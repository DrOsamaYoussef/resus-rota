/// The review and request records: how a month reaches approval, and how a
/// doctor's request becomes (or does not become) a change to the month.
///
/// Plain Dart, no Flutter, so the rules of the record can be tested on their
/// own. Nothing here writes to a month: a request is its own record and only an
/// approval by the head produces a revision.
library;

import 'doctor_message.dart';

/// Where a month stands. A month is never approved by accident: every path to
/// [approved] is recorded with the actor and the time.
enum MonthStatus { draft, inReview, approved }

/// How an approved month got there.
enum ApprovalPath {
  /// The head approved it directly, before any review.
  headApproved,

  /// Every doctor answered approve.
  allApproved,

  /// The review period ended with no objection.
  deemed,

  /// One or more doctors objected, and the head approved anyway, with a reason.
  forced,
}

/// One doctor's answer during review. A doctor approves or objects; he never
/// edits the month.
enum ReviewAnswer { approved, objected }

/// A doctor's answer with the time it was given.
class ReviewResponse {
  final String doctorId;
  final ReviewAnswer answer;
  final String at;
  final String note;

  const ReviewResponse({
    required this.doctorId,
    required this.answer,
    required this.at,
    this.note = '',
  });

  Map<String, dynamic> toJson() => {
        'doctorId': doctorId,
        'answer': answer.name,
        'at': at,
        if (note.isNotEmpty) 'note': note,
      };

  static ReviewResponse fromJson(Map<String, dynamic> j) => ReviewResponse(
        doctorId: j['doctorId'] as String,
        answer: ReviewAnswer.values.firstWhere((v) => v.name == j['answer'],
            orElse: () => ReviewAnswer.objected),
        at: j['at'] as String,
        note: (j['note'] as String?) ?? '',
      );
}

/// One recorded change of state, with who did it and when.
class StateChange {
  final MonthStatus from;
  final MonthStatus to;
  final ApprovalPath? path;
  final String actorId;
  final String at;
  final String reason;

  const StateChange({
    required this.from,
    required this.to,
    required this.actorId,
    required this.at,
    this.path,
    this.reason = '',
  });

  Map<String, dynamic> toJson() => {
        'from': from.name,
        'to': to.name,
        if (path != null) 'path': path!.name,
        'actorId': actorId,
        'at': at,
        if (reason.isNotEmpty) 'reason': reason,
      };

  static StateChange fromJson(Map<String, dynamic> j) => StateChange(
        from: MonthStatus.values.firstWhere((v) => v.name == j['from']),
        to: MonthStatus.values.firstWhere((v) => v.name == j['to']),
        path: j['path'] == null
            ? null
            : ApprovalPath.values.firstWhere((v) => v.name == j['path']),
        actorId: j['actorId'] as String,
        at: j['at'] as String,
        reason: (j['reason'] as String?) ?? '',
      );
}

/// The review of one revision of one month.
class MonthReview {
  final int revision;

  /// The department's review_deadline_hours at the moment it was sent. Kept on
  /// the review, not read back from settings later: the notice promised this
  /// number to the doctors.
  final int deadlineHours;
  final String? sentAt;
  final String? sentBy;
  /// The doctors this revision was sent to. Empty means the whole department,
  /// which is how a month goes out the first time. An amended revision goes only
  /// to the doctor who asked for the change and to those whose rows actually
  /// changed, so one small change does not send the department back to the start
  /// of a full review.
  final List<String> sentTo;

  /// The names those people were known by at the moment the month was sent,
  /// keyed by doctor id. Written with the send, never looked up later: a
  /// notice names people as they were when it went out, and a doctor who is
  /// renamed, or who leaves, keeps the name the head was told about. Empty on
  /// a review written before this field existed, and on a month sent without
  /// names - both read as "no name recorded", which is not the same as a name.
  final Map<String, String> sentNames;

  final Map<String, ReviewResponse> responses;
  final MonthStatus status;
  final ApprovalPath? path;
  final String? closedAt;

  /// The head's reason when he approved over an objection.
  final String? forcedBy;
  final String? forcedReason;

  /// Every transition, oldest first.
  final List<StateChange> history;

  const MonthReview({
    required this.revision,
    this.deadlineHours = 72,
    this.sentAt,
    this.sentBy,
    this.sentTo = const [],
    this.sentNames = const {},
    this.responses = const {},
    this.status = MonthStatus.draft,
    this.path,
    this.closedAt,
    this.forcedBy,
    this.forcedReason,
    this.history = const [],
  });

