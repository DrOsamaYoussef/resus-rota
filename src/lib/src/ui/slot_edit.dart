import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../model/model.dart';
import '../model/month_edit.dart';
import '../store/store.dart';
import '../validation/validator.dart';
import '../theme/theme.dart';
import 'widgets.dart';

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

  final edit = await showModalBottomSheet<SlotEdit>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SlotEditSheet(
      date: date,
      slot: slots[index],
      config: config,
    ),
  );
  if (edit == null) return;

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
  final edit = await showModalBottomSheet<SlotEdit>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SlotEditSheet(
      date: date,
      slot: Slot(code: allowed.first, doctorId: doctorId),
      config: config,
    ),
  );
  if (edit == null || edit.code.isEmpty) return;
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
  const SlotEdit(this.code, this.doctorId);
}

class SlotEditSheet extends StatefulWidget {
  final DateTime date;
  final Slot slot;
  final DepartmentConfig config;
  const SlotEditSheet({
    required this.date,
    required this.slot,
    required this.config,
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
                    Expanded(child: Text(l.t('emptyCell'))),
                    if (doctorId.isEmpty)
                      Icon(Icons.check, size: 16, color: p.accent),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () =>
                    Navigator.pop(context, SlotEdit(code, doctorId)),
                child: Text(l.t('save')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
