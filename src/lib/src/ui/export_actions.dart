import 'package:flutter/material.dart';

import '../export/exporter.dart';
import '../export/native_print.dart';
import '../export/sheet_launcher.dart';
import '../l10n/l10n.dart';
import '../model/model.dart';
import '../store/store.dart';
// exportLabelsFor is the sheet's word list, defined beside the month page that
// first needed it. Imported rather than duplicated: two lists would drift and
// the Arabic sheet would print half English again.
import 'month.dart' show exportLabelsFor;

/// The three exports, callable from anywhere that holds a month.
///
/// They lived as private methods on the Month page, which is why the Export tab
/// could not export: its button could only push that page and let the reader
/// find the menu. The body is unchanged - it was moved, not rewritten - so the
/// file a head gets from the tab is the same file he got from the month.

Future<void> printMonth(BuildContext context, AppStore store, L10n l,
  MonthSchedule month) async {
  final pages = Exporter.pageCount(store.config!,
      month,
      paperSize: store.config?.paperSize ?? 'A4');
  final proceed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
        scrollable: true,
      title: Text(l.t('pageCountTitle')),
      content: Text(pages == 1
          ? l.t('onePage')
          : '${l.t('pagesBefore')} $pages ${l.t('pages')}'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.t('cancel'))),
        FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.t('export'))),
      ],
    ),
  );
  if (proceed == true && context.mounted) {
    await exportMonth(context, store, month, false);
  }
}

Future<void> exportMonth(BuildContext context, AppStore store,
  MonthSchedule month, bool csv,
  {bool summary = false}) async {
  final l = L10n.of(context);
  final config = store.config;
  if (config == null) return;
  final stem = Exporter.fileStem(config, month);
  final labels = exportLabelsFor(l, config);
  // An export that dies must say what died. A silent failure here looks like
  // a dead button, and the head has no way to tell it from a slow one.
  try {
    // `print: !csv` is the whole difference between a saved file and a print
    // job: without it a CSV went down the print path and the browser was
    // handed HTML instead of a spreadsheet.
    // The totals are their own file with their own shape: four columns, one
    // row per doctor, nothing else in it.
    final contents = summary
        ? Exporter.csvSummary(config, month, labels: labels)
        : csv
            ? Exporter.csv(config, month, labels: labels)
            : Exporter.html(config, month,
                labels: labels,
                summaryLine: l.t('appTitle'),
                paperSize: config.paperSize);
    // A print job on a phone goes to the platform's print sheet; in a browser
    // and for every file, it goes to the browser's own delivery.
    final String? path;
    if (!csv && !summary && canPrintNatively) {
      await printSheetNative(contents, name: stem);
      path = null;
    } else {
      path = await deliverSheet(
        summary
            ? '$stem-totals.csv'
            : csv
                ? '$stem.csv'
                : '$stem.html',
        contents,
        print: !csv && !summary,
      );
    }
    await store.markExportedActive(month);
    if (!context.mounted) return;
    // A download names the file it saved; a print job says it went to the
    // printer, because on the web there is no file to name.
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(path == null
            ? l.t('sentToPrinter')
            : '${l.t('downloaded')}: $path')));
  } catch (error, stack) {
    // ignore: avoid_print
    print('export failed: $error\n$stack');
    if (!context.mounted) return;
    final said = error is Error && error.toString().isEmpty
        ? error.runtimeType.toString()
        : error.toString();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${l.t('exportFailed')}: $said'),
        duration: const Duration(seconds: 8)));
  }
}
