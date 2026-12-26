import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../model/model.dart';
import '../theme/theme.dart';
import 'widgets.dart';

/// Rule 49, in its own words:
///
///   "A table of every doctor against every shift code with the count he has of
///   each, each cell a number starting from zero."
///
/// Every doctor is a row, every shift code is a column, and each cell is how
/// many of that code he holds in this month. A cell is always a number: a
/// doctor who holds none of a code shows 0, and a code nobody worked is a
/// column of zeros. Nothing is blank, and nothing is a dash.
///
/// The counts are read from the month itself - `MonthSchedule.days`, the same
/// source the rota grid is drawn from - and never from `DoctorLedger.byCode`.
/// `byCode` is the doctor's running total for the **year** (it is written by
/// `plus()` and merged month after month by `YearLedger.add`), so a table of a
/// month filled from it would answer a question nobody asked: what he has held
/// since January, shown under the name of December. `analysisCounts` takes only
/// a month for that reason, and the test beside this file holds the case that
/// tells the two apart - a doctor who holds a code in another month must show
/// only the count in the month on screen.
Map<String, Map<String, int>> analysisCounts(MonthSchedule schedule) {
  final counts = <String, Map<String, int>>{};
  for (final slots in schedule.days.values) {
    for (final slot in slots) {
      final doctorId = slot.doctorId;
      if (doctorId == null) continue;
      final row = counts[doctorId] ??= <String, int>{};
      row[slot.code] = (row[slot.code] ?? 0) + 1;
    }
  }
  return counts;
}

/// The columns: the department's own codes in its own order, then any code the
/// month carries that the department no longer lists. A shift somebody worked
/// is shown, not hidden because its code was deleted afterwards - the same rule
/// the rota grid's code columns follow.
List<String> analysisCodes(DepartmentConfig? config, MonthSchedule schedule) {
  final known = <String>{
    for (final code in (config?.shiftCodes ?? const <ShiftCode>[])) code.code
  };
  final extras = <String>{};
  for (final slots in schedule.days.values) {
    for (final slot in slots) {
      if (!known.contains(slot.code)) extras.add(slot.code);
    }
  }
  return <String>[...known, ...extras];
}

/// The doctors: the department's list in its own order, then any doctor who
/// holds a shift in the month but is no longer on the panel. A doctor with a
/// shift in the month is a row even if the panel has since dropped him, and a
/// doctor with none is a row of zeros.
List<({String id, String name})> analysisDoctors(
    DepartmentConfig? config, MonthSchedule schedule) {
  final listed = <String>{};
  final rows = <({String id, String name})>[];
  for (final doctor in (config?.doctors ?? const <Doctor>[])) {
    listed.add(doctor.id);
    rows.add((id: doctor.id, name: doctor.name));
  }
  for (final slots in schedule.days.values) {
    for (final slot in slots) {
      final id = slot.doctorId;
      if (id == null || listed.contains(id)) continue;
      listed.add(id);
      rows.add((id: id, name: id));
    }
  }
  return rows;
}

class AnalysisTable extends StatelessWidget {
  final DepartmentConfig? config;
  final MonthSchedule schedule;

  /// Width of the doctor column, and of each code column. Fixed so the cells
  /// line up in a column the way a table has to.
  static const double nameWidth = 160;
  static const double cellWidth = 64;

  const AnalysisTable({super.key, this.config, required this.schedule});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final codes = analysisCodes(config, schedule);
    final doctors = analysisDoctors(config, schedule);
    final counts = analysisCounts(schedule);
    final text = Theme.of(context).textTheme;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _head(context, l.t('doctors'), nameWidth, p,
                  alignment: AlignmentDirectional.centerStart),
              for (final code in codes)
                _head(context, code, cellWidth, p,
                    alignment: Alignment.center),
            ],
          ),
          for (final doctor in doctors)
            Row(
              children: [
                Container(
                  width: nameWidth,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 6, vertical: 8),
                  decoration: BoxDecoration(
                    border: Border(
                        bottom: BorderSide(color: p.border)),
                  ),
                  child: Text(doctor.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall),
                ),
                for (final code in codes)
                  Container(
                    width: cellWidth,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: BorderDirectional(
                          bottom: BorderSide(color: p.border),
                          start: BorderSide(color: p.border)),
                    ),
                    // Always a number, never a dash: the rule says a cell
                    // starts from zero, so zero is written.
                    child: Text(
                        l.digits('${counts[doctor.id]?[code] ?? 0}'),
                        style: text.bodySmall),
                  ),
              ],
            ),
          if (codes.isNotEmpty)
            Row(
              children: [
                Container(
                  width: nameWidth,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 6, vertical: 8),
                  decoration: BoxDecoration(color: p.surfaceAlt),
                  child: Text(l.t('total'),
                      style: text.bodySmall
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ),
                for (final code in codes)
                  Container(
                    width: cellWidth,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        border: BorderDirectional(
                            start: BorderSide(color: p.border))),
                    child: Text(
                        l.digits(
                            '${counts.values.fold<int>(0, (sum, row) => sum + (row[code] ?? 0))}'),
                        style: text.bodySmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _head(BuildContext context, String label, double width, AppPalette p,
      {required AlignmentGeometry alignment}) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      alignment: alignment,
      decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.border))),
      child: Text(label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(fontWeight: FontWeight.w700, color: p.muted)),
    );
  }
}
