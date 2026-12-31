import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../engine/feasibility.dart';
import '../l10n/l10n.dart';
import '../model/invitation.dart';
import '../model/model.dart';
import '../store/store.dart';
import 'import_month.dart';
import 'widgets.dart';

/// The department setup: shifts, coverage, rules, doctors. Everything a
/// non-technical head of department fills in, and nothing else.
class SetupPage extends StatefulWidget {
  /// True when the page is shown inside a tab of the shell rather than pushed
  /// as a page of its own. The shell already draws the app bar, so an embedded
  /// page draws the five-tab strip and the editors and nothing above them.
  final bool embedded;

  /// The month the shell is showing. The coverage tab's arithmetic is about a
  /// month, so it reads the one on screen and never the calendar's.
  final DateTime? month;

  const SetupPage({super.key, this.embedded = false, this.month});

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  DepartmentConfig? _draft;

  /// The revision this page last took from the store. When the store moves
  /// without this page (an accepted leave, an approval), the draft is stale and
  /// the rows show the old numbers until the app is reloaded; comparing the
  /// revision is what makes the page follow the store instead.
  int? _seenRevision;

  DepartmentConfig get draft => _draft!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stored = AppScope.of(context).config;
    if (_draft == null) {
      _draft = stored ?? _starterConfig();
      _seenRevision = _draft!.revision;
      return;
    }
    if (stored != null &&
        stored.id == _draft!.id &&
        stored.revision != _seenRevision) {
      // Every edit on this page is saved as it is made, so the stored copy is
      // never behind a change made here: it is newer only when something else
      // wrote it.
      _draft = stored;
      _seenRevision = stored.revision;
    }
  }

  void _update(DepartmentConfig next) {
    setState(() => _draft = next);
    AppScope.of(context).saveConfig(next);
  }

  /// The import door, the same one the month screen carries. A workbook is the
  /// other way a month arrives, and a head who is already in the department's
  /// room should not have to leave it to use it. The month is the one the shell
  /// is showing when it passed one, and today's otherwise.
  Future<void> _import() async {
    final store = AppScope.of(context);
    final month = widget.month ?? DateTime.now();
    await importRosterFlow(context, store, month.year, month.month);
  }

  static DepartmentConfig _starterConfig() => DepartmentConfig(
        // Unique per department, not a constant: two departments must never
        // share an id, because an account keys its departments by it.
        id: 'dept-${DateTime.now().microsecondsSinceEpoch}',
        // Empty until the head names them: a department with no name and no
        // hospital is not a department the sheet can be headed with.
        name: '',
        hospital: '',
        // The starter values are marked as such until the head replaces them.
        isStarter: true,
        coverage: const {
          1: ['A', 'B', 'C'],
          2: ['A', 'B', 'C'],
          3: ['A', 'B', 'C'],
          4: ['A', 'B', 'C'],
          5: ['A', 'B', 'C'],
          6: ['A', 'B', 'C'],
          7: ['A', 'B', 'C'],
        },
        shiftCodes: const [
          ShiftCode(code: 'A', label: 'Morning', startMin: 7 * 60, endMin: 15 * 60),
          ShiftCode(code: 'B', label: 'Evening', startMin: 15 * 60, endMin: 23 * 60),
          ShiftCode(code: 'C', label: 'Night', startMin: 23 * 60, endMin: 7 * 60),
        ],
        doctors: const [],
      );

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final strip = TabBar(
      // Five tabs on one row: each label shrinks to fit rather than
      // running off the edge where the last one is cut in half.
      isScrollable: false,
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      labelStyle:
          Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 12),
      unselectedLabelStyle:
          Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 12),
      tabs: [
        for (final key in const [
          'department',
          'shifts',
          'coverage',
          'rules',
          'doctors'
        ])
          Tab(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(l.t(key)),
            ),
          ),
      ],
    );
    final views = TabBarView(
      children: [
        _DepartmentTab(
            config: draft,
            onChanged: _update,
            onSave: () async {
              await AppScope.of(context).saveConfig(draft);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(L10n.of(context).t('departmentSaved'))));
            }),
        _ShiftsTab(config: draft, onChanged: _update),
        _CoverageTab(config: draft, onChanged: _update, month: widget.month),
        _RulesTab(config: draft, onChanged: _update),
        _DoctorsTab(config: draft, onChanged: _update),
      ],
    );
    if (widget.embedded) {
      // Inside the shell's Department tab: the shell owns the app bar, so this
      // is the tab strip and the editors, with no second app bar above them.
      return DefaultTabController(
        length: 5,
        child: Column(
          children: [
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: LayoutBuilder(builder: (context, constraints) {
                // The import door travels with the department's room: the shell
                // owns the app bar here, so the strip carries it.
                //
                // A narrow phone has no room for a tooltip and no hover to raise
                // one, so an icon with no word is a door nobody opens: under 500
                // the door prints its own label on a row beneath the strip. His
                // word, 26 December 2026: a label under a twenty-pixel icon is
                // not a fix; a text row of its own is.
                if (constraints.maxWidth >= 500) {
                  return Row(
                    children: [
                      Expanded(child: strip),
                      IconButton(
                        key: const Key('import-roster-setup'),
                        tooltip: l.t('importRoster'),
                        icon: const Icon(Icons.upload_file, size: 20),
                        onPressed: _import,
                      ),
                    ],
                  );
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    strip,
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        key: const Key('import-roster-setup'),
                        onPressed: _import,
                        icon: const Icon(Icons.upload_file, size: 18),
                        label: Text(l.t('importRoster')),
                      ),
                    ),
                  ],
                );
              }),
            ),
            Expanded(child: views),
          ],
        ),
      );
    }
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l.t('setup'), maxLines: 2, softWrap: true,
              overflow: TextOverflow.visible),
          toolbarHeight: 68,
          // Item 2: the two paths are one store with two doors. This is the
          // door to the guided path from the full one; it opens the same
          // department the page is editing, so nothing is copied and nothing
          // is re-entered.
          //
          // 26 Dec 2026: two text buttons and a two-line title do not fit a
          // phone's app bar. At 400 px the row overflowed by 85 px, and the
          // screen that holds the doctors, the shifts and the rules was the one
          // overflowing. On a narrow window the two doors move into one menu:
          // the same two doors, reachable, and nothing runs off the edge.
          actions: MediaQuery.of(context).size.width < 480
              ? [
                  PopupMenuButton<String>(
                    key: const Key('setup-overflow'),
                    tooltip: l.t('setup'),
                    onSelected: (choice) {
                      if (choice == 'import') _import();
                      if (choice == 'guided') {
                        Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) =>
                                GuidedSetupPage(month: widget.month)));
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                          value: 'import', child: Text(l.t('importRoster'))),
                      PopupMenuItem(
                          value: 'guided', child: Text(l.t('guidedMode'))),
                    ],
                  ),
                ]
              : [
                  TextButton(
                    key: const Key('import-roster-setup'),
                    onPressed: _import,
                    child: Text(l.t('importRoster')),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => GuidedSetupPage(month: widget.month))),
                    child: Text(l.t('guidedMode')),
                  ),
                ],
          bottom: strip,
        ),
        body: views,
      ),
    );
  }
}

