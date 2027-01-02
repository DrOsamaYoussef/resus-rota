import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../model/model.dart';
import '../store/store.dart';
import '../validation/validator.dart';
import 'import_month.dart';
import 'backup_restore.dart';
import 'month.dart';
import 'export_actions.dart';
import 'rule_titles.dart';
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
  /// The clock Today reads, so a screen that prints today's date can be held
  /// still in a test. Null means the device's own clock.
  final DateTime Function()? now;

  const HomeShell({super.key, this.now});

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

  /// The month that holds today, for the bar on Today. Same source as the
  /// cards: the device date, not the month in hand.
  String _todayLabel(L10n l) {
    final now = DateTime.now();
    return '${l.month(now.month)} ${now.year}';
  }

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
    // Rule 2: a department whose steps nobody confirmed does not build, and the
    // Month tab says so here rather than letting the press fail afterwards. The
    // sentence is the store's own key, so the two cannot disagree about why.
    if (!config.allStepsConfirmed) return 'generateBlockedUnconfirmed';
    return null;
  }

  /// The door beside that sentence: confirm the five steps in one tap and build
  /// the month, from the screen that said the button could not work. A gate with
  /// no way through is worse than no gate (his word, 29 December).
  Future<void> _confirmDefaultsAndBuild() async {
    final store = AppScope.of(context);
    final config = store.config;
    if (config == null) return;
    await store.saveConfig(config.confirming(setupStepKeys));
    if (!mounted) return;
    await _generate();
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
    // The button comes back whatever happens. It used to come back only on the
    // line after the await, so a build that ended any other way left the screen
    // on a spinner with a dead button until the page was reloaded.
    MonthGeneration result;
    try {
      result = await store.generateMonth(year: year, month: month);
    } on Object catch (error) {
      if (mounted) setState(() => _generating = false);
      if (mounted) _say(l.t('generateFailed'));
      debugPrint('generate threw: $error');
      return;
    } finally {
      if (mounted && _generating) setState(() => _generating = false);
    }
    if (!mounted) return;
    final blocked = result.blockedKey;
    if (blocked != null) {
      _say(l.t(blocked));
      return;
    }
    final error = result.errorKey;
    if (error != null) {
      // The key's own sentence. The engine's words are appended only when the
      // engine sent any: prefixing every key with `generateFailed` printed the
      // same sentence for a timeout, a refusal and a stop, and printed it twice
      // when the key itself was `generateFailed`.
      final said = l.t(error);
      final detail = (result.detail ?? '').trim();
      _say(detail.isEmpty ? said : '$said: $detail');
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

  /// His decision of 28 December 2026: a month can be deleted, with the month
  /// named in the question and the approved sheet called out when it is
  /// approved. What goes is the month and its days: the department, its doctors
  /// and every other month are not touched.
  Future<void> _deleteMonth() async {
    final store = AppScope.of(context);
    final schedule = store.monthFor(year, month);
    if (schedule == null) return;
    final l = L10n.of(context);
    final approved = schedule.state == MonthState.approved;
    final name = l.monthYear(schedule.year, schedule.month);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l.t('deleteMonth')),
        content: Text((approved
                ? l.t('deleteMonthApprovedBody')
                : l.t('deleteMonthBody'))
            .replaceAll('{month}', name)),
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
    if (sure != true || !mounted) return;
    final gone = await store.deleteActive(schedule,
        by: store.config?.headName ?? '');
    if (!mounted) return;
    if (gone) _say(l.t('deleteMonthDone').replaceAll('{month}', name));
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

  /// The approved month that holds today, whatever month the bar is on. Today
  /// is about the shift happening now: reading the month in hand made the two
  /// cards that answer that question - On duty and the seven days - go blank the
  /// moment the bar sat on another month, which is the state the app opens in
  /// after a month is built (the bar opens on the last month stored). Measured
  /// on the published build at 390 on 27 December: the bar read February 2027
  /// and On duty said "No shift is set for today" while December 2026 was
  /// approved and had the shift. The bar still moves the month; this only
  /// decides what Today reads.
  MonthSchedule? _approvedMonthHoldingToday(AppStore store) {
    final now = DateTime.now();
    final m = store.monthFor(now.year, now.month);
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
          // refresh, the export, and settings. Each opens something real - an
          // icon that opens nothing is the fault he named on the month.
          //
          // This was the backup icon (`settings_backup_restore`, which reads as
          // a refresh arrow) and it opened Backup & restore: an icon that
          // promised a refresh and delivered a page. Backup & restore is a door
          // in Settings, where it belongs; this button now re-reads the device
          // and says so (his decision, 27 December).
          IconButton(
            key: const Key('refresh'),
            tooltip: l.t('refresh'),
            icon: const Icon(Icons.refresh),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              await store.load();
              messenger.showSnackBar(
                  SnackBar(content: Text(l.t('refreshed'))));
            },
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
              // Today names the month it is about and does not switch it: the
              // cards under this bar answer "what is happening now", so a bar
              // that could move to another month made the screen contradict
              // itself. Month and Rota keep the switcher.
              header: _MonthBar(label: _todayLabel(l)),
              store: store,
              config: config,
              // Today reads the approved rota, not the month in hand: what is
              // happening now is what the department has approved, and a draft
              // is not that. Rota reads the same record; Month keeps the draft.
              now: widget.now,
              schedule: _approvedMonthHoldingToday(store),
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
                // The month the day lives in, not the month that happened to
                // be under the bar. The strip reaches past the end of the
                // month in hand, and on 27 December it opened February while
                // the reader had pressed 28 December: an answer that ignored
                // the tap. If the department has no month there, the month
                // screen says so in its own words - "has not been generated
                // yet" - instead of showing another month's grid and letting
                // it pass for a response.
                year = day.year;
                month = day.month;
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
                onConfirmDefaults: _confirmDefaultsAndBuild,
                generating: _generating,
                onImport: _import,
                onDelete: _deleteMonth,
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
            canBuild(config, year: year, month: month)
                ? SetupPage(embedded: true, month: DateTime(year, month))
                : GuidedSetupPage(
                    embedded: true, month: DateTime(year, month)),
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
          // head actually looks for. The label is the short one the language
          // file keeps for this bar: six labels share a 390-wide phone, and the
          // full word wraps to two lines there and breaks the bar.
          NavigationDestination(
              icon: const Icon(Icons.settings_outlined),
              selectedIcon: const Icon(Icons.settings),
              label: l.t('departmentTab')),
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
  // Rule 2: "no month is built until he answers ... every number is confirmed,
  // even when he keeps the default." A department whose steps are answered but
  // never confirmed is a set of numbers nobody stood behind, so it does not
  // build. The gate and the confirm buttons ship together: a gate with no door
  // is worse than no gate.
  if (!config.allStepsConfirmed) return false;
  return true;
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

  /// Null on Today: that bar names the month the screen is showing and does not
  /// move it. A month switcher on a screen about today promised a move the
  /// screen then contradicted - measured on the published build at 390 on 27
  /// December: the bar read February 2027 while the card under it said Sun 27
  /// December. Month and Rota keep the switcher, which is where a month is
  /// actually chosen (his decision, 27 December).
  final void Function(int)? onShiftMonth;
  const _MonthBar({required this.label, this.onShiftMonth});

  @override
  Widget build(BuildContext context) {
    final shift = onShiftMonth;
    if (shift == null) {
      return Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(label,
                  key: const Key('today-month-label'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        // The row mirrors in a right-to-left locale but the icons do not, so the
        // icon has to be chosen for the direction the month actually moves:
        // previous is "back", and back points right on an Arabic screen. Fixed
        // chevron_left/chevron_right read as reversed there, which is what he
        // reported on 22 December.
        IconButton(
          onPressed: () => shift(-1),
          icon: Icon(backChevron(context)),
        ),
        Expanded(
          child: Text(label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium),
        ),
        IconButton(
          onPressed: () => shift(1),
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
            // The rule number leads the title in both languages: an
            // unisolated title takes the page's direction and the number
            // travels to the end of the line (his report, 27 December 2026).
            title: l.isolateDigits(ownDirection(
                '${r.rule}. ${ruleTitle(r.rule, r.title, arabic: l.isArabic)}',
                arabic: l.isArabic)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // His rule, 27 December 2026: one fact is one line. A
                // sentence a rule repeats over several days is a fact about
                // those days, so the days are gathered into runs and the line
                // carries them - and no "+25", because every breach is shown.
                for (final line in breachLines(l, r.breaches))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    // The date in a breach is read, not printed: a stored
                    // 2026-12-06 is the record's form, and the head reads the
                    // day the app writes everywhere else (item 50).
                    child: Text(l.isolateDigits(line), style: base),
                  ),
                // The count sits on its own line under the list, never inside
                // a sentence: a number in the middle of a sentence is read as
                // part of it, and this one is about the list.
                //
                // A soft rule is not a breach and is not counted as one. Rule
                // 37 says its four ceilings are "reported, not enforced" and
                // that the department's own months sit past them; counting them
                // as breaches told a head his build had broken its own rules
                // when it had done exactly what the rule asks (his test of 27
                // December: five rule-37 ceilings read as five breaches).
                if (r.kind == RuleKind.soft)
                  Text(l.t('checkReportedOnly'),
                      style: base?.copyWith(color: p.muted))
                else
                  BreachCountLine(
                      count: r.breaches.length,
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

/// The count under a rule's list. A number on its own says nothing about what
/// it counts, so the number carries its word - "5 breaches", "1 breach",
/// and in Arabic the same two shapes - and a list with nothing in it shows no
/// count at all (his rule, 27 December 2026).
class BreachCountLine extends StatelessWidget {
  const BreachCountLine({super.key, required this.count, this.style});

  final int count;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return Text(L10n.of(context).breachCount(count), style: style);
  }
}

/// One line per distinct sentence. A rule that fires the same words for
/// several days states a fact about those days, not several facts: the days
/// are gathered into runs and the line carries them.
///
/// The line always has the same shape - doctor, then the days, then the
/// sentence - so a reader's eye finds the day in the same place on every row,
/// whether the row is one day or thirty-one. A row with no day has no gap
/// where the day would be.
List<String> breachLines(L10n l, List<RuleBreach> breaches) {
  final order = <String>[];
  final groups = <String, List<RuleBreach>>{};
  for (final b in breaches) {
    final text =
        b.key == null ? b.detail : l.breachText(b.key, b.args, b.detail);
    final key = '${b.doctor ?? ''}\u0000$text';
    final group = groups.putIfAbsent(key, () {
      order.add(key);
      return <RuleBreach>[];
    });
    group.add(b);
  }
  final lines = <String>[];
  for (final key in order) {
    final group = groups[key]!;
    final doctor = group.first.doctor;
    final text = key.substring(key.indexOf('\u0000') + 1);
    final days = dayRuns(l, [
      for (final b in group)
        if (b.date != null && b.date!.isNotEmpty) b.date!
    ]);
    // Each part keeps its own direction: the isolate goes around the part that
    // needs it, not around the line. An Arabic line holding a Latin sentence
    // would otherwise draw that sentence with its weak pieces moved -
    // "off by 1.65" comes out "off 1 by 1.65", which is another sentence.
    lines.add([
      if (doctor != null && doctor.isNotEmpty) ownDirection(doctor, arabic: l.isArabic),
      if (days.isNotEmpty) ownDirection(days, arabic: l.isArabic),
      ownDirection(text, arabic: l.isArabic),
    ].join(' - '));
  }
  return lines;
}

/// The days one line covers, in the reader's language. One day is that day;
/// several are their runs, joined with a middle dot, so 1-31 January reads as
/// the whole month and 1-6, 12-14 and 22 read as three runs.
///
/// A day is counted once however many times it is reported. A date that is not
/// yyyy-MM-dd is printed as it came rather than dropped: a day this function
/// cannot read is still a day the reader has to see.
String dayRuns(L10n l, List<String> keys) {
  final seen = <String>{};
  final dates = <DateTime>[];
  final odd = <String>[];
  for (final k in keys) {
    if (!seen.add(k)) continue;
    final d = _dayOf(k);
    if (d == null) {
      odd.add(k);
    } else {
      dates.add(d);
    }
  }
  dates.sort();
  final runs = <List<DateTime>>[];
  for (final d in dates) {
    if (runs.isNotEmpty && d.difference(runs.last[1]).inDays == 1) {
      runs.last[1] = d;
    } else {
      runs.add([d, d]);
    }
  }
  String label(DateTime d) => l.dateKeyLabel(_dayKey(d));
  return [
    for (final run in runs)
      run[0] == run[1] ? label(run[0]) : '${label(run[0])}-${label(run[1])}',
    ...odd,
  ].join(' \u00b7 ');
}

DateTime? _dayOf(String key) {
  final parts = key.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  return DateTime(y, m, d);
}

String _dayKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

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
  final VoidCallback? onDelete;

  /// The way through the unconfirmed-steps gate, on the screen that names it.
  final Future<void> Function()? onConfirmDefaults;

  const _MonthTab({required this.config, required this.schedule,
      required this.label, required this.onShiftMonth, this.blocker,
      this.onGenerate, this.onOpenSettings, this.onImport, this.onDelete,
      this.onConfirmDefaults, this.generating = false, this.focusDay});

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
          onConfirmDefaults: onConfirmDefaults,
          onImport: onImport,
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
          onDelete: onDelete,
          generating: generating,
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
  final Future<void> Function()? onConfirmDefaults;
  final VoidCallback? onImport;
  final bool generating;

  const _MonthEmpty({required this.label, this.blocker, this.onGenerate,
      this.onOpenSettings, this.onConfirmDefaults, this.onImport,
      this.generating = false});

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
                          // Flexible: the label is a word in English and a
                          // longer phrase in Arabic, and at 390 it ran 28 px
                          // past the button's edge with the spinner beside it.
                          Flexible(
                              child: Text(l.t('generating'),
                                  overflow: TextOverflow.ellipsis)),
                        ],
                      )
                    : Text(l.t('generateAction')),
              )
            else if (blocker == 'generateBlockedUnconfirmed' &&
                onConfirmDefaults != null)
              FilledButton(
                key: const Key('confirm-defaults-and-build'),
                onPressed: generating ? null : () => onConfirmDefaults!(),
                style: FilledButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 30, vertical: 16),
                ),
                child: Text(l.t('confirmAllDefaults')),
              ),
            // The import door belongs here as much as it does beside a built
            // month: the head who needs it most is the one with nothing built
            // yet, arriving with a department on paper. It used to sit only in
            // the bar a generated month draws, so the empty state - the one
            // state that needs it - hid it (his report, 2 January 2027: "ليه
            // مافيش import from excel").
            if (onImport != null) ...[
              const SizedBox(height: 6),
              // A Wrap, not a Row: the import's label is a phrase and it is
              // longer in Arabic, so at 390 the pair with the chevron came out
              // wider than the screen on the integrator's run. A Wrap puts the
              // chevron under the button rather than past the edge; nothing is
              // cut and nothing overlaps.
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                TextButton.icon(
                  key: const Key('month-import-empty'),
                  onPressed: onImport,
                  icon: const Icon(Icons.file_upload_outlined, size: 20),
                  label: Text(l.t('importRoster')),
                ),
                // The menu the bar carries on a generated month, on the state
                // that has no bar. His words, 2 January 2027: the menu must be
                // there before the month is generated. Import is live because
                // it needs nothing built; the other three act on a month that
                // does not exist yet, so they are drawn and disabled rather
                // than hidden - a door that is absent reads as a door that was
                // forgotten, and a door that does nothing is worse.
                PopupMenuButton<String>(
                  key: const Key('month-menu-empty'),
                  // The menu opens under the row, not over it. Anchored to the
                  // chevron it reached left across the import button and left
                  // "Imp" showing past its edge (seen on the 390 golden, 2
                  // January 2027). The row is 56 high, so the menu starts below
                  // it and the door it came from stays whole.
                  offset: const Offset(0, 56),
                  position: PopupMenuPosition.under,
                  icon: const Icon(Icons.keyboard_arrow_down),
                  onSelected: (choice) {
                    if (choice == 'import') onImport!();
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                        value: 'regenerate',
                        enabled: false,
                        child: Text(l.t('regenerate'))),
                    PopupMenuItem(
                        value: 'import', child: Text(l.t('importRoster'))),
                    PopupMenuItem(
                        value: 'delete',
                        enabled: false,
                        child: Text(l.t('deleteMonth'))),
                    PopupMenuItem(
                        value: 'print',
                        enabled: false,
                        child: Text(l.t('exportHtml'))),
                  ],
                ),
                ],
              ),
            ],
            if (blocker != null)
              TextButton(
                onPressed: onOpenSettings,
                // A Wrap, not a Row: the label is a sentence, and at 390 it
                // runs 28 px past the edge in a Row. A door whose words are cut
                // in half is a door the head has to guess at.
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [
                    Text(l.t('openSettings'), textAlign: TextAlign.center),
                    // A direction glyph is drawn, never mirrored: it points the
                    // way the reader reads, in either language.
                    Icon(forwardChevron(context), size: 18),
                  ],
                ),
              ),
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
            // The button exported nothing: it opened the month page and left
            // the reader to find the menu. It exports now - the same three
            // files the month's menu offers, from the same code - because a tab
            // called Export that opens a screen is the fault he named (his
            // decision, 27 December).
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('export-csv'),
                  onPressed: s.canExport
                      ? () => exportMonth(context, AppScope.of(context), s, true)
                      : null,
                  icon: const Icon(Icons.table_chart_outlined, size: 18),
                  label: Text(l.t('exportCsv')),
                ),
                OutlinedButton.icon(
                  key: const Key('export-totals'),
                  onPressed: s.canExport
                      ? () => exportMonth(context, AppScope.of(context), s, true,
                          summary: true)
                      : null,
                  icon: const Icon(Icons.summarize_outlined, size: 18),
                  label: Text(l.t('totalsCsv')),
                ),
                OutlinedButton.icon(
                  key: const Key('export-print'),
                  onPressed: s.canExport
                      ? () => printMonth(
                          context, AppScope.of(context), l, s)
                      : null,
                  icon: const Icon(Icons.print_outlined, size: 18),
                  label: Text(l.t('exportHtml')),
                ),
              ],
            ),
          ],
        ),
      ),
    ]);
  }
}
