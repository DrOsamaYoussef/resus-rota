import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/accounts/auth_api.dart';
import 'package:resus_rota/src/accounts/doctor_row.dart';
import 'package:resus_rota/src/model/model.dart';

/// An account is tied to a row in the table by something a person cannot get
/// wrong and two people cannot share: the row id the service sends, or the
/// email written on the row. Never the name.

DepartmentConfig _dept(List<Doctor> doctors) => DepartmentConfig(
      id: 'dept-1',
      name: 'Emergency Department',
      hospital: 'Northwind Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: const {1: ['A']},
      shiftCodes: const [ShiftCode(code: 'A', startMin: 0, endMin: 480)],
      doctors: doctors,
    );

AccountIdentity _identity({String doctorId = '', String email = 'x@y.z'}) =>
    AccountIdentity(
        userId: 'u1', email: email, role: 'doctor', doctorId: doctorId.isEmpty ? null : doctorId);

void main() {
  group('the row an account owns', () {
    test('the id the service sends wins, even when an email points elsewhere',
        () {
      final config = _dept(const [
        Doctor(
            id: 'd1',
            name: 'Dr One',
            targetShifts: 10,
            accountEmail: 'one@hospital.sa'),
        Doctor(
            id: 'd2',
            name: 'Dr Two',
            targetShifts: 10,
            accountEmail: 'two@hospital.sa'),
      ]);
      final row = rowForAccount(
          config, _identity(doctorId: 'd2', email: 'one@hospital.sa'));
      expect(row?.id, 'd2');
    });

    test('with no id, the email on the row decides, and case does not', () {
      final config = _dept(const [
        Doctor(
            id: 'd1',
            name: 'Dr One',
            targetShifts: 10,
            accountEmail: 'One@Hospital.SA '),
      ]);
      final row =
          rowForAccount(config, _identity(email: ' one@hospital.sa'));
      expect(row?.id, 'd1');
    });

    test('two rows claiming one email is nobody, not the first of them', () {
      final config = _dept(const [
        Doctor(
            id: 'd1',
            name: 'Dr One',
            targetShifts: 10,
            accountEmail: 'same@hospital.sa'),
        Doctor(
            id: 'd2',
            name: 'Dr Two',
            targetShifts: 10,
            accountEmail: 'same@hospital.sa'),
      ]);
      expect(rowForAccount(config, _identity(email: 'same@hospital.sa')),
          isNull);
    });

    test('a name that matches is still not an identity', () {
      final config = _dept(const [
        Doctor(id: 'd1', name: 'Dr One', targetShifts: 10),
      ]);
      // The account's email is the doctor's own name; the row has no email.
      expect(rowForAccount(config, _identity(email: 'dr.one@hospital.sa')),
          isNull);
    });

    test('an id this department does not hold is no row, not an email guess',
        () {
      final config = _dept(const [
        Doctor(
            id: 'd1',
            name: 'Dr One',
            targetShifts: 10,
            accountEmail: 'one@hospital.sa'),
      ]);
      expect(
          rowForAccount(
              config, _identity(doctorId: 'gone', email: 'one@hospital.sa')),
          isNull);
    });

    test('a doctor with no account on his row is found by nothing', () {
      final config = _dept(const [
        Doctor(id: 'd1', name: 'Dr One', targetShifts: 10),
      ]);
      expect(rowForAccount(config, _identity(email: 'one@hospital.sa')), isNull);
    });
  });

  group('the department an account belongs to', () {
    test('named by the service, it is that one', () {
      final a = _dept(const []);
      final b = DepartmentConfig(
        id: 'dept-2',
        name: 'ICU',
        hospital: 'Northwind Hospital',
        headName: 'Dr Head',
        headTitle: 'Consultant',
        weekendDays: const [5, 6],
        coverage: const {1: ['A']},
        shiftCodes: const [ShiftCode(code: 'A', startMin: 0, endMin: 480)],
        doctors: const [],
      );
      final found = departmentForAccount(
          [a, b],
          const AccountIdentity(
              userId: 'u', email: 'e', role: 'doctor', departmentId: 'dept-2'));
      expect(found?.id, 'dept-2');
    });

    test('a device holding one department can still answer', () {
      final a = _dept(const []);
      expect(
          departmentForAccount(
                  [a], const AccountIdentity(userId: 'u', email: 'e', role: 'doctor'))
              ?.id,
          'dept-1');
    });

    test('a device holding two, with no department named, answers nothing', () {
      final a = _dept(const []);
      final b = DepartmentConfig(
        id: 'dept-2',
        name: 'ICU',
        hospital: 'Northwind Hospital',
        headName: 'Dr Head',
        headTitle: 'Consultant',
        weekendDays: const [5, 6],
        coverage: const {1: ['A']},
        shiftCodes: const [ShiftCode(code: 'A', startMin: 0, endMin: 480)],
        doctors: const [],
      );
      expect(
          departmentForAccount(
              [a, b], const AccountIdentity(userId: 'u', email: 'e', role: 'doctor')),
          isNull);
    });
  });

  group('a department saved before accounts existed', () {
    test('loads with no account on any row, and saves back unchanged', () {
      final saved = {
        'id': 'd1',
        'name': 'Dr One',
        'role': 'Registrar',
        'targetShifts': 12,
        'allowedCodes': <String>[],
        'preferredCodes': <String>[],
        'unavailableDates': <String>[],
        'worksWeekends': true,
        'pins': <dynamic>[],
      };
      final doctor = Doctor.fromJson(saved);
      expect(doctor.accountEmail, '');
      // The key is written only when it has a value: a row that never had an
      // account saves exactly as it did before this field existed.
      expect(doctor.toJson().containsKey('accountEmail'), isFalse);
    });

    test('an account on the row survives the round trip', () {
      const doctor = Doctor(
          id: 'd1',
          name: 'Dr One',
          targetShifts: 12,
          accountEmail: 'one@hospital.sa');
      final again = Doctor.fromJson(doctor.toJson());
      expect(again.accountEmail, 'one@hospital.sa');
      expect(again.toJson()['accountEmail'], 'one@hospital.sa');
    });
  });
}