class _ShiftsTab extends StatelessWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  const _ShiftsTab({required this.config, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        for (final shift in config.shiftCodes)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: ListTile(
                title:
                    Text(l.isolateDigits('${shift.code}  ·  ${shift.timeRange}')),
                subtitle: Text(l.isolateDigits(
                    '${shift.label.isEmpty ? '' : '${l.shiftLabel(shift.label)} · '}'
                    '${l.digits('${shift.durationMinutes ~/ 60}h')}'
                    '${config.isNightShift(shift.code) ? ' · ${l.t('nightWord')}' : ''}')),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () async {
                        final edited = await _editShift(context, shift);
                        if (edited == null) return;
                        onChanged(config.copyWith(shiftCodes: [
                          for (final s in config.shiftCodes)
                            if (s.code == shift.code) edited else s,
                        ]));
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      // A shift code carries a month's cover with it, so the
                      // row asks first and names the code.
                      onPressed: () async {
                        final sure =
                            await _confirmDeleteShift(context, shift);
                        if (sure != true) return;
                        // The code's posts leave the cover in the same write:
                        // a shift removed from the list but left in the cover
                        // is a post with no time, counted in the requirement
                        // and impossible to fill.
                        onChanged(config.copyWith(
                          shiftCodes: config.shiftCodes
                              .where((s) => s.code != shift.code)
                              .toList(),
                          coverage: {
                            for (final entry in config.coverage.entries)
                              entry.key: [
                                for (final c in entry.value)
                                  if (c != shift.code) c
                              ],
                          },
                          dayCover: {
                            for (final entry in config.dayCover.entries)
                              entry.key: [
                                for (final c in entry.value)
                                  if (c != shift.code) c
                              ],
                          },
                        ));
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        FilledButton.icon(
          icon: const Icon(Icons.add, size: 18),
          label: Text(l.t('addShift')),
          onPressed: () async {
            // A new shift starts from the department's own first code when it
            // has one, and from 07:00-15:00 only when it has none.
            final first =
                config.shiftCodes.isEmpty ? null : config.shiftCodes.first;
            final created = await _editShift(
                context,
                ShiftCode(
                    code: '',
                    startMin: first?.startMin ?? 7 * 60,
                    endMin: first?.endMin ?? 15 * 60));
            if (created == null) return;
            onChanged(config.copyWith(
                shiftCodes: [...config.shiftCodes, created]));
          },
        ),
      ],
    );
  }

  Future<ShiftCode?> _editShift(BuildContext context, ShiftCode shift) async {
    final code = TextEditingController(text: shift.code);
    final label = TextEditingController(text: shift.label);
    // A new shift starts at its own times, never the previous one's.
    final start = TextEditingController(text: hhmm(shift.startMin));
    final end = TextEditingController(text: hhmm(shift.endMin));
    var kind = shift.kind;
    var distributable = shift.distributable;
    return showDialog<ShiftCode>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(L10n.of(context).t('shifts')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: code,
                decoration: InputDecoration(labelText: L10n.of(context).t('code'))),
            const SizedBox(height: 10),
            TextField(
                controller: label,
                decoration: InputDecoration(labelText: L10n.of(context).t('name'))),
            const SizedBox(height: 10),
            StatefulBuilder(
              builder: (context, setLocal) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Rules 19 and 20: what kind of shift this is. Only a clinical
                  // shift covers a day; the others fill a cell and count in the
                  // month's number.
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 2),
                      child: Text(L10n.of(context).t('shiftKind'),
                          style: Theme.of(context).textTheme.bodySmall),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final k in const [
                        'clinical',
                        'supervision',
                        'administrative',
                        'educational'
                      ])
                        ChoiceChip(
                          label: Text(L10n.of(context).t('kind_$k')),
                          selected: kind == k,
                          onSelected: (_) => setLocal(() => kind = k),
                        ),
                    ],
                  ),
                  // Rule 33: this code may carry a surplus post. A code without
                  // the flag never appears in the surplus order.
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(L10n.of(context).t('distributable')),
                    // The switch's own default is off, so the line under it has
                    // to say what off does, not only what on does: a head who
                    // leaves it as it came loses the surplus and finishes the
                    // month under the numbers.
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(L10n.of(context).t('distributableHint'),
                            style: Theme.of(context).textTheme.bodySmall),
                        const SizedBox(height: 2),
                        Text(L10n.of(context).t('distributableOffHint'),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                    color: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.color
                                        ?.withValues(alpha: 0.7))),
                      ],
                    ),
                    value: distributable,
                    onChanged: (v) => setLocal(() => distributable = v),
                  ),
                ],
              ),
            ),
            // A supervision shift has no hours, so it asks for none: the kind
            // is the one control and the times follow from it.
            if (kind != 'supervision')
              Row(
                children: [
                  Expanded(
                    child: TextField(
                        controller: start,
                        decoration: InputDecoration(
                            labelText: L10n.of(context).t('start'))),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                        controller: end,
                        decoration: InputDecoration(
                            labelText: L10n.of(context).t('end'))),
                  ),
                ],
              ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(L10n.of(context).t('cancel'))),
          FilledButton(
            onPressed: () {
              final c = code.text.trim();
              if (c.isEmpty) return;
              Navigator.pop(
                context,
                ShiftCode(
                  code: c,
                  label: label.text.trim(),
                  startMin: _minutes(start.text, shift.startMin),
                  endMin: _minutes(end.text, shift.endMin),
                  // The switch is gone, the field is not: ShiftCode.night
                  // still exists and the dialog still writes it, so it must
                  // pass through what was stored. Deleting the argument would
                  // write night:false on every save and silently turn a stored
                  // night code into a non-night.
                  night: shift.night,
                  noHours: kind == 'supervision',
                  kind: kind,
                  distributable: distributable,
                ),
              );
            },
            child: Text(L10n.of(context).t('save')),
          ),
        ],
      ),
    );
  }

  int _minutes(String raw, int fallback) {
    try {
      return parseHhmm(raw.trim());
    } catch (_) {
      return fallback;
    }
  }
}

/// The department's own identity: the name and the hospital. Both are printed on
/// every page of the official sheet, so neither is optional in practice.
class _DepartmentTab extends StatefulWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  const _DepartmentTab(
      {required this.config,
      required this.onChanged,
      required this.onSave});
  final VoidCallback onSave;

  @override
  State<_DepartmentTab> createState() => _DepartmentTabState();
}

/// What is missing, named. "Set both" left the reader looking at a field that
/// already reads as filled - the department's own name is shown as a hint in
/// the same grey a value would use - so the sentence says which field is
/// empty instead of counting them.
String _missingSentence(L10n l, bool nameMissing, bool hospitalMissing) {
  if (nameMissing && hospitalMissing) return l.t('needNameAndHospital');
  if (nameMissing) return l.t('needName');
  return l.t('needHospital');
}

class _DepartmentTabState extends State<_DepartmentTab> {
  late final TextEditingController _name =
      TextEditingController(text: widget.config.name);
  late final TextEditingController _hospital =
      TextEditingController(text: widget.config.hospital);
  late final TextEditingController _headName =
      TextEditingController(text: widget.config.headName);
  late final TextEditingController _headTitle =
      TextEditingController(text: widget.config.headTitle);
  // Rule 60: the two lines the printed page signs with, in the department's own
  // words, with the words it ships with shown as the value to edit.
  late final TextEditingController _chiefSignature =
      TextEditingController(text: widget.config.chiefSignature);
  late final TextEditingController _directorSignature =
      TextEditingController(text: widget.config.directorSignature);
  // Rule 60: the name above the second signature line. The first line signs
  // with the head's own name, which the department already carries.
  late final TextEditingController _directorName =
      TextEditingController(text: widget.config.directorName);

  @override
  void dispose() {
    _name.dispose();
    _hospital.dispose();
    _headName.dispose();
    _headTitle.dispose();
    _chiefSignature.dispose();
    _directorSignature.dispose();
    _directorName.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final nameMissing = widget.config.name.trim().isEmpty;
    final hospitalMissing = widget.config.hospital.trim().isEmpty;
    final missing = nameMissing || hospitalMissing;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        // The notice keeps its place in the list whether or not it has anything
        // to say. Taking it out of the list would shift every field below it up
        // by one, and the field being typed into would be rebuilt mid-word: a
        // new element, a new focus node, and the browser drops the caret after
        // the first character.
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Visibility(
            // The row keeps its height when it has nothing to say. Collapsing
            // it moved every field under it up by the notice's height, so a
            // field could slide out from under the finger that was typing in
            // it - the very thing the comment above promised would not happen.
            visible: missing,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 18, color: p.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(_missingSentence(l, nameMissing, hospitalMissing),
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: p.warning)),
                ),
              ],
            ),
          ),
        ),
        _Field(
          label: l.t('department'),
          hint: l.t('departmentHint'),
          controller: _name,
          onChanged: (v) =>
              widget.onChanged(widget.config.copyWith(name: v.trim())),
        ),
        const SizedBox(height: 18),
        _Field(
          label: l.t('hospital'),
          hint: l.t('hospitalHint'),
          controller: _hospital,
          onChanged: (v) =>
              widget.onChanged(widget.config.copyWith(hospital: v.trim())),
        ),
        const SizedBox(height: 18),
        // The head's own identity: the only name an approval is ever recorded
        // under, and the name the printed sheet signs with.
        _Field(
          label: l.t('headName'),
          controller: _headName,
          onChanged: (v) =>
              widget.onChanged(widget.config.copyWith(headName: v.trim())),
        ),
        const SizedBox(height: 18),
        _Field(
          label: l.t('headTitle'),
          controller: _headTitle,
          onChanged: (v) =>
              widget.onChanged(widget.config.copyWith(headTitle: v.trim())),
        ),
        const SizedBox(height: 18),
        // The two signature lines under the grid. They are the department's
        // words: the page prints what is typed here and nothing when a line is
        // left empty.
        _Field(
          label: l.t('chiefSignature'),
          hint: l.t('signatureHint'),
          controller: _chiefSignature,
          onChanged: (v) => widget.onChanged(
              widget.config.copyWith(chiefSignature: v.trim())),
        ),
        const SizedBox(height: 18),
        _Field(
          label: l.t('directorName'),
          hint: l.t('directorNameHint'),
          controller: _directorName,
          onChanged: (v) =>
              widget.onChanged(widget.config.copyWith(directorName: v.trim())),
        ),
        const SizedBox(height: 18),
        _Field(
          label: l.t('directorSignature'),
          hint: l.t('signatureHint'),
          controller: _directorSignature,
          onChanged: (v) => widget.onChanged(
              widget.config.copyWith(directorSignature: v.trim())),
        ),
        const SizedBox(height: 22),
        // Saving is visible and says it saved, rather than happening silently
        // while the head wonders whether the page took his typing.
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            onPressed: widget.onSave,
            icon: const Icon(Icons.save_outlined, size: 18),
            label: Text(l.t('saveDepartment')),
          ),
        ),
      ],
    );
  }
}

