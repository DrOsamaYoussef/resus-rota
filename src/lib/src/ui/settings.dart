import 'package:flutter/material.dart';

import '../boot_timing.dart';
import '../build_stamp.dart';
import '../l10n/l10n.dart';
import '../store/store.dart';
import '../theme/theme.dart';
import 'accounts_demo.dart';
import 'backup_restore.dart';
import 'setup.dart';
import 'widgets.dart';

/// The gear's two pages: the app's own settings, and the department's room.
///
/// He asked for both - the department as a destination of its own on the bar
/// (21 Dec 17:36:27) and the gear holding two pages, app settings and the rota
/// rules and department (21 Dec 22:02:17). So the department page is one page
/// with two ways in: its tab, and the gear's second door. A shortcut, not a
/// second copy.
class SettingsPage extends StatelessWidget {
  /// True when the page is shown inside the shell. The shell draws the app bar,
  /// so an embedded page draws no second title.
  final bool embedded;

  /// The month the shell is showing, passed to the department room so its
  /// coverage arithmetic names the month on screen.
  final DateTime? month;

  /// Whether the department can already build, decided by the shell: [canBuild]
  /// lives in the shell, and a settings page that imported the shell would
  /// close a circle.
  final bool canBuild;

  const SettingsPage({
    super.key,
    this.embedded = false,
    this.month,
    this.canBuild = false,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);

    final store = AppScope.of(context);
    final doors = ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
      children: [
        // Rule 1 and rule 2: the app is a builder for any department, and a
        // second one is set up from the beginning with nothing inherited. The
        // switch sits where the departments are listed, so the head sees which
        // one he is editing before he edits it.
        if (store.departments.length > 1) ...[
          for (final d in store.departments)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _SettingsDoor(
                icon: d.id == store.activeId
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                title: d.name.isEmpty ? l.t('unnamedDepartment') : d.name,
                subtitle: d.hospital.isEmpty ? null : d.hospital,
                onTap: () => store.setActiveDepartment(d.id),
              ),
            ),
          const SizedBox(height: 4),
        ],
        _SettingsDoor(
          icon: Icons.tune,
          title: l.t('department'),
          subtitle: canBuild ? null : l.t('guidedPath'),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => canBuild
                ? SetupPage(month: month)
                : GuidedSetupPage(month: month),
          )),
        ),
        const SizedBox(height: 12),
        _SettingsDoor(
          icon: Icons.palette_outlined,
          title: l.t('appSettings'),
          subtitle: l.t('settingsHint'),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => const AppSettingsPage(),
          )),
        ),
        const SizedBox(height: 12),
        _SettingsDoor(
          icon: Icons.settings_backup_restore_outlined,
          title: BackupRestorePage.title(context),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => const BackupRestorePage(),
          )),
        ),
        const SizedBox(height: 12),
        // Accounts, and it says demo in its own name. The section exists so a
        // head can sign in before the service is deployed; it reads no month and
        // writes none, and a door that called itself "Accounts" while doing a
        // tenth of that would be the kind of promise he asked me to stop making.
        _SettingsDoor(
          icon: Icons.badge_outlined,
          title: l.t('accountsDemo'),
          subtitle: l.t('accountsDemoHint'),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => const AccountsDemoPage(),
          )),
        ),
        const SizedBox(height: 12),
        // A second department, from the beginning: a fresh id, nothing copied
        // from the one on screen, and the guided path opens on it.
        _SettingsDoor(
          icon: Icons.add_circle_outline,
          title: l.t('newDepartment'),
          subtitle: l.t('newDepartmentHint'),
          onTap: () async {
            final starter = starterDepartmentConfig();
            await store.saveDepartment(starter);
            await store.setActiveDepartment(starter.id);
            if (!context.mounted) return;
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => GuidedSetupPage(month: month)));
          },
        ),
      ],
    );

    if (embedded) return doors;
    return Scaffold(
      appBar: titledBar(context, title: l.t('settings')),
      body: doors,
    );
  }
}

