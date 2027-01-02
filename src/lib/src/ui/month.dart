import 'package:flutter/material.dart';

import '../export/exporter.dart';
import '../export/native_print.dart';
import '../export/sheet_launcher.dart';
import '../engine/fairness_stages.dart';
import '../engine/repair.dart';
import '../l10n/l10n.dart';
import '../model/model.dart';
import '../model/review.dart';
import '../store/roster_store.dart';
import 'slot_edit.dart';
import '../store/store.dart';
import '../validation/validator.dart';
import 'month_table.dart';
import 'export_actions.dart';
import 'widgets.dart';

/// Every word the exported sheet prints, taken from the app's own language.
///
/// The number the head sets for a doctor in this month, or clears.
///
/// Rule 18: a month's numbers belong to that month, and the build is handed
/// `terms.numbers` before it places anything - so the number set here is what
/// the next build works to, and an empty field puts the row back to the
/// department's own number.
Future<void> _setMonthNumber(BuildContext context, AppStore store,
    MonthSchedule schedule, DepartmentConfig? config, String doctorId) async {
  final l = L10n.of(context);
  // A month opened before the department is set has no row to number: the same
  // null the table already carries, and nothing to open. The screen hands its
  // own `config` straight through, and that one is nullable - the guard lives
  // here so the two call sites stay as they are.
  final cfg = config;
  if (cfg == null) return;
  final doctor = cfg.doctorById(doctorId);
  if (doctor == null) return;
  // One number, one place: the month's own when it has one, and the
  // department's default when it does not. The panel above used the same line
  // and this dialog did not, so the same doctor read 18 in the panel and an
  // empty field here, on the same screen. Measured on the published build of
  // 28 December 2026 (`498f385`) at 17:09: the row header opened a blank
  // Shifts field for a month whose panel showed the number.
  final current = schedule.terms.numberFor(doctorId) ?? doctor.targetShifts;
  final field = TextEditingController(text: current.toString());
  final asked = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
        scrollable: true,
      title: Text(displayName(doctor.name)),
      content: TextField(
        controller: field,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: l.t('exportShifts')),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l.t('cancel'))),
        FilledButton(
            onPressed: () => Navigator.pop(context, field.text.trim()),
            child: Text(l.t('save'))),
      ],
    ),
  );
  if (asked == null) return;
  final number = int.tryParse(asked);
  // An empty field is "as the department has it"; a zero is a number. The two
  // used to be one value, so a doctor away for the whole month could not be
  // written as zero and fell back to the department's number instead - the
  // month then asked him for shifts he cannot work.
  await store.setMonthNumber(
      schedule: schedule,
      doctorId: doctorId,
      number: asked.isEmpty ? null : (number ?? 0) < 0 ? null : (number ?? 0));
}

/// A tap on a cell in the grid.
///
/// The grid knows the doctor and the day; the store edits a slot by its place in
/// that day, so the two are joined here. A cell with a shift opens the editor on
/// that slot. A cell with nothing in it opens the same editor and writes a new
/// shift: measured on the published build of 28 December 2026 (`498f385`) at
/// 17:09, the empty cell opened nothing, and importing a sheet was the only way
/// into a day the generator left empty.
Future<void> _editCell(BuildContext context, MonthSchedule schedule,
    DepartmentConfig? config, String key, String doctorId) async {
  // Same guard as the number: no department, no editor to open against.
  if (config == null) return;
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
      schedule: schedule,
      config: config,
      date: parseDateKey(key),
      index: index);
}

/// His rule, 23 December 2026: "الطباعه حسب اللغة المختارة من التطبيق" - the print
/// follows the language chosen in the app. Until then the sheet took eight
/// labels from the string table and printed the rest as English constants, so
/// an Arabic department signed an English-headed page. Everything the paper says
/// comes from here now, and the direction follows the language with it.
ExportLabels exportLabelsFor(L10n l, DepartmentConfig config) => ExportLabels(
  onDuty: l.t('onDuty'),
  coverLine: l.t('exportCoverLine'),
  noHours: l.t('rotaNoHours'),
      date: l.t('exportDate'),
      day: l.t('exportDay'),
      post: l.t('exportPost'),
      doctor: l.t('exportDoctor'),
      shifts: l.t('exportShifts'),
      number: l.t('exportNumber'),
      difference: l.t('exportDifference'),
      totals: l.t('exportTotals'),
      open: l.t('emptyCell'),
      no: l.t('exportNo'),
      rota: l.t('exportRotaTitle'),
      legend: l.t('exportLegend'),
      contact: l.t('exportContact'),
      onLeave: l.t('exportOnLeave'),
      from: l.t('exportFrom'),
      to: l.t('exportTo'),
      type: l.t('exportType'),
      page: l.t('exportPage'),
      of: l.t('exportOf'),
      months: [for (var m = 1; m <= 12; m++) l.month(m)],
      weekdays: [for (var w = 1; w <= 7; w++) l.weekdayShort(w)],
      rtl: l.locale.languageCode == 'ar',
      // Rule 60: the page signs in the department's own words, with the app's
      // wording only as the fallback when the department has cleared a line.
      chiefSign: config.chiefSignature.trim().isEmpty
          ? l.t('chiefSign')
          : config.chiefSignature,
      directorSign: config.directorSignature.trim().isEmpty
          ? l.t('directorSign')
          : config.directorSignature,
      // Rule 60: the names above the two lines. The head's name is already the
      // department's own; the director's has its own field.
      chiefSignName: config.headName,
      directorSignName: config.directorName,
    );

class MonthPage extends StatefulWidget {
  final MonthSchedule schedule;
  final bool isPreview;

  /// A doctor to bring into view when the month opens: the Today card taps a
  /// name and the reader lands on that row, not on the top of the grid.
  final String? focusDoctorId;

  /// The day the month opens on. The seven-day strip on Today names a day, so
  /// the month lands on that column with it marked; null opens on nothing in
  /// particular and the table starts at the first of the month.
  final DateTime? focusDay;

  /// Drawn inside the shell's Month tab instead of on a page of its own. The
  /// month is one screen (his decision, 25 December: a thing that has two
  /// places ends up different in each), so the tab hosts this body rather than
  /// keeping a summary card of its own beside it.
  final bool embedded;

  /// The two doors that are not approval: building the month again, and taking
  /// an old roster in. The shell owns both (the store and the engine are its),
  /// so the screen only offers them; when it is drawn inside the tab they sit
  /// behind the chevron beside Approve, and when it is a page of its own they
  /// are absent rather than dead.
  final Future<void> Function()? onGenerate;
  final VoidCallback? onImport;

  /// His decision of 28 December 2026: a month can be deleted. The screen only
  /// offers the door; the shell asks the question and does the deleting.
  final VoidCallback? onDelete;
  final bool generating;
  const MonthPage({super.key, required this.schedule, this.isPreview = false,
      this.focusDoctorId, this.focusDay, this.embedded = false,
      this.onGenerate, this.onImport, this.onDelete, this.generating = false});

  @override
  State<MonthPage> createState() => _MonthPageState();
}

class _MonthPageState extends State<MonthPage> {
  bool asList = false;

  MonthSchedule get schedule => widget.schedule;

