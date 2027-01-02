// The Month screen's menu: ONE definition, used by both states of that screen.
//
// Why this file exists. The menu was written twice - once in month.dart for a
// month that exists, once in shell.dart for the empty month - and the two copies
// drifted. On 2 January 2027 the empty-state copy opened over the import row and
// left "Imp" showing past its edge; a fix went into month.dart, the golden did
// not move by a single byte, and the reason was that the screen was drawing the
// other copy. Two definitions of one door means the next fix lands in the wrong
// one, and the only difference between the states is which rows are live.
//
// The rule here is the one the two copies shared: every row is drawn, and the
// enabled set is what changes. Import needs nothing built, so it is live in both
// states; regenerate, delete and print act on a month, so they are live only
// when a month exists. A row whose callback is absent on a month that exists is
// not drawn at all - that is the older behaviour of the built-month menu, kept
// because a door that leads nowhere is not a door.
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

/// The month's menu, in either state of the screen.
class MonthMenu extends StatelessWidget {
  const MonthMenu({
    super.key,
    required this.monthExists,
    this.onGenerate,
    this.onImport,
    this.onDelete,
    required this.onPrint,
    this.generating = false,
    this.offset = const Offset(0, 56),
    this.position = PopupMenuPosition.under,
  });

  /// Whether there is a built month for the rows to act on.
  final bool monthExists;
  final VoidCallback? onGenerate;
  final VoidCallback? onImport;
  final VoidCallback? onDelete;
  final VoidCallback onPrint;

  /// The build is running: the first row says so rather than looking dead.
  final bool generating;

  /// The menu opens under the row that carries it, not over it.
  final Offset offset;
  final PopupMenuPosition position;

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return PopupMenuButton<String>(
      offset: offset,
      position: position,
      icon: const Icon(Icons.keyboard_arrow_down),
      onSelected: (choice) {
        switch (choice) {
          case 'regenerate':
            if (monthExists) onGenerate?.call();
            break;
          case 'import':
            onImport?.call();
            break;
          case 'delete':
            if (monthExists) onDelete?.call();
            break;
          case 'print':
            if (monthExists) onPrint();
            break;
        }
      },
      itemBuilder: (context) => [
        if (monthExists && onGenerate != null)
          PopupMenuItem(
              value: 'regenerate',
              child: Text(generating ? l.t('generating') : l.t('regenerate')))
        else if (!monthExists)
          PopupMenuItem(
              value: 'regenerate',
              enabled: false,
              child: Text(l.t('regenerate'))),
        if (monthExists && onImport != null)
          PopupMenuItem(value: 'import', child: Text(l.t('importRoster')))
        else if (!monthExists && onImport != null)
          PopupMenuItem(value: 'import', child: Text(l.t('importRoster'))),
        if (monthExists && onDelete != null)
          PopupMenuItem(value: 'delete', child: Text(l.t('deleteMonth')))
        else if (!monthExists)
          PopupMenuItem(
              value: 'delete',
              enabled: false,
              child: Text(l.t('deleteMonth'))),
        if (monthExists)
          PopupMenuItem(value: 'print', child: Text(l.t('exportHtml')))
        else
          PopupMenuItem(
              value: 'print',
              enabled: false,
              child: Text(l.t('exportHtml'))),
      ],
    );
  }
}
