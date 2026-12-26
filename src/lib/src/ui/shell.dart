import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../model/model.dart';
import '../store/store.dart';
import '../validation/validator.dart';
import 'import_month.dart';
import 'backup_restore.dart';
import 'month.dart';
import 'month_wizard.dart';
import 'setup.dart';
import 'settings.dart';
import 'today.dart';
import 'rota.dart';
import 'widgets.dart';

// test/today_caption_test.dart reads the caption through this library, so the
// one function that decides those three sentences is exported here rather than
// copied into a second place.
export 'today.dart' show buildCaption;

/// Rule 47's five screens, one tab each - Today, the rota, the check, the month
/// and the export - and the department's own room as the sixth.
///
/// The gear in the header holds the app's own settings: the language, the
/// palette, the data and the build stamp. The department is not a door inside
/// those and not a sub-page of them - it is a destination on the bar, because a
/// head changes a code or adds a doctor far more often than he changes a
/// palette, and a room he opens daily should not be behind a gear.
///
/// No page is reachable two ways: the department only from its tab, the app's
/// settings only from the gear.
///
/// One tab is one task. The month you are looking at belongs to the shell, not
/// to a tab, so switching tabs never changes the month under you and no tab
/// rebuilds anything to show it.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  /// The day the seven-day strip on Today asked to see, kept here because the
  /// strip and the month are two tabs of one screen: the tap sets the day and
  /// the month reads it.
  DateTime? _focusDay;
  late int year;
  late int month;
  bool _initialised = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    _initialised = true;
    final now = DateTime.now();
    year = now.year;
    month = now.month;
    final store = AppScope.of(context);
    if (store.months.isNotEmpty) {
      final keys = store.months.keys.toList()..sort();
      final parts = keys.last.split('-');
      year = int.parse(parts[0]);
      month = int.parse(parts[1]);
    }
  }

  void _shiftMonth(int delta) {
    var m = month + delta;
    var y = year;
    if (m < 1) {
      m = 12;
      y -= 1;
    } else if (m > 12) {
      m = 1;
      y += 1;
    }
    setState(() {
      month = m;
      year = y;
    });
  }

  String _label(L10n l) => '${l.month(month)} $year';

  /// Why this month cannot be built, as the key the screen shows, or null when
  /// it can. Three facts and no others, each named: no department at all, no
  /// doctors, no cover.
  ///
  /// The cover question goes through the department's own `postsInMonth`, which
  /// reads both the weekday default and a single day's own entry (rule 21), so
  /// a department whose cover is all per-day is not refused for having an empty
  /// weekday map. That is the same call `canBuild` makes below; this is the
  /// narrower question the Month tab asks, because the design names these
  /// reasons and the tab has to say which one it is.
  String? _blockerFor(DepartmentConfig? config) {
    if (config == null) return 'generateBlockedNoDepartment';
    if (config.doctors.isEmpty) return 'generateBlockedNoDoctors';
    if (config.postsInMonth(year, month) <= 0) return 'generateBlockedNoCover';
    return null;
  }

  /// Builds the month through the store, which owns the path, and says what it
  /// answered. No exception reaches the screen: the store answers with a key -
  /// blocked, or failed - and this reads it. The month itself arrives by the
  /// store's own notification, so nothing here puts it on the screen.
  /// True while the month is being built. The build runs off this thread, so
  /// this flag reaches the screen and the button can say it is working instead
  /// of looking dead for the seconds a big department takes.
  bool _generating = false;

  Future<void> _generate() async {
    if (_generating) return;
    final store = AppScope.of(context);
    final l = L10n.of(context);
    setState(() => _generating = true);
    final result = await store.generateMonth(year: year, month: month);
    if (!mounted) return;
    setState(() => _generating = false);
    final blocked = result.blockedKey;
    if (blocked != null) {
      _say(l.t(blocked));
      return;
    }
    final error = result.errorKey;
    if (error != null) {
      final reason = l.t(error);
      // A key the table does not carry comes back as itself; then the sentence
      // says only that it failed, rather than printing a key at a doctor. The
      // reason is appended with a colon, exactly as generate.dart already
      // appends it, so the one existing key keeps its words and needs no
      // placeholder.
      _say(reason == error
          ? l.t('generateFailed')
          : '${l.t('generateFailed')}: $reason');
      return;
    }
    // Rule 44's completion line, with its numbers: the month the store now
    // holds is the record the table draws, so the filled/required pair is read
    // off it rather than counted here. A count made on the screen can look
    // right while describing a different month, which is the failure this line
    // exists to end.
    final stored = store.monthFor(year, month);
    final report = stored?.report ?? result.schedule?.report;
    // A month whose posts are all covered can still leave doctors below their
    // own numbers, and "The month is built. covered / needed: 93 / 93" read as
    // success while nine doctors sat under their number. The line carries both
    // facts: the posts, and how many doctors are under. Silence about the
    // second is the part that misled.
    //
    // The gaps are read off the same report the month card draws its warning
    // from - BreachReport.of(config, schedule) - and not off
    // MonthSchedule.report, which is a GenerationReport and carries no
    // numberGaps at all. One source, so the line and the card cannot state two
    // different counts.
    final underSchedule = stored ?? result.schedule;
    final department = store.config;
    final under = (underSchedule == null || department == null)
        ? 0
        : BreachReport.of(department, underSchedule).numberGaps.length;
    final underLine = under == 0
        ? ''
        : ' \u00b7 ${l.count('doctor', under)} ${l.t('offNumberShort')}';
    _say(report == null
        ? l.t('generateDone')
        : '${l.t('generateDone')} ${l.t('coveredNeeded')}: '
            '${report.filled} / ${report.required}$underLine');
  }

  /// The import door. A workbook is the other way a month arrives, and it had
  /// no door: import_month.dart was imported at the top of this file and never
  /// called, so the whole flow existed and nothing could reach it. The button
  /// sits on the month's own screen, beside Generate again, because that is
  /// where a head is when he wants the month that already exists on paper.
  Future<void> _import() async {
    final store = AppScope.of(context);
    await importRosterFlow(context, store, year, month);
  }

  /// The month wizard (item 52): the month, the department, the size, the
  /// build. It runs on the month under the bar, and its last step hands the
  /// head to this same month tab, where it is reviewed and approved.
  Future<void> _openWizard() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => MonthWizardPage(
        year: year,
        month: month,
        onOpenMonth: () => setState(() => _tab = 3),
      ),
    ));
  }

  void _say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  /// The month in hand, but only when it is approved: Rota reads a record, not
  /// a draft.
  /// The month that exists and is not approved, or null.
  MonthSchedule? _draftMonth(AppStore store) {
    final m = store.monthFor(year, month);
    if (m == null || m.isApproved) return null;
    return m;
  }

  MonthSchedule? _approvedMonth(AppStore store) {
    final m = store.monthFor(year, month);
    if (m == null || !m.isApproved) return null;
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final l = L10n.of(context);
    final config = store.config;
    final schedule = store.previewFor(year, month) ?? store.monthFor(year, month);

    return Scaffold(
      appBar: titledBar(
        context,
        title: l.t('appTitle'),
        actions: [
          // The design's header carries the app's own doors in one row: the
          // backup, the export, and settings. Each opens something real - an
          // icon that opens nothing is the fault he named on the month.
          IconButton(
            tooltip: BackupRestorePage.title(context),
            icon: const Icon(Icons.settings_backup_restore),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const BackupRestorePage())),
          ),
          IconButton(
            tooltip: l.t('export'),
            icon: const Icon(Icons.ios_share),
            onPressed: () => setState(() => _tab = 4),
          ),
          // One action in the header, and it is the gear. Requests are a card
          // on Today, where the count already is; a second door to the same
          // room is the duplication he asked me to stop drawing.
          // The gear in the header, as rule 47 says: settings are not a tab.
          IconButton(
            tooltip: l.t('settings'),
            icon: const Icon(Icons.settings_outlined),
            // The gear opens the app's own settings and only the gear does: the
            // palette, the language, the data and the build stamp are not on the
            // bar, and no page is reachable two ways.
            // The gear holds two pages: app settings, and the department's own
            // room. The department page is the same page the sixth destination
            // mounts - one page, two ways in, because he asked for both.
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => SettingsPage(
                    month: DateTime(year, month),
                    canBuild: canBuild(config, year: year, month: month),
                  ),
                )),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: IndexedStack(
          index: _tab,
          children: [
            TodayScreen(
              header: _MonthBar(label: _label(l), onShiftMonth: _shiftMonth),
              store: store,
              config: config,
              // Today reads the approved rota, not the month in hand: what is
              // happening now is what the department has approved, and a draft
              // is not that. Rota reads the same record; Month keeps the draft.
              schedule: _approvedMonth(store),
              // The month in hand, so the month card's button builds this one
              // and no other.
              month: DateTime(year, month),
              // Today is a view: every action opens another screen. A day cell
              // goes to the month, the department line to the department's own
              // room - by selecting the destination rather than pushing a
              // second copy of it. The month card builds; it does not navigate.
              // A tap on a day carries that day: the month opens on it, marks
              // it, and shows it. Throwing the argument away (it used to be
              // `(_) =>`) opened the month at the first of the month, which on
              // a phone could leave the chosen day off the screen entirely.
              onOpenDay: (day) => setState(() {
                _focusDay = day;
                _tab = 3;
              }),
              // The Department card's chevron opens the department's room - the
              // same page the bar's sixth destination mounts.
              onOpenDepartment: () => setState(() => _tab = 5),
              // The month card's link opens the month screen, where building
              // the month belongs. Same raise as the seven-day strip: one
              // screen, one upload.
              onOpenMonth: () => setState(() => _tab = 3),
              // The month that exists but is not approved. Today reads the
              // approved month, so without this it cannot tell "nothing built"
              // from "built and waiting for the head" - and it told the second
              // one the first one's sentence.
              draftMonth: _draftMonth(store),
            ),
            // Rota shows an approved month and nothing else: a month that has
            // not been approved has no rota to read.
            RotaTab(
                config: config,
                approved: _approvedMonth(store),
                label: _label(l),
                onShiftMonth: _shiftMonth),
            _CheckTab(config: config, schedule: schedule, label: _label(l)),
            _MonthTab(
                config: config,
                schedule: schedule,
                // A day that was asked for wins. With none, the month opens on
                // today when today is in the month under the bar.
                focusDay: _focusDay ??
                    (schedule != null &&
                            schedule.year == DateTime.now().year &&
                            schedule.month == DateTime.now().month
                        ? DateTime.now()
                        : null),
                label: _label(l),
                onShiftMonth: _shiftMonth,
                blocker: _blockerFor(config),
                onGenerate: _generate,
                generating: _generating,
                onImport: _import,
                onOpenWizard: _openWizard,
                // The department's own room: the blocked sentence names what
                // the department has not answered, so the door beside it goes
                // there and not to the app's settings.
                onOpenSettings: () => setState(() => _tab = 5)),
            _ExportTab(config: config, schedule: schedule, label: _label(l)),
            // The department's own room, as a destination of its own. His
            // later word overrides the earlier bar: department settings is a
            // tab that stands out on its own, not a door inside app settings.
            // The same two states the card used to carry - the guided path
            // while the department cannot build, its own settings once it can.
            //
            // Read off the store on every build, never cached: a tab that
            // decides once, while the store is still empty, shows a blank
            // wizard over a department that already exists - and finishing that
            // wizard writes a second department and makes it active, so the
            // month afterwards can come from either one with nothing on screen
            // saying which.
            // The key is the department's id: switching departments must build
            // a new page, not keep the state of the one before it. Without it a
            // head who switched to his second department would be looking at the
            // first one's fields until he left the tab.
            canBuild(config, year: year, month: month)
                ? SetupPage(
                    key: ValueKey(config?.id),
                    embedded: true,
                    month: DateTime(year, month))
                : GuidedSetupPage(
                    key: ValueKey(config?.id),
                    embedded: true,
                    month: DateTime(year, month)),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        // The design's active tab is a navy pill, not a teal dot. The palette's
        // primary is that navy (#123A5E) and its accent is the teal the bar used
        // to draw; the design picks the first, and a 16 radius, the card family.
        indicatorColor: paletteOf(context).primary,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(
              icon: const Icon(Icons.today_outlined),
              selectedIcon: const Icon(Icons.today),
              label: l.t('today')),
          NavigationDestination(
              icon: const Icon(Icons.grid_on_outlined),
              selectedIcon: const Icon(Icons.grid_on),
              label: l.t('rotaTab')),
          NavigationDestination(
              icon: const Icon(Icons.fact_check_outlined),
              selectedIcon: const Icon(Icons.fact_check),
              label: l.t('checkTab')),
          NavigationDestination(
              icon: const Icon(Icons.calendar_month_outlined),
              selectedIcon: const Icon(Icons.calendar_month),
              label: l.t('month')),
          NavigationDestination(
              icon: const Icon(Icons.ios_share_outlined),
              selectedIcon: const Icon(Icons.ios_share),
              label: l.t('export')),
          // The design's last destination is Settings, not the department: the
          // department is a room inside settings, and the bar names the door a
          // head actually looks for.
          NavigationDestination(
              icon: const Icon(Icons.settings_outlined),
              selectedIcon: const Icon(Icons.settings),
              label: l.t('settings')),
        ],
      ),
    );
  }
}