/// A label with its field under it. The label sits above the box, never on its
/// edge, so a head reading the screen never sees a label half outside a field.
class _Field extends StatelessWidget {
  final String label;
  final String? hint;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  const _Field({
    required this.label,
    this.hint,
    required this.controller,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style:
                Theme.of(context).textTheme.labelLarge?.copyWith(color: p.muted)),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: hint,
            // A hint is not a value. The department's own name is hinted with
            // the very name a department would carry, so in the value's colour
            // and weight it read as already filled and the Next button looked
            // broken. Italic and muted, it reads as an example.
            hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: p.muted,
                  fontStyle: FontStyle.italic,
                ),
            border: const OutlineInputBorder(),
          ),
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _CoverageTab extends StatelessWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  final DateTime? month;
  const _CoverageTab(
      {required this.config, required this.onChanged, this.month});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    // The month on screen, not the calendar's: a head working January must not
    // read December's arithmetic.
    final shown = month ?? DateTime.now();
    // The app's own pre-build check, the one the Today card warns with and
    // Generate runs, so this line cannot disagree with either. Since the
    // fallback places every extra down its three stages, a cover that asks for
    // more than the numbers add up to is the normal case, not a warning. The
    // warning colour is kept for what the fallback cannot close: a day with
    // more posts than doctors who may work it, or a code with more posts than
    // doctors who may take it.
    final report = Feasibility(config).check(shown.year, shown.month);
    final owed = report.capacity;
    final posts = report.requirement;
    // A cover the numbers cannot reach is the normal case and not a warning -
    // the fallback places every extra - but numbers that add up to nothing are
    // not the normal case: they build a month with every post empty and the
    // page said the department was complete. Zero is a blocker, a shortfall is
    // not.
    final blocked = report.issues
        .where((i) => i.kind != 'capacity' || report.capacity <= 0)
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Text(l.t('coverage'), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(l.isolateDigits('${config.postsPerWeek()} ${l.t('postsPerWeek')}'),
            style: Theme.of(context).textTheme.bodySmall),
        // Shown whenever the month has a post, not only when the numbers are
        // above zero: a department whose numbers are all zero used to draw
        // nothing here at all, which is how "complete" and 0 shifts could sit
        // on the same screen.
        if (posts > 0) ...[
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                  blocked.isNotEmpty
                      ? Icons.error_outline
                      : Icons.info_outline,
                  size: 18,
                  color: blocked.isNotEmpty ? p.warning : p.muted),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l
                          .t('coverArithmetic')
                          .replaceAll('{posts}', l.digits('$posts'))
                          .replaceAll('{month}', l.month(shown.month))
                          .replaceAll('{owed}', l.digits('$owed')),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: blocked.isNotEmpty ? p.warning : p.muted),
                    ),
                    if (owed > posts)
                      Text(
                        l
                            .t(owed - posts == 1
                                ? 'coverSurplusGapOne'
                                : 'coverSurplusGap')
                            .replaceAll('{extra}', l.digits('${owed - posts}')),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color:
                                blocked.isNotEmpty ? p.warning : p.muted),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
        // The surplus switch lives here, next to the codes it applies to and
        // beside the line that says when it matters. It used to be two taps
        // deeper, inside a per-code edit dialog behind a pencil, which is why a
        // head could describe a month that could never be complete and never
        // find the control that would have fixed it.
        if (config.shiftCodes.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(l.t('distributable'),
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 2),
          Text(l.t('distributableHint'),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: p.muted)),
          const SizedBox(height: 2),
          Text(l.t('distributableOffHint'),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: p.muted)),
          for (final shift in config.shiftCodes)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(l.isolateDigits('${shift.code} · ${shift.label}')),
              value: shift.distributable,
              onChanged: (v) => onChanged(config.copyWith(shiftCodes: [
                for (final c in config.shiftCodes)
                  c.code == shift.code ? c.copyWith(distributable: v) : c,
              ])),
            ),
          const SizedBox(height: 12),
        ],
        const SizedBox(height: 12),
        for (var weekday = 1; weekday <= 7; weekday++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.weekday(weekday),
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final shift in config.shiftCodes)
                          _CountStepper(
                            code: shift.code,
                            count: config.weekdayCover(weekday)
                                .where((c) => c == shift.code)
                                .length,
                            onChanged: (value) {
                              final posts = [
                                ...config.weekdayCover(weekday)
                                    .where((c) => c != shift.code)
                              ];
                              for (var i = 0; i < value; i++) {
                                posts.add(shift.code);
                              }
                              onChanged(config.copyWith(coverage: {
                                ...config.coverage,
                                weekday: posts,
                              }));
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        _DayCoverCard(config: config, onChanged: onChanged),
      ],
    );
  }
}

/// Rule 21: a day may set its own posts. This card is the only place a head
/// sets one, and it lists every day in the current month that has its own cover
/// so an exception is always visible rather than remembered.
class _DayCoverCard extends StatelessWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  const _DayCoverCard({required this.config, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final now = DateTime.now();
    final overridden = config.dayCoversIn(now.year, now.month);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('dayCover'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(l.t('dayCoverNote'),
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            if (overridden.isEmpty)
              Text(l.t('dayCoverNone'),
                  style: Theme.of(context).textTheme.bodySmall)
            else
              for (final key in overridden)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(key),
                  subtitle:
                      Text(_summary(config.dayCover[key] ?? const <String>[])),
                  trailing: IconButton(
                    tooltip: l.t('delete'),
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => onChanged(
                        config.withDayCover(DateTime.parse(key), null)),
                  ),
                ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                icon: const Icon(Icons.add, size: 18),
                label: Text(l.t('dayCoverAdd')),
                onPressed: () => _setDay(context, now),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _summary(List<String> codes) {
    final counts = <String, int>{};
    for (final c in codes) {
      counts[c] = (counts[c] ?? 0) + 1;
    }
    return counts.entries
        .map((e) => e.value > 1 ? '${e.key} x${e.value}' : e.key)
        .join(' \u00b7 ');
  }

  Future<void> _setDay(BuildContext context, DateTime month) async {
    final l = L10n.of(context);
    final chosen = await showDatePicker(
      context: context,
      initialDate: DateTime(month.year, month.month, 1),
      firstDate: DateTime(month.year, month.month, 1),
      lastDate: DateTime(month.year, month.month + 1, 0),
    );
    if (chosen == null || !context.mounted) return;
    // Start from what that day asks for now: its own cover, or its weekday's.
    final codes = <String>[...config.postsFor(chosen)];
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
        scrollable: true,
          title: Text(dateKey(chosen)),
          content: SingleChildScrollView(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final shift in config.shiftCodes)
                  FilterChip(
                    label: Text(shift.code),
                    selected: codes.contains(shift.code),
                    onSelected: (on) => setLocal(() {
                      if (on) {
                        codes.add(shift.code);
                      } else {
                        codes.remove(shift.code);
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l.t('cancel')),
            ),
            FilledButton(
              onPressed: () {
                onChanged(config.withDayCover(chosen, codes));
                Navigator.of(ctx).pop();
              },
              child: Text(l.t('save')),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountStepper extends StatelessWidget {
  final String code;
  final int count;
  final ValueChanged<int> onChanged;
  const _CountStepper(
      {required this.code, required this.count, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final active = count > 0;
    final p = paletteOf(context);
    return Container(
      decoration: BoxDecoration(
        color: active ? p.accent.withValues(alpha: 0.10) : p.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: active ? p.accent : p.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove, size: 16),
            onPressed: count == 0 ? null : () => onChanged(count - 1),
          ),
          Text(l.isolateDigits('$code ×$count'),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: active ? p.accent : null)),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add, size: 16),
            onPressed: count >= 3 ? null : () => onChanged(count + 1),
          ),
        ],
      ),
    );
  }
}


/// A one-of-a-few pick, drawn by the app rather than by a ChoiceChip.
///
/// It is the same shape as the theme and language tiles, so the department's
/// picks look like the rest of the app's picks. (An earlier version of this
/// comment blamed a ChoiceChip that refused a real click on the web. That was
/// wrong: the click never landed, because the measurement that placed it was
/// off by forty pixels. ChoiceChip presses fine; this control is a look, not a
/// workaround.)
class PickChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const PickChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? p.accent : null,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
              color: selected ? p.accent : p.muted.withValues(alpha: 0.35)),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: selected ? Colors.white : null,
                fontWeight: selected ? FontWeight.w700 : null,
              ),
        ),
      ),
    );
  }
}

/// Rule 33 as the department amended it: one ranked list of shift-and-day
/// pairs, and the list is the whole decision. A pair that is not here takes no
/// surplus at all - which is how the department says "no extra on Tuesday" -
/// and there is no per-day maximum on top of it.
/// Rule 42: the department's night window.
///
/// Night governs the consecutive-night limit, the rest a night owes and the
/// night count in fairness, so it is a setting and not a constant. The window
/// has a default so a department is never blocked by it, but the card says when
/// nobody has chosen it: a fairness number computed on a default the head never
/// confirmed is a number about the code, not about the department. Confirming
/// the value, even by leaving it as it stands and touching one side, sets the
/// flag; nothing is pre-set on the head's behalf.
class _NightWindowCard extends StatelessWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  const _NightWindowCard({required this.config, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final rules = config.rules;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('nightWindow'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
                rules.nightWindowSet
                    ? l.t('nightWindowHint')
                    : l.t('nightWindowUnset'),
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            _NumberRule(
              label: l.t('nightStartsAt'),
              value: rules.nightStartMin ~/ 60,
              min: 0,
              max: 23,
              onChanged: (v) => onChanged(config.copyWith(
                  rules: rules.copyWith(
                      nightStartMin: v * 60, nightWindowSet: true))),
            ),
          ],
        ),
      ),
    );
  }
}

class _SurplusOrderCard extends StatefulWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  const _SurplusOrderCard({required this.config, required this.onChanged});

  @override
  State<_SurplusOrderCard> createState() => _SurplusOrderCardState();
}

class _SurplusOrderCardState extends State<_SurplusOrderCard> {
  String? _code;
  int _weekday = 1;

  List<ShiftCode> get _distributable =>
      [for (final c in widget.config.shiftCodes) if (c.distributable) c];

  void _write(List<SurplusRow> rows) => widget.onChanged(widget.config
      .copyWith(rules: widget.config.rules.copyWith(surplusOrder: rows)));

