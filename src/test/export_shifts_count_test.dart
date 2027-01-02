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

  test('the cover is one line in the header, not a row in the grid', () {
    // His restatement, 2 January 2027: the grid's bottom row counts doctors,
    // the same row the screen shows, and the cover is one line under the title.
    // The paper keeps the cover; it stops being a row that competes with the
    // doctors on duty.
    final config = _department();
    final month = _month();
    final core = CoreCoverage.of(config, month);
    final sheet = _sheet();
    final at = sheet.indexOf('<div class="l4">');
    expect(at, greaterThan(-1), reason: 'the header carries the cover line');
    final line = sheet.substring(at, sheet.indexOf('</div>', at));
    expect(line, contains('cover 1 a day'),
        reason: 'the department asks for one post a day');
    expect(line,
        contains('${core.filled} of ${core.needed} core shifts placed'),
        reason: 'the same count the screen draws, not a second one');
    expect(sheet.contains('<tr class="cv"'), isFalse,
        reason: 'no row of the sheet counts posts any more');
  });

  test('a day short of its cover shows in the line and in the headcount', () {
    // A day emptied of its doctor has to read as short somewhere the head can
    // see it: the header's covered count drops by one, and the on-duty row says
    // nobody stands there. The grid's rows stay about people.
    final config = _department();
    final month = _month();
    for (final key in month.days.keys) {
      month.days[key] = [Slot(code: 'A', doctorId: 'doc-alpha')];
    }
    final first = month.orderedDates.first;
    month.days[first] = [Slot(code: 'A')];

    final sheet = Exporter.html(config, month,
        labels: exportLabelsFor(const L10n(Locale('en'), {}), config),
        paperSize: 'A4');
    final at = sheet.indexOf('<div class="l4">');
    final line = sheet.substring(at, sheet.indexOf('</div>', at));
    expect(line, contains('30 of 31 core shifts placed'),
        reason: 'the emptied day is the one shift nobody holds');
    final od = _row(sheet, 'od');
    expect(od.startsWith('<tr class="od"'), isTrue);
    expect(RegExp(r'>0</td>').allMatches(od).length, 1,
        reason: 'the emptied day is the only one with nobody on duty');
    expect(RegExp(r'>1</td>').allMatches(od).length, 30,
        reason: 'the other thirty days carry the doctor');
    expect(od, contains('<td class="tot">30</td>'),
        reason: 'the row closes with the shifts placed on the sheet');
  });
}
