import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// Rule 32 as the department reads it: the day's cover comes before the post
/// above it. Two things follow, and neither was true before:
///
///   * the shortfall a head acts on is the cover posts nobody holds - not the
///     arithmetic gap between the doctors' numbers and the cover, which read
///     `shortfall 0` beside a sheet with empty cover posts;
///   * a post above the cover is never held on a day whose cover still has a
///     hole - a month may not show a doctor on the extra while the sheet shows
///     an empty cover code beside him.
enum CTakers { none, one, enough }

DepartmentConfig _config(CTakers takers) {
  const codes = ['A', 'C', 'A*', 'B*'];
  const all = ['A', 'A*', 'C', 'B*', 'B'];
  List<String> codesFor(int i) {
    if (takers == CTakers.none) return all.where((c) => c != 'C').toList();
    if (takers == CTakers.enough) return all;
    // One doctor for the night cover: he cannot hold every C post in a month.
    return i == 1 ? all : all.where((c) => c != 'C').toList();
  }

  return DepartmentConfig.fromJson({
    'id': 'probe',
    'name': 'P',
    'hospital': 'H',
    'weekendDays': [5, 6],
    'coverage': {
      '1': codes,
      '2': codes,
      '3': codes,
      '4': codes,
      '5': codes,
      '6': codes,
      '7': ['B', 'C', 'A', 'A', 'B*'],
    },
    'shiftCodes': [
      {'code': 'A', 'label': 'A', 'start': '07:00', 'end': '15:00', 'distributable': true},
      {'code': 'C', 'label': 'C', 'start': '23:00', 'end': '07:00', 'distributable': true},
      {'code': 'A*', 'label': 'A*', 'start': '11:00', 'end': '19:00', 'distributable': true},
      {'code': 'B*', 'label': 'B*', 'start': '19:00', 'end': '03:00', 'distributable': true},
      {'code': 'B', 'label': 'B', 'start': '15:00', 'end': '23:00', 'distributable': true},
    ],
    'rules': {
      'maxConsecutiveShifts': 5,
      'maxConsecutiveNights': 4,
      'minRestHours': 11,
      'noBackwardShiftWithoutDayOff': true,
      'targetTolerance': 0,
      'blockTarget': 3,
    },
    'doctors': [
      for (var i = 1; i <= 8; i++)
        {
          'id': 'd$i',
          'name': 'Dr $i',
          'role': 'S',
          'targetShifts': 18,
          'worksWeekends': true,
          'allowedCodes': codesFor(i),
        },
    ],
    'headName': 'H',
    'headTitle': 'T',
  });
}

/// A day's posts, split the way the department reads them: the first posts of
/// each code the day asks for are the cover, the rest are above it.
({int cover, int surplus}) _split(DepartmentConfig config, String key,
    List<Slot> slots) {
  final demand = <String, int>{};
  for (final code in config.postsFor(DateTime.parse(key))) {
    demand[code] = (demand[code] ?? 0) + 1;
  }
  var cover = 0;
  final seen = <String, int>{};
  for (final slot in slots) {
    final left = (demand[slot.code] ?? 0) - (seen[slot.code] ?? 0);
    if (left <= 0) continue;
    seen[slot.code] = (seen[slot.code] ?? 0) + 1;
    cover++;
  }
  return (cover: cover, surplus: slots.length - cover);
}

int _openCoverPosts(DepartmentConfig config, MonthSchedule schedule) {
  var open = 0;
  for (final entry in schedule.days.entries) {
    final slots = entry.value;
    final split = _split(config, entry.key, slots);
    var seen = 0;
    for (final slot in slots) {
      if (seen >= split.cover) break;
      seen++;
      if (slot.doctorId == null) open++;
    }
  }
  return open;
}

/// The days that show a doctor on a post above the cover while a cover post on
/// the same day is still open - the defect the sheet showed on 1, 2 and 15
/// January: `A · C(None) · A* · B* · A`.
int _surplusOverHole(DepartmentConfig config, MonthSchedule schedule) {
  var days = 0;
  for (final entry in schedule.days.entries) {
    final slots = entry.value;
    final split = _split(config, entry.key, slots);
    final coverOpen =
        slots.take(split.cover).any((slot) => slot.doctorId == null);
    if (!coverOpen) continue;
    if (slots.skip(split.cover).any((slot) => slot.doctorId != null)) days++;
  }
  return days;
}

int _cellsWithDoctor(MonthSchedule schedule) => schedule.days.values
    .expand((slots) => slots)
    .where((slot) => slot.doctorId != null)
    .length;

void main() {
  test('a cover post nobody can take is the month\'s shortfall', () {
    final config = _config(CTakers.none);
    final schedule = RosterEngine(config, seed: 202701).generate(2027, 1);
    final open = _openCoverPosts(config, schedule);
    expect(open, greaterThan(0),
        reason: 'the fixture has to leave cover posts open');
    expect(schedule.report.shortfall, open,
        reason: 'shortfall is the cover posts nobody holds');
  });

  test('every total comes off the table itself', () {
    final config = _config(CTakers.none);
    final schedule = RosterEngine(config, seed: 202701).generate(2027, 1);
    // Rule 32: the requirement is the cover posts and nothing else. The posts
    // above it are counted separately, and no figure adds the two together.
    final coverPosts = schedule.days.entries.fold<int>(
        0, (sum, entry) => sum + _split(config, entry.key, entry.value).cover);
    expect(schedule.report.required, coverPosts);
    expect(schedule.report.filled, _cellsWithDoctor(schedule));
    expect(schedule.report.perDoctor.values.fold<int>(0, (a, b) => a + b),
        _cellsWithDoctor(schedule));
  });

  test('no surplus post is held while a cover post on that day is open', () {
    final config = _config(CTakers.one);
    final schedule = RosterEngine(config, seed: 202701).generate(2027, 1);
    expect(_openCoverPosts(config, schedule), greaterThan(0),
        reason: 'the fixture has to leave cover posts open');
    expect(_surplusOverHole(config, schedule), 0,
        reason: 'the cover comes before the surplus');
  });

  test('a month whose cover can be filled leaves no cover post open', () {
    final config = _config(CTakers.enough);
    final schedule = RosterEngine(config, seed: 202701).generate(2027, 1);
    expect(_openCoverPosts(config, schedule), 0);
    expect(_surplusOverHole(config, schedule), 0);
    expect(schedule.report.shortfall, 0);
    expect(schedule.report.capacity,
        greaterThan(schedule.report.baseRequirement));
  });
}
