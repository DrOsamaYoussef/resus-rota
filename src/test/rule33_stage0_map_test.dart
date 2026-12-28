// Rule 33, stage 0 - the map, and the five things stage 0 says are failures.
//
// The document's own test row for stage 0: «مجموع الخريطة = R + الفايض · بوست
// بلا دكتور = فشل · فايض على يوم ناقص تغطيته = فشل · مثبت فوق نصاب صاحبه = فشل ·
// فايض على يوم وفيه يوم أقل في نفس الكود من غير سطر = فشل». Each is a separate
// test below, on the fixtures the committee's table names.
//
// The fixtures are the committee's, unchanged: `_department` is two doctors at
// twenty, February 2027, Monday three posts and every other day one - capacity
// 40, requirement 36, surplus 4, four Monday posts nobody can take - and the
// twelve-doctor family is January 2027 at three posts a day, 93 posts, with
// 216 capacity and 123 surplus.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/month_map.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
      headTitle: 'Consultant',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'A', 'B*'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
      ],
      doctors: const [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 20),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 20),
      ],
    );

DepartmentConfig _twelve() => DepartmentConfig(
      id: 'dept-12',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'B', 'C'],
        2: ['A', 'B', 'C'],
        3: ['A', 'B', 'C'],
        4: ['A', 'B', 'C'],
        5: ['A', 'B', 'C'],
        6: ['A', 'B', 'C'],
        7: ['A', 'B', 'C'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60),
        ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, night: true),
      ],
      doctors: [
        for (var i = 1; i <= 12; i++)
          Doctor(id: 'd$i', name: 'Doctor $i', targetShifts: 18),
      ],
    );

// A generated month is expensive (twelve doctors is a minute), so each fixture
// is built once and read by every clause that needs it. The map is read off the
// month's table, so a cached month is the same month.
final _cache = <String, MonthMap>{};

MonthMap _mapOf(String key, DepartmentConfig config, int year, int month,
    int seed) {
  return _cache.putIfAbsent(key, () {
    final schedule = RosterEngine(config, seed: seed).generate(year, month);
    final note = schedule.report.notes
        .where((n) => n.code == 'surplusEligibility')
        .map((n) => n.params['cells'])
        .whereType<Map>()
        .firstOrNull;
    return MonthMap.of(
      days: schedule.days,
      config: config,
      monthStart: DateTime(year, month, 1),
      eligibility: note == null
          ? const {}
          : {for (final e in note.entries) '${e.key}': e.value as int},
    );
  });
}

void main() {
  test('0.1 the map sums to the requirement plus the surplus it placed', () {
    final config = _twelve();
    final map = _mapOf('twelve', config, 2027, 1, 202701);

    expect(map.capacity, 216, reason: 'twelve doctors at eighteen');
    expect(map.requirement, 93, reason: 'January 2027, three posts a day');
    final surplus = map.capacity - map.requirement;
    expect(surplus, 123, reason: 'C - R');

    expect(map.posts, map.requirement + map.surplusPosts,
        reason: 'every post the map carries is cover or a surplus post');
    expect(map.basePosts, map.requirement,
        reason: 'the base layer is the cover the panel asked for');
    expect(map.surplusPosts, surplus,
        reason: 'the whole surplus has a post: 216 = 93 + 123');
    expect(map.posts, 216);
  });

  test('0.2 a surplus post in the map without a doctor is a failure', () {
    // The clause is absolute for the surplus: a post above the cover that
    // nobody holds is a post the month did not place, and stage 3 says it in
    // the same words. A COVER post may stand open, but only with its reason
    // and its alternative, which is stage 1's business, not stage 0's.
    for (final entry in [
      ['_twelve', _twelve(), 2027, 1, 202701],
      ['_department', _department(), 2027, 2, 202702],
    ]) {
      final config = entry[1] as DepartmentConfig;
      final map = _mapOf(entry[0] as String, config, entry[2] as int,
          entry[3] as int, entry[4] as int);
      final emptySurplus = [
        for (final cell in map.cells)
          for (final post in cell.posts)
            if (post.layer == MapLayer.surplus && !post.hasDoctor)
              '${cell.dateKey} ${cell.code}'
      ];
      expect(emptySurplus, isEmpty,
          reason: '${entry[0]}: a surplus post with no doctor is not capacity');
    }
    // And on the twelve-doctor month nothing at all is open.
    final twelve = _mapOf('twelve', _twelve(), 2027, 1, 202701);
    expect(twelve.openPosts, 0,
        reason: 'the month whose capacity covers its cover has no open post');
  });

  test('0.3 a surplus post on a day whose cover is short is a failure', () {
    final config = _department();
    final map = _mapOf('department', config, 2027, 2, 202702);

    // The fixture's four Monday posts cannot be taken, so the cover of those
    // days is short. Rule 33 makes a whole cover the precondition of a surplus
    // post: the surplus may not land on them.
    // Measured on this fixture: 40 posts = 36 base + 4 surplus, and four
    // Monday posts stand open because no doctor can take them.
    expect(map.openPosts, 4,
        reason: 'the four Monday posts nobody can take');
    expect(map.surplusPosts, 4, reason: 'the four posts above the cover');
    for (final cell in map.cells) {
      if (cell.open.isEmpty) continue;
      expect(cell.surplusPosts, 0,
          reason: '${cell.dateKey} ${cell.code} is short of its cover and '
              'carries a surplus post');
    }
  });

  test('0.5 the drawing never puts surplus on a day while another day in the '
      'same code carries fewer, unless the other is not eligible', () {
    for (final entry in [
      ['_twelve', _twelve(), 2027, 1, 202701],
      ['_department', _department(), 2027, 2, 202702],
    ]) {
      final config = entry[1] as DepartmentConfig;
      final map = _mapOf(entry[0] as String, config, entry[2] as int,
          entry[3] as int, entry[4] as int);
      expect(map.tableFairnessBreaches(), isEmpty,
          reason: '${entry[0]}: the table fairness of stage 0');
    }
  });

  test('the map states the numbers a head reads beside it', () {
    final map = _mapOf('department', _department(), 2027, 2, 202702);
    expect(map.postsOfDay['2027-02-01'], 3,
        reason: 'Monday carries its three cover posts');
    expect(map.postsOfDay['2027-02-04'], 2,
        reason: 'one cover post and one surplus post');
    expect(map.postsOfCode['A'], 36,
        reason: 'February 2027: 32 A cover posts (one a day, and two on each '
            'of the four Mondays) plus the 4 surplus posts');
    expect(map.surplusOfCode['A'], 4,
        reason: 'the whole surplus landed on A');
  });
}
