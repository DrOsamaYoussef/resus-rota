// The map is the surface the placement writes on, not a picture of the month.
//
// «الخريطة المفروض أولوية، دي اللي التطبيق قايم عليها» - his confirmation of
// 28 December 2026. So the drawing has to exist BEFORE anything is distributed,
// built from the department's own cover and numbers, and the month is a reading
// of it. This test is the first step of that: the draft is built from the
// config alone, it carries exactly R posts, every one of them empty, and it has
// the same shape as the month the engine goes on to build.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/month_map.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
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

void main() {
  test('the draft is the cover, every post empty, before anything is placed',
      () {
    final config = _department();
    final draft =
        MonthMap.draft(config: config, monthStart: DateTime(2027, 2, 1));

    expect(draft.requirement, 36, reason: 'February 2027 on this cover');
    expect(draft.posts, 36,
        reason: 'the drawing before distribution is R posts and nothing else');
    expect(draft.surplusPosts, 0,
        reason: 'no surplus post exists before the drawing puts one');
    expect(draft.openPosts, 36, reason: 'every post is empty at this point');
    expect(draft.pinnedPosts, 0);
    for (final cell in draft.cells) {
      expect(cell.posts.every((p) => p.layer == MapLayer.base), isTrue);
    }
    // Monday asks for two A posts and one B*, and the other days one A.
    final monday = draft.cells
        .where((c) => c.dateKey == '2027-02-01')
        .fold<int>(0, (sum, c) => sum + c.postsCount);
    expect(monday, 3);
  });

  test('the month the engine builds has the same shape as the draft', () {
    final config = _department();
    final draft =
        MonthMap.draft(config: config, monthStart: DateTime(2027, 2, 1));
    final s = RosterEngine(config, seed: 202702).generate(2027, 2);
    final built = MonthMap.of(
        days: s.days, config: config, monthStart: DateTime(2027, 2, 1));

    expect(built.requirement, draft.requirement);
    expect(built.cells.length, draft.cells.length,
        reason: 'the same day and code cells, one for one');
    for (final cell in draft.cells) {
      final other = built.cells.firstWhere(
          (c) => c.dateKey == cell.dateKey && c.code == cell.code);
      expect(other.cover, cell.cover,
          reason: '${cell.dateKey} ${cell.code} asks for the same cover');
    }
    // And the month is the draft plus what the drawing added above the cover.
    expect(built.posts, draft.posts + built.surplusPosts);
  });
}
