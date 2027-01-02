import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../model/answer_message.dart';
import '../model/doctor_message.dart';
import '../model/model.dart';
import '../model/review.dart';
import '../store/store.dart';
import '../theme/theme.dart';
import 'widgets.dart';
import 'clock.dart';

/// The head's half of a doctor's request: paste the code he sent, read it, and
/// answer it. Nothing here changes a month by itself - an accepted leave goes
/// into his own record, and the table is rebuilt by the head so the change goes
/// through the same rules as any other.
class RequestsPage extends StatelessWidget {
  const RequestsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final store = AppScope.of(context);
    final p = paletteOf(context);
    final config = store.config;
    final requests = store.requests;

    return Scaffold(
      appBar: titledBar(context,
          title: l.t('requests'),
          actions: [
          IconButton(
            key: const Key('new-request'),
            tooltip: l.t('request_special'),
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: () => _compose(context, l, store),
          ),
          IconButton(
            tooltip: l.t('pasteRequestCode'),
            icon: const Icon(Icons.qr_code_2),
            onPressed: () => _paste(context, l, store),
          ),
        ]),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            if (requests.isEmpty)
              SectionCard(
                title: l.t('requests'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.t('noRequests'),
                        style: Theme.of(context).textTheme.bodyMedium),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      key: const Key('new-request-empty'),
                      onPressed: () => _compose(context, l, store),
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(l.t('request_special')),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => _paste(context, l, store),
                      icon: const Icon(Icons.qr_code_2, size: 18),
                      label: Text(l.t('pasteRequestCode')),
                    ),
                  ],
                ),
              )
            else
              for (final request in requests)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(l.isolateDigits(
                                  '${_doctorName(config, request.byDoctorId)} · '
                                  '${l.t('request_${request.kind.name}')}'),
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ),
                              _stateChip(context, l, request, p),
                            ],
                          ),
                          const SizedBox(height: 6),
                          // Dates and digits keep their own direction, so the
                          // month and the range read in order in either
                          // language instead of flipping around each other.
                          Wrap(
                            spacing: 8,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(_monthLabel(l, request.month),
                                  style:
                                      Theme.of(context).textTheme.bodySmall),
                              if (request.targetDate != null)
                                Text(l.dateKeyLabel(request.targetDate!),
                                    style:
                                        Theme.of(context).textTheme.bodySmall),
                              if (request.targetFrom != null)
                                Text(
                                    '${l.dateKeyLabel(request.targetFrom!)} - '
                                    '${l.dateKeyLabel(request.targetTo ?? request.targetFrom!)}',
                                    style:
                                        Theme.of(context).textTheme.bodySmall),
                              // A swap names the shift, not only the day: both
                              // legs of a same-day swap carry the same date, so a
                              // line of two dates told the head nothing about
                              // what he was approving. The code travels with the
                              // day, and a leg that carries no code (a doctor's
                              // own message) prints the day alone rather than an
                              // empty slot after it.
                              if (request.legs.length > 1)
                                Text(
                                    '${l.t('givesUp')} ${_legLabel(l, request.legs[0])}'
                                    ' · ${l.t('wants')} ${_legLabel(l, request.legs[1])}',
                                    style:
                                        Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                          if (request.reason.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(request.reason,
                                style: Theme.of(context).textTheme.bodyMedium),
                          ],
                          // A swap carries the other doctor's answer: the head
                          // reads both before he decides, and the buttons that
                          // decide appear only once the second one is in.
                          // A decision stays on the page as a record, so it
                          // carries the time it was taken: a card that says
                          // "accepted" and nothing else cannot be told from one
                          // accepted yesterday or last month.
                          if (request.headAt != null) ...[
                            const SizedBox(height: 6),
                            Text(l.t('decidedAt')
                                .replaceAll('{at}', _decidedAt(l, request.headAt!)),
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: p.muted)),
                          ],
                          if (request.colleagueAt != null &&
                              request.state !=
                                  RequestState.refusedByColleague) ...[
                            const SizedBox(height: 6),
                            Text(l.t('colleagueAgreed'),
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: p.accent)),
                          ],
                          if (request.decisionNote != null) ...[
                            const SizedBox(height: 6),
                            Text(request.decisionNote!,
                                style: Theme.of(context).textTheme.bodySmall),
                          ],
                          if (request.needsColleague) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton(
                                  key: Key('colleague-agreed-${request.id}'),
                                  onPressed: () => _colleague(
                                      context, l, store, request, true),
                                  child: Text(l.t('colleagueAgreedAction')),
                                ),
                                OutlinedButton(
                                  key: Key('colleague-refused-${request.id}'),
                                  onPressed: () => _colleague(
                                      context, l, store, request, false),
                                  child: Text(l.t('colleagueRefusedAction')),
                                ),
                              ],
                            ),
                          ] else if (request.state == RequestState.approved &&
                              request.kind == RequestKind.leave) ...[
                            // Rule 73 item 5: the head may amend an approved
                            // leave afterwards. The amendment is a record with
                            // its own date and his reason, not a quiet rewrite
                            // of a signed leave - so it needs a door on the
                            // approved row, which it did not have.
                            const SizedBox(height: 10),
                            OutlinedButton(
                              key: Key('amend-${request.id}'),
                              onPressed: () =>
                                  _amend(context, l, store, request),
                              child: Text(l.t('amendLeave')),
                            ),
                          ] else if (request.state ==
                              RequestState.returnedForAmendment) ...[
                            // Rule 73: a returned request stays open. The
                            // doctor changes it and sends it again; without
                            // this the only way forward was a new request, and
                            // the head's note was left hanging on a dead one.
                            const SizedBox(height: 10),
                            OutlinedButton(
                              key: Key('resend-${request.id}'),
                              onPressed: () =>
                                  _resend(context, l, store, request),
                              child: Text(l.t('editAndResend')),
                            ),
                          ] else if (request.canHeadDecide) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton(
                                  key: Key('accept-${request.id}'),
                                  onPressed: () =>
                                      _answer(context, l, store, request, true),
                                  child: Text(l.t('accept')),
                                ),
                                OutlinedButton(
                                  key: Key('refuse-${request.id}'),
                                  onPressed: () =>
                                      _answer(context, l, store, request, false),
                                  child: Text(l.t('refuse')),
                                ),
                                OutlinedButton(
                                  key: Key('return-${request.id}'),
                                  onPressed: () =>
                                      _return(context, l, store, request),
                                  child: Text(l.t('returnForAmendment')),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  /// "2027-01" as the head reads a month: January 2027.
  String _monthLabel(L10n l, String month) {
    final parts = month.split('-');
    if (parts.length != 2) return month;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (y == null || m == null || m < 1 || m > 12) return month;
    return '${l.month(m)} $y';
  }

  String _doctorName(DepartmentConfig? config, String id) =>
      config?.doctorById(id)?.name ?? id;

  Widget _stateChip(BuildContext context, L10n l, RosterRequest request,
      AppPalette p) {
    final (String text, Color colour) = switch (request.state) {
      RequestState.awaitingHead => (l.t('awaitingYou'), p.warning),
      RequestState.approved => (l.t('accepted'), p.accent),
      RequestState.refusedByHead => (l.t('refused'), p.muted),
      RequestState.returnedForAmendment =>
        (l.t('stateReturnedForAmendment'), p.warning),
      RequestState.awaitingColleague =>
        (l.t('stateAwaitingColleague'), p.muted),
      RequestState.refusedByColleague =>
        (l.t('stateRefusedByColleague'), p.muted),
      _ => (request.state.name, p.muted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: colour)),
    );
  }

  /// Days of a leave range that are already behind today. They cannot become
  /// leave: the table keeps what has been worked, and the head is told before he
  /// accepts rather than meeting three breaches afterwards.
  int _pastDays(RosterRequest request) {
    final from = request.targetFrom;
    if (from == null) return 0;
    final to = request.targetTo ?? from;
    final now = appNow();
    final today = dateKey(DateTime(now.year, now.month, now.day));
    var past = 0;
    for (var d = parseDateKey(from);
        !d.isAfter(parseDateKey(to));
        d = d.add(const Duration(days: 1))) {
      if (dateKey(d).compareTo(today) < 0) past++;
    }
    return past;
  }

  /// How many days the range covers in all, so "all of them have passed" can be
  /// said in one sentence instead of a count of days next to a count of days.
  int _rangeDays(RosterRequest request) {
    final from = request.targetFrom;
    if (from == null) return 0;
    final to = request.targetTo ?? from;
    var n = 0;
    for (var d = parseDateKey(from);
        !d.isAfter(parseDateKey(to));
        d = d.add(const Duration(days: 1))) {
      n++;
    }
    return n;
  }

  Future<void> _answer(BuildContext context, L10n l, AppStore store,
      RosterRequest request, bool accepted) async {
    final reason = TextEditingController();
    final past = accepted && request.kind == RequestKind.leave
        ? _pastDays(request)
        : 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(accepted ? l.t('accept') : l.t('refuse')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                accepted
                    ? (request.kind == RequestKind.leave
                        ? l.t('acceptLeaveHint')
                        : l.t('acceptOtherHint'))
                    : l.t('refuseHint'),
                style: Theme.of(context).textTheme.bodySmall),
            if (past > 0) ...[
              const SizedBox(height: 6),
              Text(
                  past == _rangeDays(request)
                      ? l.t('leaveAllPast')
                      : '${l.count('day', past)} ${l.t('leavePastStayWorked')}',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: paletteOf(context).warning)),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: reason,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: l.t('yourAnswer'),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.t('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.t('save'))),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final leave = await store.answerRequest(request.id,
        accepted: accepted, reason: reason.text.trim());
    if (!context.mounted) return;
    // The doctor gets an answer, not only a change: the same shape as his
    // request, travelling the other way.
    final parts = request.month.split('-');
    final answer = AnswerMessage(
      requestId: request.id,
      doctorId: request.byDoctorId,
      doctorName: _doctorName(store.config, request.byDoctorId),
      year: int.tryParse(parts.first) ?? 0,
      month: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
      revision: request.revision ?? 1,
      accepted: accepted,
      note: reason.text.trim(),
    );
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l.t('answerCode')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('answerCodeHint'),
                style: Theme.of(context).textTheme.bodySmall),
            if (leave != null) ...[
              const SizedBox(height: 8),
              Text(
                  leave.allPast
                      ? l.t('leaveAllPast')
                      : leave.past > 0
                          ? '${l.count('day', leave.past)} ${l.t('leavePastStayWorked')}'
                          : l.t('leaveStartsToday'),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: paletteOf(context).warning)),
            ],
            const SizedBox(height: 10),
            SelectableText(answer.encode(),
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: answer.encode()));
              if (!context.mounted) return;
              Navigator.pop(context);
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(l.t('copied'))));
            },
            child: Text(l.t('copy')),
          ),
          FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l.t('done'))),
        ],
      ),
    );
  }

  /// The other doctor's answer to a swap, recorded here because the two
  /// doctors settle it between themselves before the head is asked. Nothing is
  /// applied: the head decides after it, and only his acceptance moves a month.
  Future<void> _colleague(BuildContext context, L10n l, AppStore store,
      RosterRequest request, bool accepted) async {
    final reason = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(accepted
            ? l.t('colleagueAgreedAction')
            : l.t('colleagueRefusedAction')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('colleagueHint'),
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 10),
            TextField(
              controller: reason,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: l.t('yourAnswer'),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.t('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.t('save'))),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await store.answerSwap(request.id,
        accepted: accepted, reason: reason.text.trim());
  }

  /// The head sends a request back to the doctor instead of answering it. It is
  /// not a refusal: the request stays open and the note is what the doctor has
  /// to change. Without a note he is told to try again with nothing to go on,
  /// so the button waits for one.
  /// Rule 73 item 5: the head amends an approved leave. Two dates and a
  /// reason; the store refuses an empty reason, a bad range, or a leave it
  /// cannot find, and the screen says so rather than pretending it saved.
  Future<void> _amend(BuildContext context, L10n l, AppStore store,
      RosterRequest request) async {
    final from = TextEditingController(text: request.targetFrom ?? '');
    final to = TextEditingController(text: request.targetTo ?? '');
    final reason = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
        scrollable: true,
          title: Text(l.t('amendLeave')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.t('amendLeaveHint'),
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 10),
              TextField(
                controller: from,
                decoration: InputDecoration(
                    labelText: l.t('fromDate'),
                    border: const OutlineInputBorder()),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: to,
                decoration: InputDecoration(
                    labelText: l.t('toDate'),
                    border: const OutlineInputBorder()),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: reason,
                decoration: InputDecoration(
                    labelText: l.t('amendReason'),
                    border: const OutlineInputBorder()),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l.t('cancel'))),
            FilledButton(
              key: const Key('amend-save'),
              onPressed: from.text.trim().isEmpty ||
                      to.text.trim().isEmpty ||
                      reason.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, true),
              child: Text(l.t('save')),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !context.mounted) return;
    final entry = await store.amendLeave('leave-${request.id}',
        from: from.text.trim(), to: to.text.trim(), reason: reason.text.trim());
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(entry == null ? l.t('amendRefused') : l.t('amendSaved'))));
  }

  /// Rule 73: the doctor changes a returned request and sends it again.
  Future<void> _resend(BuildContext context, L10n l, AppStore store,
      RosterRequest request) async {
    final from = TextEditingController(text: request.targetFrom ?? '');
    final to = TextEditingController(text: request.targetTo ?? '');
    final note = TextEditingController();
    final send = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
        scrollable: true,
          title: Text(l.t('editAndResend')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.t('resendHint'),
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 10),
              TextField(
                controller: from,
                decoration: InputDecoration(
                    labelText: l.t('fromDate'),
                    border: const OutlineInputBorder()),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: to,
                decoration: InputDecoration(
                    labelText: l.t('toDate'),
                    border: const OutlineInputBorder()),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: note,
                decoration: InputDecoration(
                    labelText: l.t('yourAnswer'),
                    border: const OutlineInputBorder()),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l.t('cancel'))),
            FilledButton(
              key: const Key('resend-send'),
              onPressed: from.text.trim().isEmpty || to.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, true),
              child: Text(l.t('send')),
            ),
          ],
        ),
      ),
    );
    if (send != true || !context.mounted) return;
    await store.resubmitRequest(request.id,
        from: from.text.trim(), to: to.text.trim(), note: note.text.trim());
  }

  Future<void> _return(BuildContext context, L10n l, AppStore store,
      RosterRequest request) async {
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
        scrollable: true,
          title: Text(l.t('returnForAmendment')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.t('returnHint'),
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 10),
              TextField(
                controller: note,
                maxLines: 3,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: l.t('yourAnswer'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l.t('cancel'))),
            FilledButton(
              onPressed: note.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, true),
              child: Text(l.t('save')),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await store.returnRequest(request.id, note: note.text.trim());
  }

  /// A request the head enters himself, chosen from the department's own
  /// doctors instead of pasted from a code he was sent. Without it this page
  /// has one way in, a doctor's code, so a head whose doctors have not sent one
  /// yet can put nothing here, and a request he took down on the phone has
  /// nowhere to go.
  ///
  /// What it makes is the record a pasted code makes, through the same builder:
  /// one shape, and accepting it goes to the month by the same path and the
  /// same rules. A swap is not offered, because a swap is two doctors and the
  /// colleague answers before the head sees it.
  Future<void> _compose(BuildContext context, L10n l, AppStore store) async {
    final doctors = store.config?.doctors ?? const <Doctor>[];
    if (doctors.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('addDoctor'))));
      return;
    }

    // A request points at a month. The days offered reach one month past the
    // last month this device holds, because the month a doctor asks about is
    // often the one being planned, which may not be built yet. A day in a month
    // that is not here is still recorded, and the dialog says so: it is the
    // doctor's ask, and accepting it waits for that month.
    final now = appNow();
    final keys = store.months.keys.toList()..sort();
    final DateTime firstDay;
    final DateTime lastDay;
    if (keys.isEmpty) {
      firstDay = DateTime(now.year, now.month, 1);
      lastDay = DateTime(now.year, now.month + 2, 0);
    } else {
      final a = keys.first.split('-');
      final b = keys.last.split('-');
      firstDay = DateTime(int.parse(a[0]), int.parse(a[1]), 1);
      lastDay = DateTime(int.parse(b[0]), int.parse(b[1]) + 2, 0);
    }
    final today = DateTime(now.year, now.month, now.day);
    final opening = today.isBefore(firstDay)
        ? firstDay
        : today.isAfter(lastDay)
            ? lastDay
            : today;

    var doctor = doctors.first;
    var kind = 'leave';
    var from = opening;
    DateTime? to;
    final note = TextEditingController();

    final made = await showDialog<DoctorMessage>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
        scrollable: true,
          title: Text(l.t('request_special')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InputDecorator(
                  decoration: InputDecoration(
                    labelText: l.t('doctors'),
                    border: const OutlineInputBorder(),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<Doctor>(
                      isExpanded: true,
                      value: doctor,
                      items: [
                        for (final d in doctors)
                          DropdownMenuItem(value: d, child: Text(d.name)),
                      ],
                      onChanged: (d) {
                        if (d != null) setState(() => doctor = d);
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final k in const ['leave', 'objection', 'circumstance'])
                      ChoiceChip(
                        label: Text(l.t(k == 'objection'
                            ? 'request_objectionOnDay'
                            : 'request_$k')),
                        selected: kind == k,
                        onSelected: (_) => setState(() => kind = k),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(kind == 'leave' ? l.t('leaveRange') : l.t('whichDay'),
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            firstDate: firstDay,
                            lastDate: lastDay,
                            initialDate: from,
                          );
                          if (picked != null) {
                            setState(() {
                              from = picked;
                              if (to != null && to!.isBefore(from)) to = null;
                            });
                          }
                        },
                        child: Text(
                          kind == 'leave'
                              ? '${l.t('from')} ${l.dayDate(from)}'
                              : l.dayDate(from),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                        ),
                      ),
                    ),
                    if (kind == 'leave') ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              firstDate: from,
                              lastDate: lastDay,
                              initialDate:
                                  (to == null || to!.isBefore(from)) ? from : to!,
                            );
                            if (picked != null) setState(() => to = picked);
                          },
                          child: Text(
                            to == null
                                ? l.t('to')
                                : '${l.t('to')} ${l.dayDate(to!)}',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                if (store.months[
                        '${from.year}-${from.month.toString().padLeft(2, '0')}'] ==
                    null) ...[
                  Text(
                    '${l.month(from.month)} ${l.number(from.year)}: '
                    '${l.t('notGenerated')}',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: paletteOf(context).warning),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: note,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: l.t('yourNote'),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l.t('cancel'))),
            FilledButton(
              onPressed: () {
                final monthKey =
                    '${from.year}-${from.month.toString().padLeft(2, '0')}';
                Navigator.pop(
                  context,
                  DoctorMessage(
                    kind: kind,
                    doctorId: doctor.id,
                    doctorName: doctor.name,
                    year: from.year,
                    month: from.month,
                    revision: store.months[monthKey]?.revision ?? 1,
                    date: dateKey(from),
                    to: kind == 'leave' && to != null ? dateKey(to!) : null,
                    note: note.text.trim(),
                  ),
                );
              },
              child: Text(l.t('save')),
            ),
          ],
        ),
      ),
    );
    if (made == null || !context.mounted) return;
    await store.addRequest(RosterRequest.fromDoctorMessage(made));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('requestAdded'))));
  }

  Future<void> _paste(BuildContext context, L10n l, AppStore store) async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l.t('pasteRequestCode')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('pasteCodeHint'),
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              autofocus: true,
              maxLines: 2,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l.t('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: Text(l.t('open'))),
        ],
      ),
    );
    if (text == null || text.isEmpty || !context.mounted) return;
    try {
      final message = DoctorMessage.decode(text);
      final request = RosterRequest.fromDoctorMessage(message);
      await store.addRequest(request);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.t('requestAdded'))));
    } on DoctorMessageError catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${l.t('badRequestCode')}: $e')));
    }
  }
}

/// When the head decided, as the card prints it: the day and the clock.
String _decidedAt(L10n l, String iso) {
  final day = iso.split('T').first;
  final clock = iso.length >= 16 && iso.contains('T') ? iso.substring(11, 16) : '';
  return clock.isEmpty ? l.dateKeyLabel(day) : '${l.dateKeyLabel(day)} $clock';
}

/// One side of a swap as the head reads it: the day, and the shift on it.
String _legLabel(L10n l, SwapLeg leg) {
  final day = leg.dates.isEmpty ? '' : l.dateKeyLabel(leg.dates.first);
  final code = leg.codes.isEmpty ? '' : leg.codes.first;
  if (day.isEmpty) return code;
  return code.isEmpty ? day : '$day · $code';
}
