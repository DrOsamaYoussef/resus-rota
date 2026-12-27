import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../model/model.dart';
import '../validation/validator.dart';
import '../theme/theme.dart';

class SectionCard extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing;

  /// Space between the title and the card's content. The design does not put one
  /// fixed gap under every title: it is 11 CSS under the Department card's title
  /// and 18.5 under On duty's, so the gap belongs to the card, not to the frame.
  /// Measured off the approved design at 390x844 (24 Dec).
  final double gap;

  const SectionCard(
      {super.key,
      required this.title,
      required this.child,
      this.trailing,
      this.gap = 0});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        // 17, measured: the design's card top-to-title is 17.0 CSS on all three
        // cards, and the frame was drawing 18.5.
        padding: const EdgeInsets.all(17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: Theme.of(context).textTheme.titleMedium),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            if (gap > 0) SizedBox(height: gap),
            child,
          ],
        ),
      ),
    );
  }
}

AppPalette paletteOf(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  for (final p in palettes) {
    if (p.primary == scheme.primary && p.background == Theme.of(context).scaffoldBackgroundColor) {
      return p;
    }
  }
  return palettes.first;
}

/// The chevron that means "back" on this screen, in this direction.
///
/// A Row mirrors in a right-to-left locale and the icons do not, so a fixed
/// chevron_left points the wrong way on an Arabic screen: he reported exactly
/// that on 22 December for the month bar. One helper, so a screen cannot get it
/// right while the next one gets it wrong - Rota, Week, Day, Settings and Today
/// all had the fixed chevron.
IconData backChevron(BuildContext context) =>
    Directionality.of(context) == TextDirection.rtl
        ? Icons.chevron_right
        : Icons.chevron_left;

/// The chevron that means "forward", chosen the same way as [backChevron].
IconData forwardChevron(BuildContext context) =>
    Directionality.of(context) == TextDirection.rtl
        ? Icons.chevron_left
        : Icons.chevron_right;

/// The chevron that opens a row or a card: it points the way the reader reads,
/// so it is forward in English and the other way in Arabic.
IconData opensChevron(BuildContext context) => forwardChevron(context);

/// A shift post: the code, and the doctor holding it.
class ShiftChip extends StatelessWidget {
  final String code;
  final String? doctor;
  final bool night;
  final bool compact;

  /// The chip's colour, when the screen that draws it has one of its own.
  ///
  /// Null on every screen but Today, which passes the shift's colour so the
  /// code carries it. A chip that decided its own colour here would change
  /// every other screen at the same time, which is not what was asked for.
  final Color? base;

  const ShiftChip({super.key, required this.code, this.doctor, this.night = false, this.compact = false, this.base});

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final base = this.base ?? (night ? p.primary : p.accent);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 5 : 7),
      decoration: BoxDecoration(
        color: base.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: base.withValues(alpha: 0.35)),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            code,
            style: TextStyle(
              fontFamily: 'Tajawal',
              fontSize: compact ? 12 : 13,
              fontWeight: FontWeight.w700,
              color: base,
            ),
          ),
          if (doctor != null) ...[
            const SizedBox(width: 6),
            Text(
              doctor!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: compact ? 11.5 : 12.5,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
            ),
          ],
        ],
        ),
      ),
    );
  }
}

