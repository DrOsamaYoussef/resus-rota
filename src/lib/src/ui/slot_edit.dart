import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../model/model.dart';
import '../model/month_edit.dart';
import '../model/review.dart' show RosterRequest, RequestKind, SwapLeg;
import '../model/slot_approval.dart';
import '../store/store.dart';
import '../validation/validator.dart';
import '../theme/theme.dart';
import 'widgets.dart';
import 'clock.dart';

/// The request a doctor's edit turns into, in the store's own request model:
/// a swap with its two legs, or a change to his own shift tied to its day.
///
/// Nothing here saves anything. Rule 5 of his decision of 29 December 2026: the
/// approval is one answer, the engine's verdict is another, and neither stands
/// in for the other.
Future<void> raiseEditRequest(
  BuildContext context, {
  required AppStore store,
  required DepartmentConfig config,
  required MonthSchedule live,
  required DateTime date,
  required String fromCode,
  required EditSeat seat,
  required SlotEdit edit,
}) async {
  final l = L10n.of(context);
  final now = appNow();
  final monthKey = '${live.year}-${live.month.toString().padLeft(2, '0')}';
  final swap = edit.right == EditRight.askColleagueThenHead;
  final request = swap
      ? RosterRequest(
          id: 'swap-${now.microsecondsSinceEpoch}',
          kind: RequestKind.swap,
          byDoctorId: seat.actorId,
          againstDoctorId: edit.doctorId,
          month: monthKey,
          createdAt: now.toIso8601String(),
          targetDate: dateKey(date),
          legs: [
            SwapLeg(dates: [dateKey(date)], codes: [fromCode]),
            SwapLeg(dates: [dateKey(date)], codes: [edit.code]),
          ],
        )
      : RosterRequest(
          id: 'change-${now.microsecondsSinceEpoch}',
          kind: RequestKind.special,
          byDoctorId: seat.actorId,
          month: monthKey,
          createdAt: now.toIso8601String(),
          targetDate: dateKey(date),
          suggestion: edit.code,
        );
  await store.addRequest(request);
  if (!context.mounted) return;
  final other = edit.doctorId.isEmpty
      ? ''
      : displayName(config.doctorById(edit.doctorId)?.name ?? edit.doctorId);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(swap
        ? l.t('editSwapSent').replaceAll('{name}', other)
        : l.t('editRequestSent')),
  ));
}

/// Rule 57 with his answer of 21 December 2026.
///
/// The hand changes the cell and the check judges: the change is applied, the
/// hard rules re-run, and the result is shown either way. An approved month
/// takes the edit too and stays approved - the sheet with a break in it prints,
/// exports and is archived like any other - and there is no second gate between
/// the tap and the save. What is refused here is only silence about the cost.
Future<void> editSlotOn(
  BuildContext context, {
  required MonthSchedule schedule,
  required DepartmentConfig config,
  required DateTime date,
  required int index,
}) async {
  final store = AppScope.of(context);
  final l = L10n.of(context);
  final live = store.monthFor(schedule.year, schedule.month) ?? schedule;
  final slots = live.days[dateKey(date)] ?? const <Slot>[];
  if (index >= slots.length) return;

  final seat = seatFor(store);
  final approved = live.state == MonthState.approved;

  final edit = await showModalBottomSheet<SlotEdit>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SlotEditSheet(
      date: date,
      slot: slots[index],
      config: config,
      seat: seat,
      monthApproved: approved,
    ),
  );
  if (edit == null) return;

  // Who was entitled to this edit decides what happens to it. Only the head's
  // own edit is saved here; anyone else's is a request, and the sheet already
  // named who it goes to (his decision of 29 December 2026).
  if (edit.right == EditRight.none) return;
  if (edit.right != EditRight.direct) {
    await raiseEditRequest(context,
        store: store,
        config: config,
        live: live,
        date: date,
        fromCode: slots[index].code,
        seat: seat,
        edit: edit);
    return;
  }

  final breaches = await store.editSlot(
    schedule: live,
    date: dateKey(date),
    slotIndex: index,
    newDoctorId: edit.doctorId.isEmpty ? null : edit.doctorId,
    newCode: edit.code,
    by: config.doctors.isNotEmpty ? config.doctors.first.name : 'Department head',
  );
  if (!context.mounted) return;
  // The sheet closed itself when it handed the edit back. Popping here as well
  // took the screen down with it, so this is the whole of that defect.
  //
  // A refusal is not a saved edit. Measured on the build of 27 December at
  // 13:25: saving a cell in an approved month answered "Saved. Approval will
  // record this: that month is approved and locked" and nothing had been saved -
  // the refusal was dressed as a save because both came back as one string.
  final refused = breaches.any((b) => b.rule <= 0);
  final said = breaches.isEmpty
      ? l.t('saved')
      : refused
          ? breaches.map((b) => b.detail).join(' · ')
          : '${l.t('editSavedRecorded')}'
              '${breaches.map((b) => formatBreach(l, b)).join(' · ')}';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(said),
    backgroundColor: breaches.isEmpty ? null : paletteOf(context).warning,
  ));
}