  /// Rule 50: say how many pages before anything prints.
  Future<void> _print(BuildContext context, AppStore store, L10n l,
          MonthSchedule month) =>
      printMonth(context, store, l, month);

  Future<void> _export(BuildContext context, AppStore store, bool csv,
          {bool summary = false}) =>
      exportMonth(context, store, schedule, csv, summary: summary);

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final l = L10n.of(context);
    final config = store.config;
    final dates = schedule.orderedDates;
    final month = store.monthFor(schedule.year, schedule.month) ?? schedule;

    return Scaffold(
      // Embedded in the Month tab the shell already carries the bar, so the
      // page contributes the month and nothing else.
      appBar: widget.embedded ? null : titledBar(context,
          title: '${l.month(schedule.month)} ${l.number(schedule.year)}',
          actions: [
          IconButton(
            tooltip: asList ? l.t('grid') : l.t('list'),
            icon: Icon(asList ? Icons.grid_view_outlined : Icons.view_list_outlined),
            onPressed: () => setState(() => asList = !asList),
          ),
          // Rule 67: a doctor who leaves the month partway through. Recorded on
          // the month's own terms, not on the doctor, so an old month keeps the
          // absence it was built with (rule 8).
          IconButton(
            tooltip: l.t('recordAbsence'),
            icon: const Icon(Icons.person_off_outlined),
            onPressed: () => _recordAbsence(context, store, l),
          ),
          // One menu instead of three icons. At phone width four actions ate
          // the title and a head could not read which month he was looking at;
          // a menu costs one tap and gives the title its room back.
          PopupMenuButton<String>(
            icon: const Icon(Icons.ios_share_outlined),
            tooltip: l.t('export'),
            onSelected: (choice) {
              if (!month.canExport) {
                _explainLock(context, l);
                return;
              }
              switch (choice) {
                case 'csv':
                  _export(context, store, true);
                case 'totals':
                  _export(context, store, true, summary: true);
                case 'print':
                  _print(context, store, l, month);
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(value: 'csv', child: Text(l.t('exportCsv'))),
              PopupMenuItem(value: 'totals', child: Text(l.t('totalsCsv'))),
              PopupMenuItem(value: 'print', child: Text(l.t('exportHtml'))),
            ],
          ),
        ]),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        itemCount: asList ? dates.length + 2 : 2,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          // The month is the first thing on the tab and Approve is the last:
          // he reads the grid and the numbers, then signs. Embedded, the two
          // rows are the grid then the approve row, and the header row is the
          // one the approve row replaced - so the index that holds the grid is
          // 0 embedded and 1 otherwise, and nothing else moves.
          if (!asList && index == (widget.embedded ? 0 : 1)) {
            final short = _shortSentence(context, schedule);
            // The month's own table, and under it the month's own numbers.
            // Rota's Grid draws this same widget, so the two cannot disagree
            // about a row height, a column or the CORE row.
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // An approved month that no account owns is editable by whoever
                // holds the app. The allowance is said out loud, not silent.
                if (needsOwnerNotice(store, month))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline,
                            size: 14, color: paletteOf(context).warning),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(l.t('editNoOwner'),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                      color: paletteOf(context).warning)),
                        ),
                      ],
                    ),
                  ),
                MonthTable(
                  schedule: schedule,
                  config: config,
                  dates: [for (final key in dates) parseDateKey(key)],
                  focusDay: widget.focusDay,
                  // The month is edited by hand from the grid itself: a tap on
                  // a cell that holds a shift opens the app's own editor.
                  // Rule 75: on an approved month the department's own account
                  // edits, and the grid asks the same question the list asks.
                  onEditCell: config == null || !canEditMonth(store, month)
                      ? null
                      : (doctorId, key) =>
                          _editCell(context, schedule, config, key, doctorId),
                  // Rule 3 of 29 December 2026: a shift dragged onto another
                  // cell starts a swap, which the colleague answers first.
                  onSwapCells: config == null || !canEditMonth(store, month)
                      ? null
                      : (from, to) => swapCellsOn(context,
                          store: store,
                          schedule: schedule,
                          config: config,
                          from: from,
                          to: to),
                  // A part-time contract is the days he works in this month,
                  // set here and pro-rated by the build.
                  onEditNumber: (doctorId) => _setMonthNumber(
                      context, store, schedule, config, doctorId),
                ),
                // v1.12 (main, 22 Dec 21:38): the card sits ON the grid, not ten
                // pixels under it. The two read as one object - the month and the
                // numbers that describe it - and a gap between them made the card
                // look like a separate box about something else.
                MonthSummaryCard(schedule: schedule, config: config),
                // Rule 51: a month the search could not solve says so with the
                // least number of shifts AND with what blocked the solution.
                if (short != null) short,
                // Under the grid, not above it: he reads the month, then signs.
                // Embedded, the month's one action is the Approve row at the
                // top of the screen; a second set of buttons under the grid is
                // the duplication he named.
                if (!widget.embedded)
                  _MonthActions(
                    // The store's copy, not the snapshot this page was opened
                    // with: an action that changed the month (approving, forcing,
                    // reverting) has already written to the store, and a panel
                    // that keeps drawing the state it held before the write tells
                    // the head his press did nothing. `month` is read from the
                    // store on every build, so the screen cannot be stale even if
                    // a future path forgets to tell it.
                    schedule: month,
                    config: config,
                    isPreview: widget.isPreview,
                    onSave: () => store.saveMonthForActive(schedule),
                    onApprove: () => _approve(context, store, l, month),
                    onForce: () => _force(context, store, l, month),
                    onSendForReview: () => _sendForReview(context, store, l, month),
                    onRevert: () => store.revertActive(month),
                  ),
              ],
            );
          }
          if (index == 1 && widget.embedded) {
            // Approve is the screen's one action and it sits where he reads for
            // it: under the grid and the month's numbers, full width, with the
            // month's other doors behind the chevron beside it. It was at the
            // top of the tab, which is where a header row sits, and a head who
            // has just read the month should not have to scroll back up to
            // sign it.
            final approved = month.state == MonthState.approved;
            return Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                Row(children: [
                Expanded(
                  child: FilledButton(
                    key: const Key('approve-month'),
                    onPressed: approved
                        ? null
                        : () => _approve(context, store, l, month),
                    style: FilledButton.styleFrom(
                      backgroundColor: paletteOf(context).primary,
                      minimumSize: const Size.fromHeight(56),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    child: Text(l.t('approve'),
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(width: 8),
                // Line 29, his words of 21 December 2026: «فين زرار الاستيراد».
                // The import was in the chevron's menu, which is where a button
                // goes when nobody wants to see it. It is a door of its own now.
                if (widget.onImport != null) ...[
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                        border: Border.all(color: paletteOf(context).border),
                        borderRadius: BorderRadius.circular(8)),
                    child: IconButton(
                      key: const Key('month-import'),
                      tooltip: l.t('importRoster'),
                      icon: const Icon(Icons.file_upload_outlined),
                      onPressed: () => widget.onImport?.call(),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                      border: Border.all(color: paletteOf(context).border),
                      borderRadius: BorderRadius.circular(8)),
                  child: PopupMenuButton<String>(
                    key: const Key('month-menu'),
                    icon: const Icon(Icons.keyboard_arrow_down),
                    onSelected: (choice) {
                      if (choice == 'regenerate') widget.onGenerate?.call();
                      if (choice == 'import') widget.onImport?.call();
                      if (choice == 'delete') widget.onDelete?.call();
                      // Printing lives where the month is, not on a bar the
                      // reader has to guess at: the sheet, the pages and the
                      // export all come from here (rule 50).
                      if (choice == 'print') _print(context, store, l, month);
                    },
                    itemBuilder: (context) => [
                      if (widget.onGenerate != null)
                        PopupMenuItem(
                            value: 'regenerate',
                            child: Text(widget.generating
                                ? l.t('generating')
                                : l.t('regenerate'))),
                      if (widget.onImport != null)
                        PopupMenuItem(
                            value: 'import',
                            child: Text(l.t('importRoster'))),
                      if (widget.onDelete != null)
                        PopupMenuItem(
                            value: 'delete',
                            child: Text(l.t('deleteMonth'))),
                      PopupMenuItem(
                          value: 'print', child: Text(l.t('exportHtml'))),
                    ],
                  ),
                ),
              ]),
              // Approve is dim on a closed month, and a dim button with no
              // sentence beside it reads as a broken button: he pressed and
              // nothing happened. This says which month is closed, when, and by
              // whom - the three facts that make the dimming an answer rather
              // than a silence.
              if (approved)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    l
                        .t('approveWhyClosed')
                        .replaceAll('{by}', month.approvedBy ?? '')
                        .replaceAll('{at}',
                            '${(month.approvedAt ?? '').split('T').first}'),
                    key: const Key('approve-reason'),
                    style: TextStyle(
                        fontSize: 12, color: paletteOf(context).muted),
                  ),
                ),
              // A build takes seconds and the menu closes the moment it starts;
              // without this line the press looks like nothing happened.
              if (widget.generating)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(children: [
                    const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 10),
                    Text(l.t('generating'),
                        style: Theme.of(context).textTheme.bodyMedium),
                  ]),
                ),
                ],
              ),
            );
          }
          if (!widget.embedded && index == 0) {
            return _MonthHeader(
              schedule: month,
              config: config,
              onRepair: () => _repair(context, store, config!),
              onApproveAnyway: () => _approve(context, store, l, month),
            );
          }
          if (asList && index == dates.length + 1) {
            if (!widget.embedded)
              return _MonthActions(
                schedule: month,
                config: config,
                isPreview: widget.isPreview,
                onSave: () => store.saveMonthForActive(schedule),
                onApprove: () => _approve(context, store, l, month),
                onForce: () => _force(context, store, l, month),
                onSendForReview: () => _sendForReview(context, store, l, month),
                onRevert: () => store.revertActive(month),
              );
          }
          final key = dates[index - 1];
          final date = parseDateKey(key);
          final slots = schedule.days[key]!;
          final weekend = config?.weekendDays.contains(date.weekday) ?? false;
          return _DayRow(
            date: date,
            weekend: weekend,
            slots: slots,
            config: config,
            // A month is edited by the hand and the check judges it (rule 57).
            // On an approved month the department's own account alone edits
            // (rule 75), and that is the grid's question too: the cell is not
            // offered rather than offered and refused after the tap.
            onTapSlot: config == null || !canEditMonth(store, month)
                ? null
                : (i) => editSlotOn(context,
                        schedule: month,
                        config: config,
                        date: date,
                        index: i),
          );
        },
      ),
    );
  }

  /// Rule 67: record an absence on this month. The month is not rebuilt here -
  /// the head builds it, and the engine reads the absence off the month's own
  /// terms (plan item 21), so the record and the build cannot disagree.
  Future<void> _recordAbsence(
      BuildContext context, AppStore store, L10n l) async {
    final config = store.config;
    if (config == null || config.doctors.isEmpty) return;
    var doctorId = schedule.terms.absences.isNotEmpty
        ? schedule.terms.absences.first.doctorId
        : config.doctors.first.id;
    if (config.doctorById(doctorId) == null) doctorId = config.doctors.first.id;
    final from = TextEditingController();
    final to = TextEditingController();
    final reason = TextEditingController();
    String? problem;

    final absence = await showDialog<MonthAbsence>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
        scrollable: true,
          title: Text(l.t('recordAbsence')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButton<String>(
                  isExpanded: true,
                  value: doctorId,
                  items: [
                    for (final doctor in config.doctors)
                      DropdownMenuItem(
                          value: doctor.id, child: Text(doctor.name)),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => doctorId = value ?? doctorId),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: from,
                  keyboardType: TextInputType.datetime,
                  decoration: InputDecoration(
                      labelText: l.t('absenceFrom'),
                      helperText: l.t('startDateHint')),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: to,
                  keyboardType: TextInputType.datetime,
                  decoration: InputDecoration(labelText: l.t('absenceTo')),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: reason,
                  decoration: InputDecoration(labelText: l.t('absenceReason')),
                ),
                if (problem != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(problem!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: paletteOf(context).warning)),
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
                final start = _dateKey(from.text);
                if (start == null) {
                  setDialogState(() => problem = l.t('absenceBad'));
                  return;
                }
                final end = to.text.trim().isEmpty ? null : _dateKey(to.text);
                if (to.text.trim().isNotEmpty && end == null) {
                  setDialogState(() => problem = l.t('absenceBad'));
                  return;
                }
                Navigator.pop(
                  context,
                  MonthAbsence(
                    doctorId: doctorId,
                    from: start,
                    to: end,
                    reason: reason.text.trim(),
                  ),
                );
              },
              child: Text(l.t('save')),
            ),
          ],
        ),
      ),
    );
    if (absence == null) return;
    final next = schedule.copyWith(terms: schedule.terms.withAbsence(absence));
    await store.saveMonthForActive(next);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('absenceSaved'))));
  }

  /// Rule 58: move shifts between doctors instead of building the month again.
  /// What it will do is shown before it is applied, and what it cannot do is
  /// named with its reason, so the head decides with the facts in front of him.
  Future<void> _repair(
      BuildContext context, AppStore store, DepartmentConfig config) async {
    final l = L10n.of(context);
    final outcome =
        repairToNumbers(config, schedule, frozenUntil: DateTime.now());
    if (outcome.refused) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('repairLocked'))));
      return;
    }
    final reasons = [
      for (final note in outcome.notes)
        '${note.params['doctor']} ${note.params['got']}/${note.params['target']}'
            ' · ${l.repairReason('${note.params['reason']}')}',
    ];
    final apply = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l.t('repairTitle')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('repairBody'),
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 10),
            Text(
                outcome.changed
                    ? l.count('shift', outcome.moves.length)
                    : l.t('repairNone'),
                style: Theme.of(context).textTheme.bodyMedium),
            for (final line in reasons.take(6))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child:
                    Text(line, style: Theme.of(context).textTheme.bodySmall),
              ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.t('cancel'))),
          if (outcome.changed)
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(l.t('repairApply'))),
        ],
      ),
    );
    if (apply != true || !context.mounted) return;
    await store.saveMonthForActive(outcome.month);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('repairDone'))));
  }

  /// Approval is the head's own act, recorded under the identity the
  /// department carries. It never borrows a doctor's name, and it asks for the
  /// head's identity rather than guessing one. Both the card's button and the
  /// sheet's "approve anyway" come through here.
  /// Rule 51's sentence, once, under the month's numbers.
  ///
  /// The rule asks a short month for two things: the least number of shifts it
  /// is short, and what blocked the solution - rest, blocks, or no eligible
  /// day. Both are read off the month's own report and never recomputed here:
  /// `shortfall` is the cover posts nobody holds (rule 32), and every open post
  /// carries the reason `openPostReason` worked out from the finished month -
  /// the same four words rule 51 uses, plus `free` for the case the rule
  /// forbids, an eligible doctor left free while the post stayed open. A reason
  /// that did not occur is not printed.
  ///
  /// Returns null when the month is not short: a full month says nothing.
  Widget? _shortSentence(BuildContext context, MonthSchedule schedule) {
    final report = schedule.report;
    if (report.shortfall <= 0) return null;
    final l = L10n.of(context);
    var rest = 0;
    var blocks = 0;
    var noDay = 0;
    var free = 0;
    for (final note in report.notes) {
      if (note.code != 'unfilledPost') continue;
      switch ('${note.params['reason']}') {
        case openForRest:
          rest++;
        case openForBlocks:
          blocks++;
        case openForFree:
          free++;
        default:
          noDay++;
      }
    }
    final names = <String>[
      if (rest > 0) l.t('blockerRest'),
      if (blocks > 0) l.t('blockerBlocks'),
      if (noDay > 0) l.t('blockerNoDay'),
      if (free > 0) l.t('blockerFree'),
    ];
    final first =
        l.t('monthShort').replaceAll('{n}', l.digits('${report.shortfall}'));
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(first,
              key: const Key('month-short-sentence'),
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: paletteOf(context).text)),
          if (names.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                  l
                      .t('monthShortBlocked')
                      .replaceAll('{list}', names.join(' · ')),
                  key: const Key('month-short-blockers'),
                  style: TextStyle(
                      fontSize: 13, color: paletteOf(context).muted)),
            ),
          // The difficult month says THAT it took several attempts - a fact
          // about the month, and the one thing a head can act on ("short by
          // three" alone invites "try harder"). It does not say how many
          // attempts or how long they took: those describe the run that
          // produced the month, not the month, and a number from one build has
          // no business being read beside a month that outlives it. The counts
          // live on the build's own bar while it runs.
          if (report.searchAttempts > 1)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(l.t('monthShortSeveralAttempts'),
                  key: const Key('month-short-tried'),
                  style: TextStyle(
                      fontSize: 13, color: paletteOf(context).muted)),
            ),
        ],
      ),
    );
  }

  Future<void> _approve(BuildContext context, AppStore store, L10n l,
      MonthSchedule month) async {
    var outcome = await store.approveActive(month);
    if (!context.mounted) return;
    if (outcome.needsHeadIdentity) {
      final set = await _askHeadIdentity(context, l, store);
      if (!set || !context.mounted) return;
      outcome = await store.approveActive(month);
      if (!context.mounted) return;
    }
    if (outcome.approved) return;
    if (outcome.warnings.isEmpty) {
      // Nothing to override and nothing approved: say so, rather than return
      // as if the head's press had done something.
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.t('approvalRecordedNothing'))));
      return;
    }
    final reason = await _askOverrideReason(context, l, outcome.warnings);
    if (reason == null || reason.trim().isEmpty) return;
    if (!context.mounted) return;
    await store.approveActive(month, overrideReason: reason);
  }

  /// Sends the month to the doctors, after telling the head exactly what that
  /// means: who it goes to, how long they have, and that nobody can answer yet.
  Future<void> _sendForReview(BuildContext context, AppStore store, L10n l,
      MonthSchedule month) async {
    final config = store.activeDepartment;
    if (config == null) return;
    final hours = config.reviewHours;
    final to = <String>[];
    for (final doctor in config.doctors) {
      final number = month.terms.numberFor(doctor.id) ?? doctor.targetShifts;
      if (number > 0) to.add(doctor.name);
    }
    if (to.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('sendRefusedNoDoctors'))));
      return;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l.t('approve')),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${l.t('sendToCount')} ${to.length}'),
            const SizedBox(height: 6),
            Text('${l.t('sendWindow')} $hours ${l.t('hours')}',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 6),
            // Said here rather than discovered later: this build has no doctor
            // side, so the window opens for nobody. It is not a warning about a
            // mistake, it is the state of the build.
            Text(l.t('sendNobodyYet'),
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.t('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.t('send'))),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    final refusal = await store.sendActiveForReview(month);
    if (!context.mounted) return;
    if (refusal != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t(refusal))));
    }
  }

  /// The head ends a review that the window can no longer end: an objection is
  /// standing, or the deadline passed with the month still open. He has to say
  /// why, the reason is kept with his name on the review and on the approval,
  /// and the month afterwards carries both.
  Future<void> _force(BuildContext context, AppStore store, L10n l,
      MonthSchedule month) async {
    final review = month.review;
    if (review == null) return;
    final reason = await askForceReason(context, l, review);
    // Backing out and an empty reason are the same outcome: nothing is written.
    if (reason == null || reason.trim().isEmpty) return;
    if (!context.mounted) return;
    var head = store.activeDepartment?.headSignature ?? '';
    if (head.isEmpty) {
      final set = await _askHeadIdentity(context, l, store);
      if (!set || !context.mounted) return;
      head = store.activeDepartment?.headSignature ?? '';
    }
    final at = DateTime.now().toIso8601String();
    final closed = review.force(headId: head, at: at, reason: reason.trim());
    final outcome = await store.approveActive(
      month.copyWith(review: closed),
      overrideReason: reason.trim(),
    );
    if (!context.mounted) return;
    if (!outcome.approved) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.t('approvalRecordedNothing'))));
    }
  }

  /// The head's own identity, asked for before an approval that has none to
  /// record. Saved on the department, so it is asked once.
  Future<bool> _askHeadIdentity(
      BuildContext context, L10n l, AppStore store) async {
    final name = TextEditingController();
    final title = TextEditingController();
    // A dialog that closes on Save and records nothing tells the head his
    // decision was taken when it was not. Save is refused in the dialog, with
    // the reason under the field, until there is a name to record it under.
    var missingName = false;
    var noConfig = false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
        scrollable: true,
        title: Text(l.t('headIdentityTitle')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.t('headIdentityBody'),
                style: Theme.of(context).textTheme.bodySmall),
            // A store with no department has nowhere to keep the name. Save
            // used to close the dialog and return false, which reads as "your
            // decision was taken" when nothing was written. The dialog now
            // stays open and says what is missing.
            if (noConfig) ...[
              const SizedBox(height: 8),
              Text(l.t('headIdentityNoConfig'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: name,
              autofocus: true,
              onChanged: (_) {
                if (missingName || noConfig) {
                  setDialogState(() {
                    missingName = false;
                    noConfig = false;
                  });
                }
              },
              decoration: InputDecoration(
                labelText: l.t('headName'),
                errorText: missingName ? l.t('headNameMissing') : null,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: title,
              decoration: InputDecoration(
                labelText: l.t('headTitle'),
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
            onPressed: () {
              if (name.text.trim().isEmpty) {
                setDialogState(() => missingName = true);
                return;
              }
              if (store.config == null) {
                setDialogState(() => noConfig = true);
                return;
              }
              Navigator.pop(context, true);
            },
            child: Text(l.t('save')),
          ),
        ],
      )),
    );
    if (saved != true) return false;
    if (name.text.trim().isEmpty) return false;
    final config = store.config;
    if (config == null) return false;
    await store.saveConfig(config.copyWith(
        headName: name.text.trim(), headTitle: title.text.trim()));
    return true;
  }

  /// The warning, then the head's reason. Returns null if he backs out; an
  /// empty reason is not an override and approves nothing, so the dialog stays
  /// open and says the reason is what is missing. A dialog that closes on an
  /// empty reason reads as an approval that happened, and it did not.
  Future<String?> _askOverrideReason(
      BuildContext context, L10n l, List<ApprovalWarning> warnings) {
    final controller = TextEditingController();
    var missing = false;
    return showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
        scrollable: true,
        title: Text(l.t('approvalRefused')),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // The list scrolls in its own box: the reason field stays in view
            // and the list opens at its first line, not wherever autofocus
            // happened to leave it.
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 230),
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final w in warnings)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(_warningLine(l, w)),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: l.t('overrideReason'),
                  border: const OutlineInputBorder(),
                  errorText: missing ? l.t('overrideReasonRequired') : null,
                ),
                maxLines: 2,
                onChanged: (v) {
                  if (missing && v.trim().isNotEmpty) {
                    setState(() => missing = false);
                  }
                },
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l.t('cancel')),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().isEmpty) {
                setState(() => missing = true);
                return;
              }
              Navigator.pop(context, controller.text);
            },
            child: Text(l.t('approveAnyway')),
          ),
        ],
      ),
      ),
    );
  }

  /// One warning, said in the head's language, with the doctor and the date it
  /// belongs to.
  String _warningLine(L10n l, ApprovalWarning w) => approvalLine(
        l,
        rule: w.rule,
        doctor: w.doctor,
        date: w.date,
        key: w.key,
        args: w.args,
        detail: w.detail,
      );

  void _explainLock(BuildContext context, L10n l) {
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l.t('exportNeedsApproval'))));
  }
}

