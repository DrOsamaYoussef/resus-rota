// The printed sheet carries no covered row.
//
// His word, 26 December 2026: «لا مش محتاجه في ورقة الطباعة». The row that
// printed how many shifts the month covers is off the sheet, and this is the
// test that keeps it off: anything that puts a coverage row back under the grid
// fails here.
//
// It replaces the test that used to assert the row was there. The file keeps
// its name because that is where a reader looks for this rule.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/export/exporter.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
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
      ],
      doctors: [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 14),
      ],
    );

MonthSchedule _month() {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    days['2026-12-${d.toString().padLeft(2, '0')}'] = [
      Slot(code: 'A', doctorId: d.isEven ? 'doc-alpha' : null),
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

void main() {
  test('the sheet carries no covered row', () {
    final sheet = _sheet();
    expect(sheet.contains('class="cover"'), isFalse,
        reason: 'the coverage row is off the sheet the chief signs');
    expect(sheet.contains('<tfoot'), isFalse,
        reason: 'a footer written to carry it back is the same defect in '
            'another place');
    expect(sheet.contains('15 / 31'), isFalse,
        reason: 'filled against required was the whole of that row, and it is '
            'gone with it');
    expect(sheet.contains('Covered'), isFalse,
        reason: 'the label does not survive anywhere on the paper');
  });

  test('the on-duty row is what closes the grid instead', () {
    final sheet = _sheet();
    final od = sheet.indexOf('<tr class="od"');
    expect(od, greaterThan(-1), reason: 'the on-duty row is on the sheet');
    expect(od < sheet.indexOf('</tbody>'), isTrue,
        reason: 'it closes the body of the grid, not a footer under it');
    expect(od > sheet.indexOf('<tbody>'), isTrue,
        reason: 'it comes after the doctor rows');
  });
}