/// An open post. Never colour alone: dashed outline, icon and the word.
class OpenPostCell extends StatelessWidget {
  final String code;
  final bool compact;
  const OpenPostCell({super.key, required this.code, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final l = L10n.of(context);
    return CustomPaint(
      painter: _DashedBorder(color: p.warning),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 10, vertical: compact ? 5 : 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: compact ? 13 : 15, color: p.warning),
            const SizedBox(width: 5),
            Text(
              '$code · ${l.t('emptyCell')}',
              style: TextStyle(
                fontFamily: 'Tajawal',
                fontSize: compact ? 11.5 : 12.5,
                fontWeight: FontWeight.w700,
                color: p.warning,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  final Color color;
  _DashedBorder({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    const dash = 5.0;
    const gap = 3.5;
    final rrect = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10));
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + dash), paint);
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}

/// A small schedule grid used to show a theme before you pick it.
class MiniGridPreview extends StatelessWidget {
  final AppPalette palette;
  final double height;
  const MiniGridPreview({super.key, required this.palette, this.height = 76});

  @override
  Widget build(BuildContext context) {
    final rows = [
      ['A', 'B', 'C', 'A*'],
      ['B*', 'C', null, 'A'],
      ['C', 'A', 'B', 'B*'],
    ];
    return Container(
      height: height,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (var r = 0; r < rows.length; r++)
            Row(
              children: [
                for (var c = 0; c < rows[r].length; c++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: rows[r][c] == null
                          ? Container(
                              height: 16,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                    color: palette.warning, style: BorderStyle.solid),
                              ),
                              child: Icon(Icons.error_outline,
                                  size: 10, color: palette.warning),
                            )
                          : Container(
                              height: 16,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: r == 2
                                    ? palette.primary.withValues(alpha: 0.16)
                                    : palette.surface,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: palette.border),
                              ),
                              child: Text(
                                rows[r][c]!,
                                style: TextStyle(
                                  fontFamily: 'Tajawal',
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: palette.text,
                                ),
                              ),
                            ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The month's one line, built from segments rather than one concatenated
/// string. Each segment is its own run and each number is isolated, so Arabic
/// reads in Arabic order with the digits in place instead of being reordered by
/// the bidi algorithm.
class ReportLine extends StatelessWidget {
  final MonthSchedule schedule;
  final String monthLabel;
  final TextStyle? style;

  /// True when anything at all is reported under this card. A month with a
  /// reported line is never described as if it were clean, so the phrase that
  /// says every doctor is on his number is left out.
  final bool anythingReported;

  /// The same breach report the list under this line is built from. The line
  /// reads its verdict here, so the sentence and the list cannot disagree: a
  /// doctor missing from the counts is missing here too.
  final BreachReport? breaches;

  /// True when the warning line sits directly under this one. The counts it
  /// would repeat are then said once, in that line, and not twice in a row.
  final bool countsBelow;

  const ReportLine({
    super.key,
    required this.schedule,
    required this.monthLabel,
    this.style,
    this.anythingReported = false,
    this.breaches,
    this.countsBelow = false,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final report = schedule.report;
    final base = style ?? Theme.of(context).textTheme.bodyMedium;

    Widget number(String text) => Text(l.digits(text), style: base);

    final parts = <Widget>[
      Text(monthLabel, style: base),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          number('${report.filled}'),
          const SizedBox(width: 4),
          Text(l.t('of'), style: base),
          const SizedBox(width: 4),
          // The noun is counted in the reader's language: Arabic changes it with
          // the number, and a bare noun beside a number reads as a mistake.
          Text(l.count('shift', report.required), style: base),
        ],
      ),
    ];

    // The verdict comes from the list under it, never from a second sum: the
    // doctors' numbers, the doctors at nothing, and the posts they have to fit
    // in are one set of facts.
    final gaps = breaches?.numberGaps ?? const <NumberGap>[];
    final leaveShort = breaches?.leaveShortfalls ?? const <NumberGap>[];
    final short = [
      ...gaps.where((g) => g.gap < 0),
      ...leaveShort,
    ].length;
    if (report.numbersAbovePosts) {
      // His numbers add up to more than the month holds. That is the fact, and
      // it is the only thing this line may say about the numbers.
      parts.add(Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          Text(l.t('numbersTotal'), style: base),
          number('${report.capacity}'),
          Text(l.t('againstPosts'), style: base),
          Text(l.count('post', report.required), style: base),
        ],
      ));
      if (short > 0) {
        parts.add(Text('${l.count('doctor', short)} ${l.t('cannotReach')}',
            style: base));
      }
    } else if (!countsBelow && gaps.isNotEmpty) {
      parts.add(Text('${l.t('offNumber')}: ${l.count('doctor', gaps.length)}',
          style: base));
    } else if (!countsBelow && leaveShort.isNotEmpty) {
      parts.add(Text(
          '${l.t('leaveShortfall')}: ${l.count('doctor', leaveShort.length)}',
          style: base));
    } else if (!countsBelow &&
        !anythingReported &&
        report.perDoctor.isNotEmpty) {
      parts.add(Text(l.t('everyoneOnNumber'), style: base));
    }

    if (!countsBelow && report.breaches.isNotEmpty) {
      parts.add(Text(l.count('breach', report.breaches.length), style: base));
    }

    final children = <Widget>[];
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) {
        children.add(Text(' · ', style: base));
      }
      children.add(parts[i]);
    }
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 0,
      runSpacing: 4,
      children: children,
    );
  }
}