class _MonthHeader extends StatelessWidget {
  final MonthSchedule schedule;
  final DepartmentConfig? config;

  /// Rule 58: repair the numbers by moving shifts between doctors.
  final VoidCallback? onRepair;

  /// Approve from the detail sheet, with a reason, for a head who needs to
  /// publish a month that still has an open post.
  final Future<void> Function()? onApproveAnyway;
  const _MonthHeader({
    required this.schedule,
    this.config,
    this.onRepair,
    this.onApproveAnyway,
  });

  /// What was overridden, in one phrase: the rule, the day and the doctor of
  /// the first override, and how many more there are.
  String _overrideSummary(L10n l, DepartmentConfig? config) {
    final first = schedule.overrides.first;
    final parts = <String>[l.ruleLabel(first.rule)];
    if (first.date != null) parts.add(l.dateKeyLabel(first.date!));
    if (first.doctorId != null) {
      parts.add(config?.doctorById(first.doctorId!)?.name ?? first.doctorId!);
    }
    final more = schedule.overrides.length - 1;
    return '${parts.join(' · ')}${more > 0 ? ' (+$more)' : ''}';
  }

  void _showOverrides(
      BuildContext context, L10n l, DepartmentConfig? config) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.5,
        maxChildSize: 0.92,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          children: [
            Text(l.t('overrideWhat'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            for (final record in schedule.overrides)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The header is the whole story only for a record that has
                    // no lines; with lines, each one carries its own rule, day
                    // and doctor and a second heading would just repeat it.
                    if (record.lines.isEmpty)
                      Text(
                        [
                          l.ruleLabel(record.rule),
                          if (record.date != null)
                            l.dateKeyLabel(record.date!),
                          if (record.doctorId != null)
                            config?.doctorById(record.doctorId!)?.name ??
                                record.doctorId!,
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    // Each accepted warning in the app's own words. The
                    // engine's identifier ("daysOffInRow") is not a sentence a
                    // head reads, so the stored parts are rendered through the
                    // same table the breach lines use.
                    if (record.lines.isNotEmpty)
                      for (final line in record.lines)
                        Text(
                          approvalLine(
                            l,
                            rule: (line['rule'] as num?)?.toInt(),
                            doctor: line['doctor'] as String?,
                            date: line['date'] as String?,
                            key: line['key'] as String?,
                            args: ((line['args'] as Map?) ?? const {})
                                .map((k, v) => MapEntry(k.toString(), '$v')),
                            detail: (line['detail'] as String?) ?? '',
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        )
                    else if (record.detail.isNotEmpty)
                      Text(record.detail,
                          style: Theme.of(context).textTheme.bodySmall),
                    Text('${l.t('overrideReason')}: ${record.reason}',
                        style: Theme.of(context).textTheme.bodySmall),
                    Text('${record.by} · ${l.stamp(record.at)}',
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The rules that stop this month being published, in the head's words. The
  /// folded line names the first of them, so folding never hides a blocker.
  List<String> _blockingRules(L10n l, DepartmentConfig config) {
    final verdict = Validator(config).run(schedule);
    return [
      for (final rule in verdict.hardFailures)
        if (rule.breaches.isNotEmpty)
          '${l.ruleLabel(rule.rule)}: '
              '${rule.breaches.first.doctor == null ? '' : '${rule.breaches.first.doctor} \u00b7 '}'
              '${l.breachText(rule.breaches.first.key, rule.breaches.first.args, rule.breaches.first.detail)}',
    ];
  }

  /// Rule 18: the numbers this month was built with, edited on the month
  /// itself. Every doctor starts at the number the month carries, the
  /// department's own number where the month carries none. Saving writes the
  /// month's terms and builds the month again, so the distribution follows the
  /// numbers that were typed; the department is not touched.
  Future<void> _editNumbers(BuildContext context) async {
    final l = L10n.of(context);
    final store = AppScope.of(context);
    final config = store.config;
    if (config == null) return;
    final month = store.monthFor(schedule.year, schedule.month) ?? schedule;
    final edited = <String, int>{
      for (final doctor in config.doctors)
        doctor.id: month.terms.numberFor(doctor.id) ?? doctor.targetShifts,
    };
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l.t('monthNumbers')),
        content: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final doctor in config.doctors)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                            child: Text(doctor.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis)),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 70,
                          child: TextFormField(
                            initialValue: '${edited[doctor.id] ?? 0}',
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            onChanged: (value) {
                              final number = int.tryParse(value.trim());
                              if (number != null && number >= 0) {
                                edited[doctor.id] = number;
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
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
    if (save != true || !context.mounted) return;
    var terms = month.terms;
    for (final entry in edited.entries) {
      terms = terms.withNumber(entry.key, entry.value);
    }
    // Saving is saving. This used to regenerate the month right after the
    // save, which replaced every hand-made shift in it: the head edited a
    // number and lost the day he had just placed. The generator has one
    // trigger, the Generate button, and no editor calls it.
    await store.saveMonthForActive(month.copyWith(terms: terms));
  }

  /// Whether this month has been built at all: a built month holds days. A
  /// department with no posts still builds a month - an empty one - so the
  /// requirement is not part of the test, and a draft that was never built
  /// carries no day at all.
  bool _built(MonthSchedule schedule) => schedule.days.isNotEmpty;

  /// Doctors on the department today who hold nothing in this month. A month
  /// built before a doctor joined is not a month about today's department, and
  /// the screen has to say so rather than show his row as a row of zeros.
  int _doctorsNotInMonth(DepartmentConfig config) {
    final assigned = <String>{
      for (final slots in schedule.days.values)
        for (final slot in slots)
          if (slot.doctorId != null) slot.doctorId!,
    };
    return config.doctors.where((d) => !assigned.contains(d.id)).length;
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final state = schedule.state;
    final approved = state == MonthState.approved;
    final label = switch (state) {
      MonthState.draft => l.t('draft'),
      MonthState.saved => l.t('savedDraft'),
      MonthState.inReview => l.t('inReview'),
      MonthState.approved => l.t('approved'),
    };
    final tint = approved ? p.accent : p.warning;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tint.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tint.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    approved ? Icons.verified_outlined : Icons.edit_note_outlined,
                    size: 18,
                    color: tint,
                  ),
                  const SizedBox(width: 8),
                  Text(label,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(color: tint)),
                  const Spacer(),
                  // Rule 18 from the screen: a number set here belongs to this
                  // month and to no other. The department's row is left as it
                  // is, so the next month keeps its own default.
                  if (!approved) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      key: const Key('month-numbers'),
                      tooltip: l.t('monthNumbers'),
                      icon: const Icon(Icons.tune, size: 18),
                      onPressed: () => _editNumbers(context),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              // One line, tappable. The month shows the month; the detail opens
              // when a head asks for it.
              // A month that was never built has nothing to warn about: the
              // counts below are the build's own, and a draft carries none.
              if (config != null && _built(schedule)) ...[
                const SizedBox(height: 10),
                WarningBar(
                  report: BreachReport.of(config!, schedule),
                  config: config,
                  schedule: schedule,
                  blocking: _blockingRules(l, config!),
                  onApproveAnyway: approved ? null : onApproveAnyway,
                  notes: [
                    if (_doctorsNotInMonth(config!) > 0)
                      '${l.count('doctor', _doctorsNotInMonth(config!))} '
                          '${l.t('notInThisMonth')}',
                    // Rule 67: who is away this month, and from when.
                    for (final absence in schedule.terms.absences)
                      absenceLine(l, config!, absence),
                    // Item 7: a post nobody holds, and the smallest single
                    // change that would fill it.
                    for (final change in schedule.report.smallestChanges)
                      smallestChangeLine(l, config!, change),
                    // Rule 44, reported and never gated: a doctor whose month
                    // carries more than one stretch of a family is named here
                    // with his count. His decision on 22 December is that the
                    // rule informs the head who judges the month and does not
                    // stop the month being built, so this line reports and the
                    // build goes on.
                    for (final finding
                        in doctorsAboveOneStretch(config!, schedule))
                      rule44Line(l, finding),
                  ],
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              // The card's central claim, always on the card: capacity, the
              // rule's requirement, the surplus if the roster holds one, and
              // the doctors' numbers against cover. A line that only appears
              // when something is wrong is a line nobody has seen work.
              if (config != null) ...[
                const SizedBox(height: 10),
                // A month that holds nothing has no report to show. A stored
                // draft carried whatever the last build wrote, and the card
                // printed it as this month's report - 144 against 93 posts
                // before the first build, 156 after it, on the same month.
                // The card now says which it is: nothing built yet, or the
                // numbers of the build stored here.
                if (!_built(schedule))
                  Text(l.t('monthNotBuilt'),
                      style: Theme.of(context).textTheme.bodySmall)
                else ...[
                  PlanLine(
                    report: schedule.report,
                    breaches: BreachReport.of(config!, schedule),
                    config: config,
                    schedule: schedule,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  // Rule 32: when the doctors' numbers add up to more than the
                  // cover, the month's size is the numbers and the difference
                  // is the surplus. The card said "156 of 156" and read as if
                  // the department needed 156 posts; this line says what the
                  // department actually needs and how much of the month is
                  // surplus, so the two numbers cannot be read for each other.
                  if (schedule.report.surplusPlaced > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        l
                            .t('surplusLine')
                            .replaceAll('{posts}',
                                l.digits('${schedule.report.baseRequirement}'))
                            .replaceAll('{surplus}',
                                l.digits('${schedule.report.surplusPlaced}')),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
                // Rule 51: what the engine reported, in the reader's language.
                // The generator has always emitted these facts and the widget
                // to write them has always existed; no screen mounted it, so a
                // month that was short, over a ceiling or refused its overtime
                // looked exactly like a month that was fine. Small on purpose:
                // one line per fact, above the month, where a head decides
                // whether to trust it.
                if (schedule.report.notes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final note in schedule.report.notes)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: NoteLine(
                            note: note,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                    ],
                  ),
                ],
                // Rule 49: every doctor against every shift code, with the
                // count he has of each, each cell a number starting from zero.
                // The card keeps its one line and the table opens from it: a
                // head reads the month on the card and asks for the numbers
                // when he wants them. The counts come from the month's own
                // days, never from the year's ledger.
              ],
              if (schedule.overrides.isNotEmpty) ...[
                const SizedBox(height: 6),
                // A line a head signs may not say "1 override" and stop: it
                // names what was overridden, and opens to every one of them.
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _showOverrides(context, l, config),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${l.t('overridesCarried')}: '
                            '${l.count('override', schedule.overrides.length, englishPlural: 'overrides')}'
                            ' · ${_overrideSummary(l, config)}',
                            maxLines: 2,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: p.warning),
                          ),
                        ),
                        Icon(Icons.expand_more, size: 18, color: p.warning),
                      ],
                    ),
                  ),
                ),
              ],
              // The seed and the solver version stay in the month's own record
              // so a month can be rebuilt exactly; they are engine terms and a
              // head never needs them on screen.
              if (isSampleDepartment(config)) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SampleDataChip(
                      style: Theme.of(context).textTheme.bodySmall),
                ),
              ],
              // The engine that made this month is carried on the month as
              // data (its identity, the solver's name and the seed), and it is
              // not shown here. Nothing on this screen names it: a head reading
              // a built month cannot tell whether the server or the device
              // solved it. Recorded as a gap on 2 January 2027, to be said on
              // the month itself after this build.
              if (schedule.provisional) ...[
                const SizedBox(height: 6),
                Text(l.t('provisional'),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: p.warning)),
              ],
              if (approved && schedule.approvedBy != null) ...[
                const SizedBox(height: 6),
                Text('${l.t('approvedBy')}: ${schedule.approvedBy}',
                    style: Theme.of(context).textTheme.bodySmall),
              ],
              if (schedule.exportSuperseded) ...[
                const SizedBox(height: 6),
                Text(l.t('previousVersion'),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: p.warning)),
              ],
              const SizedBox(height: 12),
              // The approve action, its cover line, Save and the approved hint
              // are NOT here: he reads the month and then signs it, so they sit
              // under the grid as a footer (_MonthActions) rather than above it
              // as the first thing on the page.
            ],
          ),
        ),
        // The breach lines above are the authority; the raw notes are not
        // repeated underneath them.
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Asks the head why he is approving a month over an objection.
///
/// Returns null when he backs out, and never returns an empty reason: a forced
/// approval that leaves no reason recorded is the thing this action exists to
/// prevent, so the dialog stays open with the reason marked under the field
/// until there is one. The reason is also the approval's override reason, so
/// the head explains himself once and both records carry the same words.
Future<String?> askForceReason(
    BuildContext context, L10n l, MonthReview review) {
  final controller = TextEditingController();
  var missing = false;
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        scrollable: true,
        title: Text(l.t('forceTitle')),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.t('forceBody'), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: l.t('forceReason'),
                border: const OutlineInputBorder(),
                errorText: missing ? l.t('overrideReasonRequired') : null,
              ),
              onChanged: (v) {
                if (missing && v.trim().isNotEmpty) {
                  setDialogState(() => missing = false);
                }
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.t('cancel')),
          ),
          FilledButton(
            onPressed: () {
              final reason = controller.text.trim();
              if (reason.isEmpty) {
                setDialogState(() => missing = true);
                return;
              }
              Navigator.of(context).pop(reason);
            },
            child: Text(l.t('forceConfirm')),
          ),
        ],
      ),
    ),
  );
}

