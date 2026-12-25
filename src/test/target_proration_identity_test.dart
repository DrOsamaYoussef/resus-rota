import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/model.dart';

/// Rule 68: a doctor's number is his own number prorated over the days he is
/// in the month, and the record keeps the number he was given.
///
/// His case, 26 December 2026: Dr Amir, 20 shifts, joined 20 December 2026,
/// last day 18 January 2027. January must be 12 and December 8. A number
/// written back into the record is then prorated again, and the month is built
/// on a smaller number than the doctor was ever given - which is how a real
/// department lost a whole doctor's worth of capacity.
void main() {
  Doctor amir() => Doctor.fromJson({
        'id': 'doctor-9',
        'name': 'Dr. Amir',
        'role': 'Registrar',
        'targetShifts': 20,
        'startDate': '2026-12-20',
        'leftDate': '2027-01-18',
        'unavailableDates': <String>[],
      });

  test('his own numbers: January 12, December 8', () {
    expect(amir().targetFor(2027, 1), 12,
        reason: '20 over the 18 days of 1-18 January, out of 31');
    expect(amir().targetFor(2026, 12), 8,
        reason: '20 over the 12 days of 20-31 December, out of 31');
    expect(amir().targetFor(2027, 2), 0,
        reason: 'his contract ended on 18 January');
  });

  test('the record keeps the raw number, and prorating never changes it', () {
    final doctor = amir();
    expect(doctor.targetShifts, 20);
    doctor.targetFor(2027, 1);
    doctor.targetFor(2026, 12);
    expect(doctor.targetShifts, 20,
        reason: 'targetFor answers a question, it does not edit the doctor');
  });

  test('a number that was prorated once and prorated again comes out short', () {
    final once = amir().targetFor(2027, 1); // 12
    final writtenBack = Doctor.fromJson({
      'id': 'doctor-9',
      'name': 'Dr. Amir',
      'role': 'Registrar',
      'targetShifts': once,
      'startDate': '2026-12-20',
      'leftDate': '2027-01-18',
    });
    final twice = writtenBack.targetFor(2027, 1);
    expect(twice, lessThan(once),
        reason: '12 prorated again gives 7, and 7 again gives 4');
  });

  test('a doctor with no contract dates keeps his number to the shift', () {
    final full = Doctor.fromJson({
      'id': 'doctor-1',
      'name': 'Dr. One',
      'role': '',
      'targetShifts': 18,
    });
    expect(full.targetFor(2027, 1), 18);
    expect(full.targetFor(2026, 12), 18);
  });
}
