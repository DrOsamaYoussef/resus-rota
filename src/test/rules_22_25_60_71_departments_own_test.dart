// Rules 22, 25, 60 and 71 - the department's own things: the cover of a day,
// leave and holidays, its leave types and signatures, and its logo.
//
// Each of these is a value the department owns, and the assertion is the same
// shape in all four: put the department's own value in, and the app uses that
// value rather than one of its own. Where a month is involved it is built, not
// imagined, so a program that quietly raised a day's cover or ignored a holiday
// fails here.
//
// Rule 22's day override is the one that needs care: the program must use the
// day's own cover exactly, not the weekday's, and not a number in between.
//
// Written 22 December 2026 by the rules warden, against the tree at b8a7d91.
// NOT RUN: no Dart or Flutter toolchain in this lane; the probe runs it.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/ledger.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department({
  Map<String, List<String>> dayCover = const {},
  List<String> holidays = const [],
  List<String> leaveTypes = const ['Annual', 'Sick'],
  String? logo,
  String logoPosition = 'center',
  List<Doctor> doctors = const [
    Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
    Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
  ],
}) =>
    DepartmentConfig(
      id: 'dept-own',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      chiefSignature: 'Chief, own hand',
      directorSignature: 'Director, own hand',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      dayCover: dayCover,
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day', distributable: true),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'Late', distributable: true),
      ],
      holidays: holidays,
      leaveTypes: leaveTypes,
      logoDataUri: logo,
      logoPosition: logoPosition,
      doctors: doctors,
    );

void main() {
  test('rule 22: a day\'s cover is his, and the program uses it exactly', () {
    // The second of February carries two posts where its weekday asks for one.
    final config = _department(dayCover: const {
      '2027-02-02': ['A', 'B'],
    });

    expect(config.postsFor(DateTime(2027, 2, 1)).length, 1,
        reason: 'a Monday asks for the weekday cover');
    expect(config.postsFor(DateTime(2027, 2, 2)).length, 2,
        reason: 'the second carries the cover he set, not the weekday\'s');

    final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);
    expect((schedule.days['2027-02-02'] ?? const <Slot>[]).length, 2,
        reason: 'the month is built to the day\'s own cover - neither raised '
            'nor lowered by the program');
    expect((schedule.days['2027-02-01'] ?? const <Slot>[]).length, 1);
    expect(schedule.report.baseRequirement, 29,
        reason: '28 days at one post, and the second day carrying two: the '
            'cover is counted as he set it');
  });

  test('rule 25: a holiday is counted as a holiday, and leave is not worked',
      () {
    final config = _department(
      holidays: const ['2027-02-15'],
      doctors: const [
        Doctor(
          id: 'doc-one',
          name: 'Dr One',
          targetShifts: 10,
          unavailableDates: ['2027-02-08', '2027-02-09'],
        ),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 18),
      ],
    );

    final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);
    final his = {
      for (final entry in schedule.days.entries)
        if (entry.value.any((slot) => slot.doctorId == 'doc-one')) entry.key,
    };
    expect(his.contains('2027-02-08'), isFalse,
        reason: 'he is on leave on the eighth');
    expect(his.contains('2027-02-09'), isFalse);

    // The holiday is the department's, and the year's ledger is where it is
    // counted for fairness.
    // Only an approved month moves the year (rule 13, and the ledger's own
    // refusal). The engine hands back a draft, so it is approved before the
    // year is asked to count it: the alternative would be to weaken the
    // refusal, and a draft is not part of the carry.
    final ledger = const YearLedger(year: 2027)
        .add(config, schedule.copyWith(state: MonthState.approved));
    var holidays = 0;
    for (final doctor in config.doctors) {
      holidays += ledger.of(doctor.id).holidays;
    }
    expect(holidays, greaterThan(0),
        reason: 'the fifteenth is a holiday he set, and the year counts it');
  });

  test('rule 60: the leave types and the signatures are the department\'s', () {
    final config = _department(leaveTypes: const ['Annual', 'Sick', 'Hajj']);
    final back = DepartmentConfig.fromJson(
        jsonDecode(jsonEncode(config.toJson())) as Map<String, dynamic>);

    expect(back.leaveTypes, ['Annual', 'Sick', 'Hajj'],
        reason: 'a leave type the program has never heard of is data, and it '
            'survives the file');
    expect(back.chiefSignature, 'Chief, own hand');
    expect(back.directorSignature, 'Director, own hand');

    // The list is his and only his: a department that has named none has none,
    // rather than a set of three the program brought with it.
    expect(_department(leaveTypes: const []).leaveTypes, isEmpty,
        reason: 'no leave types named means no leave types, not the program\'s');
  });

  test('rule 71: the logo is his, and it travels with the department', () {
    const logo = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUg==';
    final config = _department(logo: logo, logoPosition: 'right');
    final back = DepartmentConfig.fromJson(
        jsonDecode(jsonEncode(config.toJson())) as Map<String, dynamic>);

    expect(back.logoDataUri, logo,
        reason: 'the house logo survives the file the device writes');
    expect(back.logoPosition, 'right',
        reason: 'and so does where he put it on the sheet');
    expect(_department().logoDataUri, isNull,
        reason: 'a department with no logo has none, rather than a default one '
            'the program brought with it');
  });
}
