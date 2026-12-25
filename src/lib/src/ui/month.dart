import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../export/exporter.dart';
import '../export/native_print.dart';
import '../export/sheet_launcher.dart';
import '../engine/fairness_stages.dart';
import '../engine/repair.dart';
import '../l10n/l10n.dart';
import '../model/model.dart';
import '../model/review.dart';
import '../store/roster_store.dart';
import 'week_grid.dart';
import '../store/store.dart';
import '../export/sheet_pdf.dart';
import '../validation/validator.dart';
import 'month_sheet.dart';
import 'month_table.dart';
import 'widgets.dart';

/// Every word the exported sheet prints, taken from the app's own language.
///
/// His rule, 23 December 2026: "الطباعه حسب اللغة المختارة من التطبيق" - the print
/// follows the language chosen in the app. Until then the sheet took eight
/// labels from the string table and printed the rest as English constants, so
/// an Arabic department signed an English-headed page. Everything the paper says
/// comes from here now, and the direction follows the language with it.
ExportLabels exportLabelsFor(L10n l, DepartmentConfig config) => ExportLabels(
  covered: l.t('coveredShifts'),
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
  final bool generating;

  /// The doctor's own copy of the month: his row, every day, and none of the
  /// head's doors.
  ///
  /// There is no Approve here and nothing that changes the department: the
  /// screen is read-only, the table is narrowed to [onlyDoctorId], and in place
  /// of the head's summary card it carries one line - his name, his shifts and
  /// his number - because the card's detail names colleagues and his own number
  /// is the one he came to read. Off by default, so the head's month is the
  /// month it was.
  final bool doctorView;

  /// The one doctor the table draws. Null draws every row, which is the head's
  /// table; the doctor's copy carries his own id and nothing else.
  final String? onlyDoctorId;

  const MonthPage({super.key, required this.schedule, this.isPreview = false,
      this.focusDoctorId, this.focusDay, this.embedded = false,
      this.onGenerate, this.onImport, this.generating = false,
      this.doctorView = false, this.onlyDoctorId});

  @override
  State<MonthPage> createState() => _MonthPageState();
}

class _MonthPageState extends State<MonthPage> {
  bool asList = false;

  /// True while the sheet is staged for a capture: the page draws it off the
  /// left edge, one frame is built, and the pixels are taken.
  bool _capturing = false;
  final GlobalKey _sheetKey = GlobalKey();

  MonthSchedule get schedule => widget.schedule;

