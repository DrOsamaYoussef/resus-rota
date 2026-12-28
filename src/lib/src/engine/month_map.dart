// Rule 33, stage 0 - the map.
//
// His wording of 28 December 2026, in translation: the output is the month's map
// - for each day, the cover posts by code and the surplus posts by code, in
// three layers: pinned to a doctor, the general base, and the surplus, with their
// numbers: the posts of the day, the posts of the code, the pinned. The drawing
// is a thing a head can read before anyone is distributed: every post the month
// carries, what layer it belongs to, and whether it has a doctor.
//
// The map is read off the month's own table rather than kept as a second plan.
// A parallel structure would be one more thing that can disagree with the sheet
// the head is looking at, and the clause it serves - "a post without a doctor is
// a failure" - is only worth anything if it is asked of the posts that are
// really there.
//
// Layers:
//   pinned  a post the head fixed to a doctor (rule 21's day cover, a hand
//           placement); it is not the pass's to move.
//   base    the cover the panel asks for on that day and code.
//   surplus the posts above the cover, which is what rule 33 distributes.
//
// The count of eligible doctors is who may hold that day and code at all: the
// code is theirs to work (rule 24's allowed codes). The month's own constraints
// - rest, the run, the night ceiling - are what the audit names per post, and
// they are deliberately not folded in here: a map that said "nobody eligible"
// because of a run would hide the post that the ladder of rule 33 has to try
// before it may leave it open (stage 0.1, widen the eligible).

import '../model/model.dart';

/// Which layer of the drawing a post belongs to.
enum MapLayer { pinned, base, surplus }

/// One post in the map: its code, its layer, and the doctor holding it.
class MapPost {
  final String code;
  final MapLayer layer;

  /// Where this post sits in the department's own cover list for its day. The
  /// map groups its posts by code; the cover wrote them in an order (a day may
  /// list A, B, A), and the placement is offered them in that order.
  final int order;
  final String? _doctorId;

  /// The post in the month's own grid that this map post IS, when the map is
  /// the record the engine builds from. Every move, every fill and every
  /// clearing in the engine then shows in the map without a second bookkeeping
  /// call - and there is nothing left to disagree.
  Slot? slot;

  MapPost(
      {required this.code,
      required this.layer,
      this.order = 0,
      String? doctorId,
      this.slot})
      : _doctorId = doctorId;

  String? get doctorId => slot?.doctorId ?? _doctorId;

  bool get hasDoctor => doctorId != null;
}

/// One day and code: the posts it carries, the cover the panel asked for, and
/// how many doctors could hold that code at all.
class MapCell {
  final String dateKey;
  final String code;
  final List<MapPost> posts;
  final int cover;

  /// How many doctors could take this day and code when the drawing reached it,
  /// or who may hold the code at all when the pass never reached it.
  final int eligible;

  /// True when [eligible] is the drawing's own count rather than the standing
  /// "who may hold this code" number.
  final bool eligibilityKnown;

  const MapCell({
    required this.dateKey,
    required this.code,
    required this.posts,
    required this.cover,
    required this.eligible,
    this.eligibilityKnown = false,
  });

  int get postsCount => posts.length;
  int get surplusPosts => posts.where((p) => p.layer == MapLayer.surplus).length;
  int get basePosts => posts.where((p) => p.layer == MapLayer.base).length;
  int get pinnedPosts => posts.where((p) => p.layer == MapLayer.pinned).length;

  /// Posts nobody holds. Rule 33 stage 1 allows them only with a stated reason.
  List<MapPost> get open => [for (final p in posts) if (!p.hasDoctor) p];
}

/// The month's drawing: every post, its layer, its doctor, and the numbers the
/// head reads beside it.
class MonthMap {
  final List<MapCell> cells;

  /// C, the sum of the doctors' numbers.
  final int capacity;

  /// R, the cover summed over the month.
  final int requirement;

  /// S41, `fairness_tolerance`: how far apart two days may be in surplus
  /// posts. Rule 33 item 5, and the tolerance stage 0's table clause reads.
  final int tolerance;

  const MonthMap({
    required this.cells,
    required this.capacity,
    required this.requirement,
    this.tolerance = 1,
  });

