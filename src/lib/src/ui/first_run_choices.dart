import 'package:flutter/material.dart';

import 'widgets.dart';

class FirstRunChoices extends StatelessWidget {
  final VoidCallback onRestore;
  final VoidCallback? onImport;
  final VoidCallback onStart;

  const FirstRunChoices(
      {super.key,
      required this.onRestore,
      this.onImport,
      required this.onStart});

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    String tr(String en, String arabic) => ar ? arabic : en;
    return Scaffold(
      appBar: titledBar(context, title: 'Resus-Rota'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
        children: [
          Text(tr('How would you like to start?', 'تحب تبدأ إزاي؟'),
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          Card(
              child: ListTile(
            key: const Key('first-run-restore-backup'),
            leading: const Icon(Icons.settings_backup_restore_outlined),
            title: Text(tr('I have a backup', 'عندي نسخة احتياطية')),
            subtitle: Text(tr('Restore your departments and months.',
                'استعيد الأقسام والشهور من الملف.')),
            onTap: onRestore,
          )),
          if (onImport != null)
            Card(
                child: ListTile(
              key: const Key('first-run-import-workbook'),
              leading: const Icon(Icons.file_open_outlined),
              title:
                  Text(tr('I have an old roster file', 'عندي ملف جدول قديم')),
              subtitle:
                  Text(tr('Import an existing roster.', 'استورد جدول موجود.')),
              onTap: onImport,
            )),
          Card(
              child: ListTile(
            key: const Key('first-run-start-fresh'),
            leading: const Icon(Icons.add_circle_outline),
            title: Text(tr('Start from scratch', 'أبدأ من الأول')),
            subtitle: Text(
                tr('Set up your first department.', 'اضبط إعدادات أول قسم.')),
            onTap: onStart,
          )),
        ],
      ),
    );
  }
}