  /// The moment the review period ends. The reminder goes out 24 hours before
  /// it. Null while the month has not been sent.
  String? get deadlineAt {
    final sent = sentAt;
    if (sent == null) return null;
    final t = DateTime.tryParse(sent);
    if (t == null) return null;
    return t.add(Duration(hours: deadlineHours)).toIso8601String();
  }

  String? get reminderAt {
    final deadline = deadlineAt;
    if (deadline == null) return null;
    final t = DateTime.tryParse(deadline);
    if (t == null) return null;
    return t.subtract(const Duration(hours: 24)).toIso8601String();
  }

  bool get anyObjection =>
      responses.values.any((r) => r.answer == ReviewAnswer.objected);

  bool get allApproved => responses.isNotEmpty &&
      responses.values.every((r) => r.answer == ReviewAnswer.approved);

  /// One objection stops automatic approval entirely: the month stays a draft
  /// until the head decides.
  bool get automaticApprovalBlocked => anyObjection;

  MonthReview copyWith({
    int? revision,
    int? deadlineHours,
    String? sentAt,
    String? sentBy,
    List<String>? sentTo,
    Map<String, String>? sentNames,
    Map<String, ReviewResponse>? responses,
    MonthStatus? status,
    ApprovalPath? path,
    String? closedAt,
    String? forcedBy,
    String? forcedReason,
    List<StateChange>? history,
  }) =>
      MonthReview(
        revision: revision ?? this.revision,
        deadlineHours: deadlineHours ?? this.deadlineHours,
        sentAt: sentAt ?? this.sentAt,
        sentBy: sentBy ?? this.sentBy,
        sentTo: sentTo ?? this.sentTo,
        sentNames: sentNames ?? this.sentNames,
        responses: responses ?? this.responses,
        status: status ?? this.status,
        path: path ?? this.path,
        closedAt: closedAt ?? this.closedAt,
        forcedBy: forcedBy ?? this.forcedBy,
        forcedReason: forcedReason ?? this.forcedReason,
        history: history ?? this.history,
      );

  Map<String, dynamic> toJson() => {
        'revision': revision,
        'deadlineHours': deadlineHours,
        if (sentAt != null) 'sentAt': sentAt,
        if (sentBy != null) 'sentBy': sentBy,
        if (sentTo.isNotEmpty) 'sentTo': sentTo,
        if (sentNames.isNotEmpty) 'sentNames': sentNames,
        'responses': responses.values.map((r) => r.toJson()).toList(),
        'status': status.name,
        if (path != null) 'path': path!.name,
        if (closedAt != null) 'closedAt': closedAt,
        if (forcedBy != null) 'forcedBy': forcedBy,
        if (forcedReason != null) 'forcedReason': forcedReason,
        'history': history.map((h) => h.toJson()).toList(),
      };

  static MonthReview fromJson(Map<String, dynamic> j) {
    final list = (j['responses'] as List?) ?? const [];
    return MonthReview(
      revision: (j['revision'] as num).toInt(),
      deadlineHours: (j['deadlineHours'] as num?)?.toInt() ?? 72,
      sentAt: j['sentAt'] as String?,
      sentBy: j['sentBy'] as String?,
      sentTo: (j['sentTo'] as List?)?.cast<String>() ?? const [],
      sentNames: ((j['sentNames'] as Map?) ?? const {}).cast<String, String>(),
      responses: {
        for (final r in list)
          (r as Map<String, dynamic>)['doctorId'] as String:
              ReviewResponse.fromJson(r),
      },
      status: MonthStatus.values
          .firstWhere((v) => v.name == j['status'], orElse: () => MonthStatus.draft),
      path: j['path'] == null
          ? null
          : ApprovalPath.values.firstWhere((v) => v.name == j['path']),
      closedAt: j['closedAt'] as String?,
      forcedBy: j['forcedBy'] as String?,
      forcedReason: j['forcedReason'] as String?,
      history: [
        for (final h in (j['history'] as List? ?? const []))
          StateChange.fromJson(h as Map<String, dynamic>),
      ],
    );
  }

  /// The head sends the month for review. The deadline is written on the review
  /// as it is sent, so the notice and the record cannot disagree later.
  MonthReview sendForReview({
    required String headId,
    required String at,
    required int hours,
    List<String> to = const [],
    Map<String, String> names = const {},
  }) {
    final change = StateChange(
        from: status,
        to: MonthStatus.inReview,
        actorId: headId,
        at: at);
    return copyWith(
      deadlineHours: hours,
      sentAt: at,
      sentBy: headId,
      sentTo: to,
      sentNames: names,
      status: MonthStatus.inReview,
      history: [...history, change],
    );
  }

