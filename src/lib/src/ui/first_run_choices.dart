import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'widgets.dart';

/// The first screen a new department sees: restore, import, or start from
/// scratch.
///
/// Its sentences are keys, not a bilingual pair beside each string. Until item
/// 50 each one was written as a `tr(english, arabic)` call, which reads
/// correctly and is invisible to the audit: nothing outside this file can tell
/// whether a sentence here exists in both languages, or whether the Arabic one
/// has drifted from the English. A key can be counted, and
/// test/item50_language_rule_test.dart counts them.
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
    final l = L10n.of(context);
    return Scaffold(
      appBar: titledBar(context, title: 'Resus-Rota'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
        children: [
          Text(l.t('firstRunQuestion'),
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          Card(
              child: ListTile(
            key: const Key('first-run-restore-backup'),
            leading: const Icon(Icons.settings_backup_restore_outlined),
            title: Text(l.t('firstRunBackupTitle')),
            subtitle: Text(l.t('firstRunBackupBody')),
            onTap: onRestore,
          )),
          if (onImport != null)
            Card(
                child: ListTile(
              key: const Key('first-run-import-workbook'),
              leading: const Icon(Icons.file_open_outlined),
              title: Text(l.t('firstRunImportTitle')),
              subtitle: Text(l.t('firstRunImportBody')),
              onTap: onImport,
            )),
          Card(
              child: ListTile(
            key: const Key('first-run-start-fresh'),
            leading: const Icon(Icons.add_circle_outline),
            title: Text(l.t('firstRunFreshTitle')),
            subtitle: Text(l.t('firstRunFreshBody')),
            onTap: onStart,
          )),
        ],
      ),
    );
  }
}