  void _add() {
    final code = _code ?? _distributable.first.code;
    final rows = List<SurplusRow>.from(widget.config.rules.surplusOrder)
      ..add(SurplusRow(code: code, weekday: _weekday));
    _write(rows);
  }

  void _remove(int at) {
    final rows = List<SurplusRow>.from(widget.config.rules.surplusOrder)
      ..removeAt(at);
    _write(rows);
  }

  void _move(int at, int delta) {
    final rows = List<SurplusRow>.from(widget.config.rules.surplusOrder);
    final to = at + delta;
    if (to < 0 || to >= rows.length) return;
    final row = rows.removeAt(at);
    rows.insert(to, row);
    _write(rows);
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final rows = widget.config.rules.surplusOrder;
    final codes = _distributable;
    final chosen = _code != null && codes.any((c) => c.code == _code)
        ? _code!
        : (codes.isEmpty ? null : codes.first.code);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.t('surplusOrder'),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(l.t('surplusOrderHint'),
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 10),
              if (rows.isEmpty)
                Text(l.t('surplusOrderNone'),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: p.muted))
              else
                for (var i = 0; i < rows.length; i++)
                  Row(
                    children: [
                      SizedBox(
                        width: 26,
                        child: Text(l.digits('${i + 1}.'),
                            style: Theme.of(context).textTheme.bodyMedium),
                      ),
                      Expanded(
                        child: Text(l.isolateDigits(
                            '${rows[i].code} · ${l.weekday(rows[i].weekday)}'),
                            style: Theme.of(context).textTheme.bodyMedium),
                      ),
                      IconButton(
                        tooltip: l.t('moveUp'),
                        visualDensity: VisualDensity.compact,
                        onPressed: i == 0 ? null : () => _move(i, -1),
                        icon: const Icon(Icons.arrow_upward, size: 18),
                      ),
                      IconButton(
                        tooltip: l.t('moveDown'),
                        visualDensity: VisualDensity.compact,
                        onPressed:
                            i == rows.length - 1 ? null : () => _move(i, 1),
                        icon: const Icon(Icons.arrow_downward, size: 18),
                      ),
                      IconButton(
                        tooltip: l.t('remove'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _remove(i),
                        icon: const Icon(Icons.close, size: 18),
                      ),
                    ],
                  ),
              const SizedBox(height: 8),
              if (codes.isEmpty)
                Text(l.t('surplusNoDistributable'),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: p.warning))
              else ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final c in codes)
                      PickChip(
                        label: c.code,
                        selected: chosen == c.code,
                        onTap: () => setState(() => _code = c.code),
                      ),
                    DropdownButton<int>(
                      value: _weekday,
                      underline: const SizedBox.shrink(),
                      items: [
                        for (var d = 1; d <= 7; d++)
                          DropdownMenuItem(value: d, child: Text(l.weekday(d))),
                      ],
                      onChanged: (v) => setState(() => _weekday = v ?? 1),
                    ),
                    OutlinedButton.icon(
                      onPressed: _add,
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(l.t('addRow')),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The order the cover posts are left empty in when a month cannot fill them
/// all. First in the list is left empty first; a code the list does not name
/// ranks after every code it does. An empty list leaves the document's own
/// default in force: nights are the last thing left empty.
class _PostPriorityCard extends StatefulWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  const _PostPriorityCard({required this.config, required this.onChanged});

  @override
  State<_PostPriorityCard> createState() => _PostPriorityCardState();
}

class _PostPriorityCardState extends State<_PostPriorityCard> {
  String? _code;

  List<ShiftCode> get _cover =>
      [for (final c in widget.config.shiftCodes) if (c.isClinical) c];

  void _write(List<String> codes) => widget.onChanged(widget.config
      .copyWith(rules: widget.config.rules.copyWith(emptyPostPriority: codes)));

  void _add(String code) {
    final codes = List<String>.from(widget.config.rules.emptyPostPriority);
    if (codes.contains(code)) return;
    codes.add(code);
    _write(codes);
  }

  void _remove(int at) {
    final codes = List<String>.from(widget.config.rules.emptyPostPriority)
      ..removeAt(at);
    _write(codes);
  }

