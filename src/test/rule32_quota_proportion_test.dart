import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/model/model.dart';

/// Rule 32: a doctor's monthly target is cut down to the days his contract
/// covers that month.
///
/// Written by the build lane, not by the fairness lane that wrote the other
/// two tests in this batch: that file was lost before it reached me. It holds
/// the behaviour `model.dart:625` describes - the month's target multiplied by
/// the days the contract covers over the month's own days - and nothing more.
/// If a case below is wrong, it is my reading that is wrong, not the engine's.
void main() {
  Doctor doctor({int target = 14, String? start, String? left}) => Doctor(
        id: 'doc-1',
        name: 'Dr One',
        targetShifts: target,
        startDate: start,
        leftDate: left,
      );

  test('no contract dates: the full target, to the shift', () {
    final d = doctor(target: 14);
    expect(d.targetFor(2026, 12), 14);
    expect(d.targetFor(2026, 2), 14);
  });

  test('dates that span the month: the ratio is exactly 1', () {
    // 1 Nov to 31 Jan covers December whole.
    final d = doctor(target: 15, start: '2026-11-01', left: '2027-01-31');
    expect(d.targetFor(2026, 12), 15);
  });

  test('a start inside the month cuts the target to the days left', () {
    // December has 31 days. Starting on the 16th leaves 16 days (16..31).
    final d = doctor(target: 31, start: '2026-12-16');
    expect(d.targetFor(2026, 12), 16);
  });

  test('a leaving date inside the month cuts the target to the days worked', () {
    // December, leaving on the 15th: 15 days (1..15).
    final d = doctor(target: 31, left: '2026-12-15');
    expect(d.targetFor(2026, 12), 15);
  });

  test('both dates inside the month: the window between them', () {
    // 10..20 December is 11 days of 31.
    final d = doctor(target: 31, start: '2026-12-10', left: '2026-12-20');
    expect(d.targetFor(2026, 12), 11);
  });

  test('a contract that misses the month entirely: nothing to work', () {
    final d = doctor(target: 14, start: '2027-02-01');
    expect(d.targetFor(2026, 12), 0);
    final gone = doctor(target: 14, left: '2026-11-30');
    expect(gone.targetFor(2026, 12), 0);
  });

  test('the month is the denominator, not the working days', () {
    // February 2026 has 28 days; a contract starting on the 8th leaves 21.
    final d = doctor(target: 28, start: '2026-02-08');
    expect(d.targetFor(2026, 2), 21);
  });

  test('prorate: false keeps the full target', () {
    final d = doctor(target: 31, start: '2026-12-16');
    expect(d.targetFor(2026, 12, prorate: false), 31);
  });

  test('a contract that starts on the last day of a 31-day month', () {
    // December has 31 days and the contract starts on the 31st: one day of 31.
    // The arithmetic gives 31 * 1 / 31 = 1, and the edge worth holding is that
    // it is 1 and not 0 - a start date equal to the month's last day is still
    // a day he works, not a contract that missed the month.
    final d = doctor(target: 31, start: '2026-12-31');
    expect(d.targetFor(2026, 12), 1);
    // And the same for leaving on the 1st: one day, the first.
    final left = doctor(target: 31, left: '2026-12-01');
    expect(left.targetFor(2026, 12), 1);
  });

  test('the result rounds to the nearest shift', () {
    // 14 of 31 days: 14 * 14 / 31 = 6.32 -> 6. Starting on the 18th leaves 14.
    final d = doctor(target: 14, start: '2026-12-18');
    expect(d.targetFor(2026, 12), 6);
  });
}