/// A tap on a cell that holds nothing: the same sheet, and the shift is written.
///
/// The table used to draw an empty cell with no gesture behind it, on the reading
/// that "adding one is another operation" - and there was no other operation, so
/// a day the generator left empty could only be reached by importing a sheet.
/// Measured on the published build of 28 December 2026 (`498f385`) at 17:09: an
/// empty cell opened nothing, a filled one opened the sheet.
Future<void> addSlotOn(
  BuildContext context, {
  required MonthSchedule schedule,
  required DepartmentConfig config,
  required DateTime date,
  required String doctorId,
}) async {
  final store = AppScope.of(context);
  final l = L10n.of(context);
  final live = store.monthFor(schedule.year, schedule.month) ?? schedule;
  final doctor = config.doctorById(doctorId);
  final allowed = doctor == null || doctor.allowedCodes.isEmpty
      ? [for (final c in config.shiftCodes) c.code]
      : doctor.allowedCodes.toList();
  if (allowed.isEmpty) return;
  final seat = seatFor(store);
  final approved = live.state == MonthState.approved;
  final edit = await showModalBottomSheet<SlotEdit>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SlotEditSheet(
      date: date,
      slot: Slot(code: allowed.first, doctorId: doctorId),
      config: config,
      seat: seat,
      monthApproved: approved,
    ),
  );
  if (edit == null || edit.code.isEmpty) return;
  // The empty cell answers to the same rule: the head writes it, and a doctor
  // asks him for it on his own row. Nobody writes on someone else's row.
  if (edit.right == EditRight.none) return;
  if (edit.right != EditRight.direct) {
    await raiseEditRequest(context,
        store: store,
        config: config,
        live: live,
        date: date,
        fromCode: '',
        seat: seat,
        edit: edit);
    return;
  }
  final breaches = await store.addSlot(
    schedule: live,
    date: dateKey(date),
    doctorId: doctorId,
    code: edit.code,
    by: config.doctors.isNotEmpty
        ? config.doctors.first.name
        : 'Department head',
  );
  if (!context.mounted) return;
  final refused = breaches.any((b) => b.rule <= 0);
  final said = breaches.isEmpty
      ? l.t('saved')
      : refused
          ? breaches.map((b) => b.detail).join(' \u00b7 ')
          : '${l.t('editSavedRecorded')}'
              '${breaches.map((b) => formatBreach(l, b)).join(' \u00b7 ')}';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(said),
    backgroundColor: breaches.isEmpty ? null : paletteOf(context).warning,
  ));
}

/// A tap on a cell that holds a shift, from any screen that draws the table.
///
/// The grid knows the doctor and the day; the store edits a slot by its place in
/// that day, so the two are joined here rather than in each screen that draws a
/// table. The Month tab and the Rota tab both call this, so the two cannot
/// disagree about what a tap does.
Future<void> editCellOn(
  BuildContext context, {
  required MonthSchedule schedule,
  required DepartmentConfig config,
  required String key,
  required String doctorId,
}) async {
  final slots = schedule.days[key] ?? const <Slot>[];
  final index = slots.indexWhere((slot) => slot.doctorId == doctorId);
  if (index < 0) {
    await addSlotOn(context,
        schedule: schedule,
        config: config,
        date: parseDateKey(key),
        doctorId: doctorId);
    return;
  }
  await editSlotOn(context,
      schedule: schedule, config: config, date: parseDateKey(key), index: index);
}

