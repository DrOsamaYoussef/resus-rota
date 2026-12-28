/// Rule 58: a month that is right in total and wrong per doctor is repaired by
/// moving shifts between doctors, never by building it again.
///
/// The repair keeps the month's shape: no post is added and none is dropped, so
/// the count of cells before and after is the same number. What cannot be
/// repaired is named with the reason it could not be, and the head decides what
/// to do about it.
///
/// Plain Dart, no Flutter: the repair is a property of the month and the
/// department, not of a screen.
library;

import '../model/model.dart';
import 'generator.dart';

/// Why a doctor could not be brought onto his number.
///
/// The first two are rule 51's own reasons: the rest a doctor would lose, and
/// the block limits. [shortByNoDay] is a day he already works, [shortByNoSpare]
/// is a month where every post that could move is held by a doctor who needs it
/// himself, and [shortBySurplus] is a doctor over a number the month has more
/// posts than.
const String shortByRest = 'rest';
const String shortByBlocks = 'blocks';
const String shortByNoDay = 'noFreeDay';
const String shortByNoSpare = 'numberHeld';

/// His contract ended inside this month, so the days were not there to give.
const String shortByContract = 'contract';
const String shortBySurplus = 'surplus';

/// One post that changed hands.
class RepairMove {
  final String date;
  final String code;

  /// Empty when the post was open and a doctor under his number took it.
  final String fromDoctorId;
  final String toDoctorId;

  /// move: the post went to another doctor; swap: two posts changed hands;
  /// chain: three did; fill: an open post was taken.
  final String kind;

  const RepairMove(this.date, this.code, this.fromDoctorId, this.toDoctorId,
      {this.kind = 'move'});

  Map<String, dynamic> toJson() => {
        'date': date,
        'code': code,
        'from': fromDoctorId,
        'to': toDoctorId,
        'kind': kind,
      };
}

/// What a repair did, and what it could not do.
class RepairOutcome {
  /// The repaired month. The same object as the month it was handed when the
  /// repair was refused or moved nothing.
  final MonthSchedule month;
  final List<RepairMove> moves;

  /// One note per doctor still off his number, carrying the reason. The engine
  /// emits the code and the numbers; the screen writes the sentence.
  final List<ReportNote> notes;

  /// The doctors still off their number after the repair, by id.
  final List<String> unrepaired;

  /// The cells the month held before and after. They are the same number: a
  /// repair that changes either has rebuilt the month, which rule 58 forbids.
  final int cellsBefore;
  final int cellsAfter;

  /// True when the month was not repaired at all: an approved month is locked
  /// (rule 13), and the repair says so rather than editing it.
  final bool refused;

  const RepairOutcome({
    required this.month,
    this.moves = const [],
    this.notes = const [],
    this.unrepaired = const [],
    required this.cellsBefore,
    required this.cellsAfter,
    this.refused = false,
  });

  bool get changed => moves.isNotEmpty;

  bool get keptEveryCell => cellsBefore == cellsAfter;

  bool get complete => unrepaired.isEmpty;

  String get summary => '$cellsBefore cells, $cellsAfter after, '
      '${moves.length} moves, ${unrepaired.length} still off';
}

/// Why each doctor is off his number, computed without moving a single post.
///
/// The repair has always known this - [repairToNumbers] names every doctor it
/// could not bring onto his number with one of the reason codes above - but a
/// month that was *generated* rather than repaired carried no reasons at all,
/// so the Check screen could only report the absence: "13 against a number of
/// 18, and nothing says why it could not be repaired". The generator now asks
/// this function at the end of a build, so a generated month says what a
/// repaired one says, in the same words.
List<ReportNote> shortReasonsFor(
    DepartmentConfig config, Map<String, List<Slot>> days) {
  final counts = <String, int>{for (final d in config.doctors) d.id: 0};
  for (final slots in days.values) {
    for (final slot in slots) {
      final id = slot.doctorId;
      if (id != null && counts.containsKey(id)) {
        counts[id] = counts[id]! + 1;
      }
    }
  }
  // A copy of the map, so reading the reasons can never disturb the month.
  final readOnly = <String, List<Slot>>{...days};
  return _Repairer(config, readOnly, counts, const <String>{}).notesFor();
}

