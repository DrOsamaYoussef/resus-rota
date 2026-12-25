import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../model/answer_message.dart';
import '../model/doctor_message.dart';
import '../model/invitation.dart';
import '../model/model.dart';
import 'month_table.dart';
import 'widgets.dart';

/// The doctor's own screen: his month, his number, and three ways to ask the
/// head of department for something. It is reached only from a link the head
/// sent him, and it holds nothing but his own shifts.
class DoctorPage extends StatefulWidget {
  final DoctorInvite invite;

  /// The head's own copy of the month, when he opens this page to see what the
  /// doctor will see. Null on the doctor's device: there the link is all there
  /// is, and it carries his own days and nothing of anybody else's.
  final DepartmentConfig? config;
  final MonthSchedule? schedule;

  const DoctorPage(
      {super.key, required this.invite, this.config, this.schedule});

  @override
  State<DoctorPage> createState() => _DoctorPageState();
}

class _DoctorPageState extends State<DoctorPage> {
  DoctorInvite get invite => widget.invite;

  /// The head's last answer, kept on this device so it is still there when he
  /// opens the link again.
  AnswerMessage? answer;

  @override
  void initState() {
    super.initState();
    _loadAnswer();
  }

  Future<void> _loadAnswer() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('answer.${invite.doctorId}');
    if (saved == null || saved.isEmpty) return;
    try {
      final message = AnswerMessage.decode(saved);
      if (!mounted) return;
      setState(() => answer = message);
    } on AnswerError {
      // A stored code that no longer reads is dropped, not shown broken.
    }
  }

  Future<void> _pasteAnswer() async {
    final l = L10n.of(context);
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.t('pasteAnswer')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 2,
          decoration: const InputDecoration(border: OutlineInputBorder()),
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
    if (text == null || text.isEmpty || !mounted) return;
    try {
      final message = AnswerMessage.decode(text);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('answer.${invite.doctorId}', message.encode());
      if (!mounted) return;
      setState(() => answer = message);
    } on AnswerError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${l.t('badRequestCode')}: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final dates = [
      for (var d = DateTime(invite.year, invite.month, 1);
          d.month == invite.month;
          d = d.add(const Duration(days: 1)))
        dateKey(d),
    ];
    final leave = invite.leaveDates.toSet();
    // The count comes from the days the card actually lists, never from a
    // stored total: a link made before the leave was recorded still carries a
    // shift on a leave day, and counting it would put a number over a list that
    // shows something else.
    final worked = invite.days.entries
        .where((e) => !leave.contains(e.key))
        .fold<int>(0, (sum, e) => sum + e.value.length);
    final short = worked < invite.target;
    final explainedByLeave = short && leave.isNotEmpty;

    return Scaffold(
      appBar: titledBar(context, title: l.t('doctorView')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
          children: [
            SectionCard(
              title: invite.doctorName,
              trailing: Text(invite.doctorRole.isEmpty
                  ? ''
                  : l.roleLabel(invite.doctorRole)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${invite.departmentName} · ${invite.hospital}',
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StatPill(
                          label: l.t('month'),
                          value: '${l.month(invite.month)} ${l.number(invite.year)}'),
                      StatPill(label: l.t('worked'), value: '$worked'),
                      StatPill(
                          label: l.t('yourNumber'), value: '${invite.target}'),
                      if (invite.leaveDates.isNotEmpty)
                        StatPill(
                            label: l.t('leave'),
                            value: '${invite.leaveDates.length}',
                            tint: p.warning),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Whether this month is a draft or a month his head signed:
                  // a doctor acting on a plan needs to know which, and his only
                  // other way of finding out is to ask.
                  Text(
                    [
                      '${l.t('revision')} ${invite.revision}',
                      // A line that stops at "Approved by" is a sentence with
                      // the name torn out of it. A month with no name against
                      // it says it is approved and nothing more; only a month
                      // that has a name says whose.
                      if (invite.approved && invite.approvedBy.isNotEmpty)
                        [
                          '${l.t('approvedBy')} ${invite.approvedBy}',
                          if (invite.approvedAt.isNotEmpty)
                            l.stamp(invite.approvedAt),
                        ].join(' · ')
                      else if (invite.approved)
                        l.t('approved')
                      else
                        l.t('notYetApproved'),
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: invite.approved ? p.accent : p.warning,
                        ),
                  ),
                  if (explainedByLeave) ...[
                    const SizedBox(height: 10),
                    Text(l.t('leaveNoteShort'),
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: p.warning)),
                  ],
                ],
              ),
            ),
            if (widget.schedule != null) ...[
              const SizedBox(height: 14),
              // Not inside a card: a card's own padding is width the table
              // cannot use, and at the folded width that is the difference
              // between seven whole days and five. The table draws its own
              // frame, so it sits on the page.
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.t('wholeMonth'),
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(l.t('yourRowMarked'),
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: p.accent)),
                  const SizedBox(height: 6),
                  MonthTable(
                    schedule: widget.schedule!,
                    config: widget.config,
                    dates: [
                      for (final key in widget.schedule!.orderedDates)
                        parseDateKey(key),
                    ],
                    // Read-only: no cell tap, no approve, nothing to press.
                    // The doctor's whole month is on one table, and his row is
                    // the marked one.
                    highlightDoctorId: invite.doctorId,
                  ),
                  const SizedBox(height: 4),
                  // Seven whole days is the floor at the folded width; the
                  // rest of the month is a drag away, the same drag the Month
                  // tab's grid takes. The line says so, because a table cut
                  // off at the seventh day looks like a month of seven days.
                  Text(l.t('gridDragHint'),
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: p.muted)),
                ],
              ),
            ],
            const SizedBox(height: 14),
            SectionCard(
              title: l.t('yourDays'),
              child: Column(
                children: [
                  for (final key in dates)
                    _DayLine(
                      date: parseDateKey(key),
                      codes: invite.days[key] ?? const [],
                      onLeave: leave.contains(key),
                      inMonth: invite.days.isNotEmpty,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SectionCard(
              title: l.t('answerFromHead'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (answer == null)
                    Text(l.t('noAnswerYet'),
                        style: Theme.of(context).textTheme.bodySmall)
                  else ...[
                    Text(
                        answer!.accepted
                            ? l.t('answerAccepted')
                            : l.t('answerRefused'),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: answer!.accepted ? p.accent : p.warning)),
                    if (answer!.note.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(answer!.note,
                          style: Theme.of(context).textTheme.bodyMedium),
                    ],
                  ],
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _pasteAnswer,
                    icon: const Icon(Icons.qr_code_2, size: 18),
                    label: Text(l.t('pasteAnswer')),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SectionCard(
              title: l.t('askHead'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _AskButton(
                      icon: Icons.swap_horiz,
                      label: l.t('askSwap'),
                      kind: 'swap',
                      invite: invite),
                  const SizedBox(height: 8),
                  _AskButton(
                      icon: Icons.beach_access_outlined,
                      label: l.t('askLeave'),
                      kind: 'leave',
                      invite: invite),
                  const SizedBox(height: 8),
                  _AskButton(
                      icon: Icons.report_outlined,
                      label: l.t('objectShift'),
                      kind: 'objection',
                      invite: invite),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayLine extends StatelessWidget {
  final DateTime date;
  final List<String> codes;
  final bool onLeave;
  /// True when this doctor holds at least one shift this month. A doctor the
  /// month was never built for has no days off to show - his days are empty
  /// because nothing was built, and the page says that once, at the top.
  final bool inMonth;
  const _DayLine(
      {required this.date,
      required this.codes,
      required this.onLeave,
      this.inMonth = true});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final working = codes.isNotEmpty && !onLeave;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: Text('${l.weekdayShort(date.weekday)} ${l.number(date.day)}',
                style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(
            child: Text(
              // A rest day and a day nothing has been given to him yet are two
              // different facts, and he must be able to tell them apart.
              // Every day is a shift, a leave day, or a day off. "Nothing
              // assigned yet" is not a state a built month has: it read as the
              // head not having got round to him, when the truth was simply
              // that he is free that day.
              onLeave
                  ? l.t('leave')
                  : working
                      ? codes.join(' · ')
                      : inMonth
                          ? l.t('dayOff')
                          : l.t('nothingAssigned'),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: onLeave
                        ? p.warning
                        : working
                            ? p.accent
                            : p.muted,
                    fontWeight: working ? FontWeight.w700 : FontWeight.w400,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AskButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String kind;
  final DoctorInvite invite;
  const _AskButton(
      {required this.icon,
      required this.label,
      required this.kind,
      required this.invite});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () => _ask(context, kind),
      icon: Icon(icon, size: 18),
      label:
          Align(alignment: AlignmentDirectional.centerStart, child: Text(label)),
    );
  }

  Future<void> _ask(BuildContext context, String kind) async {
    final l = L10n.of(context);
    final note = TextEditingController();
    DateTime? from;
    DateTime? to;
    DateTime? wanted;
    final first = DateTime(invite.year, invite.month, 1);
    final last = DateTime(invite.year, invite.month + 1, 0);
    // The picker opens where the doctor is, not on the first of the month: he
    // is asking now, and paging from the 1st is work for him.
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final opening = today.isBefore(first)
        ? first
        : today.isAfter(last)
            ? last
            : today;

    final made = await showDialog<DoctorMessage>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(label),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    kind == 'leave'
                        ? l.t('leaveRange')
                        : kind == 'swap'
                            ? l.t('swapTwoDays')
                            : l.t('whichDay'),
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 8),
                IntrinsicHeight(
                  child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            firstDate: first,
                            lastDate: last,
                            initialDate: from ?? opening,
                          );
                          if (picked != null) setState(() => from = picked);
                        },
                        child: Text(
                          from == null
                              ? (kind == 'swap'
                                  ? l.t('dayHeGivesUp')
                                  : kind == 'leave'
                                      ? l.t('from')
                                      : l.t('pickDay'))
                              : l.dayDate(from!),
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
                              firstDate: first,
                              lastDate: last,
                              initialDate: to ?? from ?? opening,
                            );
                            if (picked != null) setState(() => to = picked);
                          },
                          child: Text(to == null ? l.t('to') : l.dayDate(to!),
                              textAlign: TextAlign.center, maxLines: 2),
                        ),
                      ),
                    ],
                    if (kind == 'swap') ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              firstDate: first,
                              lastDate: last,
                              initialDate: wanted ?? from ?? opening,
                            );
                            if (picked != null) {
                              setState(() => wanted = picked);
                            }
                          },
                          child: Text(
                              wanted == null
                                  ? l.t('dayHeWants')
                                  : l.dayDate(wanted!),
                              textAlign: TextAlign.center,
                              maxLines: 2),
                        ),
                      ),
                    ],
                  ],
                  ),
                ),
                const SizedBox(height: 12),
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
                if (from == null) return;
                Navigator.pop(
                  context,
                  DoctorMessage(
                    kind: kind,
                    doctorId: invite.doctorId,
                    doctorName: invite.doctorName,
                    year: invite.year,
                    month: invite.month,
                    revision: invite.revision,
                    date: dateKey(from!),
                    to: to == null ? null : dateKey(to!),
                    wanted: wanted == null ? null : dateKey(wanted!),
                    note: note.text.trim(),
                  ),
                );
              },
              child: Text(l.t('makeCode')),
            ),
          ],
        ),
      ),
    );
    if (made == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.t('yourCode')),
        content: SelectableText(made.encode(),
            style: Theme.of(context).textTheme.bodySmall),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: made.encode()));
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
}
