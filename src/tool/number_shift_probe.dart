// How many doctors on a partial contract does the number resolver move?
//
//     dart run tool/number_shift_probe.dart
//
// One line per shape: the contract, the target, the number the month asks for
// with the written number absent and the department prorating, for two months
// (one the contract sits inside, one it spans). Run it on two trees and diff -
// the point is what moved between them, not what the number is.
import 'package:resus_rota/src/model/model.dart';

Doctor _doctor({String? start, String? left, int target = 18}) => Doctor(
      id: 'd',
      name: 'Dr One',
      targetShifts: target,
      startDate: start,
      leftDate: left,
    );

void main() {
  const shapes = <String, (String?, String?)>{
    'no contract dates': (null, null),
    'starts mid-month (12th)': ('2027-03-12', null),
    'starts on the 1st': ('2027-03-01', null),
    'ends mid-month (18th)': (null, '2027-03-18'),
    'ends on the last day': (null, '2027-03-31'),
    'both inside the month (5th..22nd)': ('2027-03-05', '2027-03-22'),
    'starts mid-month, ends in a later month': ('2027-03-12', '2027-05-10'),
    'started before, ends mid-month': ('2026-11-01', '2027-03-18'),
    'misses the month entirely': ('2027-06-01', null),
    'starts on the last day': ('2027-03-31', null),
  };
  for (final entry in shapes.entries) {
    final (start, left) = entry.value;
    for (final target in [18, 10, 0]) {
      final doctor = _doctor(start: start, left: left, target: target);
      final inMonth =
          numberForMonth(doctor, null, 2027, 3, prorate: true);
      final spanning =
          numberForMonth(doctor, null, 2027, 7, prorate: true);
      // ignore: avoid_print
      print('${entry.key} | target $target | March $inMonth | July $spanning');
    }
  }
}
