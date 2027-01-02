// One door, one definition.
//
// The Month screen's menu was written twice - month.dart for a month that
// exists, shell.dart for the empty month - and on 2 January 2027 a fix went into
// the wrong copy: the empty-state menu kept opening over the import row, and the
// golden did not move by a single byte, which is how the duplicate was found.
// Two definitions of one menu means the next fix lands in the wrong one too.
//
// This test reads the source, because the defect is in the source: a second
// PopupMenuItem that offers the month's own rows is the thing that must not
// come back. It names the file that holds the one definition so a reader who
// breaks it knows where the menu lives.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _theOneDefinition = 'lib/src/ui/month_menu.dart';

void main() {
  test('the month menu is defined once, in month_menu.dart', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();

    final definers = <String>[];
    for (final file in files) {
      final text = file.readAsStringSync();
      // A definition is a PopupMenuItem that carries one of the month's own
      // rows. Text that merely reads a label is not a definition.
      final definesRows = text.contains('PopupMenuItem<String>(') ||
          (text.contains('PopupMenuItem(') &&
              text.contains("l.t('regenerate')"));
      if (!definesRows) continue;
      final path = file.path.replaceAll('\\', '/');
      if (!definers.contains(path)) definers.add(path);
    }

    expect(definers, [_theOneDefinition],
        reason: 'the month menu is defined in $definers. It has one definition, '
            'in $_theOneDefinition, and both states of the Month screen use it: '
            'a second copy is how a fix lands in the wrong file and the golden '
            'does not move.');
  });
}