/// The state of a month that was sent to the doctors, as the head needs it:
/// the day it went out, the day answers are due, how many have answered, and
/// the names of those who have not. A head cannot chase people he cannot name,
/// so the silent ones are listed by name rather than counted.
///
/// The names come from the department's own doctor list, which is the only
/// place the app keeps them; an id that list no longer holds is shown as the id
/// rather than dropped, because a doctor who has left is still a person the
/// month is waiting on.
class MonthReviewPanel extends StatelessWidget {
  final MonthReview review;
  final DepartmentConfig? config;

  /// The names this month already carries for doctors the department no longer
  /// holds. It is the only record in the app of what a departed doctor was
  /// called in this month, so it wins over the live list: the head is chasing
  /// the person the month was sent to, not whoever holds that id today.
  final Map<String, String> departedNames;

  const MonthReviewPanel({
    super.key,
    required this.review,
    this.config,
    this.departedNames = const {},
  });

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// A stored ISO string, written the way a person reads a date. The value is
  /// kept as it was recorded; only the display is shortened.
  static String _stamp(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final t = DateTime.tryParse(iso);
    if (t == null) return iso;
    final local = t.isUtc ? t.toLocal() : t;
    return '${local.year.toString().padLeft(4, '0')}-${_two(local.month)}-'
        '${_two(local.day)} ${_two(local.hour)}:${_two(local.minute)}';
  }

