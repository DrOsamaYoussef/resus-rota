import 'package:flutter/material.dart';

import '../engine/feasibility.dart';
import '../l10n/l10n.dart';
import '../model/model.dart';
import '../store/store.dart';
import '../validation/validator.dart';
import 'setup.dart';
import 'shell.dart' show canBuild;
import 'widgets.dart';

/// The month wizard (item 52): the month, the department, the size, the build.
///
/// The department has had a guided path since rule 64 - five steps, each one
/// opening the next - and the month had none: the Month card said the month is
/// built from the department setup, and one button built it. That is fine for a
/// head who has done it twenty times and useless for the one thing the app is
/// for, which is a department building its first month.
///
/// So this walks the same month through four questions in order, and each step
/// opens the next:
///
/// 1. Which month. The one the shell is showing, changeable here.
/// 2. The department. The five answers rule 64 asks for, named one by one when
///    they are missing, with the door to the guided path beside them.
/// 3. The size. What the month asks for against what the doctors are owed, in
///    the arithmetic the coverage step already does - and nothing is changed on
///    this screen, because a number that decides where a shift lands belongs to
///    the department (rule 4).
/// 4. Build it. The same build the Month screen runs, with the numbers it
///    produced and the breaches the check names, and then the door to the month
///    where it is reviewed and approved.
///
/// The wizard never approves anything: approval is the head's written act under
/// rule 13 and it stays on the month screen, where the whole table is in front
/// of him.
class MonthWizardPage extends StatefulWidget {
  final int year;
  final int month;

  /// The build itself. Defaults to the store's own path; a test hands in a
  /// stub so the four steps can be walked without an engine.
  final Future<MonthGeneration> Function(int year, int month)? build;

  /// Where the last step sends him: the month screen, where it is reviewed and
  /// approved. The shell owns that tab, so it is the shell that moves.
  final VoidCallback? onOpenMonth;

  const MonthWizardPage({
    super.key,
    required this.year,
    required this.month,
    this.build,
    this.onOpenMonth,
  });

  @override
  State<MonthWizardPage> createState() => _MonthWizardPageState();
}

class _MonthWizardPageState extends State<MonthWizardPage> {
  static const List<String> _steps = [
    'wizardStepMonth',
    'wizardStepDepartment',
    'wizardStepSize',
    'wizardStepBuild',
  ];

  late int _year = widget.year;
  late int _month = widget.month;
  int _step = 0;
  bool _building = false;
  MonthSchedule? _built;

  /// What went wrong, in the reader's language, when the build did not happen.
  String? _failure;

  String _label(L10n l) => '${l.month(_month)} ${l.number(_year)}';

  void _shiftMonth(int delta) {
    var m = _month + delta;
    var y = _year;
    if (m < 1) {
      m = 12;
      y -= 1;
    } else if (m > 12) {
      m = 1;
      y += 1;
    }
    setState(() {
      _month = m;
      _year = y;
      // A month that has not been built yet has no build to show: moving the
      // month clears the last step rather than letting a table from another
      // month stand as this one's result.
      _built = null;
      _failure = null;
    });
  }

  /// What the department has not answered yet, as the rule 64 step that asks
  /// for it. Named one at a time, because "the department is not ready" tells a
  /// head nothing he can act on.
  List<String> _missing(DepartmentConfig? config) {
    if (config == null) return const ['stepHospital'];
    final missing = <String>[];
    if (config.hospital.trim().isEmpty || config.name.trim().isEmpty) {
      missing.add('stepHospital');
    }
    var codesAnswered = config.shiftCodes.isNotEmpty;
    for (final code in config.shiftCodes) {
      if (code.label.trim().isEmpty) codesAnswered = false;
    }
    if (!codesAnswered) missing.add('stepCodes');
    if (config.postsInMonth(_year, _month) <= 0) missing.add('stepCover');
    if (config.doctors.isEmpty) missing.add('stepDoctors');
    return missing;
  }

  bool _done(int step, DepartmentConfig? config) {
    switch (step) {
      case 0:
        return true;
      case 1:
        return canBuild(config, year: _year, month: _month);
      case 2:
        // The size is read, not answered: a month whose cover is bigger than
        // the numbers is still built, with the gap named (rules 35 and 58), so
        // this step never stands in the way.
        return config != null;
      case 3:
        return _built != null;
      default:
        return true;
    }
  }

