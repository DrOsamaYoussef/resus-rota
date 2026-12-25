/// Importing an old roster from a workbook.
///
/// The screen does three things and stops: it shows what the sheet says, it
/// asks about everything the sheet cannot prove (every code it does not define,
/// every name), and it opens the month as a draft. It never matches a name, it
/// never trusts the sheet's total column, and it will not open a month while a
/// question is still open.
library;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../import/code_mapper.dart';
import '../import/roster_import.dart';
import '../import/sheet_grid.dart';
import '../import/sheet_month.dart';
import '../import/xlsx_archive.dart';
import '../l10n/l10n.dart';
import '../model/model.dart';
import '../store/store.dart';
import 'month.dart';
import 'widgets.dart';

/// Asks for a workbook and opens the import for [year]/[month].
Future<void> importRosterFlow(
  BuildContext context,
  AppStore store,
  int year,
  int month,
) async {
  final config = store.config;
  if (config == null) return;
  final l = L10n.of(context);
  // file_selector, the Flutter team's own: one call, one file, and the bytes
  // read from it. file_picker was replaced because its Android module is
  // Kotlin with an AGP-9 assumption that never compiled here (D32).
  final group = XTypeGroup(label: 'xlsx', extensions: const ['xlsx']);
  final XFile? file = await openFile(acceptedTypeGroups: <XTypeGroup>[group]);
  if (file == null) return;
  final bytes = await file.readAsBytes();
  if (bytes.isEmpty) {
    _say(context, l.t('importFileError'));
    return;
  }
  XlsxArchive book;
  try {
    book = XlsxArchive.open(bytes);
  } on Object {
    _say(context, l.t('importFileError'));
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => ImportMonthPage(
      book: book,
      fileName: file.name,
      year: year,
      month: month,
    ),
  ));
}