/// Rule 64's five steps, read off the department itself: the hospital and its
/// weekend, the codes and their times, the cover of each day, the limits, and
/// the doctors with their leave. A department that has not answered them has
/// nothing to build from, so the build waits.
bool canBuild(DepartmentConfig? config, {int? year, int? month}) {
  if (config == null) return false;
  if (config.hospital.trim().isEmpty) return false;
  if (config.shiftCodes.isEmpty) return false;
  // Rule 21: cover can live in a day's own entry, so the question is not whether
  // the weekday map has entries but whether the month being built has a post on
  // any day. A gate that asks about the weekday map refuses a month whose cover
  // is all per-day, and passes one whose weekdays are all empty.
  final now = DateTime.now();
  if (config.postsInMonth(year ?? now.year, month ?? now.month) <= 0) {
    return false;
  }
  if (config.doctors.isEmpty) return false;
  for (final c in config.shiftCodes) {
    if (c.label.trim().isEmpty) return false;
  }
  return true;
}

String? _doctorName(DepartmentConfig? config, String? id) {
  if (config == null || id == null) return null;
  for (final d in config.doctors) {
    if (d.id == id) return d.name;
  }
  return null;
}

/// Shared frame for a tab: one scroll view, one padding, one place for the
/// month under the content.
class _TabBody extends StatelessWidget {
  final List<Widget> children;
  const _TabBody({required this.children});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _MonthBar extends StatelessWidget {
  final String label;
  final void Function(int) onShiftMonth;
  const _MonthBar({required this.label, required this.onShiftMonth});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // The row mirrors in a right-to-left locale but the icons do not, so the
        // icon has to be chosen for the direction the month actually moves:
        // previous is "back", and back points right on an Arabic screen. Fixed
        // chevron_left/chevron_right read as reversed there, which is what he
        // reported on 22 December.
        IconButton(
          onPressed: () => onShiftMonth(-1),
          icon: Icon(backChevron(context)),
        ),
        Expanded(
          child: Text(label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium),
        ),
        IconButton(
          onPressed: () => onShiftMonth(1),
          icon: Icon(forwardChevron(context)),
        ),
      ],
    );
  }
}