/// One engine fact, written in the app's language. The engine hands over the
/// code and the numbers; nothing it produces is a sentence a person reads.
class NoteLine extends StatelessWidget {
  final ReportNote note;
  final TextStyle? style;
  const NoteLine({super.key, required this.note, this.style});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final base = style ?? Theme.of(context).textTheme.bodySmall;

    Widget text(String s) => Text(s, style: base);
    // A number on its own still goes through the one rule for digits (item 50).
    // The Directionality wrapper this replaces was a second mechanism: it forced
    // a left-to-right widget where the rule asks for a left-to-right run, and it
    // could not be used for a number with a word beside it.
    Widget number(Object? n) => Text(l.digits('$n'), style: base);

    switch (note.code) {
      case 'unfilledDay':
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            text('${l.t('note_unfilledDay')} '),
            number(note.params['day']),
            text(': '),
            Text(l.isolateDigits('${note.params['codes']}'), style: base),
          ],
        );
      case 'unfilledPost':
        // Rule 51: an open post says why it is open. The reason is the engine's
        // code, written here in the reader's language.
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            text('${l.t('note_unfilledDay')} '),
            number(note.params['day']),
            text(': '),
            Text(l.isolateDigits('${note.params['code']}'), style: base),
            if ('${note.params['reason'] ?? ''}'.isNotEmpty)
              text(' · ${l.openReason('${note.params['reason']}')}'),
          ],
        );
      case 'arrangementsTried':
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            number(note.params['value']),
            text(' ${l.t('arrangementsTried')}'),
          ],
        );
      case 'overtimeLastResort':
      case 'overtimeWithoutShortfall':
        // Rule 67 item 6: overtime is the last resort. The note says how many
        // shifts past a number the ENGINE placed, and who - a head's own pinned
        // placement is never counted here, so his deliberate edit cannot come
        // back to him as a defect.
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            text(l.t(note.code)),
            text(' · '),
            number(note.params['value']),
            if ((note.params['doctors'] as List?)?.isNotEmpty ?? false)
              text(' · ${(note.params['doctors'] as List).join(', ')}'),
          ],
        );
      case 'absencePaidFromSurplus':
        // Rule 67 item 4: the shifts an absence took out of the surplus before
        // anything was distributed. The month keeps the figure so the raw
        // surplus and the one it carried can both be read.
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            number(note.params['value']),
            text(' ${l.t('absencePaidFromSurplus')}'),
          ],
        );
      case 'repairShort':
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            text('${note.params['doctor']} '),
            number(note.params['got']),
            text('/'),
            number(note.params['target']),
            text(' · ${l.repairReason('${note.params['reason']}')}'),
          ],
        );
      case 'repairLocked':
        return text(l.t('repairLocked'));
      case 'overCeiling':
        final measure = '${note.params['measure']}';
        final value = note.params['value'];
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            text('${note.params['doctor']} · '),
            text(l.measurePhrase(measure, value is num ? value.toInt() : 0)),
            text(' · ${l.t('cap')} '),
            number(note.params['cap']),
          ],
        );
      default:
        // Every code the engine emits has a `note_<code>` sentence where one
        // exists, and the values it carries follow it. A code with no sentence
        // yet shows its own name and its plain values, never an object dump:
        // an unreadable line is worse than an untranslated one, because a head
        // cannot tell a missing translation from a fault in the month.
        final parts = note.params.entries
            .where((e) => e.value is num || e.value is String)
            .map((e) => '${e.key}: ${e.value}')
            .join(' · ');
        final key = 'note_${note.code}';
        final label = l.t(key);
        final said = label == key ? note.code : label;
        return text(parts.isEmpty ? said : '$said · $parts');
    }
  }
}

/// Rules 10 and 32: the arithmetic the month was planned on, in the app's
/// language. Capacity against requirement, and what is left over or missing.
class PlanLine extends StatelessWidget {
  final GenerationReport report;

  /// The same facts the lists below are built from, so the sentence and the
  /// list can never disagree.
  final BreachReport? breaches;

