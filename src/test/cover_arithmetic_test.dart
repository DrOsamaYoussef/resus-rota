// The cover line, both directions.
//
// The head reads one sentence about his month's cover, and the failure that
// matters is a sentence that cannot fail for the reason it exists: a line that
// reports a shortfall when the arithmetic says the requirement is met, or one
// that reports full cover by counting a post no doctor is actually on.
//
// At this head the line is Feasibility(config).check(year, month) - the same
// check the Today card warns with and Generate runs (lib/src/ui/setup.dart:590,
// "so this line cannot disagree with either"). These tests hold that check to
// the four cases that settle the question:
//
//  1. a post with no doctor at all is a requirement, never cover;
//  2. numbers enough but nobody allowed to take the code is still short;
//  3. a supervision shift does not cover a clinical post;
//  4. when the arithmetic is met, nothing is reported.
//
// Written 22 December 2026 by the rules warden. NOT RUN: this environment has
// no Dart or Flutter toolchain, so the verdict belongs to the first CI run that
// carries it. January 2027 is the month used throughout: it has four Mondays
// (the 4th, 11th, 18th and 25th), and the cover below is set on weekday 1.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/feasibility.dart';
import 'package:resus_rota/src/model/model.dart';

const _clinical = ShiftCode(code: 'A', startMin: 420, endMin: 900);
const _supervision = ShiftCode(
  code: 'S',
  startMin: 480,
  endMin: 960,
  noHours: true,
  kind: 'supervision',
);

DepartmentConfig _department({
  required List<String> mondayPosts,
  required List<ShiftCode> codes,
  required List<Doctor> doctors,
}) =>
    DepartmentConfig(
      id: 'dept-example',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      coverage: {1: mondayPosts},
      shiftCodes: codes,
      doctors: doctors,
    );

FeasibilityReport _check(DepartmentConfig config) =>
    Feasibility(config).check(2027, 1);

void main() {
  test('a post with no doctor is a requirement and never cover', () {
    final report = _check(_department(
      mondayPosts: const ['A'],
      codes: const [_clinical],
      doctors: const [],
    ));

    // Four Mondays, one post each: four posts are owed whether or not anyone
    // can work them, and the capacity is nil. A line that counted the post as
    // covered because it exists would report this month as complete.
    expect(report.requirement, 4);
    expect(report.capacity, 0);
    expect(report.feasible, isFalse);
    final capacity = report.issues.where((i) => i.kind == 'capacity');
    expect(capacity.length, 1);
    expect(capacity.single.shortfall, 4);
  });

  test('enough numbers but nobody allowed the code is still short', () {
    final report = _check(_department(
      mondayPosts: const ['A'],
      codes: const [_clinical],
      doctors: const [
        Doctor(id: 'd1', name: 'Dr Alpha', targetShifts: 20, allowedCodes: ['B']),
      ],
    ));

    // Twenty shifts against four posts: the numbers are ample, and the month is
    // still short because the one doctor on the rota may not take A. This is
    // the shortfall the arithmetic can only see per code, and the reason the
    // cover line must not be a comparison of two totals.
    expect(report.capacity, greaterThan(report.requirement));
    expect(report.feasible, isFalse);
    expect(report.issues.where((i) => i.kind == 'capacity'), isEmpty);
    final codeIssues = report.issues.where((i) => i.kind == 'code').toList();
    expect(codeIssues, isNotEmpty);
    expect(codeIssues.every((i) => i.detail.startsWith('A ')), isTrue);
  });

  test('a supervision shift does not cover a clinical post', () {
    final report = _check(_department(
      mondayPosts: const ['A', 'S'],
      codes: const [_clinical, _supervision],
      doctors: const [
        Doctor(id: 'd1', name: 'Dr Alpha', targetShifts: 20, allowedCodes: ['S']),
        Doctor(id: 'd2', name: 'Dr Beta', targetShifts: 20, allowedCodes: ['S']),
      ],
    ));

    // Two posts a day and two doctors a day, so nothing is short of hands. The
    // clinical post is short all the same: rule 20 says a supervision shift
    // fills a cell and never covers a post, so the S posts cannot stand in for
    // the A post.
    expect(report.requirement, 8);
    expect(report.issues.where((i) => i.kind == 'day'), isEmpty);
    final codeIssues = report.issues.where((i) => i.kind == 'code').toList();
    expect(codeIssues, isNotEmpty);
    expect(codeIssues.every((i) => i.detail.startsWith('A ')), isTrue,
        reason: 'only the clinical code may be reported short here; a '
            'supervision post that has takers is not short');
  });

  test('the two implementations of the same two numbers agree', () {
    // The cover line reads Feasibility. The summary card does not: it sums the
    // doctors' targetShifts itself and calls coverageRequirement
    // (widgets.dart:483-490). Two implementations that agree today agree by
    // coincidence of two independent sums, and a change to either would move
    // one surface and not the other with nothing going red. This test is the
    // thing that would go red. It stays after the duplicate is removed: it is
    // what makes that removal safe, not what replaces it.
    for (final month in const [1, 2, 12]) {
      for (final doctors in const [
        <Doctor>[],
        [Doctor(id: 'd1', name: 'Dr Alpha', targetShifts: 4)],
        [
          Doctor(id: 'd1', name: 'Dr Alpha', targetShifts: 12),
          Doctor(id: 'd2', name: 'Dr Beta', targetShifts: 9),
        ],
      ]) {
        final config = _department(
          mondayPosts: const ['A', 'S'],
          codes: const [_clinical, _supervision],
          doctors: doctors,
        );
        final report = Feasibility(config).check(2027, month);

        expect(report.requirement, coverageRequirement(config, 2027, month),
            reason: 'Feasibility and coverageRequirement disagree for month '
                '$month with ${doctors.length} doctors');
        expect(
            report.capacity,
            config.doctors.fold<int>(0, (sum, d) => sum + d.targetShifts),
            reason: 'the check and the card disagree on the capacity for month '
                '$month');
      }
    }
  });

  test('when the arithmetic is met, nothing is reported', () {
    final report = _check(_department(
      mondayPosts: const ['A'],
      codes: const [_clinical],
      doctors: const [
        Doctor(id: 'd1', name: 'Dr Alpha', targetShifts: 4, allowedCodes: ['A']),
      ],
    ));

    // Four Mondays, four posts, one doctor owing exactly four shifts who may
    // take A: the month is complete and the line says so. The reverse failure -
    // a shortfall reported over a month that is met - would show here.
    expect(report.requirement, 4);
    expect(report.capacity, 4);
    expect(report.issues, isEmpty);
    expect(report.feasible, isTrue);
  });
}