/// One rule the tap stepped over, written the way the department reads it: its
/// number, its own name out of the validator's title table, and the sentence
/// about this cell. The name is looked up where it is shown, so a rule with no
/// title fails a test instead of reaching a screen as "rule 74".
String formatBreach(L10n l, SlotEditBreach breach) {
  if (breach.rule <= 0) return breach.detail;
  return l
      .t('ruleWarning')
      .replaceAll('{n}', l.digits('${breach.rule}'))
      .replaceAll('{name}', Validator.titleFor(breach.rule))
      .replaceAll('{detail}', breach.detail);
}

/// Rule 75, asked of the app rather than of a store: the grid and the list both
/// call this, so the two cannot answer differently about who may edit.
bool canEditMonth(AppStore store, MonthSchedule month) => canEditMonthAs(
      state: month.state,
      owner: store.activeDepartment?.owner,
      signedInUserId: store.identity?.userId,
    );

/// Who is holding the phone, for the approval rule of 29 December 2026.
///
/// The head is the department's own account, the same test rule 75 uses; a
/// department no account has claimed yet is the local case the app ships with
/// and its holder is the head, so the phone stays usable. Everyone else is a
/// doctor, and the sheet reads his row from the account rather than from a name.
EditSeat seatFor(AppStore store) {
  final identity = store.identity;
  final owner = store.activeDepartment?.owner ?? '';
  if (identity == null || owner.isEmpty) return const EditSeat.head();
  if (identity.userId == owner) return const EditSeat.head();
  return EditSeat.doctor(identity.doctorId ?? '');
}

/// True when an approved month is editable only because no account owns the
/// department. The month screen prints the notice, so nothing is allowed in
/// silence.
bool needsOwnerNotice(AppStore store, MonthSchedule month) =>
    needsOwnerNoticeAs(
        state: month.state, owner: store.activeDepartment?.owner);

/// What the manager chose in the edit sheet: a shift type and the doctor on
/// it. The type is the department's, so the picker carries every code the
/// department has, not only the codes the day was built with.
class SlotEdit {
  final String code;
  final String doctorId;

  /// What the person who made this choice was entitled to do with it. The
  /// caller saves only a [EditRight.direct]; anything else is a request, and
  /// the sheet has already said who it goes to.
  final EditRight right;
  const SlotEdit(this.code, this.doctorId,
      [this.right = EditRight.direct]);
}

/// The two cells a drag named, as `date#doctorId`, resolved against the month
/// and handed to the swap sheet. A drag that lands on an empty cell, or on a
/// cell the month no longer holds, does nothing: there is no second shift to
/// exchange.
Future<void> swapCellsOn(
  BuildContext context, {
  required AppStore store,
  required MonthSchedule schedule,
  required DepartmentConfig config,
  required String from,
  required String to,
}) async {
  String? codeOf(String cell) {
    final parts = cell.split('#');
    if (parts.length != 2) return null;
    final slots = schedule.days[parts[0]] ?? const <Slot>[];
    final i = slots.indexWhere((slot) => slot.doctorId == parts[1]);
    return i < 0 ? null : slots[i].code;
  }

  final a = from.split('#');
  final b = to.split('#');
  if (a.length != 2 || b.length != 2) return;
  final codeA = codeOf(from);
  final codeB = codeOf(to);
  if (codeA == null || codeB == null) return;
  await swapSheetOn(context,
      store: store,
      config: config,
      dateA: parseDateKey(a[0]),
      doctorA: a[1],
      codeA: codeA,
      dateB: parseDateKey(b[0]),
      doctorB: b[1],
      codeB: codeB);
}

