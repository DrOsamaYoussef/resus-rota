import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../export/sheet_launcher.dart';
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
      _tr(context, 'Backup & restore', 'النسخ الاحتياطي والاستعادة');

  @override
  State<BackupRestorePage> createState() => _BackupRestorePageState();
}

class _BackupRestorePageState extends State<BackupRestorePage> {
  DeviceRestorePlan? _plan;
  bool _busy = false;
  bool _confirming = false;
  String? _status;

  String tr(String en, String ar) => _tr(context, en, ar);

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
        () => _status = kIsWeb
            ? tr(
                'Download started: $name',
                'بدأ تنزيل الملف: $name',
              )
            : tr('Backup saved: $name', 'اتحفظت النسخة: $name'),
      );
    } on Object {
      if (!mounted) return;
      setState(
        () => _status = tr(
          'Could not save the backup. No data changed.',
          'مقدرناش نحفظ النسخة الاحتياطية. مفيش بيانات اتغيّرت.',
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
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
        () => _status = tr(
          'This is not a readable full Resus-Rota backup. No data changed.',
          'الملف مش نسخة كاملة صالحة من Resus-Rota. مفيش بيانات اتغيّرت.',
        ),
      );
    } on Object {
      if (!mounted) return;
      setState(
        () => _status = tr(
          'Could not open the file. No data changed.',
          'مقدرناش نفتح الملف. مفيش بيانات اتغيّرت.',
        ),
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
          title: Text(
            _tr(
              context,
              'Replace data on this device?',
              'تستبدل البيانات على الجهاز ده؟',
            ),
          ),
          content: Text(
            _tr(
              context,
              'The selected backup will replace all current departments, months, requests, and settings. Anything not in the file will be removed.',
              'النسخة اللي اخترتها هتستبدل كل الأقسام والشهور والطلبات والإعدادات الحالية. أي حاجة مش في الملف هتتمسح.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(_tr(context, 'Cancel', 'إلغاء')),
            ),
            FilledButton(
              key: const Key('backup-confirm-replace'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                _tr(context, 'Replace and restore', 'استبدال واستعادة'),
              ),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      setState(() => _confirming = false);
      await restoreBackupSafe(
        store,
        plan,
        confirmed: true,
        commit: store.applyDeviceBackup,
      );
      if (!mounted) return;
      setState(() {
        _plan = null;
        _status = store.languageCode == 'ar'
            ? 'تمت استعادة النسخة.'
            : 'Backup restored.';
      });
    } on StaleRestorePlan {
      if (!mounted) return;
      setState(() {
        _plan = null;
        _status = tr(
          'Device data changed. Choose the file again to review it.',
          'البيانات اتغيّرت. اختار الملف تاني عشان تراجع التغييرات.',
        );
      });
    } on DeviceBackupRollbackFailed {
      if (!mounted) return;
      setState(() {
        _plan = null;
        _status = tr(
          'Could not finish restoring or recover the saved copy. Keep this app open and download a backup of the data still on screen before closing it.',
          'الاستعادة مرجعتش كل البيانات المحفوظة. سيب التطبيق مفتوح ونزّل نسخة من البيانات اللي لسه ظاهرة قبل ما تقفله.',
        );
      });
    } on Object {
      if (!mounted) return;
      setState(
        () => _status = tr(
          'Could not restore. Your current data is unchanged.',
          'الاستعادة ما تمتّش. بياناتك الحالية ما اتغيّرتش.',
        ),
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
          Text(
            tr(
              'Save all departments, months and settings in one file. It contains staff data. Keep it somewhere private.',
              'احفظ كل الأقسام والشهور والإعدادات في ملف واحد. فيه بيانات فريق العمل، فاحتفظ بيه في مكان خاص.',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('backup-save-file'),
            onPressed: _busy ? null : () => _save(store),
            icon: const Icon(Icons.download_outlined),
            label: Text(tr('Save backup', 'حفظ نسخة احتياطية')),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('backup-pick-file'),
            onPressed: _busy ? null : () => _pick(store),
            icon: const Icon(Icons.file_open_outlined),
            label: Text(tr('Choose a backup file', 'اختيار ملف نسخة احتياطية')),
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
              child: Text(tr('Review replacement', 'مراجعة الاستبدال')),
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
    String tr(String en, String ar) => _tr(context, en, ar);
    final dates = MaterialLocalizations.of(context);
    final created = dates.formatFullDate(plan.writtenAt.toLocal());
    final incoming = plan.incoming;
    final current = plan.current;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Backup from $created', 'نسخة احتياطية بتاريخ $created'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              tr('In this file', 'محتوى الملف'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            _counts(context, incoming),
            for (final d in incoming.departments) ...[
              const SizedBox(height: 8),
              Text(d.name, style: Theme.of(context).textTheme.titleSmall),
              Text(
                incoming.monthsOf(d.id).isEmpty
                    ? tr('No saved months', 'مفيش شهور محفوظة')
                    : incoming
                        .monthsOf(d.id)
                        .map(
                          (month) => dates.formatMonthYear(
                            DateTime(month.year, month.month),
                          ),
                        )
                        .join(tr(', ', '، ')),
              ),
            ],
            const Divider(height: 24),
            Text(
              tr(
                'On this device now (will be replaced)',
                'الموجود على الجهاز دلوقتي (هيتستبدل)',
              ),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            _counts(context, current),
            const SizedBox(height: 8),
            Text(
              tr(
                'Current data and settings will be replaced, not merged.',
                'البيانات والإعدادات الحالية هتتستبدل، مش هتتدمج.',
              ),
            ),
            if (plan.discardsDraft)
              Text(
                tr(
                  'The open unsaved draft will also be discarded.',
                  'المسودة المفتوحة غير المحفوظة هتتمسح كمان.',
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _counts(BuildContext context, BackupContents data) => Text(
        _tr(
          context,
          'Departments: ${data.departments.length} · Months: ${data.monthCount}\nRequests: ${data.requestCount} · Settings versions: ${data.settingsVersionCount}',
          'الأقسام: ${data.departments.length} · الشهور: ${data.monthCount}\nالطلبات: ${data.requestCount} · إصدارات الإعدادات: ${data.settingsVersionCount}',
        ),
      );
}

String _tr(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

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
