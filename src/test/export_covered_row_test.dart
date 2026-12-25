// The covered row on the printed sheet.
//
// He asked for one row: how many shifts the month covers, and nothing else. The
// sheet he signs carries no explanatory text, so the row is a label and the two
// numbers the month screen already shows - filled against required - and any
// explanation belongs to the legend, not to this row.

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
      coverage: {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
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

void main() {
  test('the sheet carries one covered row with the two numbers', () {
    final config = _department();
    final month = _month();
    final sheet = Exporter.html(config, month,
        labels: exportLabelsFor(const L10n(Locale('en'), {}), config),
        paperSize: 'A4');

    expect(sheet.contains('class="cover"'), isTrue,
        reason: 'the covered row is on the sheet');
    expect(sheet.contains('15 / 31'), isTrue,
        reason: 'filled against required, the same two numbers the month '
            'screen shows, and the only thing the row says');

    // The row must not grow into the sentence he banned on paper.
    final row = sheet.substring(sheet.indexOf('<tfoot>'), sheet.indexOf('</tfoot>'));
    for (final banned in ['filled', 'of 31', 'doctors', 'exactly', 'none over']) {
      expect(row.contains(banned), isFalse,
          reason: 'the covered row carries no sentence: "$banned" must not be '
              'in it');
    }
    expect(row.contains('Covered'), isTrue,
        reason: 'it carries its own label and nothing more');
  });

  test('the row closes the table, inside the grid it describes', () {
    final config = _department();
    final month = _month();
    final sheet = Exporter.html(config, month,
        labels: exportLabelsFor(const L10n(Locale('en'), {}), config),
        paperSize: 'A4');
    final tbody = sheet.indexOf('</tbody>');
    final tfoot = sheet.indexOf('<tfoot>');
    final table = sheet.indexOf('</table>', tfoot);
    expect(tbody < tfoot, isTrue,
        reason: 'a footer written inside the body is invalid nesting and a '
            'browser may reparent it out of the grid');
    expect(tfoot < table, isTrue);
  });
}
