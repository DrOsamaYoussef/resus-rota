// The hospital's own workbook, chosen and kept with the department.
//
// The plan's approved feature 5 stores a template file per department, and this
// is the screen where a department hands its own workbook over. It sits with
// the hospital's other things - the logo, the paper size, the two signature
// names - because the template is the hospital's document, not one month's.
//
// Nothing here fills anything. Filling is an export, and rule 13 keeps an
// export behind an approved month, so the month does the filling and this page
// only says what the file will fill.

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../export/hospital_template.dart';
import '../l10n/l10n.dart';
import '../model/model.dart';
import '../store/store.dart';
import 'widgets.dart';

/// A workbook kept in the department config is carried in every backup and
/// copied with the department, so it is bounded: a letterhead and a grid, not a
/// year of scans.
const int hospitalTemplateMaxBytes = 4 * 1024 * 1024;

class HospitalTemplatePage extends StatefulWidget {
  final Future<XFile?> Function()? pickFile;
  const HospitalTemplatePage({super.key, this.pickFile});

  static String title(BuildContext context) =>
      L10n.of(context).t('hospitalTemplateTitle');

  @override
  State<HospitalTemplatePage> createState() => _HospitalTemplatePageState();
}

class _HospitalTemplatePageState extends State<HospitalTemplatePage> {
  /// The file the department just handed over, when it could not be stored.
  HospitalTemplate? _refused;
  String? _status;
  bool _busy = false;

  Future<void> _choose(AppStore store) async {
    final l = L10n.of(context);
    final config = store.config;
    if (config == null || _busy) return;
    setState(() {
      _busy = true;
      _status = null;
      _refused = null;
    });
    try {
      final file = await (widget.pickFile ?? _pickWorkbook)();
      if (!mounted || file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.length > hospitalTemplateMaxBytes) {
        setState(() => _status = l.t('hospitalTemplateTooBig'));
        return;
      }
      final template = HospitalTemplate.read(file.name, bytes);
      if (!template.canFill) {
        setState(() => _refused = template);
        return;
      }
      await store.saveConfig(config.copyWith(
        templateName: file.name,
        templateData: base64Encode(bytes),
      ));
      if (!mounted) return;
      setState(() => _status = l.t('hospitalTemplateSaved'));
    } on Object {
      if (!mounted) return;
      setState(() => _status = l.t('hospitalTemplateNotWorkbook'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(AppStore store) async {
    final l = L10n.of(context);
    final config = store.config;
    if (config == null || _busy) return;
    setState(() {
      _busy = true;
      _status = null;
      _refused = null;
    });
    try {
      await store.saveConfig(
          config.copyWith(templateName: '', templateData: ''));
      if (!mounted) return;
      setState(() => _status = l.t('hospitalTemplateRemoved'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final store = AppScope.of(context);
    final config = store.config;
    final stored = _storedTemplate(config);
    final refused = _refused;

    return Scaffold(
      appBar: titledBar(context, title: HospitalTemplatePage.title(context)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          Text(l.t('hospitalTemplateIntro')),
          const SizedBox(height: 14),
          if (stored != null)
            SectionCard(
              title: stored.fileName,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.t('hospitalTemplateFills'),
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 6),
                  for (final key in stored.keys)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text('{{$key}}  ${l.t('templateKey_$key')}'),
                    ),
                ],
              ),
            )
          else
            SectionCard(
              title: l.t('hospitalTemplateTitle'),
              child: Text(l.t('hospitalTemplateNone')),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('template-choose'),
            onPressed: _busy ? null : () => _choose(store),
            icon: const Icon(Icons.file_open_outlined),
            label: Text(l.t(stored == null
                ? 'hospitalTemplateChoose'
                : 'hospitalTemplateReplace')),
          ),
          if (stored != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('template-remove'),
              onPressed: _busy ? null : () => _remove(store),
              icon: const Icon(Icons.delete_outline),
              label: Text(l.t('hospitalTemplateRemove')),
            ),
          ],
          if (_busy) const LinearProgressIndicator(),
          if (_status != null) ...[
            const SizedBox(height: 12),
            Semantics(liveRegion: true, child: Text(_status!)),
          ],
          if (refused != null) ...[
            const SizedBox(height: 12),
            SectionCard(
              title: refused.fileName,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final problem in refused.problems)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(_problemLine(l, problem)),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(l.t('hospitalTemplateExportNote'),
              style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  /// The department's stored workbook, read back so the page shows what the
  /// file actually carries rather than what it carried when it was chosen.
  HospitalTemplate? _storedTemplate(DepartmentConfig? config) {
    if (config == null) return null;
    if (config.templateName.isEmpty || config.templateData.isEmpty) return null;
    try {
      final bytes = Uint8List.fromList(base64Decode(config.templateData));
      return HospitalTemplate.read(config.templateName, bytes);
    } on FormatException {
      return null;
    }
  }

  /// A problem as a sentence, with the key and the cell it names left as they
  /// are: a placeholder is written inside the department's own file, so it is
  /// not a word the app translates.
  String _problemLine(L10n l, TemplateProblem problem) {
    final where = problem.cell == null ? '' : '  ${problem.cell}';
    switch (problem.kind) {
      case TemplateProblemKind.notAWorkbook:
        return l.t('hospitalTemplateNotWorkbook');
      case TemplateProblemKind.noSheet:
        return l.t('hospitalTemplateNoSheet');
      case TemplateProblemKind.noPlaceholders:
        return l.t('hospitalTemplateNoPlaceholders');
      case TemplateProblemKind.notApproved:
        return l.t('exportNeedsApproval');
      case TemplateProblemKind.unknownKey:
        return '${l.t('hospitalTemplateUnknownKey')} {{${problem.key}}}$where';
      case TemplateProblemKind.duplicateKey:
        return '${l.t('hospitalTemplateDuplicateKey')} {{${problem.key}}}$where';
    }
  }
}

Future<XFile?> _pickWorkbook() => openFile(acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Excel workbook',
        extensions: ['xlsx'],
        mimeTypes: [
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
        ],
      ),
    ]);
