// A code that carries no hours counts in the doctor's own Shifts column and not
// in the day's headcount.
//
// His word, 26 December 2026: «ايوه صح» - the no-hours code counts in the
// doctor's Shifts column, and the doctors holding it are not in the day's
// number. Before this test nothing said which of the two was meant, and the
// printed sheet had no headcount row at all.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/export/exporter.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/coverage.dart';
import 'package:resus_rota/src/ui/month.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: [5, 6],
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
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'S', startMin: 0, endMin: 0, noHours: true),
      ],
      doctors: [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 14),
      ],
    );

/// One doctor, one code every day: A on the even days, S on the odd ones. So
/// fifteen shifts and sixteen no-hours days, and the two counts cannot agree by
/// accident.
MonthSchedule _month() {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    days['2026-12-${d.toString().padLeft(2, '0')}'] = [
      Slot(code: d.isEven ? 'A' : 'S', doctorId: 'doc-alpha'),
    ];
  }
  return MonthSchedule(
    year: 2026,
    month: 12,
    days: days,
    report: const GenerationReport(required: 31, filled: 15),
    terms: const MonthTerms(numbers: {'doc-alpha': 14}),
    solverVersion: 'test',
  );
}

String _sheet() {
  final config = _department();
  return Exporter.html(config, _month(),
      labels: exportLabelsFor(const L10n(Locale('en'), {}), config),
      paperSize: 'A4');
}

String _row(String sheet, String cls) {
  final start = sheet.indexOf('<tr class="$cls"');
  expect(start, greaterThan(-1), reason: 'the sheet carries a "$cls" row');
  return sheet.substring(start, sheet.indexOf('</tr>', start));
}

void main() {
  test('the Shifts column counts every code, the no-hours one included', () {
    expect(_sheet(), contains('<td class="tot">31</td>'),
        reason: 'the doctor holds 31 codes - 15 A and 16 S - and the Shifts '
            'column is his own count, so it says 31');
  });

  test('the on-duty row leaves the no-hours code out', () {
    final od = _row(_sheet(), 'od');
    expect(RegExp(r'>1</td>').allMatches(od).length, 15,
        reason: 'the fifteen even days carry A, so one doctor is on duty');
    expect(RegExp(r'>0</td>').allMatches(od).length, 16,
        reason: 'the sixteen odd days carry S, which has no hours, so nobody '
            'is counted on them');
  });

  test('the no-hours code prints in its own ink', () {
    expect(_sheet(), contains(Exporter.inkNoHours),
        reason: 'S prints in the muted ink, so the letter says what the code '
            'is without a fill behind it');
  });

  test('the covered row prints the screen\'s own numbers, per day and in all',
      () {
    // Rule 50, at his word of 26 December 2026: the sheet carries the month's
    // core coverage - covered against needed, per day and for the month - and
    // the numbers are the screen's CORE numbers, not a second count that could
    // drift from them. The comparison is against CoreCoverage, which is what
    // the screen draws.
    final config = _department();
    final month = _month();
    final core = CoreCoverage.of(config, month);
    final covered = _row(_sheet(), 'cv');

    for (final key in month.orderedDates) {
      final date = parseDateKey(key);
      final day = core.forDate(date)!;
      expect(covered, contains('>${day.filled}/${day.needed}</td>'),
          reason: 'the row says ${day.filled}/${day.needed} on '
              '${dateKey(date)}, as the screen does');
    }
    expect(covered, contains('<td class="tot">${core.filled}/${core.needed}'
        '</td>'),
        reason: 'the month\'s own pair closes the row');
  });

  test('a day short of its cover prints 3/4, not 4/4', () {
    // The point of a pair rather than a number: a day one post short has to
    // read as short on the paper. December's cover is one post a day, so the
    // first day is emptied of its doctor and the row must say 0/1 there while
    // every other day says 1/1.
    final config = _department();
    final month = _month();
    // Every day holds the cover code, then the first day is emptied: the row
    // has to read 0/1 there and 1/1 on the thirty days that still hold it.
    for (final key in month.days.keys) {
      month.days[key] = [Slot(code: 'A', doctorId: 'doc-alpha')];
    }
    final first = month.orderedDates.first;
    month.days[first] = [Slot(code: 'A')];

    final sheet = Exporter.html(config, month,
        labels: exportLabelsFor(const L10n(Locale('en'), {}), config),
        paperSize: 'A4');
    final covered = _row(sheet, 'cv');
    expect(covered, contains('>0/1</td>'),
        reason: 'the emptied day is the only one short, and the row says so');
    expect(RegExp(r'>1/1</td>').allMatches(covered).length, 30,
        reason: 'the other thirty days are whole');
  });
}