  /// A doctor approves or objects. Objecting never edits the month.
  MonthReview respond({
    required String doctorId,
    required ReviewAnswer answer,
    required String at,
    String note = '',
  }) =>
      copyWith(responses: {
        ...responses,
        doctorId:
            ReviewResponse(doctorId: doctorId, answer: answer, at: at, note: note),
      });

  /// The outcome of the review at a given moment, if it has one. Returns null
  /// while the month is still open: one objection, or a partial set of answers
  /// with the deadline not yet reached, is not an outcome.
  MonthReview? settle({required String now, required int doctorCount}) {
    if (status != MonthStatus.inReview) return null;
    if (anyObjection) return null;
    final expected = sentTo.isEmpty ? doctorCount : sentTo.length;
    if (responses.length >= expected && allApproved) {
      final last = responses.values
          .map((r) => r.at)
          .reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
      return _close(MonthStatus.approved, ApprovalPath.allApproved, last,
          actorId: 'system');
    }
    final deadline = deadlineAt;
    if (deadline != null && now.compareTo(deadline) >= 0) {
      // Deemed approved: visible on the month afterwards, so nobody can claim
      // the department approved a rota it never saw.
      return _close(MonthStatus.approved, ApprovalPath.deemed, now,
          actorId: 'system');
    }
    return null;
  }

  /// Whether the head may force this review closed at [now].
  ///
  /// Two doors and only two. An objection freezes the clock, so the window no
  /// longer governs and force is available at once; otherwise the deadline has
  /// to have passed, because silence counts as consent only after it, and
  /// offering the button early would make the window meaningless. A review with
  /// no sent time has no deadline, and an unknown deadline is not a passed one,
  /// so that case refuses rather than guesses.
  bool canForceAt(String now) {
    if (status != MonthStatus.inReview) return false;
    if (anyObjection) return true;
    final deadline = deadlineAt;
    if (deadline == null) return false;
    return now.compareTo(deadline) >= 0;
  }

  /// The head approves over an objection. His reason is kept with his name.
  MonthReview force({
    required String headId,
    required String at,
    required String reason,
  }) =>
      _close(MonthStatus.approved, ApprovalPath.forced, at,
          actorId: headId, reason: reason);

  MonthReview _close(MonthStatus to, ApprovalPath via, String at,
      {required String actorId, String reason = ''}) {
    final change = StateChange(
        from: status,
        to: to,
        path: via,
        actorId: actorId,
        at: at,
        reason: reason);
    return copyWith(
      status: to,
      path: via,
      closedAt: at,
      forcedBy: via == ApprovalPath.forced ? actorId : forcedBy,
      forcedReason: via == ApprovalPath.forced ? reason : forcedReason,
      history: [...history, change],
    );
  }
}

/// What a doctor is asking for. Every kind is tied to a day or a range of days,
/// never free text alone: a request has to point at the rota.
enum RequestKind {
  /// A doctor asks his colleague to swap shifts, and the colleague answers
  /// before the head sees it.
  swap,

  /// A doctor objects to a day on the draft: the day, a reason, and optionally
  /// what he thinks it should be instead.
  objectionOnDay,

  /// A circumstance on a date: an exam, travel, family.
  circumstance,

  /// Leave from one date to another.
  leave,

  /// A preference for the coming month.
  preference,

  /// Anything else the department wants to carry, still tied to a day.
  special,
}

/// Where a request stands. A refusal is a state that stays: nothing is deleted.
enum RequestState {
  /// A swap waiting for the colleague.
  awaitingColleague,
  awaitingHead,
  /// Sent back to the doctor to amend and send again. It is not a refusal:
  /// the request is still open and the next move is his.
  returnedForAmendment,
  approved,
  refusedByColleague,
  refusedByHead,
  failedRules,
  withdrawn,
}

/// One side of a swap: the doctor gives up [ownDates] and takes [theirDates].
class SwapLeg {
  final List<String> dates;
  final List<String> codes;

  const SwapLeg({required this.dates, required this.codes});

  Map<String, dynamic> toJson() => {'dates': dates, 'codes': codes};

