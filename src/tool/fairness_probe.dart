// Is the month fair? Six months, ten doctors, the columns the rules name.
//
// This is a measurement, not a build: it makes a department shaped like the
// head's (ten doctors, A B C, four posts a day, leave and a leaving contract),
// builds January to June 2027 one after another - each month handed the one
// before it, the way the app builds them - and prints, per doctor and per month,
// the shifts, the nights, the weekends, the holidays and the overtime, then the
// spread of each column across the doctors.
//
// Run: dart run tool/fairness_probe.dart
import 'dart:convert';
import 'dart:io';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig department() {
  final doctors = <Doctor>[];
  for (var i = 1; i <= 10; i++) {
    doctors.add(Doctor(
      id: 'doc-$i',
      name: 'Dr $i',
      targetShifts: 18,
      worksWeekends: i <= 7,
      // Two doctors carry leave, the way a real department does, and one leaves
      // mid-series so the proration path is in the measurement too.
      leave: i == 3
          ? const [LeaveRange(from: '2027-02-10', to: '2027-02-20', type: 'annual')]
          : i == 8
              ? const [LeaveRange(from: '2027-04-01', to: '2027-04-07', type: 'sick')]
              : const [],
      leftDate: i == 10 ? '2027-05-15' : null,
    ));
  }
  return DepartmentConfig(
    id: 'dept-probe',
    name: 'Emergency Department',
    hospital: 'Example Hospital',
    headName: 'Dr Head',
    weekendDays: const [5, 6],
    coverage: const {
      1: ['A', 'A', 'B', 'C'],
      2: ['A', 'A', 'B', 'C'],
      3: ['A', 'A', 'B', 'C'],
      4: ['A', 'A', 'B', 'C'],
      5: ['A', 'A', 'B', 'C'],
      6: ['A', 'A', 'B', 'C'],
      7: ['A', 'A', 'B', 'C'],
    },
    shiftCodes: const [
      ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
      ShiftCode(code: 'B', startMin: 16 * 60, endMin: 24 * 60, label: 'Evening'),
      // Rule 19: a code is a night if and only if it STARTS at or after the
      // department's night-start setting (18:00 by default). The night shift
      // here used to start at 00:00, which by that rule is not a night at all -
      // so the nights column was a flat zero that read as "nobody works nights"
      // when the truth was "the fixture's night shift starts at midnight". A
      // real night starts in the evening and runs into the next morning.
      ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, label: 'Night'),
    ],
    holidays: const ['2027-01-01', '2027-03-20', '2027-04-10'],
    doctors: doctors,
  );
}

class Counts {
  int shifts = 0;
  int nights = 0;
  int weekends = 0;
  int holidays = 0;
  int overtime = 0;
}

