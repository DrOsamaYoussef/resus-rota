// Two tabs can both claim January: `JANUARY` and `JANURARY`, one letter apart.
// The dropdown picks by index, so choosing the wrong tab was silent - the
// import read the wrong sheet and built a month from it. These tests are the
// matcher the screen asks before it opens anything.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/import/sheet_month.dart';

void main() {
  test('two tabs that both say January are both returned', () {
    expect(sheetsMatchingMonth(['JANURARY 2027', 'JANUARY 2027'], 1), [0, 1]);
  });

  test('one tab that says January is returned once', () {
    expect(sheetsMatchingMonth(['ROTA JANUARY 2027', 'FEBRUARY'], 1), [0]);
  });

  test('a tab that is not this month is not returned', () {
    expect(sheetsMatchingMonth(['FEBRUARY', 'NOTES'], 1), isEmpty);
  });

  test('a year or a bracket is not the month', () {
    expect(sheetsMatchingMonth(['2027', 'Sheet1', 'JAN'], 1), [2]);
  });
}