  Future<void> _run() async {
    if (_building) return;
    final store = AppScope.of(context);
    final l = L10n.of(context);
    setState(() {
      _building = true;
      _failure = null;
    });
    final build =
        widget.build ?? (y, m) => store.generateMonth(year: y, month: m);
    final result = await build(_year, _month);
    if (!mounted) return;
    final blocked = result.blockedKey;
    final error = result.errorKey;
    setState(() {
      _building = false;
      _built = result.schedule ?? store.monthFor(_year, _month);
      if (blocked != null) {
        _failure = l.t(blocked);
      } else if (error != null) {
        final reason = l.t(error);
        _failure = reason == error ? l.t('generateFailed') : reason;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final l = L10n.of(context);
    final p = paletteOf(context);
    final config = store.config;
    final last = _step == _steps.length - 1;
    final open = _done(_step, config);

    void finish() {
      if (last) {
        widget.onOpenMonth?.call();
      }
      Navigator.of(context).pop();
    }

    final strip = Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                  '${l.t('stepOf')} ${l.number(_step + 1)} / '
                  '${l.number(_steps.length)}',
                  style: Theme.of(context).textTheme.labelSmall),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l.t(_steps[_step]),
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
              value: (_step + 1) / _steps.length,
              minHeight: 3,
              backgroundColor: p.muted.withValues(alpha: 0.18),
            ),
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
                key: const Key('wizard-back'),
                onPressed: () => setState(() => _step -= 1),
                child: Text(l.t('back')),
              ),
            const Spacer(),
            FilledButton(
              key: const Key('wizard-next'),
              onPressed:
                  !open ? null : last ? finish : () => setState(() => _step += 1),
              child: Text(l.t(last ? 'done' : 'next')),
            ),
          ],
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(l.t('monthWizard')),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(34),
          child: strip,
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
        child: _body(context, store, l, config),
      ),
      bottomNavigationBar: bar,
    );
  }

  Widget _body(
      BuildContext context, AppStore store, L10n l, DepartmentConfig? config) {
    switch (_step) {
      case 0:
        return _monthStep(context, store, l);
      case 1:
        return _departmentStep(context, l, config);
      case 2:
        return _sizeStep(context, l, config);
      default:
        return _buildStep(context, l, config);
    }
  }

  /// Step one: which month.
  Widget _monthStep(BuildContext context, AppStore store, L10n l) {
    final p = paletteOf(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final existing = store.monthFor(_year, _month);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.t('wizardPickMonth'),
            style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 10),
        Row(
          children: [
            IconButton(
              key: const Key('wizard-prev-month'),
              onPressed: () => _shiftMonth(-1),
              icon: Icon(rtl ? Icons.chevron_right : Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                _label(l),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              key: const Key('wizard-next-month'),
              onPressed: () => _shiftMonth(1),
              icon: Icon(rtl ? Icons.chevron_left : Icons.chevron_right),
            ),
          ],
        ),
        if (existing != null) ...[
          const SizedBox(height: 6),
          Text(
            existing.isApproved
                ? l.t('wizardMonthApproved')
                : l.t('wizardMonthExists'),
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: p.muted, height: 1.4),
          ),
        ],
      ],
    );
  }

  /// Step two: the department, and exactly what it has not answered.
  Widget _departmentStep(
      BuildContext context, L10n l, DepartmentConfig? config) {
    final p = paletteOf(context);
    final missing = _missing(config);
    if (missing.isEmpty) {
      return Text(l.t('wizardDepartmentReady'),
          style: Theme.of(context).textTheme.bodyMedium);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.t('wizardDepartmentMissing'),
            style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 8),
        for (final step in missing)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.radio_button_unchecked, size: 16, color: p.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(l.t(step),
                      style: Theme.of(context).textTheme.bodySmall),
                ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        TextButton.icon(
          key: const Key('wizard-open-guided'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => GuidedSetupPage(month: DateTime(_year, _month)),
          )),
          icon: const Icon(Icons.arrow_forward, size: 18),
          label: Text(l.t('wizardOpenGuidedPath')),
        ),
      ],
    );
  }

  /// Step three: the size of the month, in numbers and nothing else.
  Widget _sizeStep(BuildContext context, L10n l, DepartmentConfig? config) {
    if (config == null) {
      return Text(l.t('generateBlockedNoDepartment'),
          style: Theme.of(context).textTheme.bodyMedium);
    }
    final p = paletteOf(context);
    final report = Feasibility(config).check(_year, _month);
    final asked = report.requirement;
    final owed = report.capacity;
    final lines = <String>[
      l.t('wizardSizeLine')
          .replaceAll('{asked}', l.number(asked))
          .replaceAll('{owed}', l.number(owed)),
      if (owed < asked)
        l.t('wizardShortLine')
            .replaceAll('{gap}', l.number(asked - owed)),
      if (owed > asked)
        l.t('wizardSurplusLine')
            .replaceAll('{extra}', l.number(owed - asked)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(line, style: Theme.of(context).textTheme.bodyMedium),
          ),
        const SizedBox(height: 4),
        Text(
          l.t('wizardSizeNote'),
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: p.muted, height: 1.4),
        ),
      ],
    );
  }

  /// Step four: the build, and what it produced.
  Widget _buildStep(
      BuildContext context, L10n l, DepartmentConfig? config) {
    final p = paletteOf(context);
    final built = _built;
    if (_building) {
      return Row(
        children: [
          const SizedBox(
              width: 16, height: 16,
              child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
          Text(l.t('generating')),
        ],
      );
    }
    if (built == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_failure != null) ...[
            Text(_failure!, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 12),
          ],
          FilledButton(
            key: const Key('wizard-build'),
            onPressed: _run,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(l.t('wizardBuild')),
          ),
        ],
      );
    }

    final breaches =
        config == null ? 0 : Validator(config).run(built).hardFailures.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.t('wizardBuilt')
              .replaceAll('{filled}', l.number(built.report.filled))
              .replaceAll('{required}', l.number(built.report.required)),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        Text(
          breaches == 0
              ? l.t('wizardNoBreaches')
              : l.t('wizardBreaches').replaceAll('{n}', l.number(breaches)),
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: p.muted, height: 1.4),
        ),
        const SizedBox(height: 10),
        Text(l.t('wizardDoneLine'),
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: p.muted, height: 1.4)),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('wizard-open-month'),
          onPressed: () {
            widget.onOpenMonth?.call();
            Navigator.of(context).pop();
          },
          icon: const Icon(Icons.chevron_right, size: 18),
          label: Text(l.t('wizardOpenMonth')),
        ),
      ],
    );
  }
}