/// A swap between two cells: rule 3 of his decision of 29 December 2026.
///
/// The colleague on the other side agrees first, and the head takes it after
/// him. The head who drags it asks the colleague too - the shift being moved is
/// the colleague's, so his agreement is not something the head can give for him.
Future<void> swapSheetOn(
  BuildContext context, {
  required AppStore store,
  required DepartmentConfig config,
  required DateTime dateA,
  required String doctorA,
  required String codeA,
  required DateTime dateB,
  required String doctorB,
  required String codeB,
}) async {
  final l = L10n.of(context);
  final p = paletteOf(context);
  final seat = seatFor(store);
  final approved =
      store.monthFor(dateA.year, dateA.month)?.state == MonthState.approved;

  // Who may start it: the head, or the doctor whose shift it is.
  if (!seat.isHead && seat.actorId != doctorA) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('editNotYours'))));
    return;
  }

  final nameA = displayName(config.doctorById(doctorA)?.name ?? doctorA);
  final nameB = displayName(config.doctorById(doctorB)?.name ?? doctorB);
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${l.number(dateA.day)} ${l.month(dateA.month)} · '
              '${l.weekday(dateA.weekday)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            _SwapLine(name: nameA, code: codeA, note: l.t('editGivesHis')),
            _SwapLine(name: nameB, code: codeB, note: l.t('editTakesHis')),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.swap_horiz, size: 15, color: p.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          l
                              .t('editSwapColleague')
                              .replaceAll('{name}', nameB),
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      Text(l.t('editSwapBody'),
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: p.muted)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(
                    l.t('editAskColleague').replaceAll('{name}', nameB)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (confirmed != true) return;

  final now = appNow();
  final monthKey = '${dateA.year}-${dateA.month.toString().padLeft(2, '0')}';
  await store.addRequest(RosterRequest(
    id: 'swap-${now.microsecondsSinceEpoch}',
    kind: RequestKind.swap,
    byDoctorId: seat.isHead ? doctorA : seat.actorId,
    againstDoctorId: doctorB,
    month: monthKey,
    createdAt: now.toIso8601String(),
    targetDate: dateKey(dateA),
    legs: [
      SwapLeg(dates: [dateKey(dateA)], codes: [codeA]),
      SwapLeg(dates: [dateKey(dateB)], codes: [codeB]),
    ],
  ));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(l.t('editSwapSent').replaceAll('{name}', nameB))));
}

/// One side of a swap: who holds it, and which shift.
class _SwapLine extends StatelessWidget {
  final String name;
  final String code;
  final String note;
  const _SwapLine({required this.name, required this.code, required this.note});

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
              child: Text(name,
                  style: const TextStyle(fontWeight: FontWeight.w700))),
          // The line is a sentence from the app's own words, not two strings
          // joined by a dot: `note` is a phrase (its English and its Arabic both
          // live in the maps) and the code can be a code, so both go through
          // l10n and the line keeps one shape in either language.
          Text(
              L10n.of(context)
                  .t('editCodeAndNote')
                  .replaceAll('{code}', code)
                  .replaceAll('{note}', note),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: p.muted)),
        ],
      ),
    );
  }
}

class SlotEditSheet extends StatefulWidget {
  final DateTime date;
  final Slot slot;
  final DepartmentConfig config;

  /// Who opened the sheet, and whether the month is approved. Both feed the
  /// right; neither changes what the sheet shows about the shift itself.
  final EditSeat seat;
  final bool monthApproved;
  const SlotEditSheet({
    required this.date,
    required this.slot,
    required this.config,
    this.seat = const EditSeat.head(),
    this.monthApproved = false,
  });

  @override
  State<SlotEditSheet> createState() => SlotEditSheetState();
}

class SlotEditSheetState extends State<SlotEditSheet> {
  late String code = widget.slot.code;
  late String doctorId = widget.slot.doctorId ?? '';

  Doctor? get _doctor =>
      doctorId.isEmpty ? null : widget.config.doctorById(doctorId);

