import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../model/invitation.dart';
import 'doctor.dart';

/// What the address said about a doctor link.
///
/// A link is the only way a doctor reaches his own month: there is no sign-up
/// and no list of doctors to browse. The three answers are kept apart on
/// purpose - no link, a link that decoded, and a link that was there and did
/// not decode. The third used to be folded into the first, so a doctor whose
/// link was broken by a chat app was dropped into the head's app with no word
/// about the link he had been sent.
class DoctorLink {
  final DoctorInvite? invite;

  /// Whether the address carried a `doctor=` fragment at all.
  final bool present;

  /// Why a link that was present could not be read.
  final Object? error;

  const DoctorLink({this.invite, this.present = false, this.error});

  static const DoctorLink none = DoctorLink();

  bool get ok => invite != null;
  bool get broken => present && invite == null;
}

/// Reads the doctor link out of the address.
///
/// Call it in main(), before the app starts. Two places are read, in this order:
///
///  * `?doctor=...` in the query, where web/index.html moves the token at
///    document start - the framework rewrites the address as it boots and takes
///    the fragment with it, so the fragment alone is not a safe place to keep it;
///  * `doctor=...` in the fragment, which is what the link itself carries and
///    what a plain load of the address still has.
///
/// [url] is for tests; the app reads the live address.
DoctorLink doctorLinkFromUrl([Uri? url]) {
  final address = url ?? Uri.base;
  final query = address.queryParameters['doctor'];
  if (query != null && query.isNotEmpty) return _readLink(query);
  final fragment = address.fragment;
  final marker = fragment.indexOf('doctor=');
  if (marker < 0) return DoctorLink.none;
  final token = fragment.substring(marker + 'doctor='.length);
  if (token.isEmpty) {
    return const DoctorLink(
        present: true, error: InviteError('This doctor link is empty.'));
  }
  return _readLink(token);
}

DoctorLink _readLink(String token) {
  try {
    return DoctorLink(invite: DoctorInvite.decode(token), present: true);
  } on InviteError catch (e) {
    return DoctorLink(present: true, error: e);
  }
}

/// Shown in place of the head's app when the address carried a doctor link that
/// did not decode. The words are the app's own: a sentence a person can act on.
class DoctorLinkBrokenPage extends StatelessWidget {
  final Object? error;
  const DoctorLinkBrokenPage({super.key, this.error});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final detail = error?.toString() ?? '';
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.link_off, size: 48),
              const SizedBox(height: 16),
              Text(
                l.t('badDoctorLink'),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              if (detail.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  detail,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A head can also open a link he was sent on the phone, by pasting it.
Future<void> openDoctorLinkDialog(BuildContext context) async {
  final l = L10n.of(context);
  final controller = TextEditingController();
  final invite = await showDialog<DoctorInvite>(
    context: context,
    builder: (context) => AlertDialog(
        scrollable: true,
      title: Text(l.t('openDoctorLink')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.t('doctorLinkHint'),
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 10),
          TextField(
            controller: controller,
            autofocus: true,
            maxLines: 2,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l.t('cancel'))),
        FilledButton(
          onPressed: () {
            final text = controller.text.trim();
            final marker = text.indexOf('doctor=');
            final token = marker >= 0 ? text.substring(marker + 7) : text;
            try {
              Navigator.pop(context, DoctorInvite.decode(token));
            } on InviteError catch (e) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text('${l.t('badDoctorLink')}: $e')));
            }
          },
          child: Text(l.t('open')),
        ),
      ],
    ),
  );
  if (invite == null || !context.mounted) return;
  await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DoctorPage(invite: invite)));
}
