// Who may change a shift, per the owner's decision of 29 December 2026.
//
// These are the five lines of that decision as assertions. Nothing here reads a
// rule: rule 5 keeps approval and the engine apart, and this file is the
// approval side of that line.

import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/slot_approval.dart';

void main() {
  const head = EditSeat.head();
  const drA = EditSeat.doctor('a');
  const drB = EditSeat.doctor('b');

  group('1. a draft month: the head edits directly', () {
    test('the head saves with no one in between', () {
      expect(
          editRightFor(
              seat: head, monthApproved: false, slotDoctorId: 'a', newDoctorId: 'a'),
          EditRight.direct);
      expect(
          editRightFor(
              seat: head, monthApproved: false, slotDoctorId: 'a', newDoctorId: 'b'),
          EditRight.direct);
      expect(
          editRightFor(
              seat: head, monthApproved: false, slotDoctorId: null, newDoctorId: 'b'),
          EditRight.direct);
    });
  });

  group('2. a doctor asks for his own shift; the head approves', () {
    test('his own shift, same doctor: the head is asked', () {
      expect(
          editRightFor(
              seat: drA, monthApproved: false, slotDoctorId: 'a', newDoctorId: 'a'),
          EditRight.askHead);
    });

    test('an open cell is not his to claim', () {
      expect(
          editRightFor(
              seat: drA, monthApproved: false, slotDoctorId: null, newDoctorId: 'a'),
          EditRight.none);
    });

    test('another doctor\'s cell is not his to ask for', () {
      expect(
          editRightFor(
              seat: drA, monthApproved: false, slotDoctorId: 'b', newDoctorId: 'b'),
          EditRight.none);
    });
  });

  group('3. a swap: the colleague first, then the head', () {
    test('giving his own shift to another doctor asks the colleague', () {
      expect(
          editRightFor(
              seat: drA, monthApproved: false, slotDoctorId: 'a', newDoctorId: 'b'),
          EditRight.askColleagueThenHead);
    });

    test('the head swapping two doctors needs no colleague step from him', () {
      expect(
          editRightFor(
              seat: head, monthApproved: false, slotDoctorId: 'a', newDoctorId: 'b'),
          EditRight.direct);
    });
  });

  group('4. an approved month: every edit goes through the head, and is marked', () {
    test('the head still saves directly, and the cell is marked', () {
      expect(
          editRightFor(
              seat: head, monthApproved: true, slotDoctorId: 'a', newDoctorId: 'a'),
          EditRight.direct);
      expect(marksTheCell(monthApproved: true), isTrue);
    });

    test('a doctor on an approved month is asking the head, not saving', () {
      expect(
          editRightFor(
              seat: drA, monthApproved: true, slotDoctorId: 'a', newDoctorId: 'a'),
          EditRight.askHead);
    });

    test('a draft cell carries no mark', () {
      expect(marksTheCell(monthApproved: false), isFalse);
    });
  });

  group('the sheet\'s button follows the right', () {
    test('each right has one action', () {
      expect(actionFor(EditRight.direct), EditAction.save);
      expect(actionFor(EditRight.askHead), EditAction.sendToHead);
      expect(actionFor(EditRight.askColleagueThenHead), EditAction.askColleague);
      expect(actionFor(EditRight.none), EditAction.none);
    });

    test('a doctor never gets the save button on someone else\'s cell', () {
      final right = editRightFor(
          seat: drB, monthApproved: true, slotDoctorId: 'a', newDoctorId: 'a');
      expect(actionFor(right), EditAction.none);
    });
  });
}