/// Repairs [schedule] onto the department's numbers by moving posts between
/// doctors.
///
/// [frozenUntil] is the day the month may change from: the days before it have
/// been worked and are not touched (rule 27). When it is null the whole month is
/// open, which is what a head editing a month before it starts expects.
RepairOutcome repairToNumbers(DepartmentConfig config, MonthSchedule schedule,
    {DateTime? frozenUntil, String by = 'repair', DateTime? now}) {
  final cellsBefore = schedule.days.values.fold<int>(0, (n, s) => n + s.length);

  // Rule 13: an approved month is locked. A repair is a change to the month, so
  // it is refused rather than applied behind the approval.
  if (schedule.isApproved) {
    return RepairOutcome(
      month: schedule,
      cellsBefore: cellsBefore,
      cellsAfter: cellsBefore,
      refused: true,
      notes: const [ReportNote('repairLocked')],
    );
  }

  // A copy: the month handed in is the head's record, and a repair he does not
  // keep must leave it exactly as it was.
  final days = <String, List<Slot>>{
    for (final entry in schedule.days.entries)
      entry.key: [
        for (final slot in entry.value)
          Slot(
            code: slot.code,
            doctorId: slot.doctorId,
            pinned: slot.pinned,
            issues: List<String>.from(slot.issues),
          ),
      ],
  };

  final counts = <String, int>{for (final d in config.doctors) d.id: 0};
  for (final slots in days.values) {
    for (final slot in slots) {
      final id = slot.doctorId;
      if (id != null && counts.containsKey(id)) {
        counts[id] = counts[id]! + 1;
      }
    }
  }

  final keys = days.keys.toList()..sort();
  final locked = <String>{};
  if (frozenUntil != null) {
    final stop =
        DateTime(frozenUntil.year, frozenUntil.month, frozenUntil.day);
    for (final key in keys) {
      if (parseDateKey(key).isBefore(stop)) locked.add(key);
    }
  }

  final repair = _Repairer(config, days, counts, locked);
  repair.run();

  final cellsAfter = days.values.fold<int>(0, (n, s) => n + s.length);
  final notes = repair.notesFor();
  final unrepaired = [
    for (final note in notes) '${note.params['doctorId']}',
  ];

  if (repair.moves.isEmpty) {
    return RepairOutcome(
      month: schedule,
      notes: notes,
      unrepaired: unrepaired,
      cellsBefore: cellsBefore,
      cellsAfter: cellsAfter,
    );
  }

  final stamp = (now ?? DateTime.now()).toIso8601String();
  var month = schedule.copyWith(
    days: days,
    updatedAt: stamp,
    // Every post that moved is in the record, so a month that was repaired can
    // say which posts moved and between whom (rule 57's record, applied to the
    // repair).
    audit: [
      ...schedule.audit,
      for (final move in repair.moves)
        AuditEntry(
          at: stamp,
          by: by,
          date: move.date,
          code: move.code,
          fromDoctorId: move.fromDoctorId.isEmpty ? null : move.fromDoctorId,
          toDoctorId: move.toDoctorId,
        ),
    ],
  );
  month = recountMonth(config, month);
  final old = month.report;
  month = month.copyWith(
    report: GenerationReport(
      required: old.required,
      filled: old.filled,
      // The repair's own notes replace the last repair's: what could not be
      // repaired is a fact about this month now, not about the month before.
      notes: [
        ...old.notes.where((n) => n.code != 'repairShort'),
        ...notes,
      ],
      perDoctor: old.perDoctor,
      targets: old.targets,
      // The breaches are worked out again: a month that was repaired must not
      // carry the lines of the month it was before.
      breaches: RosterEngine(config)
          .validate(days, [for (final key in keys) parseDateKey(key)]),
      analysis: old.analysis,
      capacity: old.capacity,
      baseRequirement: old.baseRequirement,
      requirement: old.requirement,
      surplusPlaced: old.surplusPlaced,
      surplus: old.surplus,
      surplusUnplaced: old.surplusUnplaced,
      surplusRowPlaced: old.surplusRowPlaced,
      surplusFallback: old.surplusFallback,
      shortfall: old.shortfall,
    ),
  );

  return RepairOutcome(
    month: month,
    moves: repair.moves,
    notes: notes,
    unrepaired: unrepaired,
    cellsBefore: cellsBefore,
    cellsAfter: cellsAfter,
  );
}

