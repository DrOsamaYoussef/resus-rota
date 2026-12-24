// Line 31, the model half of the contract window: a doctor row can carry a
// contract start and a contract end, and they survive being saved and read back.
//
// His words, 21 December 2026 22:15: «احيانا في عمالة مؤقته لوكم او بارت تايم
// ليهم تاريخ تعاقد وانتهاء. برضه لو في حد في القسم عقدة هيخلص وماشي نص الشهر
// ماعملناش حسابها».
//
// The rule behind it is 68 item 1 (a joining doctor's quota over the days
// available from his start) and 67 item 3 (a doctor who leaves: capacity is
// recalculated over the remaining days). Part-time as a WEEKLY pattern is not in
// the rules, so it is expressed as a window and nothing here invents more.
//
// WHAT THIS FILE IS: the entry side already exists in the tree - `setup.dart`
// builds both controllers at `:2241-2242`, renders both fields at `:2291-2305`,
// refuses an unreadable date at `:2380-2405` and saves through `copyWith` at
// `:2424-2426` - so this file does not turn red on today's tree. It is the
// evidence that the two dates travel and can be cleared, which is what the
// dialog depends on and what a regression would break silently.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/model/model.dart';

Doctor _doctor({String? start, String? left}) => Doctor(
      id: 'doc-one',
      name: 'Dr One',
      targetShifts: 14,
      startDate: start,
      leftDate: left,
    );

void main() {
  test('a locum row keeps both dates through a save and a read back', () {
    final locum = _doctor(start: '2027-02-15', left: '2027-02-28');
    final back = Doctor.fromJson(locum.toJson());
    expect(back.startDate, '2027-02-15',
        reason: 'the start is the locum\'s first day and it must survive the '
            'file, or the quota is prorated over a month he was not there for');
    expect(back.leftDate, '2027-02-28',
        reason: 'the end is the day his contract finishes; a row saved without '
            'it is a doctor who never leaves');
  });

  test('a row with no dates writes neither, and reads back as null', () {
    final plain = _doctor();
    final json = plain.toJson();
    expect(json.containsKey('startDate'), isFalse,
        reason: 'an absent date is absent from the file, not an empty string: a '
            'stored "" would parse to null in some readers and to a bad date in '
            'others');
    expect(json.containsKey('leftDate'), isFalse);
    final back = Doctor.fromJson(json);
    expect(back.startDate, isNull);
    expect(back.leftDate, isNull);
  });

  test('a start date can be cleared, which `?? this.startDate` cannot express', () {
    final dated = _doctor(start: '2027-02-15');
    final cleared = dated.copyWith(clearStartDate: true);
    expect(cleared.startDate, isNull,
        reason: 'a contract corrected to start on the 1st must be able to lose '
            'its start date; a copyWith that cannot clear leaves the old one '
            'behind and the quota stays wrong with no way to fix it');
  });

  test('an end date can be cleared, which is an extension not a deletion', () {
    final leaving = _doctor(left: '2027-02-10');
    final extended = leaving.copyWith(clearLeftDate: true);
    expect(extended.leftDate, isNull,
        reason: 'a contract that was extended is corrected by clearing the end, '
            'and the doctor must not be left looking as though he still leaves');
  });

  test('setting one date does not disturb the other', () {
    final both = _doctor(start: '2027-02-05', left: '2027-02-20');
    final moved = both.copyWith(leftDate: '2027-02-25');
    expect(moved.startDate, '2027-02-05');
    expect(moved.leftDate, '2027-02-25',
        reason: 'the two dates are independent: editing one must not rewrite '
            'the other, or the dialog would save a window nobody typed');
  });
}