  static SwapLeg fromJson(Map<String, dynamic> j) => SwapLeg(
        dates: (j['dates'] as List).cast<String>(),
        codes: (j['codes'] as List).cast<String>(),
      );
}

/// A request from a doctor. It is its own record: who asked, what kind, which
/// days or month, who it is against, both signatures with their times, the
/// head's decision with his reason and time, and the revision it produced.
class RosterRequest {
  final String id;
  final RequestKind kind;
  final String byDoctorId;
  final String? againstDoctorId;
  final List<SwapLeg> legs;
  final String month;

  /// The day the request points at, for an objection or a circumstance.
  final String? targetDate;

  /// The range a leave covers, inclusive. Null for the other kinds.
  final String? targetFrom;
  final String? targetTo;

  /// The doctor's own suggestion for what the day should be instead.
  final String? suggestion;
  final RequestState state;
  final String createdAt;
  final String? colleagueAt;
  final String? headAt;
  final String? headId;
  final String reason;

  /// What the colleague or the head said when they answered. Kept apart
  /// from [reason] so a request that comes back still shows what the doctor
  /// himself asked for.
  final String? decisionNote;

  /// The month revision this request produced, when it was applied.
  final int? revision;

  /// Which rule stopped it, when it failed the rules after the head approved.
  final List<String> ruleFailures;

  /// Rule 73 item 2: the doctor amended a returned request and sent it again.
  /// When that happened, so the head can see the request he is reading now is
  /// not the one he sent back.
  final String? resubmittedAt;

  const RosterRequest({
    required this.id,
    required this.kind,
    required this.byDoctorId,
    required this.month,
    required this.createdAt,
    this.againstDoctorId,
    this.legs = const [],
    this.targetDate,
    this.targetFrom,
    this.targetTo,
    this.suggestion,
    this.state = RequestState.awaitingColleague,
    this.colleagueAt,
    this.headAt,
    this.headId,
    this.reason = '',
    this.decisionNote,
    this.revision,
    this.ruleFailures = const [],
    this.resubmittedAt,
  });

  bool get needsColleague =>
      kind == RequestKind.swap && state == RequestState.awaitingColleague;

  /// Whether the head may decide now. A swap waits for the colleague first; a
  /// leave, a preference or a special request goes straight to him.
  bool get canHeadDecide =>
      state == RequestState.awaitingHead ||
      (state == RequestState.awaitingColleague &&
          kind != RequestKind.swap);

  RosterRequest copyWith({
    RequestState? state,
    String? colleagueAt,
    String? headAt,
    String? headId,
    String? reason,
    String? decisionNote,
    int? revision,
    List<String>? ruleFailures,
    String? targetFrom,
    String? targetTo,
    String? resubmittedAt,
  }) =>
      RosterRequest(
        id: id,
        kind: kind,
        byDoctorId: byDoctorId,
        month: month,
        createdAt: createdAt,
        againstDoctorId: againstDoctorId,
        legs: legs,
        targetDate: targetDate,
        targetFrom: targetFrom ?? this.targetFrom,
        targetTo: targetTo ?? this.targetTo,
        suggestion: suggestion,
        state: state ?? this.state,
        colleagueAt: colleagueAt ?? this.colleagueAt,
        headAt: headAt ?? this.headAt,
        headId: headId ?? this.headId,
        reason: reason ?? this.reason,
        decisionNote: decisionNote ?? this.decisionNote,
        revision: revision ?? this.revision,
        ruleFailures: ruleFailures ?? this.ruleFailures,
        resubmittedAt: resubmittedAt ?? this.resubmittedAt,
      );

  /// A doctor's own message, turned into a request the head can answer. What he
  /// sent is a message, never a change to the table.
  static RosterRequest fromDoctorMessage(DoctorMessage message) => RosterRequest(
        id: 'req-${message.encode().hashCode.toUnsigned(20)}',
        kind: switch (message.kind) {
          'leave' => RequestKind.leave,
          'swap' => RequestKind.swap,
          'circumstance' => RequestKind.circumstance,
          _ => RequestKind.objectionOnDay,
        },
        byDoctorId: message.doctorId,
        month: '${message.year}-${message.month.toString().padLeft(2, '0')}',
        targetDate: message.kind == 'leave' ? null : message.date,
        // The day he wants in exchange is carried as the swap's own leg, so the
        // head reads both days and knows what accepting means.
        legs: message.kind == 'swap' && message.wanted != null
            ? [
                SwapLeg(
                    dates: [if (message.date != null) message.date!],
                    codes: const []),
                SwapLeg(dates: [message.wanted!], codes: const []),
              ]
            : const [],
        targetFrom: message.kind == 'leave' ? message.date : null,
        targetTo: message.kind == 'leave' ? (message.to ?? message.date) : null,
        suggestion: message.note.isEmpty ? null : message.note,
        state: RequestState.awaitingHead,
        createdAt: DateTime.now().toIso8601String(),
        reason: message.note,
        revision: message.revision,
      );