  /// The department as it stands and the month as it stands. Both totals are
  /// read from these every time the line is built: a doctor added after the
  /// month was made changes the numbers here at once, instead of leaving a
  /// total from the day the month was first generated.
  final DepartmentConfig? config;
  final MonthSchedule? schedule;
  final TextStyle? style;
  const PlanLine({
    super.key,
    required this.report,
    this.breaches,
    this.config,
    this.schedule,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final base = style ?? Theme.of(context).textTheme.bodySmall;
    Widget text(String s) => Text(s, style: base);
    Widget number(int n) => Text(l.digits('$n'), style: base);

    // The capacity the card claims is the month's, not the department's: a
    // doctor whose contract covers part of the month was built to the part, and
    // a card that adds up the standing numbers while the month in front of the
    // reader was built to smaller ones is a card disagreeing with its own
    // month. The month carries its numbers in `terms` (rules 8 and 18); the
    // standing numbers are the fallback for a month saved before it did.
    final capacity = config == null
        ? report.capacity
        : config!.doctors.fold<int>(
            0,
            (sum, d) =>
                sum + (schedule?.terms.numberFor(d.id) ?? d.targetShifts));
    final requirement = config == null || schedule == null
        ? report.baseRequirement
        : coverageRequirement(config!, schedule!.year, schedule!.month);
    // What the roster holds beyond the rule: the month placed more on the days
    // than the coverage asks for. This is the month's own surplus, and the line
    // says what it means and where it sits - a day with two names on a post the
    // rule gives one.
    final held = schedule == null
        ? report.required
        : schedule!.days.values.fold<int>(0, (sum, slots) => sum + slots.length);
    final placedOver = held > requirement ? held - requirement : 0;
    final where = <String>[];
    if (config != null && schedule != null && placedOver > 0) {
      for (final post in BreachReport.of(config!, schedule!).overCoveredPosts) {
        where.add('${l.dateKeyLabel(post.date)} · ${post.code}');
      }
    }
    final surplus = capacity > requirement ? capacity - requirement : 0;
    final shortfall = requirement > capacity ? requirement - capacity : 0;
    final parts = <Widget>[
      text('${l.t('capacity')} '),
      number(capacity),
      text(' · ${l.t('requirement')} '),
      number(requirement),
    ];
    if (placedOver > 0) {
      parts.addAll([
        text(' · ${l.t('rosterOverRule')} '),
        number(placedOver),
        text(' ${l.t('overTheDaysTheRuleAsks')}'),
        if (where.isNotEmpty)
          text(where.length == 1
              ? ' (${where.first})'
              : ' (${l.count('day', where.length)} · ${l.t('fromDay')} ${where.first})'),
      ]);
    }
    // The head's own arithmetic, in his words: his doctors' numbers and the
    // posts the department covers are two totals, and when one is bigger the
    // month cannot make them equal.
    // His correction of 21 December 22:24:35, item 2: three figures were
    // landing on one line - the capacity, the surplus over it and the posts
    // above the numbers - and a head reading "capacity 144 · 51 more · 51
    // above" has to do the arithmetic himself before he can decide anything.
    // One sentence in words instead, and the figures behind a tap.
    if (surplus > 0 || shortfall > 0) {
      final stopped = report.surplusRowPlaced.indexWhere((n) => n == 0);
      // digits(), not number(): number() returns a Widget, and a Widget inside
      // an interpolated string is "Instance of 'Directionality'" on the screen.
      final sentence = surplus > 0
          ? l.t('aboveTheMinimum').replaceAll('{n}', l.digits('$surplus'))
          : l.t('belowTheMinimum').replaceAll('{n}', l.digits('$shortfall'));
      return InkWell(
        onTap: () => showDialog<void>(
          context: context,
          builder: (_) => AlertDialog(
            title: Text(l.t('theArithmetic')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${l.t('capacity')} ${l.digits('$capacity')}'),
                Text('${l.t('requirement')} ${l.digits('$requirement')}'),
                if (surplus > 0)
                  Text('${l.t('numbersAbovePostsHead')} '
                      '${l.digits('$surplus')}'),
                if (shortfall > 0)
                  Text('${l.t('postsAboveNumbers')} '
                      '${l.digits('$shortfall')}'),
                if (report.surplusUnplaced > 0) ...[
                  Text('${l.digits('${report.surplusUnplaced}')} '
                      '${l.t('surplusNotPlaced')}'),
                  if (stopped >= 0)
                    Text('${l.t('surplusRanOutAt')} '
                        '${l.digits('${stopped + 1}')}'),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l.t('cancel')),
              ),
            ],
          ),
        ),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            text(sentence),
            const SizedBox(width: 6),
            Icon(Icons.info_outline, size: 14, color: Theme.of(context).hintColor),
          ],
        ),
      );
    }
    // The arithmetic line states the arithmetic and nothing else: the one
    // verdict on this card is the breach list below it.
    return Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: parts);
  }
}