/// One door on the settings page.
class _SettingsDoor extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  const _SettingsDoor({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    // A Card rather than a SectionCard: a SectionCard carries a title row, and
    // a door's name is the first line of its own body, not a heading over it.
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Row(
            children: [
              Icon(icon, color: p.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle!,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: p.muted)),
                    ],
                  ],
                ),
              ),
              Icon(opensChevron(context), color: p.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// The app's own settings: the language, the palette, the data and the build
/// stamp - what the single page held before the gear had two.
class AppSettingsPage extends StatelessWidget {
  const AppSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final l = L10n.of(context);

    return Scaffold(
      // "App settings", not "Settings": the department is a destination of its
      // own on the bar, so this page is only ever the app's own settings and it
      // says so. Same key the two-door version used, kept because the page it
      // named is the page it still names.
      appBar: titledBar(context, title: l.t('appSettings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          Text(l.t('language'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _ChoiceTile(
                  label: l.t('languageEnglish'),
                  selected: store.languageCode == 'en',
                  onTap: () => store.setLanguage('en'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ChoiceTile(
                  label: l.t('languageArabic'),
                  selected: store.languageCode == 'ar',
                  onTap: () => store.setLanguage('ar'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text(l.t('pickTheme'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(l.t('settingsHint'),
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          for (final palette in palettes) ...[
            _ThemeCard(
              palette: palette,
              selected: store.themeId == palette.id,
              onTap: () => store.setTheme(palette.id),
            ),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 24),
          _DataCard(store: store, l: l),
          const SizedBox(height: 24),
          _AboutPanel(l: l),
        ],
      ),
    );
  }
}

/// What this build is, and which rules it was built against. A head of
/// department has to be able to answer "is this the rules version we agreed to"
/// without a developer, so the answer is on a screen he can open, and it is
/// generated at build time from the rules text the app carries - never typed.
/// The two resets. Each one deletes exactly what its confirmation says, and
/// the confirmation names the things in the department's own words - doctors,
/// months, settings - rather than asking "are you sure".
///
/// A backup of what is about to go is written first. If it cannot be written,
/// nothing is deleted: a reset that has no record of what it destroyed is worse
/// than a reset that did not happen.
class _DataCard extends StatelessWidget {
  final AppStore store;
  final L10n l;
  const _DataCard({required this.store, required this.l});

  int get _months => store.months.length;
  int get _approved => store.months.values.where((m) => m.isApproved).length;
  int get _departments => store.departments.length;
  int get _doctors => store.departments.fold<int>(0, (n, d) => n + d.doctors.length);
  int get _requests => store.requests.length;

  Future<void> _run(BuildContext context, {required bool factory}) async {
    final path = await store.writeBackup(includeDepartments: factory);
    if (path == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l.t('backupFailed'))));
      }
      return;
    }
    if (factory) {
      await store.factoryReset();
    } else {
      await store.clearRosters();
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${l.t(factory ? 'factoryResetDone' : 'clearRostersDone')}'
            ' · ${l.t('backupSaved')}: $path')));
  }

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l.t('clearRosters')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('clearRostersWhat')),
            const SizedBox(height: 8),
            Text('• ${l.count('month', _months)}'
                '${_approved > 0 ? ' · ${l.count('approved', _approved)}' : ''}'),
            const SizedBox(height: 8),
            Text(l.t('clearRostersKeeps')),
            const SizedBox(height: 8),
            Text(l.t('backupFirst'),
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.t('cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.t('clearRosters')),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await _run(context, factory: false);
    }
  }

  Future<void> _confirmFactory(BuildContext context) async {
    final word = l.t('confirmWord');
    final typed = TextEditingController();
    var matches = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
        scrollable: true,
          title: Text(l.t('factoryReset')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.t('factoryResetWhat')),
              const SizedBox(height: 8),
              Text('• ${l.count('department', _departments)}'
                  ' · ${l.count('doctor', _doctors)}'),
              Text('• ${l.count('month', _months)}'
                  '${_approved > 0 ? ' · ${l.count('approved', _approved)}' : ''}'),
              Text('• ${l.t('settingsToo')}'),
              if (_requests > 0)
                Text('• ${l.count('request', _requests)}'),
              const SizedBox(height: 8),
              Text(l.t('noUndo'),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: paletteOf(context).warning)),
              const SizedBox(height: 8),
              Text(l.t('backupFirst'),
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
              TextField(
                controller: typed,
                onChanged: (v) => setLocal(
                    () => matches = v.trim().toUpperCase() == word.toUpperCase()),
                decoration: InputDecoration(
                    labelText: l.t('typeToConfirm').replaceAll('{word}', word)),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l.t('cancel'))),
            FilledButton(
              onPressed:
                  matches ? () => Navigator.pop(context, true) : null,
              child: Text(l.t('factoryReset')),
            ),
          ],
        ),
      ),
    );
    if (ok == true && context.mounted) {
      await _run(context, factory: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('dataSection'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(l.t('dataSectionHint'),
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _confirmClear(context),
              icon: const Icon(Icons.delete_sweep_outlined, size: 18),
              label: Text(l.t('clearRosters')),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _confirmFactory(context),
              style: OutlinedButton.styleFrom(
                  foregroundColor: p.warning,
                  side: BorderSide(color: p.warning.withValues(alpha: 0.5))),
              icon: const Icon(Icons.restart_alt, size: 18),
              label: Text(l.t('factoryReset')),
            ),
          ],
        ),
      ),
    );
  }
}