  /// Why this choice will cost the manager on the check, in the app's own
  /// words. The edit is never refused for it: rule 57 lets the hand change the
  /// cell and the check says what it did, the same way a ceiling breach is
  /// named. What is refused here is only silence about it.
  String? _cost(L10n l, Doctor doctor, String code) {
    final key = dateKey(widget.date);
    if (!doctor.allows(code)) return l.t('editNotAllowed');
    if (doctor.unavailableDates.contains(key)) return l.t('editOnLeave');
    if (!doctor.worksOn(widget.date.weekday, widget.config.weekendDays)) {
      return doctor.blockedByWeekend(
              widget.date.weekday, widget.config.weekendDays)
          ? l.t('editWeekend')
          : l.t('editWeekday');
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final doctor = _doctor;
    final cost = doctor == null ? null : _cost(l, doctor, code);
    final codes = widget.config.shiftCodes;
    final maxHeight = MediaQuery.of(context).size.height * 0.86;

    // Who may do what, before any rule is read (his decision of 29 December).
    final right = editRightFor(
      seat: widget.seat,
      monthApproved: widget.monthApproved,
      slotDoctorId: widget.slot.doctorId,
      newDoctorId: doctorId.isEmpty ? null : doctorId,
    );
    final action = actionFor(right);
    final other = doctorId.isEmpty
        ? ''
        : displayName(widget.config.doctorById(doctorId)?.name ?? doctorId);
    final (String?, String?) strip = switch (right) {
      EditRight.direct => widget.monthApproved
          ? (l.t('editApprovedHeadsOnly'), l.t('editWillBeMarked'))
          : (null, null),
      EditRight.askHead => (
          widget.monthApproved
              ? l.t('editApprovedHeadApproves')
              : l.t('editYourShiftHead'),
          l.t('editSendOnly')
        ),
      EditRight.askColleagueThenHead => (
          l.t('editSwapColleague').replaceAll('{name}', other),
          l.t('editSwapBody')
        ),
      EditRight.none => (l.t('editNotYours'), null),
    };
    final stripTitle = strip.$1;
    final stripBody = strip.$2;
    final stripIcon = right == EditRight.askColleagueThenHead
        ? Icons.swap_horiz
        : Icons.lock_outline;
    final actionLabel = switch (action) {
      EditAction.save => l.t('save'),
      EditAction.sendToHead => l.t('editSendToHead'),
      EditAction.askColleague =>
        l.t('editAskColleague').replaceAll('{name}', other),
      EditAction.none => l.t('save'),
    };

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${l.number(widget.date.day)} ${l.month(widget.date.month)} · '
              '${l.weekday(widget.date.weekday)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            Text(l.t('editShiftType'),
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(l.t('editEveryCode'),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: p.muted)),
            const SizedBox(height: 8),
            // Every code the department has. A code that costs him is marked,
            // so the whole list is open and the price of a choice is visible
            // before it is taken.
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final shift in codes)
                  ChoiceChip(
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(shift.code),
                        if (doctor != null &&
                            _cost(l, doctor, shift.code) != null) ...[
                          const SizedBox(width: 4),
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: p.warning,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    selected: code == shift.code,
                    onSelected: (_) => setState(() => code = shift.code),
                  ),
              ],
            ),
            if (cost != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 14, color: p.warning),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(cost,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: p.warning)),
                    ),
                  ],
                ),
              )
            else if (doctor != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(l.t('editFits'),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: p.muted)),
              ),
            const SizedBox(height: 18),
            Text(l.t('editDoctor'),
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            // The head picks the doctor. A doctor's sheet names his own row and
            // nothing else: handing a shift to another doctor is a swap, and a
            // swap starts from the cell he drags, not from here (rule 3).
            if (widget.seat.isHead) ...[
              for (final d in widget.config.doctors)
                InkWell(
                  onTap: () => setState(() => doctorId = d.id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Expanded(child: Text(displayName(d.name))),
                        if (d.id == doctorId)
                          Icon(Icons.check, size: 16, color: p.accent),
                      ],
                    ),
                  ),
                ),
              InkWell(
                onTap: () => setState(() => doctorId = ''),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text.rich(TextSpan(children: [
                          TextSpan(text: l.t('emptyCell')),
                          TextSpan(
                              text: ' · ${l.t('editOpenValue')}',
                              style: TextStyle(color: p.muted)),
                        ])),
                      ),
                      if (doctorId.isEmpty)
                        Icon(Icons.check, size: 16, color: p.accent),
                    ],
                  ),
                ),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(children: [
                  Expanded(
                      child: Text(displayName(
                          widget.config.doctorById(doctorId)?.name ??
                              (doctorId.isEmpty
                                  ? l.t('emptyCell')
                                  : doctorId)))),
                  Icon(Icons.check, size: 16, color: p.accent),
                ]),
              ),
            if (stripTitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(stripIcon, size: 15, color: p.warning),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(stripTitle,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(fontWeight: FontWeight.w700)),
                          if (stripBody != null)
                            Text(stripBody,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: p.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            if (action != EditAction.none)
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(
                      context, SlotEdit(code, doctorId, right)),
                  child: Text(actionLabel),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
