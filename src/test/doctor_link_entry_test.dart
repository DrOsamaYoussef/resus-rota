import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/invitation.dart';
import 'package:resus_rota/src/ui/doctor_entry.dart';

/// A doctor's link is the only way he reaches his own month, and it lives in
/// the address.
///
/// The framework rewrites the address as the app starts, and takes the fragment
/// with it, so a link read inside a widget build could already be gone: a real
/// invitation then opened the head's app. web/index.html moves the token into
/// the query at document start, main() reads the address once before the app
/// starts, and these tests hold the three answers apart - no link, a link that
/// decoded, and a link that was there and did not decode - because folding the
/// third into the first is what dropped a doctor into a screen that is not his
/// with no word about the link he was sent.

DoctorInvite _invite() => const DoctorInvite(
      departmentName: 'Emergency Department',
      hospital: 'Rev I Hospital',
      doctorId: 'd1',
      doctorName: 'Doctor One',
      year: 2026,
      month: 12,
      revision: 3,
      days: {
        '2026-12-01': ['A'],
      },
      target: 12,
      leaveDates: ['2026-12-05'],
    );

void main() {
  test('an address with no link is no link at all', () {
    final link = doctorLinkFromUrl(Uri.parse('https://rota.resuspass.com/'));
    expect(link.ok, isFalse);
    expect(link.broken, isFalse);
    expect(link.invite, isNull);
  });

  test('an unrelated fragment is no link either', () {
    final link =
        doctorLinkFromUrl(Uri.parse('https://rota.resuspass.com/#/settings'));
    expect(link.ok, isFalse);
    expect(link.broken, isFalse);
  });

  test('a real invitation in the fragment decodes, and keeps its doctor', () {
    final invite = _invite();
    final link = doctorLinkFromUrl(
        Uri.parse('https://rota.resuspass.com/#doctor=${invite.encode()}'));
    expect(link.ok, isTrue);
    expect(link.broken, isFalse);
    expect(link.invite!.doctorId, 'd1');
    expect(link.invite!.doctorName, 'Doctor One');
    expect(link.invite!.year, 2026);
    expect(link.invite!.month, 12);
    expect(link.invite!.revision, 3);
    expect(link.invite!.target, 12);
    expect(link.invite!.days['2026-12-01'], ['A']);
    expect(link.invite!.leaveDates, ['2026-12-05']);
  });

  test('the same invitation moved into the query still decodes', () {
    final invite = _invite();
    final link = doctorLinkFromUrl(
        Uri.parse('https://rota.resuspass.com/?doctor=${invite.encode()}'));
    expect(link.ok, isTrue);
    expect(link.invite!.doctorId, 'd1');
  });

  test('a link that was there and did not decode is broken, not absent', () {
    final token = _invite().encode();
    // One character changed in the body: the checksum no longer holds.
    final damaged = token.replaceRange(6, 7, token[6] == 'A' ? 'B' : 'A');
    final link = doctorLinkFromUrl(
        Uri.parse('https://rota.resuspass.com/#doctor=$damaged'));
    expect(link.broken, isTrue);
    expect(link.ok, isFalse);
    expect(link.invite, isNull);
    expect(link.error, isA<InviteError>());
  });

  test('a damaged token moved into the query is broken too', () {
    final token = _invite().encode();
    final damaged = token.replaceRange(6, 7, token[6] == 'A' ? 'B' : 'A');
    final link = doctorLinkFromUrl(
        Uri.parse('https://rota.resuspass.com/?doctor=$damaged'));
    expect(link.broken, isTrue);
    expect(link.error, isA<InviteError>());
  });

  test('an empty doctor fragment is broken, not absent', () {
    final link =
        doctorLinkFromUrl(Uri.parse('https://rota.resuspass.com/#doctor='));
    expect(link.broken, isTrue);
    expect(link.invite, isNull);
  });
}