class _AboutPanel extends StatelessWidget {
  final L10n l;
  const _AboutPanel({required this.l});

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final base = Theme.of(context).textTheme.bodySmall ?? const TextStyle();
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 136, child: Text(label, style: base)),
              // A gap, so a label that fills its box never runs into the value
              // beside it.
              const SizedBox(width: 8),
              Expanded(
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: SelectableText(value, style: base),
                ),
              ),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.t('about'), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(l.t('aboutLine'), style: base.copyWith(color: p.muted)),
        const SizedBox(height: 6),
        // AR5: the line he approved, in his words, under what the app is.
        Text(l.t('everyShift'), style: base.copyWith(color: p.muted)),
        const SizedBox(height: 10),
        row(l.t('appVersion'), BuildStamp.appVersion),
        row(l.t('rulesVersion'), BuildStamp.rulesVersion),
        row(l.t('builtOn'), BuildStamp.builtAt),
        // The wait a head sees as a blank screen, as a number: from the first
        // line of main() to the first frame drawn.
        row(l.t('bootToFirstFrame'), BootTiming.describe),
        // The build names the rule text it was built against, hash and all, so
        // a head can compare it with the document he holds. The two hashes are
        // the text as recomputed from the shipped block and the exact file this
        // build ships; they agree when the build is sound.
        row(l.t('rulesHash'), BuildStamp.rulesSha256),
        row(l.t('rulesDeclaredHash'), BuildStamp.rulesReferenceSha256),
        row(l.t('rulesFileHash'), BuildStamp.shippedBytesSha256),
        const SizedBox(height: 6),
        Text(l.t('rulesVersionNote').replaceAll('{version}', BuildStamp.rulesVersion),
            style: base.copyWith(color: p.muted)),
      ],
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ChoiceTile({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? p.primary.withValues(alpha: 0.10) : p.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: selected ? p.primary : p.border, width: selected ? 2 : 1),
        ),
        child: Text(label,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: selected ? p.primary : null, fontSize: 16)),
      ),
    );
  }
}

class _ThemeCard extends StatelessWidget {
  final AppPalette palette;
  final bool selected;
  final VoidCallback onTap;
  const _ThemeCard(
      {required this.palette, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final active = paletteOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? active.primary : palette.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    palette.name(l.locale.languageCode),
                    style: TextStyle(
                      fontFamily: 'Tajawal',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: palette.text,
                    ),
                  ),
                ),
                if (selected)
                  Icon(Icons.check_circle, color: active.primary, size: 20),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (final color in [
                  palette.background,
                  palette.surface,
                  palette.primary,
                  palette.accent,
                  palette.warning,
                ])
                  Container(
                    width: 26,
                    height: 26,
                    margin: const EdgeInsetsDirectional.only(end: 8),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: palette.border),
                    ),
                  ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    l.t('paletteRoles'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: 'Tajawal',
                        fontSize: 10,
                        height: 1.2,
                        color: palette.muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            MiniGridPreview(palette: palette),
          ],
        ),
      ),
    );
  }
}


