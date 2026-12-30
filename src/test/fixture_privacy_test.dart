// The app is universal: nothing of a real department, and nothing of a real
// person, may sit in a fixture or in a test. This is the test that keeps the
// invented cast invented, so the privacy of rules 1 to 3 is enforceable
// instead of remembered.
//
// How it works: every hospital, head and doctor name that a fixture or a test
// builds with must appear in the allowlist below, and the allowlist holds
// invented names only. Adding a real department or a real person's name to
// that list is the defect this test exists to catch, which is why the list is
// short, visible and commented rather than scattered through the tests.
//
// What this list is, and what it is not: it is an audit trail of the invented
// names the fixtures use, reviewed at the moment a name is added, and the
// failure message sends the next reader to that review. It is not a privacy
// guarantee and cannot be one - it catches a name nobody reviewed, not a real
// name somebody added on purpose, and the property it protects is held by the
// person writing the test inventing the names, which no test can enforce.
//
// Written 22 December 2026 by the rules warden. NOT RUN: this environment has
// no Dart or Flutter toolchain, so the verdict belongs to the first CI run
// that carries it.
//
// Amended 23 December 2026: four case-label names were added to the allowlist
// after this test flagged them in the two files named below. The names were
// invented and the list was incomplete, so the list was the defect and the
// fixtures were not: nothing was renamed to satisfy a check.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Invented hospital names used by fixtures and tests.
///
/// 'Test' is a placeholder hospital, not a real one: it appears in
/// fairness_stages_test.dart, absence_and_joining_test.dart and
/// smallest_change_test.dart, all of which invent their departments.
const Set<String> inventedHospitals = {
  // Added 22 Dec: 'First Hospital' and 'Second Hospital' are invented for
  // rules_1_two_departments_test.dart, which needs two departments that share
  // no setting. Each name is invented, it appears only in that test, and it
  // identifies no institution - which is the whole point of the list: it
  // catches a real name in a fixture, not an invented one being added.
  'First Hospital',
  'Second Hospital',
  'Test',
  // Added 25 Dec: 'Test Hospital' is invented for import_blank_day_test.dart,
  // which builds a doctor's row with a blank day. This test flagged it, the
  // name is invented, and the list was what was short - the test was not
  // renamed to satisfy a check.
  'Test Hospital',
  // Added 25 Dec: 'Alder Hospital' and 'Northwind Hospital' are invented for
  // excel_workbook_flow_test.dart, which imports two rosters into two
  // departments. Both names are invented, each appears only in that test, and
  // neither identifies an institution. The list was what was short; the test
  // was not renamed to satisfy a check.
  'Alder Hospital',
  'Northwind Hospital',
  // Added 29 Dec 2026 for rules_2_nothing_inherited_test.dart, whose fixture is
  // a department somebody already set up on the device, with values that are
  // not the shipped example's. The name is invented for that case and
  // identifies no institution: the list was the short half again, and nothing
  // was renamed to satisfy the check.
  'His Own Hospital',
  'Example Hospital',
  // The two departments the second-department test builds from scratch.
  'Alpha Hospital',
  'Beta Hospital',
  'Example Regional Hospital',
  'A Hospital',
  'Some Other Hospital',
  'Rev I Hospital',
  'H',
};

/// Invented department names.
const Set<String> inventedDepartments = {
  'Emergency Department',
  'Medical Ward',
};

