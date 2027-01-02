/// Local workbook selection, review and explicit confirmation. Preview is read
/// only, including when the workbook is used to set up a new department.
library;

import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../import/code_mapper.dart';
import '../import/roster_import.dart';
import '../import/workbook_import.dart';
import '../import/xlsx_archive.dart';
import '../l10n/l10n.dart';
import '../model/model.dart';
import '../store/store.dart';
import 'month.dart';
import 'widgets.dart';
import 'clock.dart';

Future<void> importRosterFlow(
    BuildContext context, AppStore store, int year, int month) async {
  final id = store.config?.id;
  if (id == null) return;
  final result = await _workbookFlow(context, store,
      existingId: id, focus: DateTime(year, month));
  if (result == null || !context.mounted) return;
  await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => MonthPage(schedule: result)));
}

/// Returns true only after a new department and at least one editable month
/// were saved. Cancel/back return false and leave the empty device unchanged.
Future<bool> importFirstRosterFlow(BuildContext context, AppStore store) async {
  if (store.config != null) return false;
  return await _workbookFlow(context, store) != null;
}

Future<MonthSchedule?> _workbookFlow(BuildContext context, AppStore store,
    {String? existingId, DateTime? focus}) async {
  final l = L10n.of(context);
  try {
    const group = XTypeGroup(
        label: 'Excel',
        extensions: ['xlsx'],
        uniformTypeIdentifiers: ['org.openxmlformats.spreadsheetml.sheet']);
    final file = await openFile(acceptedTypeGroups: const [group]);
    if (file == null || !context.mounted) return null;
    if (await file.length() > 20 * 1024 * 1024) {
      if (context.mounted) _message(context, l.t('importWorkbookTooLarge'));
      return null;
    }
    final book = XlsxArchive.open(await file.readAsBytes());
    if (!context.mounted) return null;
    return await Navigator.of(context).push<MonthSchedule>(MaterialPageRoute(
        builder: (_) => WorkbookImportPage(
            sheets: SheetPlan.read(book),
            store: store,
            fileName: file.name,
            existingId: existingId,
            focus: focus)));
  } catch (_) {
    if (context.mounted) _message(context, l.t('importFileError'));
    return null;
  }
}