  /// The colleague accepts or refuses. Only an acceptance reaches the head.
  RosterRequest colleagueAccepts({required String at}) {
    if (!needsColleague) return this;
    return copyWith(state: RequestState.awaitingHead, colleagueAt: at);
  }

  RosterRequest colleagueRefuses({required String at, required String reason}) {
    if (!needsColleague) return this;
    return copyWith(
        state: RequestState.refusedByColleague,
        colleagueAt: at,
        reason: reason);
  }

  /// The head refuses: nothing changes at all, and the reason is kept for both
  /// doctors to see.
  RosterRequest headRefuses({
    required String headId,
    required String at,
    required String reason,
  }) {
    if (!canHeadDecide) return this;
    return copyWith(
        state: RequestState.refusedByHead,
        headId: headId,
        headAt: at,
        reason: reason);
  }

  /// The head approves. The rules are checked on the whole month afterwards; a
  /// swap that fails them is not applied half-way and says which rule and which
  /// doctor stopped it.
  RosterRequest headApproves({
    required String headId,
    required String at,
    required List<String> ruleFailures,
    int? revision,
  }) {
    if (!canHeadDecide) return this;
    if (ruleFailures.isNotEmpty) {
      return copyWith(
          state: RequestState.failedRules,
          headId: headId,
          headAt: at,
          ruleFailures: ruleFailures);
    }
    return copyWith(
        state: RequestState.approved,
        headId: headId,
        headAt: at,
        revision: revision);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'byDoctorId': byDoctorId,
        'month': month,
        'createdAt': createdAt,
        if (againstDoctorId != null) 'againstDoctorId': againstDoctorId,
        'legs': legs.map((l) => l.toJson()).toList(),
        if (targetDate != null) 'targetDate': targetDate,
        if (targetFrom != null) 'targetFrom': targetFrom,
        if (targetTo != null) 'targetTo': targetTo,
        if (suggestion != null) 'suggestion': suggestion,
        'state': state.name,
        if (colleagueAt != null) 'colleagueAt': colleagueAt,
        if (headAt != null) 'headAt': headAt,
        if (headId != null) 'headId': headId,
        if (reason.isNotEmpty) 'reason': reason,
        if (decisionNote != null && decisionNote!.isNotEmpty)
          'decisionNote': decisionNote,
        if (revision != null) 'revision': revision,
        if (ruleFailures.isNotEmpty) 'ruleFailures': ruleFailures,
        if (resubmittedAt != null) 'resubmittedAt': resubmittedAt,
      };

  static RosterRequest fromJson(Map<String, dynamic> j) => RosterRequest(
        id: j['id'] as String,
        kind: RequestKind.values.firstWhere((v) => v.name == j['kind']),
        byDoctorId: j['byDoctorId'] as String,
        month: j['month'] as String,
        createdAt: j['createdAt'] as String,
        againstDoctorId: j['againstDoctorId'] as String?,
        legs: [
          for (final l in (j['legs'] as List? ?? const []))
            SwapLeg.fromJson(l as Map<String, dynamic>)
        ],
        targetDate: j['targetDate'] as String?,
        targetFrom: j['targetFrom'] as String?,
        targetTo: j['targetTo'] as String?,
        suggestion: j['suggestion'] as String?,
        // A state this build does not know is not a reason to throw on the
        // doctor's screen: it is read as waiting for the head, which asks
        // nothing of him and claims neither an approval nor a refusal.
        state: RequestState.values.firstWhere((v) => v.name == j['state'],
            orElse: () => RequestState.awaitingHead),
        colleagueAt: j['colleagueAt'] as String?,
        headAt: j['headAt'] as String?,
        headId: j['headId'] as String?,
        reason: (j['reason'] as String?) ?? '',
        decisionNote: j['decisionNote'] as String?,
        revision: (j['revision'] as num?)?.toInt(),
        ruleFailures: (j['ruleFailures'] as List?)?.cast<String>() ?? const [],
        resubmittedAt: j['resubmittedAt'] as String?,
      );
}