class StatPill extends StatelessWidget {
  final String label;
  final String value;
  final Color? tint;
  const StatPill({super.key, required this.label, required this.value, this.tint});

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final color = tint ?? p.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value,
              style: TextStyle(
                  fontFamily: 'Tajawal',
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: color)),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

String doctorShortName(DepartmentConfig config, String id) {
  final name = config.doctorById(id)?.name ?? id;
  final all = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  final title = RegExp(r'^(dr|prof|doctor)\.?$', caseSensitive: false);
  var words = all.where((p) => !title.hasMatch(p)).toList();
  if (words.isEmpty) words = all;
  if (words.isEmpty) return id;
  if (words.length == 1) return words.first;
  return '${words.first} ${words[1][0]}.';
}

/// What the generated month is short of, in the three kinds the head reads
/// differently: a post nobody fills, a doctor off his own number, and a rule the
/// arrangement breaks. Shown on the month, not only in the record.
/// Everything wrong with the month, folded into one line.
///
/// The month screen shows the month. A wall of doctor rows and breach lines
/// buries it, and a head stops reading all of it. This is one line carrying the
/// count, tappable, opening the detail in a sheet. When something blocks
/// publishing the line itself says so and turns the warning colour, so folding
/// it away never hides the thing that matters.
/// An app bar whose title never ellipses.
///
/// "December 2..." in the bar is the month itself cut in half, and it happened
/// on every screen. The title wraps to two lines and the toolbar grows to hold
/// them, so the same rule applies everywhere instead of per screen.
AppBar titledBar(BuildContext context,
    {required String title,
    List<Widget>? actions,
    Widget? leading,
    double lines = 2}) {
  return AppBar(
    leading: leading,
    actions: actions,
    toolbarHeight: lines > 1 ? 68 : kToolbarHeight,
    // The lockup: the mark, then the product name, in that order, at the top of
    // every screen. The mark was missing from the bar while the sheet that
    // defines the lockup asked for it, so the bar carried the name alone.
    title: Row(
      children: [
        const BrandMark(),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            maxLines: lines.toInt(),
            softWrap: true,
            overflow: TextOverflow.visible,
          ),
        ),
      ],
    ),
  );
}

/// The house mark, as the owner defined it (rule 71 / AR15, 21 December 2026
/// 13:08-13:12; R-12): the Resus pulse in white with the gold barb on the ground
/// #1E4D3B, with the product's own icon - the 3x3 grid - above it and in front
/// of it, top-right. An icon alone is not the house mark.
///
/// The asset is the approved launcher itself, downscaled: 26 px on screen from a
/// 104 px file, so the header carries his mark rather than a redrawing of it.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 26});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/brand/mark-104.png',
      width: size,
      height: size,
      filterQuality: FilterQuality.high,
      // A missing asset leaves the product name alone rather than a broken box
      // in the header: the name is what the bar carried before the mark.
      errorBuilder: (context, error, stack) => const SizedBox.shrink(),
    );
  }
}

/// A Latin run inside an Arabic page keeps its own direction.
///
/// An unisolated Latin run takes the page's direction, and the bidi algorithm
/// then moves its weak pieces: "off by 1.65" is drawn "off 1 by 1.65", and a
/// rule title's number travels from the front of the line to its end. Neither
/// is a translation problem - both are the same English text read backwards
/// (his report, 27 December 2026).
///
/// One door for every screen: a part of a line that carries Latin letters, on
/// an Arabic page, is wrapped in a left-to-right isolate. Arabic text is left
/// alone (it already runs with the page), and an English page is untouched.
String ownDirection(String text, {required bool arabic}) {
  if (!arabic || text.isEmpty) return text;
  if (!_latin.hasMatch(text)) return text;
  return '\u2066$text\u2069';
}