  /// A person, in the order the month itself knows them: the name recorded
  /// when the month was sent, then the name this month recorded for a doctor
  /// who has left, then the live department list, and only then the id. The id is the last resort and not a label: it is shown
  /// rather than dropped so the count and the list cannot disagree, and a
  /// person the app can name nowhere is still somebody the month waits on.
  String _nameFor(String doctorId) {
    // First the name recorded at the send, because that is what the notice
    // said. Everything below it is a reconstruction of that name, and a
    // reconstruction is the second-best answer, not the first.
    final sent = review.sentNames[doctorId];
    if (sent != null && sent.isNotEmpty) return sent;
    final departed = departedNames[doctorId];
    if (departed != null && departed.isNotEmpty) return departed;
    for (final d in config?.doctors ?? const []) {
      if (d.id == doctorId) return d.name;
    }
    return doctorId;
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final theme = Theme.of(context);
    final sentTo = review.sentTo;
    final answered = review.responses.length;
    final silent = [
      for (final id in sentTo)
        if (!review.responses.containsKey(id)) _nameFor(id),
    ];
    final allAnswered = sentTo.isNotEmpty && silent.isEmpty;

    // A review that has closed says how it closed, and the difference is a
    // difference between two facts about the department: everyone answered, or
    // nobody objected before the window ran out. They are never shown as the
    // same approval, and the silent ones are named, because a month that reads
    // as if the department agreed when what happened is that nobody objected is
    // a false record of consent.
    final closed = review.status == MonthStatus.approved;
    final path = review.path;
    final headline = !closed
        ? l.t('inReview')
        : path == ApprovalPath.deemed
            ? l.t('deemedApproved')
            : path == ApprovalPath.forced
                ? l.t('forcedApproved')
                : path == ApprovalPath.allApproved
                    ? l.t('allAnsweredApproved')
                    : l.t('approved');

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            headline,
            style: theme.textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (closed) ...[
            Text('${l.t('reviewClosedOn')} ${_stamp(review.closedAt)}',
                style: theme.textTheme.bodySmall),
            if (path == ApprovalPath.forced) ...[
              Text('${l.t('forcedByLabel')} ${review.forcedBy ?? '-'}',
                  style: theme.textTheme.bodySmall),
              Text('${l.t('forceReasonLabel')} ${review.forcedReason ?? '-'}',
                  style: theme.textTheme.bodySmall),
            ],
            Text(
              '$answered ${l.t('reviewOf')} ${sentTo.length} '
              '${l.t('reviewAnswered')}',
              style: theme.textTheme.bodySmall,
            ),
            if (silent.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(l.t('neverAnswered'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(fontWeight: FontWeight.w600)),
              for (final name in silent)
                Padding(
                  padding:
                      const EdgeInsetsDirectional.only(start: 8, top: 2),
                  child: Text(name, style: theme.textTheme.bodySmall),
                ),
            ],
          ],
          if (!closed) ...[
          const SizedBox(height: 6),
          Text('${l.t('reviewSentOn')} ${_stamp(review.sentAt)}',
              style: theme.textTheme.bodySmall),
          Text('${l.t('reviewDueBy')} ${_stamp(review.deadlineAt)}',
              style: theme.textTheme.bodySmall),
          Text(
            '$answered ${l.t('reviewOf')} ${sentTo.length} '
            '${l.t('reviewAnswered')}',
            style: theme.textTheme.bodySmall,
          ),
          if (allAnswered)
            Text(l.t('reviewEveryoneAnswered'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(fontWeight: FontWeight.w600))
          else ...[
            const SizedBox(height: 4),
            Text(l.t('reviewNotYetAnswered'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(fontWeight: FontWeight.w600)),
            for (final name in silent)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8, top: 2),
                child: Text(name, style: theme.textTheme.bodySmall),
              ),
          ],
          ],
        ],
      ),
    );
  }
}