void _say(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

class ImportMonthPage extends StatefulWidget {
  final XlsxArchive book;
  final String fileName;
  final int year;
  final int month;
  const ImportMonthPage({
    super.key,
    required this.book,
    required this.fileName,
    required this.year,
    required this.month,
  });

  @override
  State<ImportMonthPage> createState() => _ImportMonthPageState();
}

class _ImportMonthPageState extends State<ImportMonthPage> {
  int _sheet = 0;
  SheetGrid? _grid;
  RosterImport? _read;
  CodeMap? _codes;

  /// Who owns a sheet row, by the row's index in the sheet. Empty until a
  /// person says; nothing is filled in from a name that looks close.
  final Map<int, String> _owners = {};

  DepartmentConfig? get _config => AppScope.of(context).config;

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The department is read through the store, so the first read waits for the
    // inherited widget rather than reaching for it in initState.
    if (_started) return;
    // The latch is set only once there is a department to read. Set before the
    // read, a page that first built without one spent the latch on nothing and
    // never read its sheet: the trap was `_started = true;` ahead of a
    // _selectSheet that returns early on a null config.
    if (_config == null) return;
    _started = true;
    _selectSheet(0);
  }

  /// The tabs whose name is this month. Two of them is a question, not a
  /// choice: a file carrying JANURARY and JANUARY built its month from whichever
  /// came first, in silence.
  List<int> get _matchingSheets => sheetsMatchingMonth(
      [for (final part in widget.book.sheets) part.name], widget.month);

  void _selectSheet(int index) {
    final book = widget.book;
    final config = _config;
    if (config == null) return;
    final part = book.sheets[index];
    final xml = book.sheetXml(part);
    if (xml == null) {
      setState(() {
        _sheet = index;
        _grid = null;
        _read = null;
        _codes = null;
      });
      return;
    }
    final grid = SheetGrid.parse(xml,
        sharedStrings: book.sharedStrings, fillByStyle: book.fillByStyle);
    final read = RosterReader.read(
      grid: grid,
      config: config,
      year: widget.year,
      month: widget.month,
    );
    setState(() {
      _sheet = index;
      _grid = grid;
      _codes = read.codes;
      _read = read;
    });
  }

  /// Re-reads the sheet with the decisions made so far, so the counts, the cover
  /// and the leave ranges on screen are always what the decisions produce.
  void _rebuild() {
    final config = _config;
    final grid = _grid;
    final codes = _codes;
    if (config == null || grid == null || codes == null) return;
    final read = RosterReader.read(
      grid: grid,
      config: config,
      year: widget.year,
      month: widget.month,
      codes: codes,
    );
    final byId = {for (final d in config.doctors) d.id: d};
    final rows = [
      for (final r in read.rows)
        r.withDoctor(_owners[r.row], target: byId[_owners[r.row]]?.targetShifts),
    ];
    setState(() {
      _read = RosterImport(
        config: read.config,
        year: read.year,
        month: read.month,
        daysInMonth: read.daysInMonth,
        dayColumns: read.dayColumns,
        rows: rows,
        coverDiffs: read.coverDiffs,
        headerLines: read.headerLines,
        legend: read.legend,
        codes: read.codes,
        hospitalLine: read.hospitalLine,
        problems: read.problems,
        warnings: read.warnings,
      );
    });
  }

  Future<void> _open(AppStore store, L10n l) async {
    final read = _read;
    if (read == null || !read.ready) return;
    final month = read.toSchedule();
    await store.saveMonthForActive(month);
    if (!mounted) return;
    _say(context, l.t('importOpened'));
    await Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => MonthPage(schedule: month)));
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final store = AppScope.of(context);
    final config = store.config;
    final read = _read;
    final codes = _codes;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall;

    if (config == null) {
      return Scaffold(appBar: titledBar(context, title: l.t('importRoster')));
    }

    return Scaffold(
      appBar: titledBar(context, title: l.t('importRoster'), actions: [
        // The rule is right: a month is not opened while a code or a name is
        // still undecided. The silence was not. The top action now says the
        // same sentence the button below it carries, in the app's own words,
        // instead of looking live and doing nothing.
        TextButton(
          onPressed: () {
            if (read != null && read.ready) {
              _open(store, l);
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(l.t('importNeedDecisions'))));
            }
          },
          child: Text(l.t('importOpen')),
        ),
      ]),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Text(widget.fileName, style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          // The sheet is chosen by its tab name, exactly as the file spells it.
          DropdownButtonFormField<int>(
            initialValue: _sheet,
            decoration: InputDecoration(
                labelText: l.t('importSheet'),
                border: const OutlineInputBorder()),
            items: [
              for (var i = 0; i < widget.book.sheets.length; i++)
                DropdownMenuItem(value: i, child: Text(widget.book.sheets[i].name)),
            ],
            onChanged: (i) {
              if (i == null) return;
              _owners.clear();
              _selectSheet(i);
            },
          ),
          if (_matchingSheets.length > 1) ...[
            const SizedBox(height: 10),
            Text(
              l
                  .t('importSheetAmbiguous')
                  .replaceAll('{count}', '${_matchingSheets.length}'),
              style: muted,
            ),
          ],
          if (read == null) ...[
            const SizedBox(height: 14),
            Text(l.t('importFileError'), style: muted),
          ] else ...[
            if (read.problems.isNotEmpty) ...[
              const SizedBox(height: 14),
              _ProblemsCard(
                  title: l.t('importProblems'),
                  items: [for (final p in read.problems) _problemLine(l, p)],
                  severe: true),
            ],
            if (read.warnings.isNotEmpty) ...[
              const SizedBox(height: 14),
              _ProblemsCard(
                  title: l.t('importWarnings'),
                  items: [for (final p in read.warnings) _problemLine(l, p)],
                  severe: false),
            ],
            if (read.headerLines.isNotEmpty) ...[
              const SizedBox(height: 14),
              _Card(
                title: l.t('importHeaderTitle'),
                children: [
                  for (final line in read.headerLines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(line, style: theme.textTheme.bodyMedium),
                    ),
                ],
              ),
            ],
            if (codes != null && codes.decisions.isNotEmpty) ...[
              const SizedBox(height: 14),
              _Card(
                title: l.t('importCodesTitle'),
                children: [
                  for (final d in codes.decisions)
                    _CodeRow(
                      decision: d,
                      config: config,
                      l: l,
                      onDecide: (kind, code) {
                        codes.decide(d.text, kind, code: code);
                        _rebuild();
                      },
                    ),
                ],
              ),
            ],
            if (read.rows.isNotEmpty) ...[
              const SizedBox(height: 14),
              _Card(
                title: l.t('importNamesTitle'),
                children: [
                  for (final row in read.rows)
                    _NameRow(
                      row: row,
                      config: config,
                      l: l,
                      onPick: (id) {
                        if (id == null) {
                          _owners.remove(row.row);
                        } else {
                          _owners[row.row] = id;
                        }
                        _rebuild();
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            _Card(
              title: l.t('importCoverTitle'),
              children: [
                Text(
                    '${l.t('required')}: ${read.requirement} - '
                    '${l.t('importCounted')}: ${read.placed}',
                    style: theme.textTheme.bodyMedium),
                const SizedBox(height: 6),
                for (final diff in read.coverDiffs.take(40))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '${l.weekday(diff.weekday)} - ${diff.code}: '
                      '${l.t('importRule')} ${diff.rule} / '
                      '${l.t('importCounted')} ${diff.sheet}',
                      style: muted,
                    ),
                  ),
              ],
            ),
            if (read.leaveByDoctor().isNotEmpty) ...[
              const SizedBox(height: 14),
              _Card(
                title: l.t('importLeaveFound'),
                children: [
                  for (final entry in read.leaveByDoctor().entries)
                    for (final range in entry.value)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          '${_doctorName(config, entry.key)}: '
                          '${l.dateKeyLabel(range.from)} - '
                          '${l.dateKeyLabel(range.to)}'
                          '${range.type.isEmpty ? '' : ' (${range.type})'}',
                          style: muted,
                        ),
                      ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: read.ready && _matchingSheets.length <= 1
                  ? () => _open(store, l)
                  : null,
              child: Text(read.ready
                  ? l.t('importOpen')
                  : l.t('importNeedDecisions')),
            ),
          ],
        ],
      ),
    );
  }

  static String _doctorName(DepartmentConfig config, String id) {
    for (final d in config.doctors) {
      if (d.id == id) return d.name;
    }
    return id;
  }

  static String _problemLine(L10n l, ImportProblem p) {
    final base = l.t('importP_${p.key}');
    final parts = <String>[base];
    if (p.detail != null && p.detail!.isNotEmpty) parts.add('(${p.detail})');
    if (p.row != null) parts.add('#${p.row! + 1}');
    return parts.join(' ');
  }
}

