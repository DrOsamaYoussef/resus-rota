// Rule 63: a sheet may suggest the numbers, and only suggest.
//
// What is asserted: reading a real workbook produces a suggested number for
// every doctor the sheet maps, and reading it changes nothing - the department's
// doctors keep the numbers they had, and the month that comes out of the read is
// a draft. What is not asserted: that the screen shows the suggestion next to
// the number it came from; that is the import screen's job and needs a widget
// test of its own.
//
// Written 27 December 2026 on branch rule36-share, for the rule-numbered suite.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/import/workbook_import.dart';
import 'package:resus_rota/src/import/xlsx_archive.dart';
import 'package:resus_rota/src/model/model.dart';

const _fixture = 'test/fixtures/excel_import/alternate-layout.xlsx';

void main() {
  test('rule 63: the sheet suggests a number for every doctor and writes none', () {
    final book = XlsxArchive.open(File(_fixture).readAsBytesSync());
    final sheet = SheetPlan.read(book).single;
    final config = firstDepartment(
        sheets: [sheet],
        id: 'rule63',
        name: 'Night clinic',
        hospital: 'Alder Hospital');
    final before = config.doctors.map((d) => d.targetShifts).toList();

    final read = sheet.preview(config)!;

    expect(read.suggestedNumbers.keys.toSet(), config.doctors.map((d) => d.id).toSet(),
        reason: 'every doctor the sheet maps gets a suggestion, and only those');
    expect(read.suggestedNumbers.values.every((n) => n >= 0), isTrue);

    final after = config.doctors.map((d) => d.targetShifts).toList();
    expect(after, before,
        reason: 'reading the sheet must not write a number into the department');

    final schedule = read.toSchedule();
    expect(schedule.state, MonthState.draft,
        reason: 'the month a read produces is a draft: applying is the head\'s decision');
  });
}
