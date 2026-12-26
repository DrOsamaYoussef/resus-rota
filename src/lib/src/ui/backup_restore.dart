import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../export/sheet_launcher.dart';
import '../l10n/l10n.dart';
import '../store/backup.dart';
import '../store/store.dart';
import '../theme/theme.dart';
import 'widgets.dart';

/// Lives in Settings and works independently of the currently shown department.
class BackupRestorePage extends StatefulWidget {
  final Future<XFile?> Function()? pickFile;
  final Future<String?> Function(DeviceBackupFile)? saveFile;

  const BackupRestorePage({super.key, this.pickFile, this.saveFile});

  static String title(BuildContext context) =>
      L10n.of(context).t('backupRestoreTitle');

  @override
  State<BackupRestorePage> createState() => _BackupRestorePageState();
}

class _BackupRestorePageState extends State<BackupRestorePage> {
  DeviceRestorePlan? _plan;
  bool _busy = false;
  bool _confirming = false;
  String? _status;

  L10n get l => L10n.of(context);

  Future<void> _save(AppStore store) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final file = DeviceBackupFile.capture(store);
      final name = await (widget.saveFile ?? _saveBackup)(file);
      if (!mounted || name == null) return;
      setState(
        () => _status = l
            .t(kIsWeb ? 'backupDownloadStarted' : 'backupSavedAs')
            .replaceAll('{name}', name),
      );
    } on Object {
      if (!mounted) return;
      setState(
        () => _status = l.t('backupSaveFailed'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Writes the whole device out under its own name and returns whether it
  /// landed. The copy is the same full-device document this screen reads back,
  /// so the way back is the file the person already has.
  Future<bool> _writeSafetyCopy(AppStore store) async {
    try {
      final file = DeviceBackupFile.capture(store, label: 'before-restore');
      final name = await (widget.saveFile ?? _saveBackup)(file);
      return name != null;
    } on Object {
      return false;
    }
  }

  Future<void> _pick(AppStore store) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
      _plan = null;
    });
    try {
      final file = await (widget.pickFile ?? _pickBackup)();
      if (!mounted || file == null) return;
      if (await file.length() > deviceBackupMaxBytes) {
        throw const FormatException('backup too large');
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final plan = DeviceRestorePlan.inspect(
        store,
        bytes,
        allowedThemes: {for (final palette in palettes) palette.id},
      );
      setState(() => _plan = plan);
    } on FormatException {
      if (!mounted) return;
      setState(
        () => _status = l.t('backupNotValid'),
      );
    } on Object {
      if (!mounted) return;
      setState(
        () => _status = l.t('backupOpenFailed'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore(AppStore store, DeviceRestorePlan plan) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      setState(() => _confirming = true);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l.t('backupReplaceTitle')),
          content: Text(l.t('backupReplaceBody')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.t('cancel')),
            ),
            FilledButton(
              key: const Key('backup-confirm-replace'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.t('backupReplaceAction')),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      setState(() => _confirming = false);
      // What is on the device now leaves it in a file before it is replaced. A
      // restore that lands on the wrong file, or on a file that turns out to be
      // older than what it replaced, is then undone by this same screen.
      if (!await _writeSafetyCopy(store)) {
        if (!mounted) return;
        setState(() => _status = l.t('backupSafetyCopyFailed'));
        return;
      }
      if (!mounted) return;
      await restoreBackupSafe(
        store,
        plan,
        confirmed: true,
        commit: store.applyDeviceBackup,
      );
      if (!mounted) return;
      setState(() {
        _plan = null;
        _status = l.t('backupRestored');
      });
    } on StaleRestorePlan {
      if (!mounted) return;
      setState(() {
        _plan = null;
        _status = l.t('backupStale');
      });
    } on DeviceBackupRollbackFailed {
      if (!mounted) return;
      setState(() {
        _plan = null;
        _status = l.t('backupRollbackFailed');
      });
    } on Object {
      if (!mounted) return;
      setState(
        () => _status = l.t('backupRestoreFailed'),
      );
    } finally {
      if (mounted)
        setState(() {
          _confirming = false;
          _busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final plan = _plan;
    return Scaffold(
      appBar: titledBar(context, title: BackupRestorePage.title(context)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          Text(l.t('backupIntro')),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('backup-save-file'),
            onPressed: _busy ? null : () => _save(store),
            icon: const Icon(Icons.download_outlined),
            label: Text(l.t('backupSaveAction')),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('backup-pick-file'),
            onPressed: _busy ? null : () => _pick(store),
            icon: const Icon(Icons.file_open_outlined),
            label: Text(l.t('backupChooseAction')),
          ),
          if (_busy && !_confirming) const LinearProgressIndicator(),
          if (_status != null) ...[
            const SizedBox(height: 12),
            Semantics(liveRegion: true, child: Text(_status!)),
          ],
          if (plan != null) ...[
            const SizedBox(height: 16),
            _RestorePreview(plan: plan),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('backup-review-replace'),
              onPressed: _busy ? null : () => _restore(store, plan),
              child: Text(l.t('backupReviewAction')),
            ),
          ],
        ],
      ),
    );
  }
}

class _RestorePreview extends StatelessWidget {
  final DeviceRestorePlan plan;
  const _RestorePreview({required this.plan});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    // The date the backup was written is read through the app's one rule for
    // digits and dates (item 50). MaterialLocalizations.formatFullDate was a
    // second date mechanism in the app, and in Arabic it counts in Arabic-Indic
    // digits: one screen writing the day in Western digits and the next in
    // Arabic-Indic ones is the defect the rule exists to prevent.
    final created = l.stamp(plan.writtenAt.toUtc().toIso8601String());
    final incoming = plan.incoming;
    final current = plan.current;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l.t('backupFrom').replaceAll('{date}', created),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              l.t('backupInThisFile'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            _counts(context, incoming),
            for (final d in incoming.departments) ...[
              const SizedBox(height: 8),
              Text(d.name, style: Theme.of(context).textTheme.titleSmall),
              Text(
                incoming.monthsOf(d.id).isEmpty
                    ? l.t('backupNoMonths')
                    : incoming
                        .monthsOf(d.id)
                        .map((month) => l.monthYear(month.year, month.month))
                        .join(l.t('listSeparator')),
              ),
            ],
            const Divider(height: 24),
            Text(
              l.t('backupOnDeviceNow'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            _counts(context, current),
            const SizedBox(height: 8),
            Text(
              l.t('backupWillReplace'),
            ),
            if (plan.discardsDraft)
              Text(
                l.t('backupDiscardsDraft'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _counts(BuildContext context, BackupContents data) {
    final l = L10n.of(context);
    return Text(l
        .t('backupCounts')
        .replaceAll('{departments}', l.digits('${data.departments.length}'))
        .replaceAll('{months}', l.digits('${data.monthCount}'))
        .replaceAll('{requests}', l.digits('${data.requestCount}'))
        .replaceAll('{settings}', l.digits('${data.settingsVersionCount}')));
  }
}

Future<XFile?> _pickBackup() => openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Resus-Rota backup',
          extensions: ['json'],
          mimeTypes: ['application/json', 'text/plain'],
          uniformTypeIdentifiers: ['public.json'],
        ),
      ],
    );

Future<String?> _saveBackup(DeviceBackupFile file) {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return const MethodChannel('resus_rota/backup').invokeMethod<String>(
      'saveBackup',
      {'name': file.name, 'bytes': Uint8List.fromList(file.bytes)},
    );
  }
  return deliverBackup(file.name, utf8.decode(file.bytes));
}