  /// The drawing before anything is distributed: the cover the panel asks for,
  /// every post empty, and the doctors who may hold each of them.
  ///
  /// This is the surface rule 33 makes the app stand on - the map comes first,
  /// it is what the app stands on - so it is built from the department's own
  /// cover and numbers, not read off a month that was distributed some other
  /// way. `posts` here is R by construction; a drawing that starts from
  /// anything else is not the drawing.
  factory MonthMap.draft({
    required DepartmentConfig config,
    required DateTime monthStart,
  }) {
    final cells = <MapCell>[];
    var requirement = 0;
    final lastDay = DateTime(monthStart.year, monthStart.month + 1, 0).day;
    for (var d = 1; d <= lastDay; d++) {
      final date = DateTime(monthStart.year, monthStart.month, d);
      final key = dateKey(date);
      final cover = config.postsFor(date);
      final codes = <String>[];
      for (final code in cover) {
        if (!codes.contains(code)) codes.add(code);
      }
      for (final code in codes) {
        final coverCount = cover.where((c) => c == code).length;
        requirement += coverCount;
        final positions = [
          for (var i = 0; i < cover.length; i++)
            if (cover[i] == code) i
        ];
        cells.add(MapCell(
          dateKey: key,
          code: code,
          posts: [
            for (var i = 0; i < coverCount; i++)
              MapPost(
                  code: code,
                  layer: MapLayer.base,
                  order: i < positions.length ? positions[i] : i)
          ],
          cover: coverCount,
          eligible: config.doctors.where((doc) => doc.allows(code)).length,
        ));
      }
    }
    return MonthMap(
      cells: cells,
      capacity: config.doctors.fold<int>(0, (sum, d) => sum + d.targetShifts),
      requirement: requirement,
      tolerance: config.rules.fairnessTolerance,
    );
  }

  /// Read the drawing off a month's table.
  factory MonthMap.of({
    required Map<String, List<Slot>> days,
    required DepartmentConfig config,
    required DateTime monthStart,
    Map<String, int> eligibility = const {},
    int? capacity,
  }) {
    final cells = <MapCell>[];
    var requirement = 0;
    // A post the head fixed to a doctor is the pinned layer, whether or not the
    // slot carries the flag: `_placePins` puts the doctor on the post and the
    // map has to read the department's pins, not a flag one pass happens to set.
    final pinnedBy = <String, String>{};
    for (final doctor in config.doctors) {
      for (final pin in doctor.pins) {
        pinnedBy['${pin.date}|${pin.code}'] = doctor.id;
      }
    }
    final lastDay = DateTime(monthStart.year, monthStart.month + 1, 0).day;
    for (var d = 1; d <= lastDay; d++) {
      final date = DateTime(monthStart.year, monthStart.month, d);
      final key = dateKey(date);
      final slots = days[key] ?? const <Slot>[];
      final cover = config.postsFor(date);
      final codes = <String>[];
      for (final code in cover) {
        if (!codes.contains(code)) codes.add(code);
      }
      // A post whose code is no longer in the cover (a hand edit, rule 57) is
      // still a post of the month and still belongs in the map.
      for (final slot in slots) {
        if (!codes.contains(slot.code)) codes.add(slot.code);
      }
      for (final code in codes) {
        final coverCount = cover.where((c) => c == code).length;
        requirement += coverCount;
        final own = [for (final s in slots) if (s.code == code) s];
        final posts = <MapPost>[];
        for (var i = 0; i < own.length; i++) {
          final slot = own[i];
          final pinnedDoctor = pinnedBy['$key|$code'];
          final isPinned = slot.pinned ||
              (pinnedDoctor != null && pinnedDoctor == slot.doctorId);
          final layer = isPinned
              ? MapLayer.pinned
              : (i < coverCount ? MapLayer.base : MapLayer.surplus);
          posts.add(MapPost(
              code: code, layer: layer, doctorId: slot.doctorId));
        }
        // The drawing's own count where the pass recorded one, and otherwise
        // who may hold the code at all. The difference matters: a day the pass
        // skipped because every doctor was on his number is not a day that
        // could have taken the post, and stage 0's fairness clause reads that
        // count, not a guess made after the month closed.
        cells.add(MapCell(
          dateKey: key,
          code: code,
          posts: posts,
          cover: coverCount,
          eligible: eligibility['$key|$code'] ??
              config.doctors.where((doc) => doc.allows(code)).length,
          eligibilityKnown: eligibility.containsKey('$key|$code'),
        ));
      }
    }
    // C is the numbers the panel declared, plus whatever the overtime card
    // added BEFORE the drawing (rule 33 stage 0.2). Read from the report when
    // the caller has it: a map that counted only the declared numbers would
    // show a month short of its cover while the card had already widened it.
    final declared =
        config.doctors.fold<int>(0, (sum, d) => sum + d.targetShifts);
    return MonthMap(
      cells: cells,
      capacity: capacity ?? declared,
      requirement: requirement,
      tolerance: config.rules.fairnessTolerance,
    );
  }

