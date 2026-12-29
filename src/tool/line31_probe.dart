// What the build actually holds for a doctor whose contract ends mid-month.
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

void main() {
  final config = DepartmentConfig(
    id: 'dept-ed',
    name: 'ED',
    hospital: 'Example Hospital',
    headName: 'Dr Head',
    headTitle: 'Consultant',
    weekendDays: const [5, 6],
    coverage: {for (var w = 1; w <= 7; w++) w: const ['A']},
    shiftCodes: const [
      ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60)
    ],
    doctors: [
      const Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 16),
      Doctor(
          id: 'doc-beta',
          name: 'Dr Beta',
          targetShifts: 15,
          leftDate: '2027-01-15'),
    ],
  );
  print('prorateTarget=${config.prorateTarget}');
  print('beta targetShifts=${config.doctors.last.targetShifts} '
      'targetFor=${config.doctors.last.targetFor(2027, 1)} '
      'numberForMonth=${numberForMonth(config.doctors.last, null, 2027, 1, prorate: config.prorateTarget)}');
  final month = RosterEngine(config, seed: 202701).generate(2027, 1);
  var held = 0;
  for (final key in month.orderedDates) {
    for (final slot in month.days[key] ?? const <Slot>[]) {
      if (slot.doctorId == 'doc-beta') held++;
    }
  }
  print('beta held=$held');
  for (final n in month.report.notes) {
    if (n.params['doctorId'] == 'doc-beta') {
      print('note ${n.code} ${n.params}');
    }
  }
}