/// Invented people: heads of department and doctors.
const Set<String> inventedPeople = {
  // Added 30 December 2026, after the department fixtures were exported as JSON
  // (tool/export_fixture_configs.py). These names are not new people and they
  // were not accepted from outside: the tests generate them at run time, from
  // `'Dr $i'` inside a loop and from a name built by interpolating a whole list
  // of Greek letters, and the export wrote them out literally. Dart prints a
  // list as [Alpha, Beta, ...], so the last entry is exactly the name the test
  // builds. Listed deliberately, at the review this list exists to force.
  'Dr 0', 'Dr 1', 'Dr 2', 'Dr 3', 'Dr 4', 'Dr 5', 'Dr 6',
  'Dr 7', 'Dr 8', 'Dr 9', 'Dr 10', 'Dr 11', 'Dr 12',
  'Dr. [Alpha, Beta, Gamma, Delta, Epsilon, Zeta, Eta, Theta, Iota, Kappa, Lambda]',
  // Added 28 Dec 2026 for rules_24_doctor_restrictions_test.dart, whose weekday
  // fixture is one doctor allowed a single weekday and one allowed every day.
  // Both names are invented for that fixture: the check was right and the list
  // was the short half again, so the names are added rather than renamed.
  'Dr Sunday', 'Dr All',
  // Added 28 Dec 2026 for number_beyond_days_test.dart, whose fixture is one
  // doctor who is away and one who leaves: the two states that file is about.
  // Both names are invented for it, and the list was the short half again.
  'Dr Left', 'Dr Away',
  // Added 29 Dec 2026 for rules_2_nothing_inherited_test.dart: the one doctor in
  // the device's own department. Invented, and the list was the short half.
  'Dr His',
  // Added 27 Dec 2026 for rule36_allowed_set_test.dart, which invents an
  // eight-doctor cast. Invented, and the list was the incomplete half again:
  // nothing was renamed to satisfy the check.
  'Dr Six', 'Dr Seven', 'Dr Eight',
  'Dr Alpha',
  'Dr Beta',
  'Dr Gamma',
  'Dr Delta',
  'Dr Epsilon',
  'Dr Zeta',
  'Dr Eta',
  'Dr Theta',
  'Dr Head',
  'Dr One',
  'Dr. One',
  'Dr Two',
  'Dr Three',
  'Dr Four',
  'Dr Five',
  'Dr. Two',
  'Dr Omar Farouk',
  'Dr. Omar Farouk',
  'Dr. Salma Al-Rashid',
  'Dr. Layla Haddad',
  'Dr. Samir Khoury',
  'Dr. Nadia Aziz',
  'Dr. Karim Mansour',
  'Dr. Rana Habib',
  'Dr. Yusuf Barakat',
  'Dr. Dina Saleh',
  'Dr. Maya Rahal',
  'Dr. Tarek Nassif',
  'Dr. Huda Kamal',
  'Dr. Fadi Qasim',
  // Added 23 December 2026, at the review this test exists to force:
  // 'Dr Test', 'Dr Full', 'Dr Part' and 'Dr Leave' are case labels in
  // doctor_target_test.dart and item9_target_print_test.dart - one doctor
  // whose number is the full one, one part, one on leave, one test-only -
  // and they name a case, not a person. Listed deliberately. The
  // alternative, renaming them to person-shaped names, would hide what
  // each test is about.
  'Dr Test',
  'Dr Full',
  'Dr Part',
  'Dr Leave',
  // Added 25 December 2026, at the review this test exists to force: 'Dr
  // Zero' is the doctor in send_for_review_test.dart who carries a number of
  // zero, and the send is what must leave him out of the review. He is a case
  // label for that rule, not a person. Listed deliberately.
  'Dr Zero',
  // Added 27 December 2026, at the review this test exists to force: five case
  // labels, not people. 'Dr Nights', 'Dr Days' and 'Dr Any' name the doctor in
  // rule_24_doctor_record_test.dart whose row is what the rule is about (one
  // allowed a night code only, one days only, one unrestricted), and
  // 'Dr Clinical' and 'Dr Admin' name the two halves of a capacity split in
  // rule_30_capacity_test.dart. All five are invented case labels, the list was
  // the short half again, and nothing was renamed to satisfy the check.
  'Dr Nights',
  'Dr Days',
  'Dr Any',
  'Dr Clinical',
  'Dr Admin',
};

/// A value that is built at run time (it interpolates something) cannot be
/// checked against a list, and is not a name sitting in a file either.
bool _isBuilt(String value) => value.contains(r'$');

/// Every string a JSON fixture carries under a name-bearing key.
Map<String, String> _namesInJson(Object? node, [String key = '']) {
  final found = <String, String>{};
  if (node is Map) {
    for (final entry in node.entries) {
      final k = entry.key.toString();
      final v = entry.value;
      if (v is String && _isNameKey(k, v)) found['$key/$k'] = v;
      if (v is Map || v is List) found.addAll(_namesInJson(v, '$key/$k'));
    }
  } else if (node is List) {
    for (var i = 0; i < node.length; i++) {
      final v = node[i];
      if (v is Map || v is List) found.addAll(_namesInJson(v, '$key/$i'));
    }
  }
  return found;
}