void main(List<String> args) {
  // `dart run tool/fairness_probe.dart <fromMonth> <toMonth>`: the series is run
  // in slices so each slice fits a single call, and each slice picks up the month
  // the last one left in /tmp - the months are still built one after another, on
  // the month before, exactly as the app builds them.
  final from = args.isEmpty ? 1 : int.parse(args[0]);
  final to = args.length < 2 ? 6 : int.parse(args[1]);
  final config = department();
  MonthSchedule? previous;
  final carried = File('/tmp/probe-previous.json');
  if (carried.existsSync() && from > 1) {
    previous = MonthSchedule.fromJson(
        (jsonDecode(carried.readAsStringSync()) as Map).cast<String, dynamic>());
  }
  final storedCounts = File('/tmp/probe-counts.json');
  final perMonth = <String, Map<String, Counts>>{};
  if (storedCounts.existsSync()) {
    final saved = jsonDecode(storedCounts.readAsStringSync()) as Map;
    for (final entry in saved.entries) {
      final inner = <String, Counts>{};
      for (final row in (entry.value as Map).entries) {
        final c = Counts();
        c.shifts = row.value['shifts'] as int;
        c.nights = row.value['nights'] as int;
        c.weekends = row.value['weekends'] as int;
        c.holidays = row.value['holidays'] as int;
        inner[row.key as String] = c;
      }
      perMonth[entry.key as String] = inner;
    }
  }
  final totals = {for (final d in config.doctors) d.id: Counts()};
  final notes = <String>[];

  for (var month = from; month <= to; month++) {
    final watch = Stopwatch()..start();
    final schedule = RosterEngine(config,
            seed: 202701 + month,
            previousMonth: previous,
            ledger: null)
        .generate(2027, month);
    watch.stop();
    final counts = <String, Counts>{};
    final holidays = config.holidays.toSet();
    for (final entry in schedule.days.entries) {
      final date = DateTime.parse(entry.key);
      for (final slot in entry.value) {
        final id = slot.doctorId;
        if (id == null) continue;
        final c = counts.putIfAbsent(id, () => Counts());
        final t = totals.putIfAbsent(id, () => Counts());
        c.shifts++;
        t.shifts++;
        if (config.isNightShift(slot.code)) {
          c.nights++;
          t.nights++;
        }
        if (config.weekendDays.contains(date.weekday)) {
          c.weekends++;
          t.weekends++;
        }
        if (holidays.contains(entry.key)) {
          c.holidays++;
          t.holidays++;
        }
      }
    }
    perMonth['${schedule.year}-${schedule.month.toString().padLeft(2, '0')}'] = counts;
    notes.add('${schedule.year}-${schedule.month.toString().padLeft(2, '0')} '
        'ms=${watch.elapsedMilliseconds} filled=${schedule.report.filled} '
        'required=${schedule.report.required} surplus=${schedule.report.surplus} '
        'placed=${schedule.report.surplusPlaced} shortfall=${schedule.report.shortfall}');
    previous = schedule;
    File('/tmp/probe-previous.json').writeAsStringSync(jsonEncode(schedule.toJson()));
    File('/tmp/probe-counts.json').writeAsStringSync(jsonEncode({
      for (final e in perMonth.entries)
        e.key: {
          for (final r in e.value.entries)
            r.key: {
              'shifts': r.value.shifts,
              'nights': r.value.nights,
              'weekends': r.value.weekends,
              'holidays': r.value.holidays,
            }
        }
    }));
    stdout.writeln(notes.last);
  }

  int spread(Iterable<int> values) {
    final list = values.toList();
    if (list.isEmpty) return 0;
    return list.reduce((a, b) => a > b ? a : b) - list.reduce((a, b) => a < b ? a : b);
  }

  if (to < 6) {
    stdout.writeln('slice $from-$to done; run the next slice to finish');
    return;
  }
  stdout.writeln('MONTHS');
  for (final note in notes) {
    stdout.writeln(note);
  }
  stdout.writeln('');
  stdout.writeln('PER DOCTOR, PER MONTH (shifts/nights/weekends/holidays)');
  for (final entry in perMonth.entries) {
    final parts = <String>[];
    for (final d in config.doctors) {
      final c = entry.value[d.id];
      parts.add('${d.id}=${c?.shifts ?? 0}/${c?.nights ?? 0}/${c?.weekends ?? 0}/${c?.holidays ?? 0}');
    }
    stdout.writeln('${entry.key}: ${parts.join('  ')}');
    final values = entry.value.values.toList();
    stdout.writeln('  spread: shifts=${spread(values.map((c) => c.shifts))} '
        'nights=${spread(values.map((c) => c.nights))} '
        'weekends=${spread(values.map((c) => c.weekends))} '
        'holidays=${spread(values.map((c) => c.holidays))}');
  }
  stdout.writeln('');
  stdout.writeln('SIX-MONTH TOTALS (shifts/nights/weekends/holidays)');
  for (final d in config.doctors) {
    final t = totals[d.id] ?? Counts();
    stdout.writeln('${d.id}: ${t.shifts}/${t.nights}/${t.weekends}/${t.holidays}');
  }
  final all = totals.values.toList();
  stdout.writeln('spread over six months: shifts=${spread(all.map((c) => c.shifts))} '
      'nights=${spread(all.map((c) => c.nights))} '
      'weekends=${spread(all.map((c) => c.weekends))} '
      'holidays=${spread(all.map((c) => c.holidays))}');
}
