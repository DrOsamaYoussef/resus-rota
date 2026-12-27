/// Rule 73: annual leave - the request, the decision, and the automatic entry.
///
/// The request itself is a [RosterRequest] of kind leave, and the doctor's own
/// leave ranges are [LeaveRange]s on his row. What this file adds is the record
/// the rule asks for beside them:
///
///   * item 5 - the head may amend an approved leave afterwards, and the
///     amendment is a record with its own date, so an approved leave that
///     changed is not the same object quietly rewritten;
///   * item 3 - the entry of the leave into the months it covers, and item 6 -
///     what happens to a month that is already approved when the leave lands.
///
/// Plain Dart, no Flutter: the record and the entry can be tested on their own.
library;

import 'model.dart';

/// One change the head made to an approved leave, with its own date.
class LeaveAmendment {
  /// When the head made the change.
  final String at;

  /// Who made it: the department's head identity, as the approval carries it.
  final String by;

  /// The range after the change.
  final String from;
  final String to;

  /// The range before it, so the record says what moved rather than only where
  /// it ended up.
  final String previousFrom;
  final String previousTo;

  /// Why. An amendment without a reason is a silent change to a signed record,
  /// which is the fault the rule is written against.
  final String reason;

  const LeaveAmendment({
    required this.at,
    required this.by,
    required this.from,
    required this.to,
    required this.previousFrom,
    required this.previousTo,
    this.reason = '',
  });

  Map<String, dynamic> toJson() => {
        'at': at,
        'by': by,
        'from': from,
        'to': to,
        'previousFrom': previousFrom,
        'previousTo': previousTo,
        if (reason.isNotEmpty) 'reason': reason,
      };

  static LeaveAmendment fromJson(Map<String, dynamic> j) => LeaveAmendment(
        at: j['at'] as String,
        by: (j['by'] as String?) ?? '',
        from: j['from'] as String,
        to: j['to'] as String,
        previousFrom: (j['previousFrom'] as String?) ?? '',
        previousTo: (j['previousTo'] as String?) ?? '',
        reason: (j['reason'] as String?) ?? '',
      );
}

/// An approved leave, as the app holds it: whose it is, the range as it stands,
/// who approved it and when, and every amendment made to it since.
///
/// It is not a copy of the doctor's row: the row carries the days, and this
/// carries the decision. Both are needed, and neither is derived from the other,
/// because a decision that can be recomputed from the data it produced is a
/// decision nobody can audit.
class LeaveRecord {
  final String id;
  final String doctorId;

  /// The department's own leave type (rule 60), e.g. annual.
  final String type;

  /// The range as it stands now.
  final String from;
  final String to;

  /// The request this approval answered. Empty when the head entered the leave
  /// himself, which rule 73 does not forbid and the panel already allows.
  final String requestId;

  final String approvedAt;
  final String approvedBy;

  /// Every amendment, oldest first.
  final List<LeaveAmendment> amendments;

  /// The month keys that were already approved or out for review when this
  /// leave landed, and so kept their shifts (rule 73 item 6). Kept on the record
  /// because the head is told once and the telling has to survive a restart.
  final List<String> heldMonths;

  const LeaveRecord({
    required this.id,
    required this.doctorId,
    required this.from,
    required this.to,
    this.type = '',
    this.requestId = '',
    required this.approvedAt,
    this.approvedBy = '',
    this.amendments = const [],
    this.heldMonths = const [],
  });

  /// Every day the leave covers now.
  List<String> get dates => LeaveRange(from: from, to: to).dates;

  bool get wasAmended => amendments.isNotEmpty;

  LeaveRecord copyWith({
    String? from,
    String? to,
    String? type,
    List<LeaveAmendment>? amendments,
    List<String>? heldMonths,
  }) =>
      LeaveRecord(
        id: id,
        doctorId: doctorId,
        from: from ?? this.from,
        to: to ?? this.to,
        type: type ?? this.type,
        requestId: requestId,
        approvedAt: approvedAt,
        approvedBy: approvedBy,
        amendments: amendments ?? this.amendments,
        heldMonths: heldMonths ?? this.heldMonths,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'doctorId': doctorId,
        if (type.isNotEmpty) 'type': type,
        'from': from,
        'to': to,
        if (requestId.isNotEmpty) 'requestId': requestId,
        'approvedAt': approvedAt,
        if (approvedBy.isNotEmpty) 'approvedBy': approvedBy,
        if (amendments.isNotEmpty)
          'amendments': [for (final a in amendments) a.toJson()],
        if (heldMonths.isNotEmpty) 'heldMonths': heldMonths,
      };

  static LeaveRecord fromJson(Map<String, dynamic> j) => LeaveRecord(
        id: j['id'] as String,
        doctorId: j['doctorId'] as String,
        type: (j['type'] as String?) ?? '',
        from: j['from'] as String,
        to: j['to'] as String,
        requestId: (j['requestId'] as String?) ?? '',
        approvedAt: j['approvedAt'] as String,
        approvedBy: (j['approvedBy'] as String?) ?? '',
        amendments: [
          for (final a in (j['amendments'] as List? ?? const []))
            LeaveAmendment.fromJson((a as Map).cast<String, dynamic>()),
        ],
        heldMonths: ((j['heldMonths'] as List?) ?? const []).cast<String>(),
      );
}

/// What entering one leave into the months did, month key -> the days it
/// changed there.
///
/// Two maps, because rule 73 asks for two different things: a month that is not
/// approved takes the leave itself (item 3), and a month that is approved or out
/// for review keeps every shift and is only told (item 6). Reporting one number
/// would make the second look like the first.
class LeaveEntry {
  /// Month key -> the days the doctor's shifts were taken off him there.
  final Map<String, List<String>> cleared;

  /// Month key -> the days the leave landed on a month that kept its shifts.
  final Map<String, List<String>> held;

  const LeaveEntry({this.cleared = const {}, this.held = const {}});

  bool get touchedAnything => cleared.isNotEmpty || held.isNotEmpty;

  List<String> get clearedMonths => cleared.keys.toList()..sort();

  List<String> get heldMonths => held.keys.toList()..sort();

  int get clearedDays =>
      cleared.values.fold<int>(0, (sum, days) => sum + days.length);

  int get heldDays => held.values.fold<int>(0, (sum, days) => sum + days.length);
}

/// Rule 25: a range whose end is before its start is not a leave. Returns the
/// key of the reason, or null when the range is a leave. Kept here rather than
/// in each caller so the request path and the amendment path refuse the same
/// thing for the same reason.
String? leaveRangeProblem(String from, String to) {
  final start = DateTime.tryParse(from);
  final end = DateTime.tryParse(to);
  if (start == null || end == null) return 'leaveRangeUnreadable';
  if (end.isBefore(start)) return 'leaveEndBeforeStart';
  return null;
}
