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
                                child: Text(
                                  '${_doctorName(config, request.byDoctorId)} · '
                                  '${l.t('request_${request.kind.name}')}',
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
                              if (request.legs.length > 1)
                                Text(
                                    '${l.t('givesUp')} ${l.dateKeyLabel(request.legs[0].dates.isEmpty ? '' : request.legs[0].dates.first)}'
                                    ' · ${l.t('wants')} ${l.dateKeyLabel(request.legs[1].dates.isEmpty ? '' : request.legs[1].dates.first)}',
                                    style:
                                        Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                          if (request.reason.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(request.reason,
                                style: Theme.of(context).textTheme.bodyMedium),
                          ],
                          if (request.state == RequestState.awaitingHead) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                FilledButton(
                                  onPressed: () =>
                                      _answer(context, l, store, request, true),
                                  child: Text(l.t('accept')),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton(
                                  onPressed: () =>
                                      _answer(context, l, store, request, false),
                                  child: Text(l.t('refuse')),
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
    final now = DateTime.now();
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

  Future<void> _paste(BuildContext context, L10n l, AppStore store) async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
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
