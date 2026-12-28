import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/accounts/accounts_session.dart';
import 'package:resus_rota/src/accounts/auth_api.dart' hide DoctorInvite;
import 'package:resus_rota/src/model/invitation.dart';
import 'package:resus_rota/src/accounts/doctor_row.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/doctor.dart';
import 'package:resus_rota/src/ui/doctor_account.dart';

/// A doctor signed in with an account opens his month without a link, and the
/// link still opens the same page. One screen, two ways in.

DepartmentConfig _department({String accountEmail = 'dr.one@hospital.sa'}) =>
    DepartmentConfig(
      id: 'dept-ed',
      name: 'Emergency Department',
      hospital: 'Northwind Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: const {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: const [ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60)],
      doctors: [
        Doctor(
            id: 'doc-one',
            name: 'Dr One',
            targetShifts: 2,
            accountEmail: accountEmail),
        const Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 2),
      ],
    );

MonthSchedule _month() => MonthSchedule(
      year: 2026,
      month: 12,
      days: {
        '2026-12-01': [Slot(code: 'A', doctorId: 'doc-one')],
        '2026-12-02': [Slot(code: 'A', doctorId: 'doc-two')],
      },
      report: const GenerationReport(required: 2, filled: 2),
      state: MonthState.approved,
      revision: 3,
      approvedBy: 'Dr Head',
    );

Future<AppStore> _store({DepartmentConfig? department, bool withMonth = true}) async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(department ?? _department());
  if (withMonth) {
    // Approved the way the app approves: saveMonth normalises a month to
    // 'saved', and only approveMonth makes it the month a doctor may read.
    await store.saveMonth('dept-ed', _month());
    await store.approveMonth('dept-ed', _month(), overrideReason: 'test fixture');
  }
  return store;
}

AccountsSessionStore _signedIn(AccountIdentity identity) {
  final sessions = AccountsSessionStore();
  sessions.adopt(
    AccountSession(
        token: 'token-1',
        expiresAt: DateTime.now().add(const Duration(hours: 4))),
    identity: identity,
  );
  return sessions;
}

AccountIdentity _identity({String doctorId = '', String email = 'dr.one@hospital.sa'}) =>
    AccountIdentity(
      userId: 'user-1',
      email: email,
      role: 'doctor',
      doctorId: doctorId.isEmpty ? null : doctorId,
      departmentId: 'dept-ed',
    );

void main() {
  testWidgets('a doctor signed in by the id the service sent sees his month',
      (tester) async {
    final store = await _store();
    final sessions = _signedIn(_identity(doctorId: 'doc-one'));

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: DoctorAccountGate(
          sessions: sessions,
          lookup: DoctorMonthLookup(store),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(DoctorPage), findsOneWidget,
        reason: 'the account opens the same page a link opens');
    expect(find.text('Dr One'), findsWidgets);
    expect(find.textContaining('Your days'), findsWidgets);
  });

  testWidgets('a doctor whose row carries his email, with no id, sees it too',
      (tester) async {
    final store = await _store();
    final sessions = _signedIn(_identity(email: 'DR.One@Hospital.SA'));

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: DoctorAccountGate(
          sessions: sessions,
          lookup: DoctorMonthLookup(store),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(DoctorPage), findsOneWidget);
  });

  testWidgets('an account with no row is told so, not shown an empty month',
      (tester) async {
    final store = await _store(
        department: _department(accountEmail: 'somebody.else@hospital.sa'));
    final sessions = _signedIn(_identity(email: 'dr.one@hospital.sa'));

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: DoctorAccountGate(
          sessions: sessions,
          lookup: DoctorMonthLookup(store),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(DoctorPage), findsNothing);
    expect(find.textContaining('not linked to a doctor'), findsOneWidget);
  });

  testWidgets('a row with no month says that instead', (tester) async {
    final store = await _store(withMonth: false);
    final sessions = _signedIn(_identity(doctorId: 'doc-one'));

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: DoctorAccountGate(
          sessions: sessions,
          lookup: DoctorMonthLookup(store),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(DoctorPage), findsNothing);
    expect(find.textContaining('no month has been built'), findsOneWidget);
  });

  testWidgets('the link still opens the same page, with no account at all',
      (tester) async {
    final config = _department();
    final schedule = _month();
    final invite =
        DoctorInvite.fromSchedule(config, schedule, 'doc-one');

    await tester.pumpWidget(MaterialApp(home: DoctorPage(invite: invite)));
    await tester.pumpAndSettle();

    expect(find.byType(DoctorPage), findsOneWidget);
    expect(find.text('Dr One'), findsWidgets);
  });
}