/// The month's actions, under the grid: the cover numbers, Save, Approve and
/// the approved-state hint.
///
/// They used to sit in the header, above the grid, so the first thing on the
/// page was a button to sign something he had not read yet. He reads the month
/// and then signs it, so they are the last thing on the page instead.
class _MonthActions extends StatelessWidget {
  final MonthSchedule schedule;
  final DepartmentConfig? config;
  final bool isPreview;
  final VoidCallback onSave;
  final VoidCallback onApprove;
  final VoidCallback onRevert;
  final VoidCallback? onForce;
  final VoidCallback? onSendForReview;

  const _MonthActions({
    required this.schedule,
    this.config,
    required this.isPreview,
    required this.onSave,
    required this.onApprove,
    required this.onRevert,
    this.onForce,
    this.onSendForReview,
  });

  /// Capacity against requirement, and the signed difference, on one line.
  String _coverLineText() {
    final cap = schedule.report.capacity;
    final req = schedule.report.required;
    final d = cap - req;
    return '$cap / $req \u00b7 ${d == 0 ? '0' : d > 0 ? '+$d' : '$d'}';
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final state = schedule.state;
    final approved = state == MonthState.approved;
    // Two enums say "in review" and they are not the same word.
    //
    // MonthState.inReview is the month's own lifecycle label: what the month
    // is, as the month list and the header say it. MonthStatus.inReview is the
    // status of one review record - one sending, with its own deadline, its own
    // answers and its own history. They agree while a review is open and they
    // part company the moment one is closed, re-sent or forced, so this screen
    // takes its facts from the review and leaves the month's label to the
    // header. Do not collapse the two into one check.
    final review = schedule.review;
    final inReview = review != null && review.status == MonthStatus.inReview;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!approved) ...[
          const SizedBox(height: 10),
          Text(
            _coverLineText(),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: schedule.report.capacity == schedule.report.required
                    ? p.text
                    : p.warning),
          ),
        ],
        // The head is waiting on the doctors, not on himself: what he needs is
        // the state of the window and the names he still has to chase.
        // An approved month that came through a review keeps its record on the
        // screen: how it closed, and who never answered if that is how it did.
        if (inReview || (approved && review != null)) ...[
          const SizedBox(height: 10),
          MonthReviewPanel(
            review: review,
            config: config,
            departedNames: schedule.departedNames,
          ),
          // The way out of a review that can no longer end by itself: an
          // objection has frozen the clock, or the deadline passed with the
          // month still open. Before either of those the window governs, and
          // offering the button would make the window meaningless.
          if (review.canForceAt(DateTime.now().toIso8601String())) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: onForce,
              child: Text(l.t('forceAction')),
            ),
          ],
        ],
        // A month that can still be sent. Not an approved month (it is signed),
        // and not one already in review. The head identity is required: a notice
        // that names nobody as the sender is not a notice.
        if (!approved &&
            !inReview &&
            (config?.headSignature.isNotEmpty ?? false)) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onSendForReview,
            icon: const Icon(Icons.send_outlined, size: 18),
            label: Text(l.t('sendToDoctors')),
          ),
        ],
        const SizedBox(height: 6),
        if (!inReview)
        Row(
          children: [
            if (!approved && (isPreview || state == MonthState.draft))
              Expanded(
                child: OutlinedButton(
                  onPressed: onSave,
                  child: Text(l.t('saveMonth')),
                ),
              ),
            if (!approved && (isPreview || state == MonthState.draft))
              const SizedBox(width: 10),
            Expanded(
              child: approved
                  ? OutlinedButton(
                      onPressed: onRevert,
                      child: Text(l.t('revertToDraft')),
                    )
                  : FilledButton(
                      onPressed: onApprove,
                      child: Text(l.t('approve')),
                    ),
            ),
          ],
        ),
        if (approved) ...[
          const SizedBox(height: 8),
          Text(l.t('lockedHint'),
              style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
    );
  }
}

