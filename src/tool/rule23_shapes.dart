import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

const a = ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60);
const b = ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60);
const c = ShiftCode(code: 'N', startMin: 23 * 60, endMin: 7 * 60, night: true);

MonthSchedule build(int year, int month, int perDay) {
  final days = <String, List<Slot>>{};
  final last = DateTime(year, month + 1, 0).day;
  final codes = ['A', 'B', 'N'];
  for (var d = 1; d <= last; d++) {
    days[dateKey(DateTime(year, month, d))] = [
      for (var i = 0; i < perDay; i++) Slot(code: codes[i % 3]),
    ];
  }
  final posts = days.values.fold<int>(0, (s, v) => s + v.length);
  return MonthSchedule(
    year: year,
    month: month,
    days: days,
    report: GenerationReport(required: posts, filled: 0),
    solverVersion: 'shape',
  );
}

void measure(String name, DepartmentConfig config, MonthSchedule month) {
  final report = Validator(config).run(month);
  final lines = <String>[];
  for (final rule in report.rules) {
    for (final breach in rule.breaches) {
      lines.add('rule ${rule.rule}: ${breach.detail}');
    }
  }
  final aggregate = lines.where((l) => l.contains('add up to')).toList();
  final againstNumber = lines.where((l) => l.contains('against a number')).length;
  print('== $name: ${lines.length} lines | against a number x$againstNumber');
  for (final l in aggregate) print('   AGG: $l');
  for (final l in lines.take(3)) print('   - $l');
}

void main() {
  final ten = DepartmentConfig(
    id: 'ten', name: 'ED', hospital: 'H', headName: 'H', headTitle: 'C',
    weekendDays: const [5, 6],
    coverage: const {1: ['A', 'B', 'N'], 2: ['A', 'B', 'N'], 3: ['A', 'B', 'N'],
      4: ['A', 'B', 'N'], 5: ['A', 'B', 'N'], 6: ['A', 'B', 'N'], 7: ['A', 'B', 'N']},
    shiftCodes: const [a, b, c],
    doctors: [for (var i = 0; i < 10; i++) Doctor(id: 'd$i', name: 'Dr $i', targetShifts: 18)],
  );
  measure('180 vs 93', ten, RosterEngine(ten, seed: 202701).generate(2027, 1));

  final two = DepartmentConfig(
    id: 'two', name: 'ED', hospital: 'H', headName: 'H', headTitle: 'C',
    weekendDays: const [5, 6],
    coverage: const {1: ['A', 'B'], 2: ['A', 'B'], 3: ['A', 'B'], 4: ['A', 'B'],
      5: ['A', 'B'], 6: ['A', 'B'], 7: ['A', 'B']},
    shiftCodes: const [a, b],
    doctors: const [
      Doctor(id: 'x', name: 'Dr X', targetShifts: 30),
      Doctor(id: 'y', name: 'Dr Y', targetShifts: 28),
    ],
  );
  measure('58 vs 56 (one at target)', two,
      RosterEngine(two, seed: 202702).generate(2027, 2));

  final four = DepartmentConfig(
    id: 'four', name: 'ED', hospital: 'H', headName: 'H', headTitle: 'C',
    weekendDays: const [5, 6],
    coverage: const {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
    shiftCodes: const [a],
    doctors: const [
      Doctor(id: 'p', name: 'Dr P', targetShifts: 7),
      Doctor(id: 'q', name: 'Dr Q', targetShifts: 7, leave: [LeaveRange(from: '2027-02-10', to: '2027-02-16', type: 'annual')]),
      Doctor(id: 'r', name: 'Dr R', targetShifts: 7),
      Doctor(id: 's', name: 'Dr S', targetShifts: 7),
    ],
  );
  measure('4x7 with one on leave', four,
      RosterEngine(four, seed: 202703).generate(2027, 2));

  // 4. both conditions at once: the targets cannot fit the posts, and one
  // doctor is away long enough that his own number is out of reach.
  final both = DepartmentConfig(
    id: 'both', name: 'ED', hospital: 'H', headName: 'H', headTitle: 'C',
    weekendDays: const [5, 6],
    coverage: const {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
    shiftCodes: const [a],
    doctors: [
      const Doctor(id: 'u', name: 'Dr U', targetShifts: 20),
      Doctor(
        id: 'v',
        name: 'Dr V',
        targetShifts: 20,
        leave: const [
          LeaveRange(from: '2027-02-01', to: '2027-02-20', type: 'annual')
        ],
        // The engine reads unavailable dates; the check reads the leave range
        // to know why a doctor is short. Both carry the same twenty days.
        unavailableDates: [
          for (var d = 1; d <= 20; d++) dateKey(DateTime(2027, 2, d)),
        ],
      ),
    ],
  );
  final m4 = RosterEngine(both, seed: 202704).generate(2027, 2);
  measure('40 targets vs 28 posts, one on leave', both, m4);
  final counts = <String, int>{'u': 0, 'v': 0};
  for (final slots in m4.days.values) {
    for (final slot in slots) {
      if (slot.doctorId != null) counts[slot.doctorId!] = (counts[slot.doctorId!] ?? 0) + 1;
    }
  }
  print('   worked: Dr U ${counts['u']} / 20, Dr V ${counts['v']} / 20 (available 8 days)');
  final report4 = Validator(both).run(m4);
  for (final rule in report4.rules) {
    for (final breach in rule.breaches) {
      if (breach.detail.contains('against a number') ||
          breach.detail.contains('add up to')) {
        print('   LINE rule ${rule.rule}: ${breach.detail}');
      }
    }
  }
}