bool _isNameKey(String key, String value) {
  // A blank is absence, not a name: a hospital of three spaces or a headName
  // of empty cannot be a real institution or a real person, and carrying ''
  // in the allowlist would assert something nobody meant. Skipped here so the
  // guard below can hold the case.
  if (value.trim().isEmpty) return false;
  if (key == 'hospital' || key == 'headName') return true;
  if (key == 'name' && value.startsWith('Dr')) return true;
  return false;
}

/// The name literals a Dart source builds with.
Map<String, String> _namesInDart(String source) {
  final found = <String, String>{};
  final patterns = <String, RegExp>{
    'hospital': RegExp(r"hospital:\s*'([^']*)'"),
    'headName': RegExp(r"headName:\s*'([^']*)'"),
    'doctor': RegExp(r"name:\s*'(Dr[^']*)'"),
  };
  for (final entry in patterns.entries) {
    for (final match in entry.value.allMatches(source)) {
      final value = match.group(1)!;
      if (value.trim().isEmpty) continue; // absence, not a name
      if (_isBuilt(value)) continue;
      found['${entry.key}: $value'] = value;
    }
  }
  return found;
}

void main() {
  test('every name in a JSON fixture is invented', () {
    final dir = Directory('assets/fixtures');
    expect(dir.existsSync(), isTrue,
        reason: 'assets/fixtures is where the invented departments live');

    final offenders = <String>[];
    for (final file in dir.listSync().whereType<File>()) {
      if (!file.path.endsWith('.json')) continue;
      final decoded = jsonDecode(file.readAsStringSync());
      final names = _namesInJson(decoded);
      for (final entry in names.entries) {
        final value = entry.value;
        final known = inventedHospitals.contains(value) ||
            inventedDepartments.contains(value) ||
            inventedPeople.contains(value);
        if (!known) offenders.add('${file.path} ${entry.key}');
      }
    }

    expect(offenders, isEmpty,
        reason: 'a fixture carries a name that is not on the invented list: '
            'if the name is invented, add it here deliberately; if it is a real '
            'department or person, invent one instead. '
            '${offenders.join(", ")}. A real department or a real person in a '
            'fixture is the personalisation this app must not have, and the '
            'fix is to invent the name, never to widen the list.');
  });

  test('a blank name is absence, not a name that needs a list entry', () {
    // Held here because the guard is two lines and the next reader will
    // otherwise delete it: an empty or whitespace-only hospital is absence,
    // and if it were treated as a name the only way to satisfy the list would
    // be to carry '' in the allowlist - which asserts nothing.
    expect(_isNameKey('hospital', ''), isFalse);
    expect(_isNameKey('hospital', '   '), isFalse);
    expect(_isNameKey('headName', ''), isFalse);
    expect(_isNameKey('hospital', 'First Hospital'), isTrue);
    // And through the scanner that actually reads the files.
    expect(_namesInJson({'hospital': '   ', 'headName': ''}), isEmpty);
    expect(_namesInJson({'hospital': 'First Hospital'}), isNotEmpty);
  });

  test('every name a test builds with is invented', () {
    final dir = Directory('test');
    expect(dir.existsSync(), isTrue);

    final offenders = <String>[];
    for (final file in dir.listSync().whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final names = _namesInDart(file.readAsStringSync());
      for (final entry in names.entries) {
        final value = entry.value;
        final known = inventedHospitals.contains(value) ||
            inventedDepartments.contains(value) ||
            inventedPeople.contains(value);
        if (!known) offenders.add('${file.path} ${entry.key}');
      }
    }

    expect(offenders, isEmpty,
        reason: 'a test builds with a name that is not on the invented list: '
            'if the name is invented, add it here deliberately; if it is a real '
            'person, invent one instead. '
            '${offenders.join(", ")}. Tests are read by whoever works on the '
            'app next, and a real name there becomes the next fixture.');
  });
}