void _message(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

class WorkbookImportPage extends StatefulWidget {
  final List<SheetPlan> sheets;
  final String fileName;
  final AppStore store;
  final String? existingId;
  final DateTime? focus;
  const WorkbookImportPage(
      {super.key,
      required this.sheets,
      required this.fileName,
      required this.store,
      this.existingId,
      this.focus});

  @override
  State<WorkbookImportPage> createState() => _WorkbookImportPageState();
}

class _WorkbookImportPageState extends State<WorkbookImportPage> {
  final _newId = 'dept-${appNow().microsecondsSinceEpoch}';
  late final TextEditingController _hospital;
  late final TextEditingController _name;
  String? _logo;
  late final List<String> _logos;
  bool _busy = false;
  bool get _isNew => widget.existingId == null;

  @override
  void initState() {
    super.initState();
    final rosters = widget.sheets.where((s) => s.included);
    _hospital = TextEditingController(
        text: sheetIdentity(
                rosters, RegExp(r'^(?:hospital|المستشفى)\s*[:=]\s*')) ??
            '');
    _name = TextEditingController(
        text: sheetIdentity(rosters,
                RegExp(r'^(?:department|unit|القسم|الوحدة)\s*[:=]\s*')) ??
            '');
    _logos = rosters.expand((s) => s.logos).toSet().toList();
    _logo = _logos.length == 1 ? _logos.single : null;
  }

  @override
  void dispose() {
    _hospital.dispose();
    _name.dispose();
    super.dispose();
  }

  DepartmentConfig? get _config {
    if (!_isNew) {
      final active = widget.store.config;
      return active?.id == widget.existingId ? active : null;
    }
    if (widget.store.config != null && widget.store.config?.id != _newId)
      return null;
    return firstDepartment(
        sheets: widget.sheets,
        id: _newId,
        name: _name.text.trim(),
        hospital: _hospital.text.trim(),
        logo: _logo);
  }

  Future<void> _pickDate(SheetPlan sheet) async {
    final now = sheet.period ?? widget.focus ?? appNow();
    final chosen = await showDatePicker(
        context: context,
        initialDate: now,
        firstDate: DateTime(1900),
        lastDate: DateTime(2099, 12, 31),
        helpText: L10n.of(context).t('importPickPeriod'));
    if (!mounted || chosen == null) return;
    setState(() => sheet.period = DateTime.utc(chosen.year, chosen.month));
  }

  Future<void> _chooseCode(
      SheetPlan sheet, CodeDecision item, DepartmentConfig config) async {
    final l = L10n.of(context);
    final next = await showDialog<ImportCodeChoice>(
        context: context,
        builder: (_) => _CodeDialog(
            item: item, shifts: config.shiftCodes, allowNew: _isNew, l: l));
    if (!mounted || next == null) return;
    setState(() => sheet.choices[item.text] = next);
  }

  Future<void> _save(DepartmentConfig config, List<RosterImport> reads) async {
    if (_busy || widget.sheets.any((s) => s.unreadable && !s.skipUnreadable))
      return;
    final store = widget.store;
    // Recheck availability before the first write. The current store has one
    // slot per department/year/month, so never replace a different record.
    if (_config?.id != config.id ||
        reads.any((r) =>
            !r.ready ||
            store.monthForDepartment(config.id, r.year, r.month) != null))
      return;
    final drafts = [
      for (final read in reads)
        read.toSchedule(
            numbers: _isNew
                ? {
                    for (final row in read.rows)
                      row.doctorId!: row.countedShifts,
                  }
                : null)
    ];
    if (drafts.isEmpty) return;
    final l = L10n.of(context);
    setState(() => _busy = true);
    try {
      if (_isNew) await store.saveConfig(config);
      for (final draft in drafts) {
        await store.saveMonth(config.id, draft);
      }
      final preferred = widget.focus;
      drafts.sort(
          (a, b) => (b.year * 12 + b.month).compareTo(a.year * 12 + a.month));
      final opened = drafts
              .where((d) =>
                  d.year == preferred?.year && d.month == preferred?.month)
              .firstOrNull ??
          drafts.first;
      final saved =
          store.monthForDepartment(config.id, opened.year, opened.month);
      if (mounted && saved != null) Navigator.of(context).pop(saved);
    } catch (_) {
      if (mounted) _message(context, l.t('importSaveError'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final config = _config;
    final sheets = widget.sheets;
    final chosen = sheets.where((s) => s.included);
    final countByDate = <DateTime, int>{};
    for (final sheet in chosen) {
      if (sheet.period case final d?)
        countByDate.update(d, (v) => v + 1, ifAbsent: () => 1);
    }
    final reads = <SheetPlan, RosterImport?>{
      if (config != null)
        for (final sheet in chosen) sheet: sheet.preview(config),
    };
    bool repeated(SheetPlan sheet) => (countByDate[sheet.period] ?? 0) > 1;
    bool savedAlready(SheetPlan sheet) {
      final d = sheet.period;
      return d != null &&
          config != null &&
          widget.store.monthForDepartment(config.id, d.year, d.month) != null;
    }

    final ready = config != null &&
        reads.isNotEmpty &&
        sheets.every((s) => !s.unreadable || s.skipUnreadable) &&
        (!_isNew ||
            (_hospital.text.trim().isNotEmpty &&
                _name.text.trim().isNotEmpty)) &&
        chosen.every((s) =>
            !repeated(s) && !savedAlready(s) && (reads[s]?.ready ?? false));
    return PopScope(
        canPop: !_busy,
        child: Scaffold(
          appBar: titledBar(context, title: l.t('importRoster')),
          bottomNavigationBar: SafeArea(
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton(
                      key: const Key('confirm-workbook-import'),
                      onPressed: ready && !_busy
                          ? () => _save(config,
                              reads.values.whereType<RosterImport>().toList())
                          : null,
                      child: Text(
                          l.t(_busy ? 'importSaving' : 'importSaveDrafts'))))),
          body: AbsorbPointer(
              absorbing: _busy,
              child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    if (widget.fileName.isNotEmpty) ...[
                      Text(widget.fileName,
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 8),
                    ],
                    Text(l.t('importReviewWorkbook')),
                    // Put errors that need a decision before the editable
                    // fields and roster cards, above the fixed save action.
                    for (final (i, sheet) in sheets.indexed)
                      if (sheet.unreadable)
                        _sheetCard(i, sheet, null, config, l, false, false),
                    if (_isNew) ...[
                      const SizedBox(height: 16),
                      TextField(
                          key: const Key('import-hospital'),
                          controller: _hospital,
                          decoration:
                              InputDecoration(labelText: l.t('hospital')),
                          onChanged: (_) => setState(() {})),
                      TextField(
                          key: const Key('import-department'),
                          controller: _name,
                          decoration:
                              InputDecoration(labelText: l.t('department')),
                          onChanged: (_) => setState(() {})),
                      if (_logos.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(l.t('importLogo')),
                        Wrap(spacing: 8, children: [
                          ChoiceChip(
                              label: Text(l.t('importNoLogo')),
                              selected: _logo == null,
                              onSelected: (_) => setState(() => _logo = null)),
                          for (final image in _logos)
                            ChoiceChip(
                                label: Image.memory(
                                    base64Decode(image.split(',').last),
                                    height: 32,
                                    width: 48,
                                    fit: BoxFit.contain,
                                    cacheWidth: 256,
                                    errorBuilder: (context, error, stack) =>
                                        const Icon(
                                            Icons.broken_image_outlined)),
                                selected: image == _logo,
                                onSelected: (_) =>
                                    setState(() => _logo = image)),
                        ]),
                      ],
                      const SizedBox(height: 12),
                      Text(l.t('importNoRulesInFile')),
                    ],
                    const SizedBox(height: 12),
                    if (config == null) Text(l.t('importDepartmentChanged')),
                    if (sheets.isEmpty) Text(l.t('importFileError')),
                    for (final (i, sheet) in sheets.indexed)
                      if (!sheet.unreadable)
                        _sheetCard(i, sheet, reads[sheet], config, l,
                            savedAlready(sheet), repeated(sheet)),
                  ])),
        ));
  }

  Widget _sheetCard(int index, SheetPlan sheet, RosterImport? read,
      DepartmentConfig? config, L10n l, bool savedAlready, bool repeated) {
    final period = sheet.period;
    // The period is named through the app's one rule for digits and dates
    // (item 50): MaterialLocalizations.formatMonthYear counts in Arabic-Indic
    // digits in Arabic, which is a second digit set on a screen that writes the
    // month's own numbers in Western ones.
    final monthName =
        period == null ? '' : l.monthYear(period.year, period.month);
    final roster = sheet.table?.found == true;
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (sheet.isReferenceSheet)
                  Text(l
                      .t('importReferenceSheet')
                      .replaceAll('{sheet}', sheet.part.name))
                else if (!roster) ...[
                  Text(
                      l
                          .t('importUnreadableSheet')
                          .replaceAll('{sheet}', sheet.part.name),
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                  CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      key: Key('skip-unreadable-sheet-$index'),
                      title: Text(l.t('importSkipUnreadableSheet')),
                      value: sheet.skipUnreadable,
                      onChanged: (value) => setState(
                          () => sheet.skipUnreadable = value ?? false)),
                ] else ...[
                  CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      key: Key('import-sheet-$index'),
                      title: Text(sheet.part.name),
                      value: sheet.included,
                      onChanged: (v) =>
                          setState(() => sheet.included = v ?? false)),
                  if (sheet.included) ...[
                    Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: OutlinedButton.icon(
                            icon: const Icon(Icons.calendar_month_outlined),
                            onPressed: () => _pickDate(sheet),
                            label: Text(period == null
                                ? l.t('importMissingPeriod')
                                : monthName))),
                    if (savedAlready && config != null)
                      Text(l
                          .t('importMonthAlreadySaved')
                          .replaceAll('{month}', monthName)
                          .replaceAll('{department}', config.name)),
                    if (repeated)
                      Text(l
                          .t('importMonthRepeated')
                          .replaceAll('{month}', monthName)),
                    if (read != null && config != null) ...[
                      Text(
                          '${l.count('doctor', read.rows.length)} · ${l.count('shift', read.placed)}'),
                      for (final p in read.problems)
                        Text(
                            '${l.t('importP_${p.key}')}${p.detail == null ? '' : ': ${p.detail}'}'),
                      for (final p in read.warnings)
                        Text(
                            '${l.t('importP_${p.key}')}${p.detail == null ? '' : ': ${p.detail}'}'),
                      if (read.withBlanks.isNotEmpty || sheet.blanksAreOff)
                        CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: sheet.blanksAreOff,
                            title: Text(l.t('importBlanksAreOff')),
                            subtitle: Text(read.withBlanks
                                .map((r) =>
                                    '${r.rawName}: ${r.blankDays.join(', ')}')
                                .join('\n')),
                            onChanged: (v) => setState(
                                () => sheet.blanksAreOff = v ?? false)),
                      for (final item in read.codes.pending)
                        ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.help_outline),
                            title: Text(
                                '${l.t('importMissingCode')}: ${item.text}'),
                            subtitle: item.definition == null
                                ? null
                                : Text(item.definition!),
                            onTap: () => _chooseCode(sheet, item, config)),
                      for (final row in read.unowned)
                        DropdownButtonFormField<String>(
                            key: Key('import-owner-$index-${row.row}'),
                            isExpanded: true,
                            decoration: InputDecoration(
                                labelText:
                                    '${l.t('importMissingDoctor')}: ${row.rawName}'),
                            items: [
                              for (final doctor in config.doctors)
                                DropdownMenuItem(
                                    value: doctor.id, child: Text(doctor.name))
                            ],
                            onChanged: (id) {
                              if (id != null)
                                setState(() => sheet.owners[row.row] = id);
                            }),
                      ExpansionTile(
                          title: Text(l.t('importHeaderTitle')),
                          tilePadding: EdgeInsets.zero,
                          children: [
                            for (final line in read.headerLines)
                              ListTile(dense: true, title: Text(line)),
                            for (final item in read.codes.decisions)
                              ListTile(
                                  dense: true,
                                  title: Text(item.text),
                                  subtitle: Text([
                                    if (item.definition != null)
                                      item.definition!,
                                    if (item.code != null &&
                                        item.code != item.text)
                                      item.code!,
                                    if (item.definition == null &&
                                        item.code == item.text)
                                      l.t('importAs${item.kind.name == 'shift' ? 'Shift' : 'Undecided'}'),
                                  ].join(' · ')),
                                  onTap: () =>
                                      _chooseCode(sheet, item, config)),
                            for (final row in read.rows)
                              ListTile(
                                  dense: true,
                                  title: Text(row.rawName),
                                  subtitle:
                                      Text(l.count('shift', row.countedShifts))),
                          ]),
                    ],
                  ],
                ],
              ],
            )));
  }
}