class _DayRow extends StatelessWidget {
  final DateTime date;
  final bool weekend;
  final List<Slot> slots;
  final DepartmentConfig? config;
  /// Rule 57 and rule 75: the month page offers the cell, and whether the tap
  /// does anything is decided by the month's state, not by the widget.
  final void Function(int index)? onTapSlot;
  const _DayRow(
      {required this.date,
      required this.weekend,
      required this.slots,
      this.config,
      this.onTapSlot});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 70,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.number(date.day),
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontSize: 20)),
                  Text(l.weekday(date.weekday),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(fontSize: 11.5)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < slots.length; i++)
                    Builder(builder: (context) {
                      final slot = slots[i];
                      final Widget chip = slot.doctorId == null
                          ? OpenPostCell(code: slot.code, compact: true)
                          : ShiftChip(
                              code: slot.code,
                              doctor: config == null
                                  ? slot.doctorId
                                  : doctorShortName(config!, slot.doctorId!),
                              night: config?.isNightShift(slot.code) ?? false,
                              compact: true,
                            );
                      if (onTapSlot == null) return chip;
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => onTapSlot!(i),
                        child: chip,
                      );
                    }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A typed date as the record's yyyy-MM-dd, or null when it cannot be read.
String? _dateKey(String text) {
  final parsed = DateTime.tryParse(text.trim());
  if (parsed == null) return null;
  return '${parsed.year.toString().padLeft(4, '0')}-'
      '${parsed.month.toString().padLeft(2, '0')}-'
      '${parsed.day.toString().padLeft(2, '0')}';
}

