import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/setup.dart';

/// A leave the head records is the day he is recording, not two years of it.
///
/// Root cause: the leave dialog opened with `from` set to two years ago and `to`
/// set to today, so pressing Save without touching both pickers recorded a range
/// from two years back, and moving only `from` recorded from that day to today.
/// Measured on the published build on 27 December: one leave day was recorded as
/// 27 days, rule 67's proration took the doctor's number from 18 to 2
/// (18 x 4 / 31), and four nights were left with no cover.
void main() {
  test('the leave dialog opens on one day', () {
    final today = DateTime(2026, 12, 27);
    final (from, to) = leaveDialogDefault(today);
    expect(from, today);
    expect(to, today);
    expect(LeaveRange(from: '2026-12-27', to: '2026-12-27').dates.length, 1,
        reason: 'and one day stays one day through the range the app records');
  });

  test('one day away does not take an 18-shift number to 2', () {
    const doctor = Doctor(
      id: 'doc-one',
      name: 'Dr One',
      targetShifts: 18,
      unavailableDates: ['2026-12-27'],
    );
    expect(doctor.targetFor(2026, 12), 17,
        reason: '30 of 31 days active: 18 x 30 / 31 rounds to 17');
  });
}