class _Card extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Card({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _ProblemsCard extends StatelessWidget {
  final String title;
  final List<String> items;
  final bool severe;
  const _ProblemsCard(
      {required this.title, required this.items, required this.severe});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colour = severe ? theme.colorScheme.error : theme.colorScheme.tertiary;
    return Card(
      color: colour.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: theme.textTheme.titleSmall?.copyWith(color: colour)),
            const SizedBox(height: 6),
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(item, style: theme.textTheme.bodySmall),
              ),
          ],
        ),
      ),
    );
  }
}

/// One code the sheet used, and what it is.
class _CodeRow extends StatelessWidget {
  final CodeDecision decision;
  final DepartmentConfig config;
  final L10n l;
  final void Function(CodeKind kind, String? code) onDecide;
  const _CodeRow({
    required this.decision,
    required this.config,
    required this.l,
    required this.onDecide,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = decision.kind == CodeKind.shift
        ? 'shift:${decision.code}'
        : decision.kind.name;
    final note = switch (decision.reasonKey) {
      'codeKnown' => l.t('importCodeKnown'),
      'codeFromLegend' =>
        '${l.t('importCodeFromLegend')}: ${decision.definition ?? ''}',
      _ => l.t('importCodeUnknown'),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: Text(decision.text,
                style: theme.textTheme.titleSmall, overflow: TextOverflow.clip),
          ),
          SizedBox(
            width: 40,
            child: Text('x${decision.cells}', style: theme.textTheme.bodySmall),
          ),
          Expanded(
            child: Text(note, style: theme.textTheme.bodySmall),
          ),
          const SizedBox(width: 8),
          DropdownButton<String>(
            value: value,
            items: [
              DropdownMenuItem(
                  value: 'undecided', child: Text(l.t('importAsUndecided'))),
              for (final s in config.shiftCodes)
                DropdownMenuItem(
                    value: 'shift:${s.code}',
                    child: Text('${l.t('importAsShift')} ${s.code}')),
              DropdownMenuItem(
                  value: 'leave', child: Text(l.t('importAsLeave'))),
              DropdownMenuItem(
                  value: 'dayOff', child: Text(l.t('importAsDayOff'))),
              DropdownMenuItem(
                  value: 'ignore', child: Text(l.t('importAsIgnore'))),
            ],
            onChanged: (v) {
              if (v == null) return;
              if (v.startsWith('shift:')) {
                onDecide(CodeKind.shift, v.substring(6));
              } else {
                onDecide(CodeKind.values.firstWhere((k) => k.name == v), null);
              }
            },
          ),
        ],
      ),
    );
  }
}

/// One name on the sheet, and who it is.
class _NameRow extends StatelessWidget {
  final ImportRow row;
  final DepartmentConfig config;
  final L10n l;
  final void Function(String? doctorId) onPick;
  const _NameRow(
      {required this.row, required this.config, required this.l, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final suggested = row.suggestedDoctorId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row.rawName, style: theme.textTheme.bodyMedium),
                Text(
                  '${row.countedShifts} ${l.t('importShiftsWord')}'
                  '${row.sheetNumber == null ? '' : ' - ${l.t('importSheetNumber')} ${row.sheetNumber}'}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          DropdownButton<String?>(
            value: row.doctorId,
            hint: Text(l.t('importNotInDepartment')),
            items: [
              DropdownMenuItem<String?>(
                  value: null, child: Text(l.t('importNotInDepartment'))),
              for (final d in config.doctors)
                DropdownMenuItem<String?>(
                  value: d.id,
                  child: Text(d.id == suggested ? '${d.name} *' : d.name),
                ),
            ],
            onChanged: onPick,
          ),
        ],
      ),
    );
  }
}
