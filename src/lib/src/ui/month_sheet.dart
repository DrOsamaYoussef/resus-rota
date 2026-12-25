import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../export/exporter.dart';
import '../l10n/l10n.dart';
import '../model/model.dart';
import 'coverage.dart';

/// The month on one sheet of paper, drawn as a widget.
///
/// The same drawing is the preview, the image and (through the same pixels)
/// the print. There used to be two: HTML for the paper and widgets for the
/// screen, which is two sources for one shape and a promise that they will
/// drift. This is the one source.
///
/// It is laid out at the paper's own size, in millimetres turned into logical
/// pixels, so what is captured is what prints: A4 landscape by default, and the
/// department's own paper size when it has chosen one (rule 50).
class MonthSheet extends StatelessWidget {
  final DepartmentConfig config;
  final MonthSchedule schedule;
  final ExportLabels labels;
  final String paperSize;

  /// The doctors on this sheet. One page holds what [Exporter.doctorsPerPage]
  /// says it holds; a longer department is drawn as more sheets, and the caller
  /// asks for each page's own slice.
  final int page;
  final int pages;

  const MonthSheet({
    super.key,
    required this.config,
    required this.schedule,
    this.labels = const ExportLabels(),
    this.paperSize = 'A4',
    this.page = 0,
    this.pages = 1,
  });

  /// Millimetres to logical pixels at 96 dpi, the unit the sheet is measured in.
  static double mm(double value) => value * 96 / 25.4;

  /// The paper, in logical pixels, landscape.
  static Size paperSizePx(String paperSize) {
    final (w, h) = switch (paperSize) {
      'A3' => (420.0, 297.0),
      'Letter' => (279.4, 215.9),
      'Legal' => (355.6, 215.9),
      _ => (297.0, 210.0),
    };
    return Size(mm(w), mm(h));
  }

  @override
  Widget build(BuildContext context) {
    final size = paperSizePx(paperSize);
    final dates = schedule.orderedDates;
    final doctors = config.doctors;
    final counts = schedule.countByDoctor();
    final core = CoreCoverage.of(config, schedule);
    final perPage = Exporter.doctorsPerPage(paperSize);
    final from = page * perPage;
    final slice = doctors.skip(from).take(perPage).toList();

    return Container(
      width: size.width,
      height: size.height,
      color: Colors.white,
      padding: EdgeInsets.all(mm(5)),
      // The app's own font, inherited rather than named: the sheet is drawn by
      // the same engine that draws the screen, and a family named here would be
      // a family the browser print had and the device did not.
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontSize: 12, color: Colors.black, height: 1.2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _head(context),
            const SizedBox(height: 4),
            Expanded(child: _grid(context, dates, slice, counts, core)),
            const SizedBox(height: 6),
            _legend(context),
            const SizedBox(height: 6),
            _signatures(context),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                '${page + 1} / $pages',
                style: const TextStyle(fontSize: 8, color: Color(0xFF444444)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _head(BuildContext context) {
    final l = L10n.of(context);
    final month = labels.months[schedule.month - 1].toUpperCase();
    return Column(
      children: [
        Text(config.hospital, style: const TextStyle(fontSize: 12)),
        Text(config.name,
            style:
                const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        Text('${l.t('rotaTab')} $month ${schedule.year}',
            style:
                const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
      ],
    );
  }

  Widget _grid(BuildContext context, List<String> dates,
      List<Doctor> doctors, Map<String, int> counts, CoreCoverage core) {
    return LayoutBuilder(
      builder: (context, box) {
        final cell = (box.maxWidth - 152) / dates.length;
        // The table is the page, not a strip on it. A fixed 6.7 mm row drew the
        // month across half the paper and left the rest blank above the
        // signatures; the rows now share the height the page actually gives
        // them - two header rows, one row per doctor, and the on-duty row.
        final rows = 2 + doctors.length + 1;
        final rowH = box.maxHeight.isFinite && rows > 0
            ? (box.maxHeight / rows).clamp(mm(5.0), mm(30.0)).toDouble()
            : mm(6.7);
        // The last cell of the on-duty row is that row's own total. It used to
        // print the core coverage count, which is a different number on the
        // same line: the row added up to 126 while the cell beside it said 121.
        final onDuty = {for (final key in dates) key: _onDuty(key)};
        final onDutyTotal = onDuty.values.fold<int>(0, (a, b) => a + b);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _row(context, rowH: rowH, cell: cell, cells: [
              const _Cell('', width: 40),
              _Cell(labels.doctor, width: 56, start: true),
              for (final key in dates)
                _Cell(labels.weekdays[parseDateKey(key).weekday - 1],
                    weekday: true),
              _Cell(labels.shifts, width: 56),
            ]),
            _row(context, rowH: rowH, cell: cell, cells: [
              const _Cell('', width: 40),
              const _Cell('', width: 56),
              for (final key in dates) _Cell('${parseDateKey(key).day}'),
              const _Cell('', width: 56),
            ]),
            for (var i = 0; i < doctors.length; i++)
              _row(context, rowH: rowH, cell: cell, cells: [
                _Cell('${i + 1}', width: 40),
                _Cell(doctors[i].name, width: 56, start: true),
                for (final key in dates) _Cell(_codeOn(key, doctors[i].id)),
                _Cell('${counts[doctors[i].id] ?? 0}', width: 56),
              ]),
            _row(context, rowH: rowH, cell: cell, covered: true, cells: [
              const _Cell('', width: 40),
              _Cell(L10n.of(context).t('sheetOnDuty'),
                  width: 56, start: true),
              for (final key in dates)
                _Cell('${onDuty[key]}',
                    warn: onDuty[key]! < _neededOn(key)),
              _Cell('$onDutyTotal', width: 56),
            ]),
          ],
        );
      },
    );
  }

  /// How many doctors are on the table that day: every post that has somebody
  /// on it counts, so a day with two A posts and a B is five doctors and not
  /// four codes. A post left empty is not a doctor and is not counted.
  int _onDuty(String dateKey) {
    var n = 0;
    for (final slot in schedule.days[dateKey] ?? const <Slot>[]) {
      if (slot.doctorId != null) n++;
    }
    return n;
  }

  /// The posts the department asks for on that day, counted as posts.
  int _neededOn(String dateKey) => config.postsFor(parseDateKey(dateKey)).length;

  String _codeOn(String dateKey, String doctorId) {
    for (final slot in schedule.days[dateKey] ?? const <Slot>[]) {
      if (slot.doctorId == doctorId) return slot.code;
    }
    return '';
  }

  Widget _row(BuildContext context,
      {required double cell,
      required double rowH,
      required List<_Cell> cells,
      bool covered = false}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (final c in cells)
          SizedBox(
            width: c.width ?? cell,
            child: Container(
              height: rowH,
              alignment:
                  c.start ? Alignment.centerLeft : Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                  border: Border.all(color: Colors.black, width: 0.6)),
              child: Text(
                c.text,
                textAlign: c.start ? TextAlign.start : TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: c.weekday ? 9 : 10,
                    color: c.warn ? const Color(0xFFB00020) : null,
                    fontWeight: (c.start || covered)
                        ? FontWeight.w700
                        : FontWeight.normal),
              ),
            ),
          ),
      ],
    );
  }

  Widget _legend(BuildContext context) {
    final core = CoreCoverage.of(config, schedule);
    final gaps = [
      for (final day in core.days)
        if (day.missing.isNotEmpty) day
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // And where: a number without a day is a number the head has to hunt
        // for. The day is named with the posts that are empty on it.
        if (gaps.isNotEmpty)
          Text(
            [
              for (final day in gaps)
                '${day.date.day} ${labels.months[day.date.month - 1]}: '
                    '${day.missing.join(', ')}'
            ].join(' · '),
            style: const TextStyle(fontSize: 9),
          ),
        const SizedBox(height: 2),
        _codes(context),
      ],
    );
  }

  Widget _codes(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 2,
      children: [
        for (final shift in config.shiftCodes)
          Text(
            '${shift.code}: ${_hours(shift)}',
            style: const TextStyle(fontSize: 9),
          ),
      ],
    );
  }

  String _hours(ShiftCode shift) {
    String hm(int minutes) {
      final h = (minutes ~/ 60) % 24;
      final m = minutes % 60;
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
    }

    return '${hm(shift.startMin)} - ${hm(shift.endMin)}';
  }

  Widget _signatures(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _signature(config.chiefSignature, config.headName),
        _signature(config.directorSignature, config.directorName),
      ],
    );
  }

  Widget _signature(String title, String name) => SizedBox(
        width: MonthSheet.mm(120),
        child: Column(
          children: [
            Container(
                height: MonthSheet.mm(6),
                decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: Colors.black)))),
            Text(title, style: const TextStyle(fontSize: 10)),
            Text(name,
                style: const TextStyle(
                    fontSize: 10, fontWeight: FontWeight.w700)),
          ],
        ),
      );
}

