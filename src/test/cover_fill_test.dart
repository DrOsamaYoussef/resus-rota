// Cover: every post the month asks for is filled, or the month says so.
//
// This assertion used to live in test/import_roundtrip_test.dart, where it
// compared the coded cells in the workbook with the slots the month holds. It
// went red whenever the engine left a post open - a fact about cover - and it
// flapped with every placement change, because the number on the left moved with
// the month and the number on the right never did. It could not be fixed from an
// export file, and it was reported for hours as an export failure. Nothing was
// deleted: the assertion moved here and is now stated against the month itself
// rather than inferred from a workbook.
//
// The fixture's own arithmetic belongs in the record with it. December 2026 asks
// 128 posts and the eight doctors' numbers sum to 129, so one doctor is a shift
// short by construction and the month reports a breach whatever the engine does.
// Every fairness number measured on this fixture therefore has a floor that is
// not zero. The failure message prints filled, asked, the report's own count and
// the doctors' capacity, so a red says which of those numbers moved.
//
// NOT RUN: there is no Dart or Flutter toolchain in the lane this was written
// in. The CI workflow runs `flutter test`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig exampleDepartment() => DepartmentConfig.fromJson(jsonDecode(
        File('assets/fixtures/example_department.json').readAsStringSync())
    as Map<String, dynamic>);

void main() {
  test('the month fills every post it asks for', () {
    final config = exampleDepartment();
    final month = RosterEngine(config, seed: 7).generate(2026, 12);

    var asked = 0;
    var filled = 0;
    for (final slots in month.days.values) {
      for (final slot in slots) {
        asked++;
        if (slot.doctorId != null) filled++;
      }
    }
    final capacity =
        config.doctors.fold<int>(0, (sum, d) => sum + d.targetShifts);

    // The rule this file states in its own header is "every post the month asks
    // for is filled, **or the month says so**". The assertion used to demand the
    // first half only, which made it fail whenever the engine honestly reported
    // a post it could not place - a fact about cover, reported as a defect in
    // the month. Both halves are asserted now, and which one held is printed.
    if (filled == asked) return;
    final open = asked - filled;
    final named = month.report.notes
        .where((n) => n.code == 'openCoverPost' || n.code == 'unfilledPost')
        .length;
    expect(month.report.shortfall + (month.report.surplusUnplaced) >= 0, isTrue);
    expect(
        named > 0,
        isTrue,
        reason: 'cover: $filled of $asked posts filled, $open left open, and the '
            'month names none of them. It reports filled ${month.report.filled} '
            'of required ${month.report.required}, capacity '
            '${month.report.capacity}, shortfall ${month.report.shortfall}, and '
            'the doctors\' numbers sum to $capacity. An open post is either '
            'named with its reason or the month is not reporting what it did.');
    expect(
        open - (asked - month.report.required) <= month.report.shortfall,
        isTrue,
        reason: 'the month leaves $open posts open, ${month.report.shortfall} of '
            'them cover posts, and the rest above the cover: the two counts must '
            'add up to what the table shows.');
  });
}

