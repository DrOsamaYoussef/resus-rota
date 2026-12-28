// Rule 18 and his decision of 28 December 2026: a number written on the month is
// a hard number.
//
// «لو اتعدل ف هو بيضغط ويكون هو الرقم القابل للتنفيذ بدون تقريب او تصغير» - when
// the head writes a number on the month, that number is what the build executes,
// with no proration, no rounding and no cap. The settings' number stays the
// default and rule 31 prorates that default alone.
//
// Measured on the backup of 28 December 2026 before this test: a written 8 came
// out of the build as 4, because store.generateMonth wrote the written number
// onto doctor.targetShifts and the engine prorated it a second time, and the
// month then reported "4 shifts against a number of 8" - neither number the
// head had set.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-hard',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A'],
          2: ['A'],
          3: ['A'],
          4: ['A'],
          5: ['A'],
          6: ['A'],
          7: ['A'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ],
        doctors: [
          // Joins on the 20th: the settings' number prorates to a part month.
          Doctor(
              id: 'doc-part',
              name: 'Dr Part',
              targetShifts: 18,
              startDate: '2026-12-20'),
          Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 12),
          Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 12),
        ],
      );

  test('a written number is taken literally, not prorated', () {
    final config = department();
    final part = config.doctorById('doc-part')!;
    final prorated = part.targetFor(2026, 12, prorate: true);
    expect(prorated, lessThan(18),
        reason: 'the fixture has to prorate, or the test proves nothing');
    final written = const MonthTerms(numbers: {'doc-part': 8});
    expect(
        numberForMonth(part, written, 2026, 12, prorate: true), 8,
        reason: 'a number written on the month is not prorated');
    expect(numberForMonth(part, null, 2026, 12, prorate: true), prorated,
        reason: 'with nothing written the settings number prorates as rule 31 '
            'says');
    expect(numberForMonth(part, null, 2026, 12, prorate: false), 18,
        reason: 'and proration off means the flat number');
  });

  test('a written zero stays zero', () {
    final part = department().doctorById('doc-part')!;
    expect(numberForMonth(part, const MonthTerms(numbers: {'doc-part': 0}),
        2026, 12, prorate: true), 0,
        reason: 'nothing in the number path may raise a written zero to one');
  });

  test('a written four and a written two are built as four and two', () {
    // The backup of 28 December 2026 carried 4 and 2 on the month and the build
    // reported "4 shifts against a number of 8": the numbers the head wrote were
    // prorated a second time on the way to the build.
    final config = department();
    final terms = const MonthTerms(numbers: {'doc-part': 4, 'doc-two': 2});
    final month = RosterEngine(config, seed: 5, existing: MonthSchedule(
      year: 2026,
      month: 12,
      days: const {},
      report: const GenerationReport(required: 31, filled: 0),
      terms: terms,
    )).generate(2026, 12);
    expect(month.report.targets['doc-part'], 4,
        reason: 'a written 4 is built as 4, whatever the contract days are');
    expect(month.report.targets['doc-two'], 2,
        reason: 'a written 2 is built as 2');
    final lines = month.report.notes
        .where((n) => n.code == 'overTarget')
        .map((n) => '${n.params['detail'] ?? n.params}')
        .join(' | ');
    expect(lines.contains('of 8'), isFalse,
        reason: 'nothing may judge either of them against 8: $lines');
  });

  test('the built month holds the number the month carries', () {
    final config = department();
    final terms = const MonthTerms(numbers: {'doc-part': 8});
    final month = RosterEngine(config, seed: 11, existing: MonthSchedule(
      year: 2026,
      month: 12,
      days: const {},
      report: const GenerationReport(required: 31, filled: 0),
      terms: terms,
    )).generate(2026, 12);
    expect(month.report.targets['doc-part'], 8,
        reason: 'the build is judged against the number written on the month');
    final overTarget = month.report.notes
        .where((n) => n.code == 'overTarget')
        .map((n) => '${n.params['detail'] ?? n.params}')
        .toList();
    expect(overTarget.any((line) => line.contains('of 4')), isFalse,
        reason: 'the month may not judge him against a prorated 4: $overTarget');
  });
}