class _Cell {
  final String text;
  final double? width;
  final bool start;
  final bool weekday;

  /// A number the reader has to act on: the day is short of the posts it asks
  /// for, so the count is printed in the warning colour rather than left for
  /// him to work out against the posts row above it.
  final bool warn;
  const _Cell(this.text,
      {this.width, this.start = false, this.weekday = false, this.warn = false});
}

/// Puts the sheet in the tree without showing it.
///
/// In the tree, not in an overlay: a boundary that is built by the page's own
/// build is laid out on the next frame and painted on the one after it, so the
/// capture needs two frames and nothing else. An overlay entry added at the
/// moment of the press needs a frame nobody pumps in a test, which is how a
/// capture that works on a device hangs in the suite.
class SheetStage extends StatelessWidget {
  final GlobalKey boundaryKey;
  final DepartmentConfig config;
  final MonthSchedule schedule;
  final ExportLabels labels;
  final String paperSize;

  const SheetStage({
    super.key,
    required this.boundaryKey,
    required this.config,
    required this.schedule,
    this.labels = const ExportLabels(),
    this.paperSize = 'A4',
  });

  @override
  Widget build(BuildContext context) {
    final size = MonthSheet.paperSizePx(paperSize);
    // Off the left edge, never under a thumb: the sheet is painted, not shown.
    return Positioned(
      left: -size.width - 200,
      top: 0,
      child: RepaintBoundary(
        key: boundaryKey,
        child: MonthSheet(
          config: config,
          schedule: schedule,
          labels: labels,
          paperSize: paperSize,
        ),
      ),
    );
  }
}

/// The sheet's pixels, from a boundary already in the tree.
Future<Uint8List> captureBoundary(GlobalKey boundaryKey,
    {double pixelRatio = 3}) async {
  final context = boundaryKey.currentContext;
  if (context == null) {
    throw StateError('the sheet is not in the tree: nothing to capture');
  }
  final boundary = context.findRenderObject() as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  if (data == null) throw StateError('the sheet produced no pixels');
  return data.buffer.asUint8List();
}
