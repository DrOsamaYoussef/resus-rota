import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/accounts/accounts_session.dart';
import 'package:resus_rota/src/accounts/auth_api.dart' hide DoctorInvite;
import 'package:resus_rota/src/accounts/doctor_row.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/doctor.dart';
import 'package:resus_rota/src/ui/doctor_account.dart';

/// A draft month is not a roster.
///
/// The doctor's screen used to open the newest month the department had, and
/// said nothing about whether anybody had approved it. A doctor then plans
/// leave, swaps and travel against a grid that can still change. The rule here
/// is the one the todo states: the approved month is what he sees, and a month
/// that is not approved says so plainly instead of being drawn as final.

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-ed',
      name: 'Emergency Department',
      hospital: 'Northwind Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: [5, 6],
      coverage: {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
      shiftCodes: [ShiftCode(code: 'A', startMin: 420, endMin: 900)],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 2, accountEmail: 'dr.one@hospital.sa'),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 2),
      ],
    );

MonthSchedule _month(int month, MonthState state) => MonthSchedule(
      year: 2026,
      month: month,
      days: {
        '2026-${month.toString().padLeft(2, '0')}-01': [
          Slot(code: 'A', doctorId: 'doc-one')
        ],
        '2026-${month.toString().padLeft(2, '0')}-02': [
          Slot(code: 'A', doctorId: 'doc-two')
        ],
      },
      report: const GenerationReport(required: 2, filled: 2),
      state: state,
      revision: 3,
      approvedBy: state == MonthState.approved ? 'Dr Head' : '',
    );

Future<AppStore> _store(List<MonthSchedule> months) async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_department());
  for (final m in months) {
    await store.saveMonth('dept-ed', m);
    if (m.state == MonthState.approved) {
      await store.approveMonth('dept-ed', m, overrideReason: 'test fixture');
    }
  }
  return store;
}

AccountsSessionStore _signedIn() {
  final sessions = AccountsSessionStore();
  sessions.adopt(
    AccountSession(
        token: 'token-1',
        expiresAt: DateTime.now().add(const Duration(hours: 4))),
    identity: const AccountIdentity(
      userId: 'user-1',
      email: 'dr.one@hospital.sa',
      role: 'doctor',
      departmentId: 'dept-ed',
    ),
  );
  return sessions;
}

Future<void> _open(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(AppScope(
    store: store,
    child: MaterialApp(
      home: DoctorAccountGate(
        sessions: _signedIn(),
        lookup: DoctorMonthLookup(store),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a month nobody approved is not drawn as a roster', (tester) async {
    final store = await _store([_month(12, MonthState.draft)]);
    await _open(tester, store);

    expect(find.byType(DoctorPage), findsNothing,
        reason: 'a draft month must not be drawn as the doctor\'s roster');
    expect(find.textContaining('not approved yet'), findsOneWidget);
  });

  testWidgets('an approved month is drawn even when a newer draft sits above it',
      (tester) async {
    final store = await _store([
      _month(12, MonthState.approved),
      _month(1, MonthState.draft),
    ]);
    final lookup = DoctorMonthLookup(store);
    final identity = const AccountIdentity(
      userId: 'user-1',
      email: 'dr.one@hospital.sa',
      role: 'doctor',
      departmentId: 'dept-ed',
    );
    final month = await lookup.forAccount(identity);
    expect(month, isNotNull);
    expect(month!.schedule.month, 12,
        reason: 'the approved month, not the newer draft');

    await _open(tester, store);
    expect(find.byType(DoctorPage), findsOneWidget);
  });

  test('pendingFor is true only when nothing at all is approved', () async {
    const identity = AccountIdentity(
      userId: 'user-1',
      email: 'dr.one@hospital.sa',
      role: 'doctor',
      departmentId: 'dept-ed',
    );
    final draftOnly = DoctorMonthLookup(await _store([_month(12, MonthState.draft)]));
    expect(await draftOnly.pendingFor(identity), isTrue);

    final mixed = DoctorMonthLookup(
        await _store([_month(12, MonthState.approved), _month(1, MonthState.draft)]));
    expect(await mixed.pendingFor(identity), isFalse);
  });
}