  /// A post the drawing added after the draft: a surplus post, or a pin on a
  /// day the cover does not ask for. Rule 33 makes the map the record, so a post
  /// that is in the month and not in the map is a post the app cannot account
  /// for - [recordPost] is the only way in.
  void recordPost(String dateKey, String code,
      {required MapLayer layer, String? doctorId, Slot? slot}) {
    final cell = cells.firstWhere(
      (c) => c.dateKey == dateKey && c.code == code,
      orElse: () {
        final made = MapCell(
            dateKey: dateKey,
            code: code,
            posts: <MapPost>[],
            cover: 0,
            eligible: 0);
        cells.add(made);
        return made;
      },
    );
    cell.posts.add(
        MapPost(code: code, layer: layer, doctorId: doctorId, slot: slot));
  }

  /// The doctor who takes an empty post of this day and code. The map keeps the
  /// same layer: a base post stays base when it is filled, and the surplus post
  /// stays surplus.
  void assignDoctor(String dateKey, String code, String doctorId) {
    for (final cell in cells) {
      if (cell.dateKey != dateKey || cell.code != code) continue;
      final i = cell.posts.indexWhere((p) => !p.hasDoctor);
      if (i < 0) continue;
      cell.posts[i] = MapPost(
          code: code, layer: cell.posts[i].layer, doctorId: doctorId);
      return;
    }
  }

  /// Every post in the order the department's cover wrote it: the day first,
  /// then the cover's own position. This is the order the placement offers them
  /// in - the map decides which posts exist, the cover decides their order.
  List<(String, MapPost)> get postsInOrder {
    final out = <(String, int, MapPost)>[
      for (final cell in cells)
        for (final post in cell.posts) (cell.dateKey, post.order, post)
    ]..sort((a, b) {
        final byDate = a.$1.compareTo(b.$1);
        return byDate != 0 ? byDate : a.$2.compareTo(b.$2);
      });
    return [for (final e in out) (e.$1, e.$3)];
  }

  /// Every post the month carries, which is R plus the surplus it placed.
  int get posts => cells.fold(0, (sum, c) => sum + c.postsCount);

  int get basePosts => cells.fold(0, (sum, c) => sum + c.basePosts);
  int get surplusPosts => cells.fold(0, (sum, c) => sum + c.surplusPosts);
  int get pinnedPosts => cells.fold(0, (sum, c) => sum + c.pinnedPosts);

  /// Posts nobody holds, flattened with their day and code.
  List<MapCell> get cellsWithOpenPosts =>
      [for (final c in cells) if (c.open.isNotEmpty) c];

  int get openPosts =>
      cells.fold(0, (sum, c) => sum + c.open.length);

  Map<String, int> get postsOfDay {
    final out = <String, int>{};
    for (final c in cells) {
      out[c.dateKey] = (out[c.dateKey] ?? 0) + c.postsCount;
    }
    return out;
  }

  Map<String, int> get postsOfCode {
    final out = <String, int>{};
    for (final c in cells) {
      out[c.code] = (out[c.code] ?? 0) + c.postsCount;
    }
    return out;
  }

  Map<String, int> get surplusOfCode {
    final out = <String, int>{};
    for (final c in cells) {
      out[c.code] = (out[c.code] ?? 0) + c.surplusPosts;
    }
    return out;
  }

  /// Stage 0's table-fairness clause: no day takes a surplus post while another
  /// day carries fewer in the same code, unless that other day has nobody who
  /// may hold the code. Returns the breaches, each one stated.
  List<String> tableFairnessBreaches() {
    final breaches = <String>[];
    final byCode = <String, List<MapCell>>{};
    for (final c in cells) {
      byCode.putIfAbsent(c.code, () => []).add(c);
    }
    for (final entry in byCode.entries) {
      final rows = entry.value;
      for (final a in rows) {
        if (a.surplusPosts == 0) continue;
        for (final b in rows) {
          if (identical(a, b)) continue;
          // The clause is about a day that carries fewer posts of that code.
          if (a.postsCount - b.postsCount <= tolerance) continue;
          // "unless the other is not eligible": a day no doctor could take
          // when the drawing reached it is not a day the drawing passed over.
          if (!b.eligibilityKnown) continue;
          if (b.eligible == 0) continue;
          breaches.add('${a.dateKey} carries a surplus post on ${entry.key} '
              '(${a.postsCount} posts) while ${b.dateKey} carries '
              '${b.postsCount} and ${b.eligible} doctors could take it: the '
              'difference is more than the tolerance of $tolerance');
        }
      }
    }
    return breaches;
  }
}
