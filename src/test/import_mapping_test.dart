// A month read from a sheet has to be able to say what its own codes meant and
// which hospital the sheet named, months later, without the file. These tests
// are the record surviving the round trip through storage.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/model/model.dart';

void main() {
  test('a month keeps the import mapping it was read with', () {
    const terms = MonthTerms(
      importMapping: {'S': 'shift', 'OFF': 'dayOff', 'AL': 'leave'},
      importHospital: 'King Fahd Hospital',
    );
    final back = MonthTerms.fromJson(terms.toJson());
    expect(back.importMapping, {'S': 'shift', 'OFF': 'dayOff', 'AL': 'leave'});
    expect(back.importHospital, 'King Fahd Hospital');
  });

  test('a month with no mapping does not pretend to have one', () {
    final back = MonthTerms.fromJson(const MonthTerms().toJson());
    expect(back.importMapping, isEmpty);
    expect(back.importHospital, isNull);
    expect(back.isEmpty, isTrue);
  });

  test('copying a month keeps the mapping and the hospital', () {
    const terms = MonthTerms(
      importMapping: {'S': 'shift'},
      importHospital: 'King Fahd Hospital',
    );
    final copied = terms.withNumber('d1', 12);
    expect(copied.importMapping, {'S': 'shift'});
    expect(copied.importHospital, 'King Fahd Hospital');
  });
}