class _CodeDialog extends StatefulWidget {
  final CodeDecision item;
  final List<ShiftCode> shifts;
  final bool allowNew;
  final L10n l;
  const _CodeDialog(
      {required this.item,
      required this.shifts,
      required this.allowNew,
      required this.l});
  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  late String _kind;
  late final TextEditingController _start;
  late final TextEditingController _end;

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _kind = item.kind == CodeKind.shift ? 'shift:${item.code}' : item.kind.name;
    _start = TextEditingController(
        text: item.hours == null ? '' : hhmm(item.hours!.startMin));
    _end = TextEditingController(
        text: item.hours == null ? '' : hhmm(item.hours!.endMin));
  }

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  int? _minutes(String raw) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(raw.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final n = int.parse(m.group(2)!);
    return h < 24 && n < 60 ? h * 60 + n : null;
  }

  ImportCodeChoice? _choice() {
    if (_kind.startsWith('shift:')) {
      return ImportCodeChoice(CodeKind.shift, existingCode: _kind.substring(6));
    }
    if (_kind != 'new') {
      return _kind == 'undecided'
          ? null
          : ImportCodeChoice(CodeKind.values.byName(_kind));
    }
    final token = widget.item.text.trim();
    final start = _minutes(_start.text);
    final end = _minutes(_end.text);
    if (start == null ||
        end == null ||
        token.isEmpty ||
        CodeMapper.isCompound(token)) return null;
    return ImportCodeChoice(CodeKind.shift,
        shift: ShiftCode(
            code: token,
            label: widget.item.definition ?? token,
            startMin: start,
            endMin: end));
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    final choice = _choice();
    return AlertDialog(
        title: Text(widget.item.text),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (widget.item.definition != null) Text(widget.item.definition!),
          DropdownButtonFormField<String>(
              initialValue: _kind,
              isExpanded: true,
              items: [
                DropdownMenuItem(
                    value: 'undecided', child: Text(l.t('importAsUndecided'))),
                DropdownMenuItem(
                    value: 'leave', child: Text(l.t('importAsLeave'))),
                DropdownMenuItem(
                    value: 'dayOff', child: Text(l.t('importAsDayOff'))),
                DropdownMenuItem(
                    value: 'ignore', child: Text(l.t('importAsIgnore'))),
                for (final shift in widget.shifts)
                  DropdownMenuItem(
                      value: 'shift:${shift.code}', child: Text(shift.code)),
                if (widget.allowNew && !CodeMapper.isCompound(widget.item.text))
                  DropdownMenuItem(
                      value: 'new', child: Text(l.t('importNewShift'))),
              ],
              onChanged: (value) =>
                  setState(() => _kind = value ?? 'undecided')),
          if (_kind == 'new') ...[
            TextField(
                controller: _start,
                decoration: InputDecoration(labelText: l.t('importStarts')),
                onChanged: (_) => setState(() {})),
            TextField(
                controller: _end,
                decoration: InputDecoration(labelText: l.t('importEnds')),
                onChanged: (_) => setState(() {})),
          ],
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l.t('cancel'))),
          FilledButton(
              onPressed:
                  choice == null ? null : () => Navigator.pop(context, choice),
              child: Text(l.t('save'))),
        ]);
  }
}
