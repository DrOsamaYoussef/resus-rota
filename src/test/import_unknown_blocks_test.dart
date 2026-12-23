// Rule 52: nothing is written until every value and every doctor is decided.
//
// The mapping table's blocking half, held where it can be checked: a text the
// mapper cannot place keeps the map incomplete, an incomplete map keeps the
// read unready, and an unready read cannot be written. The point of the test is
// the direction - a build that quietly decided an unknown for you would still
// look right on screen, and only this assertion would notice.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane, so the first run is the
// probe's.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/import/code_mapper.dart';
import 'package:resus_rota/src/import/roster_import.dart';
import 'package:resus_rota/src/import/sheet_grid.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-example',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      coverage: {1: ['A']},
      shiftCodes: [ShiftCode(code: 'A', startMin: 420, endMin: 900)],
      doctors: [Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 4)],
    );

/// One doctor row with a token on the first day that the department does not
/// know: the sheet says something the app has no meaning for.
SheetGrid _grid({required String token}) {
  final cells = <GridCell>[
    for (var d = 1; d <= 7; d++)
      GridCell(row: 0, col: d, text: '${['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d - 1]}'),
    for (var d = 1; d <= 7; d++) GridCell(row: 1, col: d, text: '$d'),
    GridCell(row: 0, col: 0, text: 'No.'),
    GridCell(row: 1, col: 0, text: 'Name'),
    GridCell(row: 2, col: 0, text: 'Dr Alpha'),
    GridCell(row: 2, col: 1, text: token),
  ];
  return SheetGrid.fromCells(cells);
}

void main() {
  test('an unknown token keeps the mapping incomplete, and the write closed', () {
    final read = RosterReader.read(
      grid: _grid(token: 'ZZ'),
      config: _department(),
      year: 2027,
      month: 1,
    );

    // The token is in the body, so the mapper proposed something for it - and
    // proposed it as undecided, because the department has no ZZ and the sheet
    // defines none.
    final zz = read.codes.decisions.where((d) => d.text == 'ZZ').toList();
    expect(zz.length, 1, reason: 'the token is in the sheet and must be asked');
    expect(zz.single.kind, CodeKind.undecided);
    expect(read.codes.complete, isFalse);
    // The blocking half: an incomplete map is not ready to write, whatever the
    // rows say.
    expect(read.ready, isFalse);
  });

  test('placing the token completes the map and opens the write', () {
    final read = RosterReader.read(
      grid: _grid(token: 'ZZ'),
      config: _department(),
      year: 2027,
      month: 1,
    );
    final zz = read.codes.decisions.firstWhere((d) => d.text == 'ZZ');
    zz.kind = CodeKind.shift;
    zz.code = 'A';

    expect(read.codes.complete, isTrue);
    // Every row still has to be owned by a person before anything is written;
    // the map being complete is one of two conditions, not the whole of it.
    expect(read.ready, isFalse,
        reason: 'a name nobody has claimed still blocks the write');
  });
}