/// The rota: the grid, and nothing else.
/// The check: what passed and what did not, in words.
class _CheckTab extends StatelessWidget {
  final DepartmentConfig? config;
  final MonthSchedule? schedule;
  final String label;
  const _CheckTab({required this.config, required this.schedule,
      required this.label});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final base = Theme.of(context).textTheme.bodySmall;

    if (config == null || schedule == null) {
      return _TabBody(children: [
        SectionCard(
          title: l.t('checkTab'),
          child: Text(l.t('notGenerated'),
              style: Theme.of(context).textTheme.bodyMedium),
        ),
      ]);
    }

    final report = Validator(config!).run(schedule!);
    final failing = report.rules
        .where((r) => r.breaches.isNotEmpty)
        .toList(growable: false);

    return _TabBody(children: [
      SectionCard(
        title: l.t('checkTab'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              report.hardFailures.isEmpty
                  ? '${l.t('checkClean')}  ($label)'
                  : '${l.t('checkShort')}  ($label)',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            // Rule 32: the month's size is the doctors' numbers when they
            // exceed the cover, and the difference is the surplus. The same
            // line the month card carries is carried here too - a number this
            // size is not a fact for one screen only, and Check is where the
            // head goes to judge the month.
            if (schedule!.report.surplusPlaced > 0) ...[
              const SizedBox(height: 6),
              Text(
                l
                    .t('surplusLine')
                    .replaceAll(
                        '{posts}', '${schedule!.report.baseRequirement}')
                    .replaceAll(
                        '{surplus}', '${schedule!.report.surplusPlaced}'),
                style: base,
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 14),
      for (final r in failing)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SectionCard(
            title: l.isolateDigits('${r.rule}. ${r.title}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final b in r.breaches.take(6))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    // The date in a breach is read, not printed: a stored
                    // 2026-12-06 is the record's form, and the head reads the
                    // day the app writes everywhere else (item 50).
                    child: Text(
                      l.isolateDigits([
                        if (b.doctor != null && b.doctor!.isNotEmpty) b.doctor!,
                        if (b.date != null && b.date!.isNotEmpty)
                          l.dateKeyLabel(b.date!),
                        b.key == null
                            ? b.detail
                            : l.breachText(b.key, b.args, b.detail),
                      ].join(' - ')),
                      style: base,
                    ),
                  ),
                if (r.breaches.length > 6)
                  Text(l.digits('+${r.breaches.length - 6}'),
                      style: base?.copyWith(color: p.muted)),
              ],
            ),
          ),
        ),
      if (failing.isEmpty)
        Text(l.t('checkNothing'), style: base?.copyWith(color: p.muted)),
    ]);
  }
}

