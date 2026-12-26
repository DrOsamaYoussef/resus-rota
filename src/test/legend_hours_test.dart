// Rule 70 item 3: the sheet's legend is the source of a shift's hours.
//
// The import read the legend for its meaning and dropped its hours, so a month
// imported from a sheet whose codes say "S = 08:00-16:00" was built on the
// department's own hours under a code the sheet defined. These tests are the
// contract of the reader that fixes it: two written times make a shift, one
// time makes nothing, and a legend with no times at all leaves the department's
// hours alone because nothing here invents one.
//
// The second group is the compound cell: "A/B" read as A drops the B in
// silence, and the month then shows a post covered by a doctor the sheet never
// gave it to. A compound cell must stay undecided so the import stops on it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/import/code_mapper.dart';

void main() {
  test('07:00H-15:00H is read as the shift it states', () {
    final hours = CodeMapper.timesOf('07:00H-15:00H');
    expect(hours, isNotNull);
    expect(hours!.startMin, 420);
    expect(hours.endMin, 900);
  });

  test('S = 08:00-16:00 gives the same two hours', () {
    final hours = CodeMapper.timesOf('08:00\u201316:00');
    expect(hours, isNotNull);
    expect(hours!.startMin, 480);
    expect(hours.endMin, 960);
  });

  test('am/pm legends are read too', () {
    final hours = CodeMapper.timesOf('7am-3pm');
    expect(hours, isNotNull);
    expect(hours!.startMin, 420);
    expect(hours.endMin, 900);
  });

  test('a legend with one time is not a shift', () {
    expect(CodeMapper.timesOf('starts at 08:00'), isNull);
  });

  test('a legend with no time at all says nothing about hours', () {
    expect(CodeMapper.timesOf('sick leave'), isNull);
    expect(CodeMapper.timesOf('off'), isNull);
  });

  test('a cell with two codes is compound, and stays undecided', () {
    expect(CodeMapper.isCompound('A/B'), isTrue);
    expect(CodeMapper.isCompound('A B'), isTrue);
    expect(CodeMapper.isCompound('A+B'), isTrue);
  });

  test('a single code, with or without a star, is not compound', () {
    expect(CodeMapper.isCompound('A'), isFalse);
    expect(CodeMapper.isCompound('N*'), isFalse);
    expect(CodeMapper.isCompound('A*'), isFalse);
  });
}
