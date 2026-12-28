// The numbers the head actually writes, measured on a department of our own:
// 0, 1, 2, 4, 8 and 18. His instruction of 28 December 2026: every figure we
// report is measured on a test department we built, with the numbers he uses, so
// a defect like the zero shows up here and not in his month.
//
// Two paths, one rule (numberForMonth): a number written on the month is
// executed as written, and a department with nothing written on the month is
// held to the settings' numbers, prorated by rule 31.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

void main() {
  const cases = <String, int>{
    'doc-zero': 0,
    'doc-one': 1,
    'doc-two': 2,
    'doc-four': 4,
    'doc-eight': 8,
    'doc-eighteen': 18,
  };

  DepartmentConfig department() => DepartmentConfig(
        id: 'dept-cases',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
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
        shiftCodes: const [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ],
        doctors: [
          for (final entry in cases.entries)
            Doctor(
                id: entry.key,
                name: 'Dr ${entry.key.split('-').last}',
                targetShifts: entry.value),
        ],
      );

  MonthSchedule blank(MonthTerms terms) => MonthSchedule(
        year: 2026,
        month: 12,
        days: const {},
        report: const GenerationReport(required: 31, filled: 0),
        terms: terms,
      );

  test('a written number is built as written for every case he uses', () {
    final month = RosterEngine(department(), seed: 3,
            existing: blank(const MonthTerms(numbers: cases)))
        .generate(2026, 12);
    for (final entry in cases.entries) {
      expect(month.report.targets[entry.key], entry.value,
          reason: 'a written ${entry.value} must be built as ${entry.value}');
    }
    expect(month.report.perDoctor['doc-zero'] ?? 0, 0,
        reason: 'the doctor written as 0 works no shift at all');
    for (final entry in cases.entries) {
      expect(month.report.perDoctor[entry.key] ?? 0, entry.value,
          reason: 'the month must place exactly the number written for '
              '${entry.key}: ${entry.value}');
    }
    expect(month.report.filled, 33,
        reason: 'the month carries the numbers it was given: 0+1+2+4+8+18');
    expect(month.report.required, 31,
        reason: 'and the cover it was asked for: one post a day for 31 days');
  });

  test('with nothing written the settings numbers stand, and they prorate', () {
    final config = department();
    final month = RosterEngine(config, seed: 3, existing: blank(const MonthTerms()))
        .generate(2026, 12);
    for (final entry in cases.entries) {
      final doctor = config.doctorById(entry.key)!;
      expect(month.report.targets[entry.key],
          doctor.targetFor(2026, 12, prorate: config.prorateTarget),
          reason: 'no written number means the settings number for ${entry.key}');
    }
    expect(month.report.perDoctor['doc-zero'] ?? 0, 0,
        reason: 'a doctor the settings give 0 shifts works none');
  });
}