/// The month: the numbers and the cover.
class _MonthTab extends StatelessWidget {
  final DepartmentConfig? config;
  final MonthSchedule? schedule;
  final String label;

  /// The day the seven-day strip on Today asked for. The month opens on it and
  /// marks it; when no day was asked for, the current day is used if it falls
  /// in the month on screen, so the month opens where the reader is.
  final DateTime? focusDay;
  final void Function(int) onShiftMonth;

  /// Why the month cannot be built, as a string key, or null when it can. The
  /// shell decides it, because the shell is what holds the month under the bar.
  final String? blocker;

  /// The build itself. It goes through the store, which owns the path and the
  /// engine behind it; this screen only presses it and reads the answer.
  final Future<void> Function()? onGenerate;

  /// Whether that build is running now.
  final bool generating;

  /// The blocked state's one door: the department's own room.
  final VoidCallback? onOpenSettings;
  final VoidCallback? onImport;

  /// The month wizard's door, on both states of this tab: a department building
  /// its first month needs the path more than the button, and a head rebuilding
  /// one may want the four questions rather than the one button.
  final VoidCallback? onOpenWizard;

  const _MonthTab({required this.config, required this.schedule,
      required this.label, required this.onShiftMonth, this.blocker,
      this.onGenerate, this.onOpenSettings, this.onImport,
      this.onOpenWizard,
      this.generating = false, this.focusDay});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    if (schedule == null) {
      return _TabBody(children: [
        _MonthBar(label: label, onShiftMonth: onShiftMonth),
        _MonthEmpty(
          label: label,
          blocker: blocker,
          onGenerate: onGenerate,
          onOpenSettings: onOpenSettings,
          onOpenWizard: onOpenWizard,
          generating: generating,
        ),
      ]);
    }
    final s = schedule!;
    final approved = s.state == MonthState.approved;
    // The month screen owns its own scroll and its own Scaffold, so the tab
    // gives it a bounded box instead of wrapping it in the tab's scroll view: a
    // Scaffold inside a SingleChildScrollView has no height and throws.
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
        child: _MonthBar(label: label, onShiftMonth: onShiftMonth),
      ),
      const SizedBox(height: 4),
      // One small line, not a block: the month's state in the head's words.
      // The orange panel that used to sit here was the biggest thing on the
      // screen and it was about the code, not about the month.
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
              color: approved ? p.muted : const Color(0xFF1E9E5A),
              shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Text(approved ? l.t('approved') : l.t('savedStillEditable'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted)),
      ]),
      const SizedBox(height: 8),
      // The month is one screen. The tab hosts it; the page is not repeated
      // here as a summary card with its own buttons (his decision, 25 Dec).
      Expanded(
        child: MonthPage(
          schedule: s,
          focusDay: focusDay,
          embedded: true,
          onGenerate: onGenerate,
          onImport: onImport,
          generating: generating,
        ),
      ),
      // The month wizard (item 52). The month screen owns Approve, Generate and
      // Import - his decision of 25 December, one screen for the month - so the
      // wizard is not a second set of buttons above it: it is one quiet line
      // under the page, and the same door the empty month carries.
      if (onOpenWizard != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
          child: TextButton.icon(
            key: const Key('month-wizard'),
            onPressed: generating ? null : () => onOpenWizard!(),
            icon: const Icon(Icons.alt_route, size: 18),
            label: Text(l.t('wizardOpen')),
          ),
        ),
    ]);
  }
}

