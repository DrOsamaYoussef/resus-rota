// A fixed department for the acceptance gate: nine doctors, January 2027,
// the same cover as his own department - four posts on a weekday (A, A*, B*, C)
// and five on a Sunday (A, A, B, B*, C) - which is 129 posts over the 31 days
// (26 x 4 + 5 x 5).
//
// Built here, in the repository, from his description of the shape: it is not
// his data, not his file, and nothing in it comes off his device.
//
// Two number sets, because they are two different cases and the arithmetic
// matters:
//   january2027Feasible    the numbers sum to 129 - the cover exactly
//   january2027Infeasible  his own numbers: 6 + 8 + 7 x 18 = 140, which is
//                          eleven above the cover
//
// The leaver's last working day is the 9th (leftDate 2027-01-09, number 6).
// The maternity leave runs to the 17th (leave 1..17, number 8, works from 18).

import 'package:resus_rota/src/model/model.dart';

/// January 2027: the 1st is a Friday, so the Sundays are 3, 10, 17, 24, 31.
const List<int> january2027Sundays = [3, 10, 17, 24, 31];

Map<int, List<String>> _cover() {
  final out = <int, List<String>>{};
  for (var d = 1; d <= 31; d++) {
    out[d] = january2027Sundays.contains(d)
        ? ['A', 'A', 'B', 'B*', 'C']
        : ['A', 'A*', 'B*', 'C'];
  }
  return out;
}

// His own shift times (his correction of 11:37): every shift is EIGHT hours,
// so the same shift tomorrow leaves 24 - 8 = 16 hours of rest, which is the
// limit exactly and therefore allowed. The first version of this fixture used
// ten- and twelve-hour shifts I made up, and that is what produced the false
// "88 forced single-day blocks" - the lengths were wrong, not the engine.
const List<ShiftCode> _codes = [
  ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'A'),
  ShiftCode(code: 'A*', startMin: 11 * 60, endMin: 19 * 60, label: 'A*'),
  ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'B'),
  ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, label: 'B*'),
  ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, label: 'C'),
  ShiftCode(code: 'C*', startMin: 7 * 60, endMin: 15 * 60, label: 'C*'),
];

/// His rules, as he states them: 16 hours' rest, no backward shift without a
/// day off, five shifts on end, three nights on end, ten blocks, one single-day
/// block, one family switch. blockMax stays soft - measured, never enforced.
const DeptRules january2027Rules = DeptRules(
  maxConsecutiveShifts: 5,
  maxConsecutiveNights: 3,
  minRestHours: 16,
  noBackwardShiftWithoutDayOff: true,
  blockTarget: 3,
  nightStartMin: 18 * 60,
  nightWindowSet: true,
  lookBackDays: 5,
  blockMaxDays: 6,
  maxBlocks: 10,
  maxSingleDayBlocks: 1,
  maxFamilySwitches: 1,
);

List<String> _daysBetween(int from, int to) {
  final out = <String>[];
  for (var d = from; d <= to; d++) {
    out.add('2027-01-${d.toString().padLeft(2, '0')}');
  }
  return out;
}

/// The leaver and the maternity leave are the same in both fixtures.
List<Doctor> _doctors(List<int> sevenNumbers) => [
      const Doctor(
        id: 'd-leaver',
        name: 'Dr Leaver',
        targetShifts: 6,
        leftDate: '2027-01-09',
      ),
      Doctor(
        id: 'd-maternity',
        name: 'Dr Maternity',
        targetShifts: 8,
        leave: const [LeaveRange(from: '2027-01-01', to: '2027-01-17', type: 'maternity')],
        unavailableDates: _daysBetween(1, 17),
      ),
      for (var i = 0; i < 7; i++)
        Doctor(id: 'd-${i + 1}', name: 'Dr ${i + 1}', targetShifts: sevenNumbers[i]),
    ];

DepartmentConfig _department(String id, List<int> sevenNumbers,
        {int singleDayCeiling = 1}) =>
    DepartmentConfig(
      id: id,
      name: 'Emergency Department',
      hospital: 'Fixture Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: _cover(),
      shiftCodes: _codes,
      rules: singleDayCeiling == 1
          ? january2027Rules
          : DeptRules(
              maxConsecutiveShifts: january2027Rules.maxConsecutiveShifts,
              maxConsecutiveNights: january2027Rules.maxConsecutiveNights,
              minRestHours: january2027Rules.minRestHours,
              noBackwardShiftWithoutDayOff:
                  january2027Rules.noBackwardShiftWithoutDayOff,
              blockTarget: january2027Rules.blockTarget,
              nightStartMin: january2027Rules.nightStartMin,
              nightWindowSet: january2027Rules.nightWindowSet,
              lookBackDays: january2027Rules.lookBackDays,
              blockMaxDays: january2027Rules.blockMaxDays,
              maxBlocks: january2027Rules.maxBlocks,
              maxSingleDayBlocks: singleDayCeiling,
              maxFamilySwitches: january2027Rules.maxFamilySwitches,
            ),
      doctors: _doctors(sevenNumbers),
    );

/// Numbers that sum to the cover exactly: 6 + 8 + (17+17+17+16+16+16+16) = 129.
DepartmentConfig january2027Feasible({int singleDayCeiling = 1}) => _department(
      'fixture-january-2027-feasible',
      const [17, 17, 17, 16, 16, 16, 16],
      singleDayCeiling: singleDayCeiling,
    );

/// His own numbers: 6 + 8 + 7 x 18 = 140, eleven above the 129 posts.
DepartmentConfig january2027Infeasible() =>
    _department('fixture-january-2027-infeasible', const [18, 18, 18, 18, 18, 18, 18]);

/// The cover the fixture asks for, counted off the coverage itself.
int january2027CoverPosts() {
  var total = 0;
  for (var d = 1; d <= 31; d++) {
    total += january2027Sundays.contains(d) ? 5 : 4;
  }
  return total;
}

/// What the doctors' numbers add up to, for the fixture in hand.
int numberTotal(DepartmentConfig config) =>
    config.doctors.fold(0, (sum, d) => sum + d.targetShifts);