  void _move(int at, int delta) {
    final codes = List<String>.from(widget.config.rules.emptyPostPriority);
    final to = at + delta;
    if (to < 0 || to >= codes.length) return;
    final code = codes.removeAt(at);
    codes.insert(to, code);
    _write(codes);
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final codes = widget.config.rules.emptyPostPriority;
    final cover = _cover;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.t('emptyPostPriority'),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(l.t('emptyPostPriorityHint'),
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 10),
              if (codes.isEmpty)
                Text(l.t('emptyPostPriorityNone'),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: p.muted))
              else
                for (var i = 0; i < codes.length; i++)
                  Row(
                    children: [
                      SizedBox(
                        width: 26,
                        child: Text(l.digits('${i + 1}.'),
                            style: Theme.of(context).textTheme.bodyMedium),
                      ),
                      Expanded(
                        child: Text(l.isolateDigits(codes[i]),
                            style: Theme.of(context).textTheme.bodyMedium),
                      ),
                      IconButton(
                        tooltip: l.t('moveUp'),
                        visualDensity: VisualDensity.compact,
                        onPressed: i == 0 ? null : () => _move(i, -1),
                        icon: const Icon(Icons.arrow_upward, size: 18),
                      ),
                      IconButton(
                        tooltip: l.t('moveDown'),
                        visualDensity: VisualDensity.compact,
                        onPressed:
                            i == codes.length - 1 ? null : () => _move(i, 1),
                        icon: const Icon(Icons.arrow_downward, size: 18),
                      ),
                      IconButton(
                        tooltip: l.t('remove'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _remove(i),
                        icon: const Icon(Icons.close, size: 18),
                      ),
                    ],
                  ),
              const SizedBox(height: 8),
              if (cover.isEmpty)
                Text(l.t('surplusNoDistributable'),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: p.warning))
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final c in cover)
                      PickChip(
                        label: c.code,
                        selected: false,
                        onTap: () => _add(c.code),
                      ),
                    OutlinedButton.icon(
                      onPressed: cover.isEmpty ? null : () => _add(cover.first.code),
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(l.t('addRow')),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Which weekday a week starts on. The grid and the week headers read it; the
/// department's week is not assumed to begin on Monday.
class _WeekStartCard extends StatelessWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  const _WeekStartCard({required this.config, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final start = config.rules.weekStart;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.t('weekStart'),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(l.t('weekStartHint'),
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var d = 1; d <= 7; d++)
                    PickChip(
                      label: l.weekday(d),
                      selected: start == d,
                      onTap: () => onChanged(config.copyWith(
                          rules: config.rules.copyWith(weekStart: d))),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RulesTab extends StatelessWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  const _RulesTab({required this.config, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final rules = config.rules;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        _LogoCard(config: config, onChanged: onChanged),
        const SizedBox(height: 6),
        _NumberRule(
          label: l.t('maxConsecutiveShifts'),
          value: rules.maxConsecutiveShifts,
          min: 1,
          max: 10,
          onChanged: (v) => onChanged(config.copyWith(
              rules: rules.copyWith(maxConsecutiveShifts: v))),
        ),
        // Rule 36 needs the department's own numbers: how far apart two
        // doctors may be on the weekend and holiday load, and how far apart on
        // any one code. Without them the rule can only be measured against a
        // constant typed into the code.
        // The key was hidden: no screen showed it, and it was the one that
        // decided whether a number written on a month survived the build. A
        // setting that changes a number the head reads on the month cannot stay
        // off the screen.
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.t('prorateTarget')),
          subtitle: Text(l.t('prorateTargetNote')),
          value: config.prorateTarget,
          onChanged: (v) => onChanged(config.copyWith(prorateTarget: v)),
        ),
        _NumberRule(
          label: l.t('fairnessTolerance'),
          value: rules.fairnessTolerance,
          min: 0,
          max: 10,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(fairnessTolerance: v))),
        ),
        _NumberRule(
          label: l.t('fairnessWindow'),
          value: rules.fairnessWindow,
          min: 0,
          max: 10,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(fairnessWindow: v))),
        ),
        // Rules 39 and 40: how long the engine may search for a month that
        // keeps the fairness numbers, and how many orders it may try. Both are
        // the department's numbers, not constants inside the engine, so both
        // are set here.
        _NumberRule(
          label: l.t('searchBudgetMinutes'),
          value: rules.searchBudgetMinutes,
          min: 1,
          max: 15,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(searchBudgetMinutes: v))),
        ),
        _NumberRule(
          label: l.t('searchBudgetAttempts'),
          value: rules.searchBudgetAttempts,
          min: 50,
          max: 1000,
          step: 50,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(searchBudgetAttempts: v))),
        ),
        _NumberRule(
          label: l.t('maxConsecutiveNights'),
          value: rules.maxConsecutiveNights,
          min: 1,
          max: 10,
          onChanged: (v) => onChanged(config.copyWith(
              rules: rules.copyWith(maxConsecutiveNights: v))),
        ),
        _NumberRule(
          label: l.t('minRestHours'),
          value: rules.minRestHours,
          min: 6,
          max: 24,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(minRestHours: v))),
        ),
        _NumberRule(
          label: l.t('lookBackDays'),
          value: rules.lookBackDays,
          min: 0,
          max: 15,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(lookBackDays: v))),
        ),
        // Rule 26's other half. The engine already sends this to the solver as
        // the share of the doctors who accept overtime, and until now no screen
        // could set it: the rule ran on whatever the stored default happened to
        // be. Unset reads as every accepter, which is what the engine does with
        // a missing value, so the first touch writes a number the head chose
        // rather than a number the code invented.
        _NumberRule(
          label: l.t('overtimeAcceptPercent'),
          value: rules.overtimeAcceptPercent ?? 100,
          min: 0,
          max: 100,
          onChanged: (v) => onChanged(config.copyWith(
              rules: rules.copyWith(overtimeAcceptPercent: v))),
        ),
        _NightWindowCard(config: config, onChanged: onChanged),
        _SurplusOrderCard(config: config, onChanged: onChanged),
        _PostPriorityCard(config: config, onChanged: onChanged),
        _WeekStartCard(config: config, onChanged: onChanged),
        _NumberRule(
          label: l.t('blockTarget'),
          value: rules.blockTarget,
          min: 1,
          max: 7,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(blockTarget: v))),
        ),
        const SizedBox(height: 6),
        _HolidaysCard(config: config, onChanged: onChanged),
        _OvertimeDaysCard(config: config, onChanged: onChanged),
        const SizedBox(height: 6),
        _LeaveTypesCard(config: config, onChanged: onChanged),
        const SizedBox(height: 6),
        Text(l.t('hoursLimits'), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(l.t('hoursLimitsHint'),
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        _CeilingRule(
          label: l.t('maxHoursPerDay'),
          value: rules.maxHoursPerDay,
          max: 24,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(maxHoursPerDay: v))),
        ),
        _CeilingRule(
          label: l.t('maxHoursPerWeek'),
          value: rules.maxHoursPerWeek,
          max: 168,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(maxHoursPerWeek: v))),
        ),
        _CeilingRule(
          label: l.t('maxHoursPerMonth'),
          value: rules.maxHoursPerMonth,
          max: 744,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(maxHoursPerMonth: v))),
        ),
        _CeilingRule(
          label: l.t('minHoursPerMonth'),
          value: rules.minHoursPerMonth,
          max: 744,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(minHoursPerMonth: v))),
        ),
        const SizedBox(height: 6),
        Text(l.t('daysOffRules'), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        _NumberRule(
          label: l.t('daysOffPerLongBlock'),
          value: rules.daysOffPerLongBlock,
          min: 0,
          max: 5,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(daysOffPerLongBlock: v))),
        ),
        _NumberRule(
          label: l.t('daysOffPerShortBlock'),
          value: rules.daysOffPerShortBlock,
          min: 0,
          max: 5,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(daysOffPerShortBlock: v))),
        ),
        _NumberRule(
          label: l.t('daysOffBlockThreshold'),
          value: rules.daysOffBlockThreshold,
          min: 1,
          max: 7,
          onChanged: (v) => onChanged(config.copyWith(
              rules: rules.copyWith(daysOffBlockThreshold: v))),
        ),
        _NumberRule(
          label: l.t('maxDaysOffInRow'),
          value: rules.maxDaysOffInRow,
          min: 1,
          max: 10,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(maxDaysOffInRow: v))),
        ),
        const SizedBox(height: 6),
        Text(l.t('blockCeilings'),
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(l.t('notSet'),
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        _CeilingRule(
          label: l.t('maxBlocks'),
          value: rules.maxBlocks,
          max: 20,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(maxBlocks: v))),
        ),
        _CeilingRule(
          label: l.t('maxSingleDayBlocks'),
          value: rules.maxSingleDayBlocks,
          max: 20,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(maxSingleDayBlocks: v))),
        ),
        _CeilingRule(
          label: l.t('maxFamilySwitches'),
          value: rules.maxFamilySwitches,
          max: 20,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(maxFamilySwitches: v))),
        ),
        _CeilingRule(
          label: l.t('blockMaxDays'),
          value: rules.blockMaxDays,
          max: 14,
          onChanged: (v) => onChanged(
              config.copyWith(rules: rules.copyWith(blockMaxDays: v))),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.t('noBackward')),
          value: rules.noBackwardShiftWithoutDayOff,
          onChanged: (v) => onChanged(config.copyWith(
              rules: rules.copyWith(noBackwardShiftWithoutDayOff: v))),
        ),
        const SizedBox(height: 10),
        Text(l.t('weekendDays'), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (var weekday = 1; weekday <= 7; weekday++)
              FilterChip(
                label: Text(l.weekday(weekday)),
                selected: config.weekendDays.contains(weekday),
                onSelected: (selected) {
                  final days = [...config.weekendDays];
                  if (selected) {
                    days.add(weekday);
                  } else {
                    days.remove(weekday);
                  }
                  onChanged(config.copyWith(weekendDays: days..sort()));
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// A ceiling the department has not set stays unset: the app never invents a
/// number the department did not choose (rule 37, rule 2).
class _CeilingRule extends StatelessWidget {
  final String label;
  final int? value;
  final int max;
  final ValueChanged<int?> onChanged;
  const _CeilingRule(
      {required this.label,
      required this.value,
      required this.max,
      required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              Expanded(child: Text(label)),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_circle_outline, size: 20),
                onPressed: value == null
                    ? null
                    : () => onChanged(value! <= 1 ? null : value! - 1),
              ),
              SizedBox(
                width: 52,
                child: Text(value == null ? l.t('notSet') : '$value',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add_circle_outline, size: 20),
                onPressed: () => onChanged((value ?? 0) + 1 > max ? value : (value ?? 0) + 1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HourStepper extends StatelessWidget {
  final String label;
  final int minutes;
  final ValueChanged<int> onChanged;
  const _HourStepper(
      {required this.label, required this.minutes, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('${l.isolateDigits(label)} ',
            style: Theme.of(context).textTheme.bodySmall),
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.remove_circle_outline, size: 18),
          onPressed: () => onChanged((minutes - 60 + 1440) % 1440),
        ),
        Text(hhmm(minutes)),
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add_circle_outline, size: 18),
          onPressed: () => onChanged((minutes + 60) % 1440),
        ),
      ],
    );
  }
}

/// Official holidays, as dates the department enters. A holiday is counted in
/// fairness like a weekend day (rule 25); it does not remove the day's cover.
class _HolidaysCard extends StatelessWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  const _HolidaysCard({required this.config, required this.onChanged});

  Future<void> _add(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDate: DateTime.now(),
    );
    if (picked == null) return;
    final key = dateKey(picked);
    if (config.holidays.contains(key)) return;
    onChanged(config.copyWith(holidays: [...config.holidays, key]..sort()));
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('holidays'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(l.t('holidaysHint'),
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 10),
            if (config.holidays.isEmpty)
              Text(l.t('noHolidays'),
                  style: Theme.of(context).textTheme.bodyMedium)
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final day in config.holidays)
                    InputChip(
                      label: Text(day),
                      onDeleted: () => onChanged(config.copyWith(
                          holidays:
                              config.holidays.where((d) => d != day).toList())),
                    ),
                ],
              ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_outlined, size: 18),
              label: Text(l.t('addHoliday')),
              onPressed: () => _add(context),
            ),
          ],
        ),
      ),
    );
  }
}

/// Rule 60: the department names its own leave types, in its own words. The app
/// supplies none - a department that has not named one yet sees an empty list
/// rather than a type it never chose - and the sheet prints the name as the
/// department wrote it.
class _LeaveTypesCard extends StatefulWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  const _LeaveTypesCard({required this.config, required this.onChanged});

  @override
  State<_LeaveTypesCard> createState() => _LeaveTypesCardState();
}