/// The passes. Every move is checked against the hard rules before it is made,
/// so a repair can never trade a number for a broken rest or a worked leave.
class _Repairer {
  final DepartmentConfig config;
  final Map<String, List<Slot>> days;
  final Map<String, int> counts;

  /// The days that have been worked and may not change (rule 27).
  final Set<String> locked;

  final List<RepairMove> moves = [];

  /// The month's dates, oldest first, and where each one sits.
  final List<String> keys;
  late final Map<String, int> _index = {
    for (var i = 0; i < keys.length; i++) keys[i]: i,
  };

  _Repairer(this.config, this.days, this.counts, this.locked)
      : keys = days.keys.toList()..sort();

  /// The number this doctor is measured over in this month.
  ///
  /// Rule 31, at his word of 21 December 2026: a doctor whose contract ends
  /// inside the month, or who starts inside it, is not held to a whole month's
  /// share - his share follows the days the month can give him. Doctor.targetFor
  /// already computes exactly that; this is the same number, read from one
  /// place, so the repair cannot hold him to a number the engine never gave him.
  int _numberFor(Doctor doctor) {
    // The number this month was built against, already resolved by the build:
    // a written month number literally, the settings' number prorated. Calling
    // targetFor again here prorated a written number a second time - the repair
    // asked for 4 where the month said 8, and neither was the number the head
    // wrote.
    return doctor.targetShifts;
  }

  /// True when his contract ends on a day this month holds: the reason a
  /// shortfall is his contract and not a shortage of places.
  bool _endsThisMonth(Doctor doctor) {
    final left =
        doctor.leftDate == null ? null : DateTime.tryParse(doctor.leftDate!);
    if (left == null || keys.isEmpty) return false;
    return keys.any((key) => key == dateKey(left));
  }

  void run() {
    for (var round = 0; round < 12; round++) {
      var changed = false;
      for (final doctor in config.doctors) {
        var guard = 0;
        while ((counts[doctor.id] ?? 0) < _numberFor(doctor)) {
          if (!_step(doctor)) break;
          changed = true;
          if (++guard > keys.length * 4) break;
        }
      }
      if (!changed) break;
    }
  }

  /// One repair step for a doctor under his number: an open post he can take, a
  /// post from a colleague over his number, an exchange, or three posts turning
  /// over. True when his count went up.
  bool _step(Doctor under) {
    if (_fillOpen(under)) return true;
    if (_takeFromOver(under)) return true;
    if (_swap(under)) return true;
    return _chain(under);
  }

  /// An open post on a day he is free: he takes it. Nothing is added to the
  /// month - the cell was already there, waiting for a doctor.
  bool _fillOpen(Doctor under) {
    for (final key in keys) {
      if (locked.contains(key)) continue;
      if (_works(key, under.id)) continue;
      for (final slot in days[key]!) {
        if (slot.doctorId != null) continue;
        if (!_mayTake(under, key, slot.code)) continue;
        slot.doctorId = under.id;
        counts[under.id] = counts[under.id]! + 1;
        moves.add(RepairMove(key, slot.code, '', under.id, kind: 'fill'));
        return true;
      }
    }
    return false;
  }

  /// A post from a colleague who is over his own number, on a day he is free.
  bool _takeFromOver(Doctor under) {
    for (final (key, slot, holder) in _overPosts()) {
      if (_works(key, under.id)) continue;
      if (!_mayTake(under, key, slot.code)) continue;
      slot.doctorId = under.id;
      counts[holder] = counts[holder]! - 1;
      counts[under.id] = counts[under.id]! + 1;
      moves.add(RepairMove(key, slot.code, holder, under.id));
      return true;
    }
    return false;
  }

