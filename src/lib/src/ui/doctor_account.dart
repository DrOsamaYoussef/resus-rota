import 'package:flutter/material.dart';

import '../accounts/accounts_session.dart';
// The account layer has its own DoctorInvite (the invite token the service
// issues); this screen uses the month invite from the model.
import '../accounts/auth_api.dart' hide DoctorInvite;
import '../accounts/doctor_row.dart';
import '../l10n/l10n.dart';
import '../model/invitation.dart';
import 'doctor.dart';
import 'widgets.dart';

/// The doctor's screen when he is signed in with an account.
///
/// It is the same screen a link opens: the same page, the same month, the same
/// words. What changes is where the month comes from - [DoctorMonthLookup] asks
/// the store, and a store that keeps its months on the device and one that keeps
/// them on the service answer the same question. The link stays a second way in
/// and is not touched by this.
///
/// The account names the row, never the other way round: a person signed in as
/// somebody else's email sees that person's month, which is why the row is
/// matched on the id the service sends or the email on the row, and never on a
/// name.
class DoctorAccountGate extends StatefulWidget {
  final AccountsSessionStore sessions;
  final DoctorMonthSource lookup;

  /// Asked only when the session holds a token but no identity: who the token
  /// belongs to is the service's answer, not something the device remembers.
  final AuthApi? api;

  const DoctorAccountGate({
    super.key,
    required this.sessions,
    required this.lookup,
    this.api,
  });

  @override
  State<DoctorAccountGate> createState() => _DoctorAccountGateState();
}

class _DoctorAccountGateState extends State<DoctorAccountGate> {
  bool _loading = true;
  DoctorMonth? _month;
  bool _pending = false;
  String? _refusal;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  Future<void> _resolve() async {
    final token = widget.sessions.token;
    if (token == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    AccountIdentity? identity = widget.sessions.identity;
    if (identity == null && widget.api != null) {
      try {
        identity = await widget.api!.me(token);
        widget.sessions.remember(identity);
      } on AuthError catch (error) {
        if (mounted) {
          setState(() {
            _loading = false;
            _refusal = error.message;
          });
        }
        return;
      }
    }
    if (identity == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final month = await widget.lookup.forAccount(identity);
    // A draft is not a roster: when nothing is approved, the screen says so
    // instead of drawing the month nobody signed off.
    final pending =
        month == null ? await widget.lookup.pendingFor(identity) : false;
    if (!mounted) return;
    setState(() {
      _month = month;
      _pending = pending;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_refusal != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_refusal!),
          ),
        ),
      );
    }
    final month = _month;
    if (month == null) {
      // Three different nothings, said differently: an account with no row is a
      // head who has not linked him yet; a row with no month is a department
      // that has not built one; a built month nobody approved is a draft, and
      // saying "not built" or drawing it as a roster would both be wrong. One
      // sentence for all three would send him to the wrong person.
      final identity = widget.sessions.identity;
      final linked = identity == null
          ? false
          : hasDoctorRow(widget.lookup, identity);
      return Scaffold(
        appBar: titledBar(context, title: l.t('doctorView')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _pending
                  ? l.t('doctorMonthNotApproved')
                  : linked
                      ? l.t('doctorNoMonth')
                      : l.t('doctorNoRow'),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    return DoctorPage(
      invite: DoctorInvite.fromSchedule(
          month.config, month.schedule, month.doctorId),
    );
  }
}

/// Whether the account has a row at all, which is what tells "not linked yet"
/// apart from "linked, but nothing built".
bool hasDoctorRow(DoctorMonthSource lookup, AccountIdentity identity) {
  // The store knows which department owns the account and whether it has a row
  // for him. A server-backed source has already answered for this account by
  // the time this is asked, so there is no local row to look for.
  if (lookup is! DoctorMonthLookup) return true;
  final department =
      departmentForAccount(lookup.store.departments, identity);
  if (department == null) return false;
  return rowForAccount(department, identity) != null;
}