class _LeaveTypesCardState extends State<_LeaveTypesCard> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final known = widget.config.leaveTypes
        .any((t) => t.toLowerCase() == name.toLowerCase());
    _name.clear();
    if (known) return;
    widget.onChanged(widget.config
        .copyWith(leaveTypes: [...widget.config.leaveTypes, name]));
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('leaveTypes'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(l.t('leaveTypesHint'),
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 10),
            if (widget.config.leaveTypes.isEmpty)
              Text(l.t('noLeaveTypes'),
                  style: Theme.of(context).textTheme.bodyMedium)
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final type in widget.config.leaveTypes)
                    InputChip(
                      label: Text(type),
                      onDeleted: () => widget.onChanged(widget.config.copyWith(
                          leaveTypes: widget.config.leaveTypes
                              .where((t) => t != type)
                              .toList())),
                    ),
                ],
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _name,
                    decoration: InputDecoration(
                      labelText: l.t('addLeaveType'),
                      hintText: l.t('leaveTypeNewHint'),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: l.t('addLeaveType'),
                  onPressed: _add,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The department's own logo, optional and kept on the device with the config.
class _LogoCard extends StatelessWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  const _LogoCard({required this.config, required this.onChanged});

  Future<void> _pick(BuildContext context) async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    final mime = picked.mimeType ?? 'image/png';
    onChanged(config.copyWith(
        logoDataUri: 'data:$mime;base64,${base64Encode(bytes)}'));
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final logo = config.logoDataUri;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('hospitalLogo'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(l.t('logoHint'), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 10),
            if (logo != null && logo.isNotEmpty)
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      base64Decode(logo.split(',').last),
                      height: 44,
                      width: 44,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(width: 12),
                  TextButton(
                    onPressed: () =>
                        onChanged(config.copyWith(logoDataUri: '')),
                    child: Text(l.t('removeLogo')),
                  ),
                ],
              ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              icon: const Icon(Icons.image_outlined, size: 18),
              label: Text(l.t('chooseImage')),
              onPressed: () => _pick(context),
            ),
            const SizedBox(height: 12),
            Text(l.t('paperSize'),
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final paper in const ['A4', 'A3', 'Letter', 'Legal'])
                  ChoiceChip(
                    label: Text(paper),
                    selected: config.paperSize == paper,
                    onSelected: (_) =>
                        onChanged(config.copyWith(paperSize: paper)),
                  ),
              ],
            ),
            if (logo != null && logo.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(l.t('logoPosition'),
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final spot in const ['left', 'center', 'right'])
                    ChoiceChip(
                      label: Text(l.t(spot)),
                      selected: config.logoPosition == spot,
                      onSelected: (_) =>
                          onChanged(config.copyWith(logoPosition: spot)),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Rule 26: the days the overtime may go to.
///
/// The engine already reads this list - it goes to the solver as the days an
/// overtime post may land on - and no screen could fill it in, so the rule ran
/// on an empty list that nobody could change. Empty is still meaningful: when
/// the list is empty the per-doctor allowance applies instead, which is his
/// words of 19 December ("unless the days there are already set"), so the card
/// says that rather than showing nothing.
class _OvertimeDaysCard extends StatelessWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  const _OvertimeDaysCard({required this.config, required this.onChanged});

  List<String> get _days => config.rules.overtimeDays;

  Future<void> _add(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDate: DateTime.now(),
    );
    if (picked == null) return;
    final key = dateKey(picked);
    if (_days.contains(key)) return;
    onChanged(config.copyWith(
        rules: config.rules.copyWith(overtimeDays: [..._days, key]..sort())));
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('overtimeDays'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(l.t('overtimeDaysHint'),
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 10),
            if (_days.isEmpty)
              Text(l.t('noOvertimeDays'),
                  style: Theme.of(context).textTheme.bodyMedium)
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final day in _days)
                    InputChip(
                      label: Text(day),
                      onDeleted: () => onChanged(config.copyWith(
                          rules: config.rules.copyWith(
                              overtimeDays:
                                  _days.where((d) => d != day).toList()))),
                    ),
                ],
              ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_outlined, size: 18),
              label: Text(l.t('addOvertimeDay')),
              onPressed: () => _add(context),
            ),
          ],
        ),
      ),
    );
  }
}

class _NumberRule extends StatelessWidget {
  final String label;
  final int value;
  final int min;
  final int max;

  /// How far one press moves the number. A budget of attempts is not set one
  /// attempt at a time, so the same row carries it in fifties.
  final int step;
  final ValueChanged<int> onChanged;
  const _NumberRule({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              Expanded(child: Text(label)),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_circle_outline, size: 20),
                onPressed: value <= min
                    ? null
                    : () => onChanged(value - step < min ? min : value - step),
              ),
              SizedBox(
                width: 34,
                child: Text(l.digits('$value'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add_circle_outline, size: 20),
                onPressed: value >= max
                    ? null
                    : () => onChanged(value + step > max ? max : value + step),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The invitation a head sends one doctor: his own month in a link, and nothing
/// else. Built from the month as it stands, so the doctor sees what the head
/// last generated or approved.
Future<void> _invite(BuildContext context, Doctor doctor) async {
  final store = AppScope.of(context);
  final config = store.config;
  final l = L10n.of(context);
  if (config == null) return;
  final months = store.monthsFor(config.id);
  final schedule = months.isEmpty ? null : months.last;
  if (schedule == null) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('inviteNeedsMonth'))));
    return;
  }
  final invite = DoctorInvite.fromSchedule(config, schedule, doctor.id);
  final base = Uri.base.removeFragment().toString();
  final link = invite.link(base);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
        scrollable: true,
      title: Text('${l.t('inviteDoctor')} · ${doctor.name}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('inviteHint'),
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 10),
            SelectableText(link, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: link));
            if (!context.mounted) return;
            Navigator.pop(context);
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(l.t('copied'))));
          },
          child: Text(l.t('copyLink')),
        ),
        FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l.t('done'))),
      ],
    ),
  );
}

/// The days a doctor is on leave, counted the way his own card counts them.
int _leaveDays(Doctor doctor) {
  var days = 0;
  for (final range in doctor.leave) {
    var d = parseDateKey(range.from);
    final end = parseDateKey(range.to);
    while (!d.isAfter(end)) {
      days++;
      d = d.add(const Duration(days: 1));
    }
  }
  return days;
}