  /// Two posts change hands: he takes a colleague's post on a day he is free and
  /// gives one of his own on a day the colleague is free. This is the case a
  /// straight move cannot reach - the doctor who could take the post already
  /// works that day.
  bool _swap(Doctor under) {
    final mine = _postsOf(under.id);
    if (mine.isEmpty) return false;
    for (final (theirKey, theirs, other) in _overPosts()) {
      for (final (myKey, mySlot) in mine) {
        if (myKey == theirKey) continue;
        if (_works(theirKey, under.id)) continue;
        final otherDoctor = config.doctorById(other);
        if (otherDoctor == null) continue;
        if (_works(myKey, other)) continue;
        // Both checks run on the grid as it will be: his own post is off the
        // month while the two are measured.
        mySlot.doctorId = null;
        final okUnder = _mayTake(under, theirKey, theirs.code);
        final okOther = _mayTake(otherDoctor, myKey, mySlot.code);
        if (!okUnder || !okOther) {
          mySlot.doctorId = under.id;
          continue;
        }
        theirs.doctorId = under.id;
        mySlot.doctorId = other;
        counts[other] = counts[other]! - 1;
        counts[under.id] = counts[under.id]! + 1;
        moves.add(
            RepairMove(theirKey, theirs.code, other, under.id, kind: 'swap'));
        moves.add(
            RepairMove(myKey, mySlot.code, under.id, other, kind: 'swap'));
        return true;
      }
    }
    return false;
  }

  /// Three posts turn over: he takes a post from a colleague exactly on his
  /// number, and that colleague takes a post from one who is over. The middle
  /// doctor's count does not change; the short doctor gains one.
  bool _chain(Doctor under) {
    for (final (midKey, midSlot, midId) in _postsAtNumber()) {
      if (_works(midKey, under.id)) continue;
      final middle = config.doctorById(midId);
      if (middle == null) continue;
      midSlot.doctorId = null;
      final okUnder = _mayTake(under, midKey, midSlot.code);
      if (!okUnder) {
        midSlot.doctorId = midId;
        continue;
      }
      for (final (overKey, overSlot, overId) in _overPosts()) {
        if (overKey == midKey) continue;
        if (_works(overKey, midId)) continue;
        final overDoctor = config.doctorById(overId);
        if (overDoctor == null) continue;
        if (!_mayTake(middle, overKey, overSlot.code)) continue;
        // Apply: the middle doctor takes the over doctor's post, and the short
        // doctor takes his.
        overSlot.doctorId = midId;
        midSlot.doctorId = under.id;
        counts[overId] = counts[overId]! - 1;
        counts[under.id] = counts[under.id]! + 1;
        moves.add(
            RepairMove(overKey, overSlot.code, overId, midId, kind: 'chain'));
        moves.add(
            RepairMove(midKey, midSlot.code, midId, under.id, kind: 'chain'));
        return true;
      }
      midSlot.doctorId = midId;
    }
    return false;
  }

  /// Why a doctor is still off his number, in the reason the rule names.
  String reasonFor(Doctor under) {
    var rest = false;
    var blocks = false;
    var dayTaken = false;
    var spare = false;
    for (final key in keys) {
      if (locked.contains(key)) continue;
      final date = parseDateKey(key);
      if (!under.worksOn(date.weekday, config.weekendDays)) {
        continue;
      }
      if (under.unavailableDates.contains(key)) continue;
      for (final slot in days[key]!) {
        if (slot.doctorId == under.id) continue;
        if (slot.pinned) continue;
        if (!under.allows(slot.code)) continue;
        if (_works(key, under.id)) {
          dayTaken = true;
          continue;
        }
        if (!_runOk(under, key, slot.code)) {
          blocks = true;
          continue;
        }
        if (!_gapOk(under, key, slot.code)) {
          rest = true;
          continue;
        }
        // He could hold this post: the doctor holding it needs it himself.
        spare = true;
      }
    }
    if (rest) return shortByRest;
    if (blocks) return shortByBlocks;
    if (dayTaken) return shortByNoDay;
    if (spare) return shortByNoSpare;
    return shortByNoDay;
  }

  /// One note per doctor still off his number, with the reason.
  List<ReportNote> notesFor() {
    final notes = <ReportNote>[];
    for (final doctor in config.doctors) {
      final got = counts[doctor.id] ?? 0;
      final number = _numberFor(doctor);
      if (got == number) continue;
      // A doctor short because his contract ended inside the month is not
      // short for want of a place: there are no days left to give him. The
      // line has to say that, or it sends the head looking for a problem the
      // month does not have.
      final reason = got > number
          ? shortBySurplus
          : (_endsThisMonth(doctor) ? shortByContract : reasonFor(doctor));
      notes.add(ReportNote('repairShort', {
        'doctor': doctor.name,
        'doctorId': doctor.id,
        'got': got,
        'target': number,
        'reason': reason,
      }));
    }
    return notes;
  }