/// Rule 67: one doctor recorded away for part of this month, as a person reads
/// it. The month's own record, so what the screen says is what the engine was
/// given.
String absenceLine(L10n l, DepartmentConfig config, MonthAbsence absence) {
  final doctor = config.doctorById(absence.doctorId);
  final who = doctor?.name ?? absence.doctorId;
  final from = l.dateKeyLabel(absence.from);
  final to = absence.to == null || absence.to!.isEmpty
      ? l.t('toEndOfMonth')
      : l.dateKeyLabel(absence.to!);
  return '$who · ${l.t('absenceLine')} $from → $to';
}

/// Rule 44: one doctor whose month carries more than one stretch of the same
/// family, by name and by count. The finding comes from the engine's own
/// fairness pass, so this line and the analysis cannot state two numbers.
String rule44Line(L10n l, Rule44Finding finding) => l
    .t('rule44Line')
    .replaceAll('{doctor}', finding.doctorName)
    .replaceAll('{count}', l.digits('${finding.switches}'));

/// Item 7: one post nobody holds and the smallest single change that would fill
/// it. The engine hands over the kind and the numbers; the sentence is here.
String smallestChangeLine(
    L10n l, DepartmentConfig config, SmallestChange change) {
  final doctor = config.doctorById(change.doctorId ?? '');
  final who = doctor?.name ?? change.doctorId ?? '';
  final when = l.dateKeyLabel(change.date);
  switch (change.kind) {
    case SmallestChange.addShift:
      return l
          .t('changeAddShift')
          .replaceAll('{doctor}', who)
          .replaceAll('{date}', when)
          .replaceAll('{code}', change.code);
    case SmallestChange.allowCode:
      return l
          .t('changeAllowCode')
          .replaceAll('{doctor}', who)
          .replaceAll('{date}', when)
          .replaceAll('{code}', change.code);
    default:
      return l
          .t('changeLowerCover')
          .replaceAll('{date}', when)
          .replaceAll('{code}', change.code);
  }
}

/// One accepted warning as a person reads it: the rule, the doctor, the day,
/// and the sentence from the app's own table. The approval dialog and the
/// stored override both go through here, so neither can show a field name.
String approvalLine(
  L10n l, {
  int? rule,
  String? doctor,
  String? date,
  String? key,
  Map<String, String> args = const {},
  String detail = '',
}) {
  final who = doctor == null || doctor.isEmpty ? '' : '$doctor · ';
  final when = date == null || date.isEmpty ? '' : '${l.dateKeyLabel(date)} · ';
  final head = rule == null || rule == 0 ? '' : '${l.ruleLabel(rule)}: ';
  return '$head$who$when${l.breachText(key, args, detail)}';
}