class _DoctorsTab extends StatelessWidget {
  final DepartmentConfig config;
  final ValueChanged<DepartmentConfig> onChanged;
  const _DoctorsTab({required this.config, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        for (final doctor in config.doctors)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: ListTile(
                title: Text(doctor.name),
                subtitle: Text(l.isolateDigits(
                    '${doctor.role.isEmpty ? '' : '${l.roleLabel(doctor.role)} · '}'
                    '${doctor.targetShifts} · '
                    '${doctor.allowedCodes.isEmpty ? l.t('allShifts') : doctor.allowedCodes.join(' ')}'
                    '${doctor.leave.isEmpty ? '' : ' · ${l.t('leave')} ${_leaveDays(doctor)}'}'
                    '${doctor.phone.isEmpty ? '' : ' · ${doctor.phone}'}')),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // The only way a doctor reaches his own month: a link the
                    // head sends him. No sign-up, no list to browse.
                    IconButton(
                      tooltip: l.t('inviteDoctor'),
                      icon: const Icon(Icons.link_outlined),
                      onPressed: () => _invite(context, doctor),
                    ),
                    IconButton(
                      tooltip: l.t('leave'),
                      icon: const Icon(Icons.beach_access_outlined),
                      onPressed: () async {
                        final range = await _addLeave(context, config);
                        if (range == null) return;
                        final dates = <String>{
                          ...doctor.unavailableDates,
                          ...range.dates,
                        }.toList();
                        var next = config.copyWith(doctors: [
                          for (final d in config.doctors)
                            if (d.id == doctor.id)
                              d.copyWith(
                                  // One entry per exact range: saving the same
                                  // leave twice must not add a second copy.
                                  leave: withLeaveRange(d.leave, range),
                                  unavailableDates: dates)
                            else
                              d,
                        ]);
                        // Rule 60: a type the head typed for the first time
                        // joins the department's own list, so the next leave
                        // can pick it instead of typing it again.
                        if (range.type.isNotEmpty &&
                            !config.leaveTypes.any((t) =>
                                t.toLowerCase() == range.type.toLowerCase())) {
                          next = next.copyWith(
                              leaveTypes: [...config.leaveTypes, range.type]);
                        }
                        onChanged(next);
                        // A leave that lands on an approved month is said out
                        // loud here, at the moment it is saved. The month keeps
                        // its record and its approval, and the head is told it
                        // now differs from what he signed: a month that changes
                        // under his signature in silence is the fault, not the
                        // leave.
                        final store = AppScope.of(context);
                        final months = <String>{};
                        for (final key in range.dates) {
                          final at = parseDateKey(key);
                          final m = store.monthFor(at.year, at.month);
                          if (m != null && m.isApproved) {
                            months.add(
                                '${l.month(at.month)} ${l.digits('${at.year}')}');
                          }
                        }
                        if (months.isNotEmpty && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(l
                                .t('leaveTouchesApproved')
                                .replaceAll('{months}', months.join('، '))),
                          ));
                        }
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () async {
                        final edited = await _editDoctor(context, config, doctor);
                        if (edited == null) return;
                        onChanged(config.copyWith(doctors: [
                          for (final d in config.doctors)
                            if (d.id == doctor.id) edited else d,
                        ]));
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      // One mis-click must not lose a doctor and the month's
                      // work for him: the row asks first, and names him in the
                      // question so the head knows which row he is on.
                      onPressed: () async {
                        final sure = await _confirmDeleteDoctor(
                            context, config, doctor);
                        if (sure != true) return;
                        onChanged(config.copyWith(
                            doctors: config.doctors
                                .where((d) => d.id != doctor.id)
                                .toList()));
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        FilledButton.icon(
          icon: const Icon(Icons.person_add_alt, size: 18),
          label: Text(l.t('addDoctor')),
          onPressed: () async {
            final created = await _editDoctor(
                context,
                config,
                Doctor(
                  id: 'doctor-${config.doctors.length + 1}-'
                      '${DateTime.now().millisecondsSinceEpoch}',
                  name: '',
                  targetShifts: 18,
                ));
            if (created == null) return;
            onChanged(config.copyWith(doctors: [...config.doctors, created]));
          },
        ),
      ],
    );
  }

  /// Leave as a range with a type. Its days are also marked unavailable, so the
  /// engine and the sheet agree by construction.
  ///
  /// The days are picked, not typed: a head reads "9 December", not 2026-12-09,
  /// and the same date formatting the rest of the app uses is used here. Rule
  /// 60: the type is the department's own, picked from the names it has set, or
  /// typed here - the app never supplies a type of its own.
  Future<LeaveRange?> _addLeave(
      BuildContext context, DepartmentConfig config) async {
    final l = L10n.of(context);
    final today = DateTime.now();
    // A leave that already started is the case that actually happens: a doctor
    // tells the head on the day, and the head has to be able to record it. The
    // window opens two years back and closes two years on. What the leave does
    // to the month is not changed by the wider window: the same rules judge it,
    // the same approval covers it, and a leave that lands on an approved month
    // is said out loud at the moment it is saved rather than redrawn in silence.
    final first = DateTime(today.year - 2, today.month, today.day);
    final last = DateTime(today.year + 2, today.month, today.day);
    // The range starts as ONE day, today, at both ends. It started as "two
    // years ago" at `from` and "today" at `to`, so a head who opened this
    // dialog and pressed Save without touching the second picker recorded a
    // leave from two years ago to today - and a head who moved only `from`
    // recorded from that day to today. Measured on the published build, 27
    // December: one leave day was recorded as 27 days, the doctor's number fell
    // from 18 to 2 by the rule-67 proration (18 x 4 / 31), and four nights were
    // left uncovered. The pickers still reach two years each way; the default
    // is the day he is recording.
    final start = leaveDialogDefault(today);
    DateTime from = start.$1;
    DateTime to = start.$2;
    final typeField = TextEditingController();
    String? problem;
    return showDialog<LeaveRange>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
        scrollable: true,
          title: Text(l.t('leave')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          firstDate: first,
                          lastDate: last,
                          initialDate: from,
                        );
                        if (picked != null) {
                          setDialogState(() {
                            from = picked;
                            if (to.isBefore(from)) to = from;
                            problem = null;
                          });
                        }
                      },
                      child: Text(l.dayDate(from),
                          textAlign: TextAlign.center, maxLines: 2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          firstDate: from,
                          lastDate: last,
                          initialDate: to.isBefore(from) ? from : to,
                        );
                        if (picked != null) {
                          setDialogState(() {
                            to = picked;
                            problem = null;
                          });
                        }
                      },
                      child: Text(l.dayDate(to),
                          textAlign: TextAlign.center, maxLines: 2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(l.t('type'), style: Theme.of(context).textTheme.bodySmall),
              if (config.leaveTypes.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final name in config.leaveTypes)
                      ChoiceChip(
                        label: Text(name),
                        selected: typeField.text == name,
                        onSelected: (_) => setDialogState(
                            () => typeField.text = name),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 6),
              TextField(
                controller: typeField,
                decoration: InputDecoration(
                  hintText: l.t('leaveTypeNewHint'),
                  isDense: true,
                ),
                onChanged: (v) => setDialogState(() {}),
              ),
              if (problem != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(problem!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: paletteOf(context).warning)),
                ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l.t('cancel'))),
            FilledButton(
              onPressed: () {
                if (to.isBefore(from)) {
                  setDialogState(() => problem = l.t('leaveEndBeforeStart'));
                  return;
                }
                Navigator.pop(
                    context,
                    LeaveRange(
                        from: dateKey(from),
                        to: dateKey(to),
                        type: typeField.text.trim()));
              },
              child: Text(l.t('save')),
            ),
          ],
        ),
      ),
    );
  }

  Future<Doctor?> _editDoctor(
      BuildContext context, DepartmentConfig config, Doctor doctor) async {
    final name = TextEditingController(text: doctor.name);
    final role = TextEditingController(text: doctor.role);
    final phone = TextEditingController(text: doctor.phone);
    // The email his account signs in with: the one thing that ties an account
    // to this row. Empty means no account, which is every row saved before
    // accounts existed.
    final accountEmail = TextEditingController(text: doctor.accountEmail);
    final target = TextEditingController(text: '${doctor.targetShifts}');
    // Rule 68: the day his contract starts. Kept on the doctor's row, and
    // copied into a month's own terms when that month is built.
    final startDate = TextEditingController(text: doctor.startDate ?? '');
    final leftDate = TextEditingController(text: doctor.leftDate ?? '');
    final allowed = {...doctor.allowedCodes};
    // Rule 24: his days, beside his codes and in the same shape. Empty means
    // every day, so a head who never touches this sees no change at all.
    final allowedDays = {...doctor.allowedWeekdays};
    var worksWeekends = doctor.worksWeekends;
    // Why Save did nothing, said in the dialog rather than in silence.
    String? problem;
    final l = L10n.of(context);
    return showDialog<Doctor>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
        scrollable: true,
          title: Text(l.t('doctors')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                    controller: name,
                    decoration: InputDecoration(labelText: l.t('name'))),
                const SizedBox(height: 10),
                TextField(
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                      labelText: l.t('phone'),
                      helperText: l.t('phoneHint')),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: accountEmail,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                      labelText: l.t('accountEmail'),
                      helperText: l.t('accountEmailHint')),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                          controller: role,
                          decoration:
                              InputDecoration(labelText: l.t('role'))),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: target,
                        keyboardType: TextInputType.number,
                        decoration:
                            InputDecoration(labelText: l.t('targetShifts')),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: startDate,
                  keyboardType: TextInputType.datetime,
                  decoration: InputDecoration(
                      labelText: l.t('startDate'),
                      helperText: l.t('startDateHint')),
                ),
                const SizedBox(height: 10),
                // Item 9, 22 December 2026: a temporary contract has two ends,
                // and the month's target follows the days between them.
                TextField(
                  controller: leftDate,
                  keyboardType: TextInputType.datetime,
                  decoration: InputDecoration(
                      labelText: l.t('leftDate'),
                      helperText: l.t('leftDateHint')),
                ),
                // The note follows the two fields as they are typed, so it is
                // true while the head is still filling the form rather than
                // only after he saves.
                AnimatedBuilder(
                  animation: Listenable.merge([startDate, leftDate]),
                  builder: (context, _) {
                    if (startDate.text.trim().isEmpty &&
                        leftDate.text.trim().isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(l.t('targetProratedNote'),
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: paletteOf(context).muted)),
                    );
                  },
                ),
                const SizedBox(height: 14),
                Text(l.t('allowedShifts'),
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final shift in config.shiftCodes)
                      FilterChip(
                        label: Text(shift.code),
                        selected: allowed.contains(shift.code),
                        onSelected: (selected) => setDialogState(() {
                          if (selected) {
                            allowed.add(shift.code);
                          } else {
                            allowed.remove(shift.code);
                          }
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(l.t('allowedWeekdays'),
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    for (var day = 1; day <= 7; day++)
                      FilterChip(
                        label: Text(l.weekdayShort(day)),
                        selected: allowedDays.contains(day),
                        onSelected: (selected) => setDialogState(() {
                          if (selected) {
                            allowedDays.add(day);
                          } else {
                            allowedDays.remove(day);
                          }
                        }),
                      ),
                  ],
                ),
                Text(l.t('allowedWeekdaysHint'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: paletteOf(context).muted)),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.t('worksWeekends')),
                  value: worksWeekends,
                  onChanged: (v) => setDialogState(() => worksWeekends = v),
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
                onPressed: () => Navigator.pop(context), child: Text(l.t('cancel'))),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty) {
                  setDialogState(() => problem = l.t('doctorNeedsName'));
                  return;
                }
                if (allowed.isEmpty) {
                  setDialogState(() => problem = l.t('doctorNeedsShift'));
                  return;
                }
                // Rule 68: an unreadable date is refused here rather than
                // stored as a string the engine cannot compare.
                final startText = startDate.text.trim();
                DateTime? start;
                if (startText.isNotEmpty) {
                  start = parseTypedDate(startText);
                  if (start == null) {
                    setDialogState(() => problem = l.t('startDateBad'));
                    return;
                  }
                }
                final startKey = start == null
                    ? null
                    : '${start.year.toString().padLeft(4, '0')}-'
                        '${start.month.toString().padLeft(2, '0')}-'
                        '${start.day.toString().padLeft(2, '0')}';
                // The same refusal for the end of the contract, and the same
                // reason: a date the engine cannot compare is not a date.
                final leftText = leftDate.text.trim();
                DateTime? left;
                if (leftText.isNotEmpty) {
                  left = parseTypedDate(leftText);
                  if (left == null) {
                    setDialogState(() => problem = l.t('leftDateBad'));
                    return;
                  }
                  if (start != null && left.isBefore(start)) {
                    setDialogState(() => problem = l.t('leftDateBad'));
                    return;
                  }
                }
                final leftKey = left == null
                    ? null
                    : '${left.year.toString().padLeft(4, '0')}-'
                        '${left.month.toString().padLeft(2, '0')}-'
                        '${left.day.toString().padLeft(2, '0')}';
                Navigator.pop(
                  context,
                  doctor.copyWith(
                    name: name.text.trim(),
                    phone: phone.text.trim(),
                    accountEmail: accountEmail.text.trim(),
                    role: role.text.trim(),
                    targetShifts: int.tryParse(target.text.trim()) ??
                        doctor.targetShifts,
                    allowedCodes: allowed.toList(),
                    worksWeekends: worksWeekends,
                    allowedWeekdays: allowedDays,
                    startDate: startKey,
                    clearStartDate: startKey == null,
                    leftDate: leftKey,
                    clearLeftDate: leftKey == null,
                  ),
                );
              },
              child: Text(l.t('save')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Removing a doctor is one mis-click away on a screen a head fills with
/// thirty of them, so the row asks first and names him in the question.
Future<bool?> _confirmDeleteDoctor(
    BuildContext context, DepartmentConfig config, Doctor doctor) {
  final l = L10n.of(context);
  final name = doctor.name.trim().isEmpty ? l.t('thisDoctor') : doctor.name;
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
        scrollable: true,
      title: Text(l.t('deleteDoctor')),
      content: Text(l.t('deleteDoctorBody').replaceAll('{name}', name)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.t('cancel'))),
        FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.t('delete'))),
      ],
    ),
  );
}

/// The same question for a shift code: deleting one takes its cover with it.
Future<bool?> _confirmDeleteShift(BuildContext context, ShiftCode shift) {
  final l = L10n.of(context);
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
        scrollable: true,
      title: Text(l.t('deleteShift')),
      content: Text(l.t('deleteShiftBody').replaceAll('{code}', shift.code)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.t('cancel'))),
        FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.t('delete'))),
      ],
    ),
  );
}