final RegExp _latin = RegExp(r'[A-Za-z]');

/// A row built of parts reads in one order.
///
/// On an Arabic page a row that begins with a Latin part - a doctor's name, a
/// code - takes the page's direction and its parts are laid out from the right,
/// so the name the row starts with lands at the far end and the numbers on both
/// sides of it stop meaning anything (his report, 27 December 2026). The row is
/// laid out left to right instead, in the order it is built, and each part keeps
/// its own direction inside it. A row that begins in Arabic is left with the
/// page.
String ownLine(List<String> parts, {required bool arabic}) {
  final line = parts.where((p) => p.isNotEmpty).join(' - ');
  if (!arabic || line.isEmpty) return line;
  final first = parts.firstWhere((p) => p.isNotEmpty, orElse: () => '');
  if (!_latin.hasMatch(first)) return line;
  return '\u2066$line\u2069';
}

/// A doctor's name as a screen shows it. The head types "Dr.Osama", "Dr.Hashim",
/// "Dr Eynas" and the sheet, the grid and the list printed it back raw. One form
/// everywhere: a title, a space, then the name.
String displayName(String raw) {
  var name = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  // Longest first, so "Dr." is matched before "Dr" - otherwise the dot is
  // left behind and the row reads "Dr. . Layla Haddad".
  const titles = ['Dr.', 'Prof.', 'د.', 'Dr', 'Prof', 'د'];
  for (final title in titles) {
    if (name.toLowerCase().startsWith(title.toLowerCase())) {
      final rest = name
          .substring(title.length)
          .trim()
          .replaceFirst(RegExp(r'^\.\s*'), '');
      if (rest.isEmpty) return name;
      // The approved 21 December design writes "Dr D 1", with no dot, so a
      // Latin title loses its full stop here. The Arabic "د." keeps its dot:
      // that dot is part of the abbreviation, not punctuation after it, and no
      // design covers the Arabic form.
      final spaced = title.startsWith('د') ? title : title.replaceAll('.', '');
      return '$spaced $rest';
    }
  }
  return name;
}

/// A department that ships with the app as an example says so on the screen,
/// wherever its names are shown. A plausible invented roster that looks finished
/// is worse than an empty one.
bool isSampleDepartment(DepartmentConfig? config) =>
    config != null && config.id.startsWith('example-');

class SampleDataChip extends StatelessWidget {
  final TextStyle? style;
  const SampleDataChip({super.key, this.style});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final base = style ?? Theme.of(context).textTheme.bodySmall;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: p.muted.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.muted.withValues(alpha: 0.30)),
      ),
      child: Text(l.t('sampleData'), style: base?.copyWith(color: p.muted)),
    );
  }
}

class WarningBar extends StatelessWidget {
  final BreachReport report;
  final DepartmentConfig? config;
  final MonthSchedule? schedule;

  /// Rules that stop the month being published, by the name a head reads.
  final List<String> blocking;

  /// Things that are not breaches but still belong in the detail: a doctor who
  /// joined after the month was built, for one.
  final List<String> notes;
  final TextStyle? style;

  /// Approve the month from this sheet, with a reason, exactly as the breach
  /// path does. A head with one open post and a doctor starting next month must
  /// be able to publish and fix it after; an app that only offers Dismiss has
  /// decided for him.
  final Future<void> Function()? onApproveAnyway;

  const WarningBar({
    super.key,
    required this.report,
    this.config,
    this.schedule,
    this.blocking = const [],
    this.notes = const [],
    this.style,
    this.onApproveAnyway,
  });

  int get _count =>
      report.unfilledPosts.length +
      report.numberGaps.length +
      report.leaveShortfalls.length +
      report.ruleBreaches.length +
      notes.length;

  bool get _anything => _count > 0 || blocking.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    if (!_anything) return const SizedBox.shrink();
    final l = L10n.of(context);
    final p = paletteOf(context);
    final base = style ??
        Theme.of(context).textTheme.bodySmall ?? const TextStyle();
    final colour = blocking.isNotEmpty ? p.warning : p.muted;

