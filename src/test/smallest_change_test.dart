import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/feasibility.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// Plan item 7: a short month names the post and the smallest change.
///
/// Nothing here has been run: there is no Dart or Flutter toolchain in the
/// environment it was written in. CI runs `flutter test` and is the proof.
///
/// The defect these tests are about is the one the plan measured: one shift of
/// over-demand absorbed by putting a doctor above his own number and reporting
/// ok. The engine must never do that, and when a post is short it must say which
/// post and what the smallest change is - a number, an allowed code, or the
/// day's cover, in that order, because the cover is the last thing to touch
/// (rule 32).
DepartmentConfig _config({
  Map<int, List<String>> coverage = const {
    1: ['A'],
  },
  List<Doctor>? doctors,
}) =>
    DepartmentConfig(
      id: 'dept-short',
      name: 'Short',
      hospital: 'Test',
      weekendDays: const [6, 7],
      coverage: coverage,
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60),
        ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, night: true),
      ],
      doctors: doctors ??
          const [
            Doctor(id: 'd1', name: 'Dr One', targetShifts: 3),
            Doctor(id: 'd2', name: 'Dr Two', targetShifts: 3),
          ],
    );

void main() {
  group('the smallest change for one post, in the order the rules rank them',
      () {
    final tuesday = DateTime(2027, 2, 2);

    test('a doctor who may take it but is at his number: one more shift', () {
      final config = _config();
      final change = Feasibility(config).smallestChangeFor(
        tuesday,
        'A',
        remaining: const {'d1': 0, 'd2': 0},
        busy: const {'d1'},
      );
      expect(change, isNotNull);
      expect(change!.kind, SmallestChange.addShift);
      expect(change.doctorId, 'd2');
      expect(change.date, '2027-02-02');
      expect(change.code, 'A');
      expect(change.by, 1);
    });

    test('a free doctor with shifts left is not a change to a number', () {
      // He could have taken the post, so what stopped him was a rest or run
      // limit. Telling the head to give him another shift would be advice that
      // does not work, so there is no answer here and the post's own reason
      // line carries it instead (rule 51).
      final config = _config();
      final change = Feasibility(config).smallestChangeFor(
        tuesday,
        'A',
        remaining: const {'d1': 0, 'd2': 2},
        busy: const {'d1'},
      );
      expect(change, isNull);
    });

    test('a doctor who is there but may not take the code: allow it', () {
      final config = _config(doctors: const [
        Doctor(id: 'd1', name: 'Dr One', targetShifts: 3, allowedCodes: ['A']),
        Doctor(id: 'd2', name: 'Dr Two', targetShifts: 3, allowedCodes: ['B']),
      ]);
      final change = Feasibility(config).smallestChangeFor(
        tuesday,
        'A',
        remaining: const {'d1': 0, 'd2': 0},
        busy: const {'d1'},
      );
      expect(change, isNotNull);
      expect(change!.kind, SmallestChange.allowCode);
      expect(change.doctorId, 'd2');
    });

    test('nobody at all: the post itself has to go', () {
      final config = _config(doctors: const [
        Doctor(
            id: 'd1',
            name: 'Dr One',
            targetShifts: 3,
            unavailableDates: ['2027-02-02']),
        Doctor(
            id: 'd2',
            name: 'Dr Two',
            targetShifts: 3,
            unavailableDates: ['2027-02-02']),
      ]);
      final change = Feasibility(config).smallestChangeFor(
        tuesday,
        'A',
        remaining: const {'d1': 0, 'd2': 0},
      );
      expect(change, isNotNull);
      expect(change!.kind, SmallestChange.lowerCover);
      expect(change.doctorId, isNull);
      expect(change.code, 'A');
    });
  });

  group('a short month reports the post and the change', () {
    test('every post it cannot fill is named, and no doctor is raised', () {
      // Four Mondays, three posts each: twelve posts and six shifts of number.
      // The month is short by six and cannot be anything else.
      final config = _config(coverage: const {
        1: ['A', 'B', 'C'],
      });
      final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);

      expect(schedule.report.baseRequirement, 12);
      expect(schedule.report.capacity, 6);
      expect(schedule.report.shortfall, 6);
      expect(schedule.filled, lessThan(schedule.required),
          reason: 'six posts cannot be filled by six shifts');

      // Item 7's evidence line: the report names the post and the smallest
      // change, and no doctor is above his own number.
      final changes = schedule.report.smallestChanges;
      expect(changes, isNotEmpty);
      for (final change in changes) {
        expect(change.date, startsWith('2027-02-'));
        expect(['A', 'B', 'C'], contains(change.code));
        expect(
            [SmallestChange.addShift, SmallestChange.allowCode,
                SmallestChange.lowerCover],
            contains(change.kind));
      }
      for (final doctor in config.doctors) {
        final placed = schedule.report.perDoctor[doctor.id] ?? 0;
        expect(placed, lessThanOrEqualTo(doctor.targetShifts),
            reason: 'the engine never puts a doctor above his own number');
      }
    });

    test('the changes travel with the month when it is written and read back',
        () {
      final config = _config(coverage: const {
        1: ['A', 'B', 'C'],
      });
      final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);
      final again = MonthSchedule.fromJson(schedule.toJson());
      expect(again.report.smallestChanges.length,
          schedule.report.smallestChanges.length);
      if (schedule.report.smallestChanges.isNotEmpty) {
        expect(again.report.smallestChanges.first.code,
            schedule.report.smallestChanges.first.code);
        expect(again.report.smallestChanges.first.kind,
            schedule.report.smallestChanges.first.kind);
      }
    });

    test('a month that fills says nothing about changes', () {
      // Two doctors at ten each and twenty posts: nothing is short, so there is
      // no change to offer and the list is empty rather than full of noise.
      final config = _config(
        coverage: const {
          1: ['A'],
          2: ['A'],
          3: ['A'],
          4: ['A'],
          5: ['A'],
        },
        doctors: const [
          Doctor(id: 'd1', name: 'Dr One', targetShifts: 10),
          Doctor(id: 'd2', name: 'Dr Two', targetShifts: 10),
        ],
      );
      final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);
      expect(schedule.filled, schedule.required);
      expect(schedule.report.smallestChanges, isEmpty);
    });
  });
}