/// Rule 64: the guided path a new department starts with.
///
/// A new department answers five things in order - the hospital and its
/// weekend, the codes and their times, the cover of each day, the limits, and
/// the doctors with their leave - and each step opens the one after it. It is
/// the same editors the settings page uses, not a second copy of them: the
/// difference is that here they are a path, one at a time, with the next step
/// closed until this one is answered.
///
/// Nothing is built until it is complete. The gate in the shell reads the
/// department, so a half-answered department cannot build a month even if the
/// head leaves this page.
/// A date as a person types it.
///
/// The dialog used to accept only what `DateTime.tryParse` accepts - yyyy-mm-dd
/// - and refused 31/12/2026 by leaving itself open with the message far below
/// the fold. Measured 31 December 2026: a start date typed the way the sheet
/// writes dates could not be saved and nothing on screen said why.
///
/// The order is day-first, because that is how the department writes a date and
/// how the field's own hint reads in Arabic. An ISO date is still read as ISO:
/// four leading digits are a year, never a day.
DateTime? parseTypedDate(String text) {
  final t = text.trim();
  if (t.isEmpty) return null;
  final iso = DateTime.tryParse(t);
  if (iso != null) {
    // tryParse rolls an impossible date over instead of refusing it: 2026-13-01
    // comes back as 2027-01-01. A date that did not survive being read is not a
    // date, so the parts have to be the ones that were written.
    final parts = t.split('-');
    if (parts.length == 3) {
      final y = int.tryParse(parts[0]);
      final mo = int.tryParse(parts[1]);
      final d = int.tryParse(parts[2]);
      if (y == null || mo == null || d == null) return null;
      if (iso.year != y || iso.month != mo || iso.day != d) return null;
    }
    return DateTime(iso.year, iso.month, iso.day);
  }
  final m = RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4})$').firstMatch(t);
  if (m == null) return null;
  final day = int.parse(m.group(1)!);
  final month = int.parse(m.group(2)!);
  final year = int.parse(m.group(3)!);
  if (month < 1 || month > 12 || day < 1) return null;
  final built = DateTime(year, month, day);
  if (built.day != day || built.month != month) return null; // 31/02 and the like
  return built;
}

class GuidedSetupPage extends StatefulWidget {
  /// True when the path is shown inside the shell's Department tab. The tab
  /// owns the app bar, so the page draws its step strip and editors only, and
  /// the last step's Done hands control back to [onDone] instead of popping a
  /// page that was never pushed.
  final bool embedded;
  final VoidCallback? onDone;

  /// The month the shell is showing, passed to the coverage step so its
  /// arithmetic names the month on screen.
  final DateTime? month;

  const GuidedSetupPage(
      {super.key, this.embedded = false, this.onDone, this.month});

  @override
  State<GuidedSetupPage> createState() => _GuidedSetupPageState();
}

class _GuidedSetupPageState extends State<GuidedSetupPage> {
  DepartmentConfig? _draft;
  int? _seenRevision;
  int _step = 0;

  DepartmentConfig get draft => _draft!;

  static const List<String> _stepTitles = [
    'stepHospital',
    'stepCodes',
    'stepCover',
    'stepLimits',
    'stepDoctors',
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stored = AppScope.of(context).config;
    if (_draft == null) {
      _draft = stored ?? _SetupPageState._starterConfig();
      _seenRevision = _draft!.revision;
      return;
    }
    if (stored != null &&
        stored.id == _draft!.id &&
        stored.revision != _seenRevision) {
      _draft = stored;
      _seenRevision = stored.revision;
    }
  }

  void _update(DepartmentConfig next) {
    setState(() => _draft = next);
    AppScope.of(context).saveConfig(next);
  }

  /// What each step has to have answered before the next one opens. These are
  /// the department's own facts, not a score: a step is done when there is
  /// something there to build from.
  bool _done(int step) {
    final c = _draft;
    if (c == null) return false;
    switch (step) {
      case 0:
        return c.hospital.trim().isNotEmpty && c.name.trim().isNotEmpty;
      case 1:
        if (c.shiftCodes.isEmpty) return false;
        for (final code in c.shiftCodes) {
          if (code.label.trim().isEmpty) return false;
        }
        return true;
      case 2:
        return c.coverage.isNotEmpty;
      case 3:
        // The limits carry their defaults, so this step is answered by being
        // read: there is nothing missing to fill in, and a default that he
        // keeps is still an answer.
        return true;
      case 4:
        return c.doctors.isNotEmpty;
      default:
        return true;
    }
  }

  Widget _editor(int step) {
    switch (step) {
      case 0:
        return _DepartmentTab(
            config: draft,
            onChanged: _update,
            onSave: () async {
              await AppScope.of(context).saveConfig(draft);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(L10n.of(context).t('departmentSaved'))));
            });
      case 1:
        return _ShiftsTab(config: draft, onChanged: _update);
      case 2:
        return _CoverageTab(config: draft, onChanged: _update, month: widget.month);
      case 3:
        return _RulesTab(config: draft, onChanged: _update);
      default:
        return _DoctorsTab(config: draft, onChanged: _update);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final last = _step == _stepTitles.length - 1;
    final open = _done(_step);

    final strip = Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('${l.t('stepOf')} ${_step + 1} / ${_stepTitles.length}',
                  style: Theme.of(context).textTheme.labelSmall),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l.t(_stepTitles[_step]),
                  style: Theme.of(context).textTheme.labelLarge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: (_step + 1) / _stepTitles.length,
              minHeight: 3,
              backgroundColor: p.muted.withValues(alpha: 0.18),
            ),
          ),
        ],
      ),
    );

    void finish() {
      // A caller that gave this page a way to finish gets the ending. The
      // first-run gate builds the wizard as the navigator's HOME, so popping
      // there removes the only route and leaves an empty navigator - a white
      // screen that stays white until a reload, with the gate never told the
      // wizard finished (measured 31 December on dd369ec: twelve seconds of
      // white after Done, then Today only after a reload). The push-and-pop
      // path still pops, because a page that was pushed is a page to leave.
      final onDone = widget.onDone;
      if (onDone != null) {
        onDone();
        return;
      }
      Navigator.of(context).pop();
    }

    // Rule 2: the step's own screen carries the one button that confirms its
    // numbers - "confirmed", or "keep the default" for a step whose numbers are
    // already the panel's defaults. One more button confirms all five, because a
    // head in a hurry should not have to walk five screens to say yes to five
    // defaults. Both write the same mark the gate reads.
    final stepKey = setupStepKeys[_step];
    final stepConfirmed = draft.confirmedSteps.contains(stepKey);
    final confirmRow = Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 2),
      // A Wrap, not a Row: at 360 the two labels do not fit side by side, and a
      // button that runs off the screen is a door nobody can reach.
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton.icon(
            key: const Key('confirm-step'),
            onPressed: stepConfirmed
                ? null
                : () => _update(draft.confirming([stepKey])),
            icon: Icon(stepConfirmed ? Icons.check : Icons.check_box_outline_blank,
                size: 18),
            label: Text(l.t(stepConfirmed ? 'stepConfirmed' : 'confirmStep')),
          ),
          TextButton(
            key: const Key('confirm-all-steps'),
            onPressed: draft.allStepsConfirmed
                ? null
                : () => _update(draft.confirming(setupStepKeys)),
            child: Text(l.t('confirmAllDefaults')),
          ),
        ],
      ),
    );

    final bar = SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
        child: Row(
          children: [
            if (_step > 0)
              TextButton(
                onPressed: () => setState(() => _step -= 1),
                child: Text(l.t('back')),
              ),
            // Item 2, the other door. The full page edits the same stored
            // department the path has been writing to, so a head who wants the
            // rules and the doctors on one screen does not lose what the path
            // already answered.
            TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => SetupPage(month: widget.month))),
              child: Text(l.t('advancedMode')),
            ),
            const Spacer(),
            // The next step stays closed until this one is answered. It is
            // disabled, not hidden, so the path is visible from the start.
            FilledButton(
              onPressed: !open
                  ? null
                  : last
                      ? finish
                      : () => setState(() => _step += 1),
              child: Text(l.t(last ? 'done' : 'next')),
            ),
          ],
        ),
      ),
    );

    if (widget.embedded) {
      return Column(
        children: [
          Padding(padding: const EdgeInsets.only(top: 12), child: strip),
          Expanded(child: _editor(_step)),
          confirmRow,
          bar,
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l.t('guidedPath')),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(34),
          child: strip,
        ),
      ),
      body: _editor(_step),
      bottomNavigationBar:
          Column(mainAxisSize: MainAxisSize.min, children: [confirmRow, bar]),
    );
  }
}

/// A department set up from the beginning: a fresh id, no name and no hospital
/// until the head gives them, the starter codes marked as starter values, and
/// no doctors. Rule 2: a new department inherits nothing, so the settings page
/// opens this one through the guided path rather than copying the one on screen.
DepartmentConfig starterDepartmentConfig() => _SetupPageState._starterConfig();

/// The range the leave dialog opens on: one day, today, at both ends.
///
/// Its own function so a test can hold the default without driving two date
/// pickers. It was `from = two years ago`, which recorded a two-year leave for
/// a head who pressed Save without touching the second picker.
(DateTime, DateTime) leaveDialogDefault(DateTime today) => (today, today);