    // One count for one thing. The rule count comes from the validator, the
    // same list the sheet shows, so the line and the detail cannot disagree.
    final ruleCount = report.ruleBreaches.length;
    final parts = <String>[
      if (report.numberGaps.isNotEmpty)
        '${l.count('doctor', report.numberGaps.length)} ${l.t('offNumberShort')}',
      if (report.leaveShortfalls.isNotEmpty)
        '${l.count('doctor', report.leaveShortfalls.length)} ${l.t('shortByLeaveShort')}',
      if (report.unfilledPosts.isNotEmpty)
        '${l.count('post', report.unfilledPosts.length)} ${l.t('openShort')}',
      // When the chip already says publishing is blocked, the rule count moves
      // into the sheet: three facts and a chip do not fit one phone line.
      if (ruleCount > 0 && blocking.isEmpty) l.count('breach', ruleCount),
    ];
    final line = parts.isEmpty ? l.t('needsReview') : parts.join(' · ');

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.92,
          builder: (context, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            children: [
              Text(l.t('whatNeedsAttention'),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              if (notes.isNotEmpty) ...[
                for (final note in notes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(l.isolateDigits('· $note'),
                        style: base.copyWith(color: p.warning)),
                  ),
                const SizedBox(height: 4),
              ],
              if (schedule != null) ...[
                PlanLine(
                  report: schedule!.report,
                  breaches: report,
                  config: config,
                  schedule: schedule,
                  style: base,
                ),
                const SizedBox(height: 10),
              ],
              BreachLines(
                report: report,
                config: config,
                schedule: schedule,
                style: base,
              ),
              if (onApproveAnyway != null) ...[
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onApproveAnyway!();
                  },
                  child: Text(l.t('approveAnyway')),
                ),
                const SizedBox(height: 6),
                Text(l.t('approveAnywayNote'),
                    style: base.copyWith(color: p.muted)),
              ],
            ],
          ),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: colour.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colour.withValues(alpha: 0.30)),
        ),
        child: Row(
          children: [
            Icon(
                blocking.isNotEmpty
                    ? Icons.error_outline
                    : Icons.info_outline,
                size: 18,
                color: colour),
            const SizedBox(width: 8),
            Expanded(
              // The line wraps rather than truncates: the words it would cut
              // are the reason the month is blocked.
              child: Text(line,
                  maxLines: 2,
                  style: base.copyWith(color: colour)),
            ),
            if (blocking.isNotEmpty) ...[
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: p.warning.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(l.t('blocksPublishing'),
                    style: base.copyWith(color: p.warning)),
              ),
            ],
            Icon(Icons.expand_more, size: 18, color: colour),
          ],
        ),
      ),
    );
  }
}

class BreachLines extends StatelessWidget {
  final BreachReport report;
  final DepartmentConfig? config;
  final MonthSchedule? schedule;
  final TextStyle? style;

