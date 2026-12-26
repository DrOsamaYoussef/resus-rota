import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';

/// Item 5: a month is reproducible, and that is proved by a hash rather than by
/// a promise.
///
/// The fingerprint is written beside the settings snapshot and the solver
/// version, so a month can be compared with a rebuild of itself - on another
/// phone, or on another engine version - without shipping the grid. Two builds
/// of the same department and the same seed must carry the same hash; a month
/// that has been changed underneath its record must not.
DepartmentConfig _department() {
  return const DepartmentConfig(
    id: 'dept-ed',
    name: 'ED',
    hospital: 'Example Hospital',
    headName: 'Dr Alpha',
    headTitle: 'Consultant',
    weekendDays: [5, 6],
    coverage: {
      1: ['A', 'B*'],
      2: ['A', 'B*'],
      3: ['A', 'B*'],
      4: ['A', 'B*'],
      5: ['A', 'B*'],
      6: ['A', 'B*'],
      7: ['A', 'B*'],
    },
    shiftCodes: [
      ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
      ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
    ],
    doctors: [
      Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 12),
      Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 12),
      Doctor(id: 'nayel', name: 'Dr Gamma', targetShifts: 12),
    ],
    settingsVersion: 7,
  );
}

void main() {
  test('a month built twice carries the same hash', () async {
    final config = _department();
    final first = await const LocalGreedyEngine().generate(config, 2027, 1);
    final second = await const LocalGreedyEngine().generate(config, 2027, 1);

    expect(first.rotaHash, hasLength(64));
    expect(first.rotaHash, second.rotaHash,
        reason: 'the same department and the same seed build the same rota, '
            'and the hash is what says so');

    // Not only the hash: the grid itself is identical, day by day, post by
    // post. The hash would be meaningless if it were computed from something
    // the grid does not carry.
    expect(first.days.keys.toList()..sort(),
        second.days.keys.toList()..sort());
    for (final key in first.days.keys) {
      expect(
          second.days[key]!.map((s) => '${s.code}:${s.doctorId}').toList(),
          first.days[key]!.map((s) => '${s.code}:${s.doctorId}').toList());
    }
  });

  test('the hash is stored beside the snapshot and the solver version',
      () async {
    final month = await const LocalGreedyEngine().generate(_department(), 2027, 1);
    final stored = month.toJson();

    expect(stored['rotaHash'], month.rotaHash);
    expect(stored['solverVersion'], month.solverVersion);
    expect((stored['terms'] as Map)['settingsVersion'], 7,
        reason: 'the hash sits with the snapshot and the version, so the three '
            'travel together');

    final readBack = MonthSchedule.fromJson(stored);
    expect(readBack.storedRotaHash, month.rotaHash);
    expect(readBack.hashMatchesStored, isTrue);
    expect(readBack.rotaHash, month.rotaHash);
  });

  test('a changed rota does not carry the old hash, and a reordered one does',
      () async {
    final config = _department();
    final month = await const LocalGreedyEngine().generate(config, 2027, 1);
    final stored = month.toJson();

    // The first day that actually has a doctor on a post. The earlier version of
    // this test swapped two doctors on the first day of the month and asserted
    // the hash moved; when that day happened to carry neither of them the swap
    // changed nothing and the test failed on a correct hash. A swap has to be a
    // real change before it can prove anything about the hash.
    String? dayKey;
    for (final key in month.orderedDates) {
      if (month.days[key]!.any((s) => s.doctorId != null)) {
        dayKey = key;
        break;
      }
    }
    expect(dayKey, isNotNull, reason: 'the month has at least one filled post');

    // One non-nullable local: a `!` on the variable does not make the variable
    // non-null for the lines after it, and indexing a Map<String, ...> with a
    // String? is a compile error, not a test failure.
    final key = dayKey!;
    final days = {
      for (final entry in month.days.entries)
        entry.key: [for (final s in entry.value) s],
    };
    final slots = days[key]!;
    final at = slots.indexWhere((s) => s.doctorId != null);
    final was = slots[at].doctorId!;
    final other = config.doctors.map((d) => d.id).firstWhere((id) => id != was);
    days[key] = [
      for (var i = 0; i < slots.length; i++)
        i == at
            ? Slot(
                code: slots[i].code,
                doctorId: other,
                pinned: slots[i].pinned)
            : slots[i],
    ];

    final edited = month.copyWith(days: days);
    expect(edited.rotaHash, isNot(month.rotaHash),
        reason: 'a post in a different hand is a different rota: the doctor on '
            'the post is part of what the hash covers');

    // The other direction, which is what the sorted day order is for: the same
    // rota stored in a different order is the same rota.
    final reordered = <String, List<Slot>>{
      for (final key in month.orderedDates.reversed) key: month.days[key]!,
    };
    expect(month.copyWith(days: reordered).rotaHash, month.rotaHash,
        reason: 'storage order is not part of the rota, so it is not part of '
            'its hash');

    // And a month read back with the hash it was written with reports the edit
    // rather than hiding it.
    final tampered = MonthSchedule.fromJson({
      ...stored,
      'days': days.map((k, v) => MapEntry(
          k,
          [
            for (final s in v)
              {'code': s.code, 'doctorId': s.doctorId}
          ])),
    });
    expect(tampered.storedRotaHash, month.rotaHash);
    expect(tampered.hashMatchesStored, isFalse,
        reason: 'the stored hash no longer describes the days it holds');
  });

  test('a month written before the record existed is not called corrupt',
      () async {
    final month = await const LocalGreedyEngine().generate(_department(), 2027, 1);
    final stored = Map<String, dynamic>.from(month.toJson())..remove('rotaHash');
    final old = MonthSchedule.fromJson(stored);
    expect(old.storedRotaHash, isNull);
    expect(old.hashMatchesStored, isTrue);
    expect(old.rotaHash, month.rotaHash,
        reason: 'the fingerprint is still computed for a month that carries '
            'none, so an old month can be compared with a new build');
  });
}