  /// Rule 50: say how many pages before anything prints.
  Future<void> _print(BuildContext context, AppStore store, L10n l,
      MonthSchedule month) async {
    final pages = Exporter.pageCount(store.config!,
        month,
        paperSize: store.config?.paperSize ?? 'A4');
    final proceed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.t('pageCountTitle')),
        content: Text(pages == 1
            ? l.t('onePage')
            : '${l.t('pagesBefore')} $pages ${l.t('pages')}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.t('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.t('export'))),
        ],
      ),
    );
    if (proceed == true && context.mounted) {
      await _printSheet(context, store, l, month);
    }
  }

  /// The sheet's pixels, taken from a boundary the page itself built: one
  /// frame to build it, one to paint it, then the image. No overlay, so a test
  /// can drive the same two frames.
  Future<Uint8List> _captureSheet(
      AppStore store, MonthSchedule month, L10n l) async {
    setState(() => _capturing = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;
      return await captureBoundary(_sheetKey);
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  /// The sheet as a picture, saved where the department can send it on.
  ///
  /// A phone that receives a PDF on WhatsApp may not open it; a picture is
  /// opened by everything, and it is the one export that covers "an image" and
  /// "a file that downloads" at once.
  Future<void> _exportPng(BuildContext context, AppStore store, L10n l,
      MonthSchedule month) async {
    final config = store.config;
    if (config == null) return;
    try {
      final bytes = await _captureSheet(store, month, l);
      final stem = Exporter.fileStem(config, month);
      final path = await deliverBytes('$stem.png', bytes);
      await store.markExportedActive(month);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(path == null
              ? l.t('sentToPrinter')
              : '${l.t('downloaded')}: $path')));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${l.t('exportFailed')}: $error')));
    }
  }

  /// The same drawing, on paper: the sheet is captured once and the print is
  /// that image, so the page and the screen cannot disagree.
  Future<void> _printSheet(BuildContext context, AppStore store, L10n l,
      MonthSchedule month) async {
    final config = store.config;
    if (config == null) return;
    try {
      final png = await _captureSheet(store, month, l);
      final pdf = await sheetPdfFromPng(png, paperSize: config.paperSize);
      final stem = Exporter.fileStem(config, month);
      if (canPrintNatively) {
        await Printing.layoutPdf(onLayout: (_) async => pdf, name: stem);
      } else {
        await deliverBytes('$stem.pdf', pdf, type: 'application/pdf');
      }
      await store.markExportedActive(month);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('sentToPrinter'))));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${l.t('exportFailed')}: $error')));
    }
  }

  /// The cell the head tapped: choose one of the department's codes, or clear
  /// the post, and read what the change costs before it is saved.
  ///
  /// The check runs on a copy of the month first. `store.editSlot` runs the
  /// same validator and returns the same line, so the rules are measured in one
  /// place; what the copy buys is the sentence *before* the press, which is the
  /// difference between a warning and an excuse.
  Future<void> _openCell(BuildContext context, AppStore store,
      DepartmentConfig? config, MonthSchedule month, String date,
      int slotIndex) async {
    if (config == null) return;
    final l = L10n.of(context);
    final slots = month.days[date] ?? const <Slot>[];
    if (slotIndex < 0 || slotIndex >= slots.length) return;
    final slot = slots[slotIndex];
    final doctorName = slot.doctorId == null
        ? ''
        : (config.doctorById(slot.doctorId!)?.name ?? slot.doctorId!);
    var chosen = slot.code;
    var clear = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) {
          final breach =
              _previewBreach(config, month, date, slotIndex,
                  newCode: chosen, clear: clear);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.t('editCell'),
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text('$date · $doctorName',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final shift in config.shiftCodes)
                      ChoiceChip(
                        key: Key('cell-code-${shift.code}'),
                        label: Text(shift.code),
                        selected: !clear && chosen == shift.code,
                        onSelected: (_) => setSheet(() {
                          chosen = shift.code;
                          clear = false;
                        }),
                      ),
                    ChoiceChip(
                      key: const Key('cell-clear'),
                      label: Text(l.t('clearCell')),
                      selected: clear,
                      onSelected: (_) => setSheet(() => clear = true),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // The consequence, before the save. Not a confirmation dialog:
                // the rule's own sentence, in the same shape the store returns.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      breach == null
                          ? Icons.check_circle_outline
                          : Icons.error_outline,
                      size: 18,
                      color: breach == null
                          ? paletteOf(context).muted
                          : paletteOf(context).warning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        breach == null
                            ? l.t('noBreach')
                            : '${l.t('beforeSave')} $breach',
                        key: const Key('cell-warning'),
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(
                                color: breach == null
                                    ? paletteOf(context).muted
                                    : paletteOf(context).warning),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(sheet),
                        child: Text(l.t('cancel')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        key: const Key('cell-save'),
                        onPressed: () async {
                          Navigator.pop(sheet);
                          final line = await store.editSlot(
                            schedule: month,
                            date: date,
                            slotIndex: slotIndex,
                            newDoctorId: clear ? null : slot.doctorId,
                            by: config.headName,
                            newCode: clear ? null : chosen,
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(line ?? l.t('done'))));
                        },
                        child: Text(l.t('save')),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// What the same edit would break, measured on a copy so nothing is written.
  /// The wording matches `store.editSlot`'s: one rule, one sentence.
  String? _previewBreach(DepartmentConfig config, MonthSchedule month,
      String date, int slotIndex,
      {String? newCode, bool clear = false}) {
    final days = <String, List<Slot>>{
      for (final e in month.days.entries)
        e.key: [for (final slot in e.value) slot.copy()],
    };
    final slots = days[date];
    if (slots == null || slotIndex >= slots.length) return null;
    var slot = slots[slotIndex];
    if (newCode != null && newCode != slot.code) {
      slot = slot.withCode(newCode);
      slots[slotIndex] = slot;
    }
    if (clear) slot.doctorId = null;
    final preview = MonthSchedule(
      year: month.year,
      month: month.month,
      days: days,
      report: month.report,
      state: month.state,
      terms: month.terms,
      seed: month.seed,
      revision: month.revision,
    );
    final failures = Validator(config).run(preview).hardFailures;
    final editedName = slot.doctorId == null
        ? null
        : config.doctorById(slot.doctorId!)?.name;
    for (final failure in failures) {
      for (final b in failure.breaches) {
        if (b.date != date) continue;
        if (editedName != null && b.doctor != null && b.doctor != editedName) {
          continue;
        }
        return 'rule ${failure.rule}: ${b.detail}';
      }
    }
    return failures.isEmpty
        ? null
        : 'rule ${failures.first.rule}: ${failures.first.breaches.first.detail}';
  }

  /// The last hand change, taken back.
  ///
  /// There was no undo in this app before today; this is it, and it is built
  /// out of the month's own audit rather than a second copy of the days. The
  /// reversal goes through `editSlot`, so it obeys the same rules as the change
  /// it takes back - a past day does not move, an approved month is locked -
  /// and leaves its own line in the audit, which is what makes a second press
  /// undo the reversal instead of undoing the same edit twice.
  Future<void> _undoLast(
      BuildContext context, AppStore store, L10n l, MonthSchedule month) async {
    if (month.audit.isEmpty) return;
    final last = month.audit.last;
    final slots = month.days[last.date] ?? const <Slot>[];
    final index = slots.indexWhere(
        (slot) => slot.doctorId == last.toDoctorId && slot.code == last.code);
    if (index < 0) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('nothingToUndo'))));
      return;
    }
    final line = await store.editSlot(
      schedule: month,
      date: last.date,
      slotIndex: index,
      newDoctorId: last.fromDoctorId,
      by: store.config?.headName ?? '',
      newCode: last.fromCode ?? last.code,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(line ?? l.t('undone'))));
  }

  Future<void> _export(
      BuildContext context, AppStore store, bool csv,
      {bool summary = false}) async {
    final l = L10n.of(context);
    final config = store.config;
    if (config == null) return;
    final stem = Exporter.fileStem(config, schedule);
    final labels = exportLabelsFor(l, config);
    // An export that dies must say what died. A silent failure here looks like
    // a dead button, and the head has no way to tell it from a slow one.
    try {
      // `print: !csv` is the whole difference between a saved file and a print
      // job: without it a CSV went down the print path and the browser was
      // handed HTML instead of a spreadsheet.
      // The totals are their own file with their own shape: four columns, one
      // row per doctor, nothing else in it.
      final contents = summary
          ? Exporter.csvSummary(config, schedule, labels: labels)
          : csv
              ? Exporter.csv(config, schedule, labels: labels)
              : Exporter.html(config, schedule,
                  labels: labels,
                  summaryLine: l.t('appTitle'),
                  paperSize: config.paperSize);
      // A print job on a phone goes to the platform's print sheet; in a browser
      // and for every file, it goes to the browser's own delivery.
      final String? path;
      if (!csv && !summary && canPrintNatively) {
        await printSheetNative(contents, name: stem);
        path = null;
      } else {
        path = await deliverSheet(
          summary
              ? '$stem-totals.csv'
              : csv
                  ? '$stem.csv'
                  : '$stem.html',
          contents,
          print: !csv && !summary,
        );
      }
      await store.markExportedActive(schedule);
      if (!context.mounted) return;
      // A download names the file it saved; a print job says it went to the
      // printer, because on the web there is no file to name.
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(path == null
              ? l.t('sentToPrinter')
              : '${l.t('downloaded')}: $path')));
    } catch (error, stack) {
      // ignore: avoid_print
      print('export failed: $error\n$stack');
      if (!context.mounted) return;
      final said = error is Error && error.toString().isEmpty
          ? error.runtimeType.toString()
          : error.toString();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${l.t('exportFailed')}: $said'),
          duration: const Duration(seconds: 8)));
    }
  }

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
          // The doctor's copy has no list toggle, no absence, no export: the
          // month he was sent is read, not worked on.
          actions: widget.doctorView ? const <Widget>[] : [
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
          if (!widget.doctorView &&
              month.state != MonthState.approved &&
              month.audit.isNotEmpty)
            IconButton(
              key: const Key('month-undo-page'),
              tooltip: l.t('undo'),
              icon: const Icon(Icons.undo),
              onPressed: () => _undoLast(context, store, l, month),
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
                case 'png':
                  _exportPng(context, store, l, month);
                case 'print':
                  _print(context, store, l, month);
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(value: 'csv', child: Text(l.t('exportCsv'))),
              PopupMenuItem(value: 'totals', child: Text(l.t('totalsCsv'))),
              PopupMenuItem(value: 'png', child: Text(l.t('exportPng'))),
              PopupMenuItem(value: 'print', child: Text(l.t('exportHtml'))),
            ],
          ),
        ]),
      body: Stack(
        clipBehavior: Clip.none,
        children: [
          ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        itemCount: asList ? dates.length + 2 : 2,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          // The approve row REPLACES the header row when the screen is
          // embedded - it does not add a row - so every index below means the
          // same thing in both layouts and no offset arithmetic is needed.
          if (!asList && index == 1) {
            // The month's own table, and under it the month's own numbers.
            // Rota's Grid draws this same widget, so the two cannot disagree
            // about a row height, a column or the CORE row.
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MonthTable(
                  schedule: schedule,
                  config: config,
                  dates: [for (final key in dates) parseDateKey(key)],
                  focusDay: widget.focusDay,
                  onlyDoctorId: widget.onlyDoctorId,
                  // An approved month is a record: it does not move by hand
                  // (rule 13), so the cells are not doors until it is a draft
                  // again. The store refuses the same edit, but a press that
                  // opens an editor only to be turned down is a worse answer
                  // than a cell that never offered.
                  onCellTap: widget.doctorView || month.isApproved
                      ? null
                      : (date, slotIndex) => _openCell(
                          context, store, config, month, date, slotIndex),
                ),
                // v1.12 (main, 22 Dec 21:38): the card sits ON the grid, not ten
                // pixels under it. The two read as one object - the month and the
                // numbers that describe it - and a gap between them made the card
                // look like a separate box about something else.
                // The doctor's copy carries no summary card: its detail line
                // names colleagues, and with a single row the TOTAL column
                // already says his number, so a card would repeat it. The CORE
                // row stays - it is the department's cover, which he needs and
                // which names nobody.
                if (!widget.doctorView)
                  MonthSummaryCard(schedule: schedule, config: config),
                // Under the grid, not above it: he reads the month, then signs.
                // Embedded, the month's one action is the Approve row at the
                // top of the screen; a second set of buttons under the grid is
                // the duplication he named.
                if (!widget.embedded && !widget.doctorView)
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
          if (index == 0 && widget.embedded) {
            // Approve is the screen's one action and it sits where the design
            // puts it: at the top, full width, with the month's other doors
            // behind the chevron beside it.
            if (widget.doctorView) return const SizedBox.shrink();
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
                if (!approved && month.audit.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                        border: Border.all(color: paletteOf(context).border),
                        borderRadius: BorderRadius.circular(8)),
                    child: IconButton(
                      key: const Key('month-undo'),
                      tooltip: l.t('undo'),
                      icon: const Icon(Icons.undo),
                      onPressed: () => _undoLast(context, store, l, month),
                    ),
                  ),
                ],
                const SizedBox(width: 8),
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
                      // Printing lives where the month is, not on a bar the
                      // reader has to guess at: the sheet, the pages and the
                      // export all come from here (rule 50).
                      if (choice == 'png') {
                        _exportPng(context, store, l, month);
                      }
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
                      PopupMenuItem(
                          value: 'png', child: Text(l.t('exportPng'))),
                      PopupMenuItem(
                          value: 'print', child: Text(l.t('exportHtml'))),
                    ],
                  ),
                ),
              ]),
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
            // A draft month is edited by the hand and the check judges it
            // (rule 57). An approved month is the primary account's alone, so
            // the cell is not offered here at all rather than offered and
            // refused after the tap (rule 75).
            onTapSlot: config == null || month.state != MonthState.draft
                ? null
                : (i) => editSlotOn(context,
                        schedule: month,
                        config: config,
                        date: date,
                        index: i),
          );
        },
          ),
          if (_capturing && store.config != null)
            SheetStage(
              boundaryKey: _sheetKey,
              config: store.config!,
              schedule: month,
              labels: exportLabelsFor(l, store.config!),
              paperSize: store.config!.paperSize,
            ),
        ],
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
    await store.saveMonthForActive(month.copyWith(terms: terms));
    await store.generateMonth(year: schedule.year, month: schedule.month);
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
                                '${schedule.report.baseRequirement}')
                            .replaceAll('{surplus}',
                                '${schedule.report.surplusPlaced}'),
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
              // Which engine made this month, said on the month itself. The
              // device path warns; the engine path names the solver, because
              // silence there reads as "the good one" without evidence.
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
    .replaceAll('{count}', '${finding.switches}');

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