/// The Month tab with no month in it, as he designed it on 21 December: one
/// sentence in the middle of the screen, and one action under it.
///
/// Two states, and the difference is the blocker. Ready: the sentence says the
/// month has not been generated yet and the action is Generate. Blocked: the
/// sentence names the one thing the department has not answered, and the action
/// is the door to the department's room instead. A Generate button on a
/// department with no doctors is a button that cannot work, which is what the
/// screen showed him before this.
class _MonthEmpty extends StatelessWidget {
  final String label;
  final String? blocker;
  final Future<void> Function()? onGenerate;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenWizard;
  final bool generating;

  const _MonthEmpty({required this.label, this.blocker, this.onGenerate,
      this.onOpenSettings, this.onOpenWizard, this.generating = false});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final key = blocker ?? 'monthNotGenerated';
    final sentence = l.t(key).replaceAll('{month}', label);
    final canGenerate = blocker == null && onGenerate != null;

    return SizedBox(
      // The sentence sits in the middle of what is left of the screen, the way
      // the design draws it, and the column still scrolls if the text wraps to
      // four lines at a narrow width.
      height: MediaQuery.sizeOf(context).height * 0.55,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Text(
                sentence,
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyLarge
                    ?.copyWith(color: p.muted, height: 1.5),
              ),
            ),
            const SizedBox(height: 26),
            if (canGenerate)
              FilledButton(
                // Disabled, not just guarded: the guard inside _generate() already
                // swallows a second press, but a button that stays lit while the
                // month is building is a button that looks pressable and answers
                // nothing. Null is the only state Flutter draws as disabled.
                onPressed: generating ? null : () => onGenerate!(),
                style: FilledButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 34, vertical: 16),
                ),
                child: generating
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 10),
                          Text(l.t('generating')),
                        ],
                      )
                    : Text(l.t('generateAction')),
              )
            else if (blocker != null)
              TextButton(
                onPressed: onOpenSettings,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l.t('openSettings')),
                    const SizedBox(width: 4),
                    // A direction glyph is drawn, never mirrored: it points the
                    // way the reader reads, in either language.
                    Icon(forwardChevron(context), size: 18),
                  ],
                ),
              ),
            // The month wizard, on the empty month too. A department building
            // its first month is exactly who the four questions are for, and
            // this is the screen he lands on: without this door the path would
            // only exist after the month already existed.
            if (onOpenWizard != null) ...[
              const SizedBox(height: 10),
              TextButton(
                key: const Key('month-wizard'),
                onPressed: generating ? null : () => onOpenWizard!(),
                child: Text(l.t('wizardOpen')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The export: what the month can be handed out as, and whether it may.
class _ExportTab extends StatelessWidget {
  final DepartmentConfig? config;
  final MonthSchedule? schedule;
  final String label;
  const _ExportTab({required this.config, required this.schedule,
      required this.label});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    if (schedule == null) {
      return _TabBody(children: [
        SectionCard(
          title: l.t('export'),
          child: Text(l.t('notGenerated'),
              style: Theme.of(context).textTheme.bodyMedium),
        ),
      ]);
    }
    final s = schedule!;
    return _TabBody(children: [
      SectionCard(
        title: l.t('export'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 6),
            Text(
              s.canExport ? l.t('monthReady') : l.t('exportNeedsApproval'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: s.canExport
                  ? () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => MonthPage(schedule: s)))
                  : null,
              icon: const Icon(Icons.ios_share, size: 18),
              label: Text(l.t('export')),
            ),
          ],
        ),
      ),
    ]);
  }
}
