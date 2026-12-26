import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/model.dart';

/// Item 9: a temporary contract, and the number that follows from it.
///
/// His rule, 22 December 2026: "كدة كده بيتحدد عدد الشفتات المطلوبة في الشهر و
/// علي اساسها عدد الايام اللي هيشتغلها من الشهر هتكون نصابة بنسبتها" - the
/// month's target is multiplied by the days he works over the month's days.
///
/// These tests hold the two things that decide whether a doctor reads short or
/// over: the whole-month cases must come out at exactly the full target, and
/// the rounding is stated here rather than discovered in a generated month.
Doctor _doctor({int target = 18, String? start, String? left}) => Doctor(
      id: 'd1',
      name: 'Dr Test',
      targetShifts: target,
      startDate: start,
      leftDate: left,
    );

void main() {
  // January 2027 has 31 days. The denominator is the month's own days, not the
  // working days, which is the denominator the leave rule already uses.
  const year = 2027;
  const month = 1;

  test('no contract dates: the full target, to the shift', () {
    expect(_doctor().targetFor(year, month), 18);
  });

  test('dates spanning the whole month: the full target, to the shift', () {
    expect(_doctor(start: '2026-12-20', left: '2027-02-10').targetFor(year, month),
        18);
  });

  test('starting on the 16th: sixteen active days of thirty-one', () {
    // 18 * 16 / 31 = 9.29, rounded to the nearest shift.
    expect(_doctor(start: '2027-01-16').targetFor(year, month), 9);
  });

  test('leaving on the 15th: fifteen active days of thirty-one', () {
    // 18 * 15 / 31 = 8.71, rounded to the nearest shift.
    expect(_doctor(left: '2027-01-15').targetFor(year, month), 9);
  });

  test('the rounding is to the nearest shift, halves up', () {
    // April 2026 has thirty days.
    // 9 * 15 / 30 = 4.5 exactly, and the half goes up.
    expect(_doctor(target: 9, start: '2026-04-16').targetFor(2026, 4), 5);
    // 9 * 14 / 30 = 4.2, and that stays down.
    expect(_doctor(target: 9, start: '2026-04-17').targetFor(2026, 4), 4);
  });

  test('a contract outside the month: nothing owed in it', () {
    expect(_doctor(left: '2026-12-31').targetFor(year, month), 0);
    expect(_doctor(start: '2027-02-01').targetFor(year, month), 0);
  });

  test('the flag off gives the flat target, whatever the dates say', () {
    expect(_doctor(start: '2027-01-16').targetFor(year, month, prorate: false),
        18);
  });

  test('a department defaults to pro-rated, and a saved department keeps it',
      () {
    const config = DepartmentConfig(
      id: 'c1',
      name: 'Test',
      hospital: '',
      coverage: {},
      shiftCodes: [],
      doctors: [],
    );
    expect(config.prorateTarget, isTrue);
    expect(config.copyWith(prorateTarget: false).prorateTarget, isFalse);
    final round = DepartmentConfig.fromJson(config.toJson());
    expect(round.prorateTarget, isTrue);
    expect(
        DepartmentConfig.fromJson(
                config.copyWith(prorateTarget: false).toJson())
            .prorateTarget,
        isFalse);
  });
}