  const BreachLines({
    super.key,
    required this.report,
    this.config,
    this.schedule,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    String name(String id) => config?.doctorById(id)?.name ?? id;

    Widget line(String text, {Color? colour}) => Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding:
                    const EdgeInsetsDirectional.only(top: 6, start: 6, end: 6),
                child: Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                      color: colour ?? p.muted, shape: BoxShape.circle),
                ),
              ),
              Expanded(child: Text(text, style: style?.copyWith(color: colour))),
            ],
          ),
        );

    // The rules are read from the independent validator, not from the engine's
    // own note: a card may never say a month is clean while a breach is listed.
    final ruleLines = <String>[];
    if (config != null && schedule != null) {
      final verdict = Validator(config!).run(schedule!);
      // Hard breaches and reported measures alike: a card may not call a month
      // clean while a reported ceiling is listed under it.
      final reported = [
        ...verdict.hardFailures,
        ...verdict.soft.where((r) => r.breaches.isNotEmpty),
      ];
      // Rule 23 is the same fact as the off-number rows above it: listing both
      // says every doctor twice, which is how a detail list stops being read.
      if (report.numberGaps.isNotEmpty) {
        reported.removeWhere((r) => r.rule == 23);
      }
      for (final rule in reported) {
        for (final breach in rule.breaches) {
          final who = breach.doctor == null ? '' : '${breach.doctor} ';
          final when = breach.date == null
              ? ''
              : '${l.dateKeyLabel(breach.date!)} ';
          ruleLines.add('${l.ruleLabel(rule.rule)}: $who$when'
              '${l.breachText(breach.key, breach.args, breach.detail)}');
        }
      }
    } else {
      ruleLines.addAll(report.ruleBreaches);
    }
    final clean = report.unfilledPosts.isEmpty &&
        report.numberGaps.isEmpty &&
        ruleLines.isEmpty;
    if (clean) {
      return Text(l.t('nothingShort'), style: style?.copyWith(color: p.accent));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (report.unfilledPosts.isNotEmpty) ...[
          line('${l.t('shortPosts')}: ${l.count('post', report.unfilledPosts.length)}',
              colour: p.warning),
          for (final post in report.unfilledPosts)
            line('  ${l.dateKeyLabel(post.date)}, ${l.t('postWord')} ${post.code}'
                '${post.count > 1 ? ' x${post.count}' : ''}'
                '${post.reason.isEmpty ? '' : ' · ${l.openReason(post.reason)}'}'
                '${post.ghost.isEmpty ? '' : ' · ${name(post.ghost)} '
                    '${l.t('noLongerInDepartment')}'}'),
        ],
        if (report.numberGaps.isNotEmpty) ...[
          line('${l.t('offNumber')}: ${l.count('doctor', report.numberGaps.length)}',
              colour: p.warning),
          for (final gap in report.numberGaps)
            line('  ${name(gap.doctorId)} ${gap.actual}/${gap.target} '
                '(${gap.gap > 0 ? '+' : ''}${gap.gap})'),
        ],
        if (report.leaveShortfalls.isNotEmpty) ...[
          line('${l.t('leaveShortfall')}: ${l.count('doctor', report.leaveShortfalls.length)}',
              colour: p.accent),
          for (final gap in report.leaveShortfalls)
            line('  ${name(gap.doctorId)} ${l.t('number')} ${gap.target}, '
                '${l.t('reachable')} ${gap.reachable}, '
                '${l.t('worked')} ${gap.actual} '
                '(${l.count('day', gap.leaveDays)})'),
        ],
        if (ruleLines.isNotEmpty) ...[
          line('${l.t('ruleBreaches')}: ${l.count('breach', ruleLines.length)}',
              colour: p.warning),
          // Every line the count names is listed: a card that says five and
          // shows four is a card a head cannot check.
          for (final breach in ruleLines) line(breach),
        ],
      ],
    );
  }
}

/// Two letters that identify a doctor wherever the app shows him. The grid and
/// the day list both call this, so they cannot disagree, and a title is never
/// the initial.
String doctorInitials(DepartmentConfig? config, String id) {
  var name = config?.doctorById(id)?.name ?? id;
  // A head writes a name the way his department says it: "Dr.Osama",
  // "Dr. Hashim", "د. أسامة". A title is not a name, so it is cut off before
  // the initials are taken, and it is cut only when it stands as a word of its
  // own (followed by a dot or a space), so "أحمد" keeps its first letter.
  const titles = [
    'professor',
    'consultant',
    'doctor',
    'prof',
    'dr',
    'دكتور',
    'دكتورة',
    'أ.د',
    'د',
  ];
  var rest = name.trim();
  var cut = true;
  while (cut && rest.isNotEmpty) {
    cut = false;
    for (final title in titles) {
      if (!rest.toLowerCase().startsWith(title)) continue;
      final after = rest.substring(title.length);
      if (after.isEmpty ||
          after.startsWith('.') ||
          after.startsWith(' ') ||
          after.startsWith('\u00A0')) {
        rest = after.replaceFirst(RegExp(r'^[.\s\u00A0]+'), '');
        cut = true;
        break;
      }
    }
  }
  final words =
      rest.split(RegExp(r'\s+')).where((w) => w.trim().isNotEmpty).toList();
  String letters(String w) =>
      w.replaceAll(RegExp(r'[^A-Za-z\u0600-\u06FF]'), '');
  if (words.isEmpty) {
    return id.length >= 2 ? id.substring(0, 2).toUpperCase() : '?';
  }
  if (words.length == 1) {
    final w = letters(words.first);
    if (w.isEmpty) return '?';
    return w.length == 1 ? w.toUpperCase() : w.substring(0, 2).toUpperCase();
  }
  final first = letters(words.first);
  final last = letters(words.last);
  if (first.isEmpty || last.isEmpty) return '?';
  return '${first[0]}${last[0]}'.toUpperCase();
}

