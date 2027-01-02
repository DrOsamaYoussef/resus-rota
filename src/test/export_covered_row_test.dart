// The printed sheet carries a covered row.
//
// This file has now said both things, and the later word wins:
//   - earlier on 26 December 2026 he said the row was not needed on the print
//     sheet («لا مش محتاجه في ورقة الطباعة»), and the file kept it off;
//   - at 18:34 the same day he reversed it: the row was missing, it prints
//     covered against needed per day and in all, in the same shape as the
//     on-duty row, with no sentence anywhere («يبقى الصف ناقص فعلًا، ويتعمل»).
//
// So the absence test is gone - it proved the absence, and the absence is now
// the defect. What the row prints is asserted in export_shifts_count_test.dart
// against the screen's own CORE count; this file keeps the place a reader looks
// for the decision, and checks that the on-duty row still stands.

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
  test('the cover is a line in the header, and the on-duty row still stands',
      () {
    // This file has said both things and the latest word wins. 26 December 2026
    // 18:34: the cover prints on the sheet. 2 January 2027: the grid's bottom
    // row counts doctors, like the screen, so the cover moves to one line under
    // the title - printed, in words, and no longer a row.
    final sheet = _sheet();
    final at = sheet.indexOf('<div class="l4">');
    expect(at, greaterThan(-1),
        reason: 'the cover is printed, in the header');
    final line = sheet.substring(at, sheet.indexOf('</div>', at));
    expect(line, contains('core shifts placed'),
        reason: 'the line says how many core shifts hold a doctor');
    final od = sheet.indexOf('<tr class="od"');
    expect(od, greaterThan(-1), reason: 'the on-duty row is printed');
    expect(sheet.contains('<tr class="cv"'), isFalse,
        reason: 'the grid has no row that counts posts');
    expect(sheet.contains('<tfoot'), isFalse,
        reason: 'a footer is the same row in another place');
  });
}