  /// Every post that may change hands, held by a doctor over his own number.
  List<(String, Slot, String)> _overPosts() {
    final out = <(String, Slot, String)>[];
    for (final key in keys) {
      if (locked.contains(key)) continue;
      for (final slot in days[key]!) {
        final holder = slot.doctorId;
        if (holder == null || slot.pinned) continue;
        final doctor = config.doctorById(holder);
        if (doctor == null) continue;
        if ((counts[holder] ?? 0) > doctor.targetShifts) {
          out.add((key, slot, holder));
        }
      }
    }
    return out;
  }

  /// Every post that may change hands, held by a doctor exactly on his number.
  List<(String, Slot, String)> _postsAtNumber() {
    final out = <(String, Slot, String)>[];
    for (final key in keys) {
      if (locked.contains(key)) continue;
      for (final slot in days[key]!) {
        final holder = slot.doctorId;
        if (holder == null || slot.pinned) continue;
        final doctor = config.doctorById(holder);
        if (doctor == null) continue;
        if ((counts[holder] ?? 0) == doctor.targetShifts) {
          out.add((key, slot, holder));
        }
      }
    }
    return out;
  }

  List<(String, Slot)> _postsOf(String doctorId) {
    final out = <(String, Slot)>[];
    for (final key in keys) {
      if (locked.contains(key)) continue;
      for (final slot in days[key]!) {
        if (slot.doctorId == doctorId && !slot.pinned) out.add((key, slot));
      }
    }
    return out;
  }

  bool _works(String key, String doctorId) =>
      (days[key] ?? const <Slot>[]).any((s) => s.doctorId == doctorId);

  Slot? _post(String key, String doctorId) {
    for (final slot in days[key] ?? const <Slot>[]) {
      if (slot.doctorId == doctorId) return slot;
    }
    return null;
  }

  /// Every hard rule for this doctor taking this code on this date, ignoring
  /// whether he already holds a post that day: the caller decides that.
  bool _mayTake(Doctor doctor, String key, String code) {
    if (!doctor.allows(code)) return false;
    if (doctor.unavailableDates.contains(key)) return false;
    final date = parseDateKey(key);
    if (!doctor.worksOn(date.weekday, config.weekendDays)) {
      return false;
    }
    return _runOk(doctor, key, code) && _gapOk(doctor, key, code);
  }

  /// Rules 38 and 42: the run of days and the run of nights.
  bool _runOk(Doctor doctor, String key, String code) {
    final index = _index[key] ?? 0;
    if (index <= 0) return true;
    var run = 0;
    var i = index - 1;
    while (i >= 0) {
      if (!_works(keys[i], doctor.id)) break;
      run++;
      i--;
    }
    if (run + 1 > config.rules.maxConsecutiveShifts) return false;
    if (config.isNightShift(code)) {
      var nights = 0;
      var j = index - 1;
      while (j >= 0) {
        final c = _post(keys[j], doctor.id)?.code;
        if (c == null || !config.isNightShift(c)) break;
        nights++;
        j--;
      }
      if (nights + 1 > config.rules.maxConsecutiveNights) return false;
    }
    return true;
  }

  /// Rule 41: the gap between yesterday's shift and this one.
  bool _gapOk(Doctor doctor, String key, String code) {
    final shift = config.shiftByCode(code);
    if (shift == null) return true;
    final index = _index[key] ?? 0;
    if (index <= 0) return true;
    final prevCode = _post(keys[index - 1], doctor.id)?.code;
    if (prevCode == null) return true;
    final prev = config.shiftByCode(prevCode);
    if (prev == null) return true;
    final rest = 1440 + shift.startMin - (prev.startMin + prev.durationMinutes);
    if (rest < config.rules.minRestHours * 60) return false;
    if (config.rules.noBackwardShiftWithoutDayOff &&
        shift.startMin < prev.startMin) {
      return false;
    }
    return true;
  }
}
