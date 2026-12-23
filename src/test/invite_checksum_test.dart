import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/invitation.dart';

/// The checksum must be the same number in every build.
///
/// The head makes a link on his phone, where Dart runs on the VM; the doctor
/// opens it in a browser, where dart2js turns the same code into JavaScript
/// numbers. `hash * 0x01000193` means two different things there - the VM keeps
/// the exact low 32 bits, and JavaScript loses them once the product passes
/// 2^53 - so the same link carried one checksum on the phone and another in the
/// browser, and each build refused the other's links.
///
/// The arithmetic is 32-bit-safe now, and this test pins it to a token whose
/// checksum was worked out independently, by exact integer arithmetic outside
/// Dart. If the VM ever drifts from that number, this fails, and the browser is
/// checked against the same token on the deployed build.
const DoctorInvite _invite = DoctorInvite(
  departmentName: 'D',
  hospital: 'H',
  doctorId: 'd1',
  doctorName: 'Doc',
  year: 2026,
  month: 12,
  revision: 1,
  target: 1,
  days: {},
  leaveDates: [],
);

const String _exactToken =
    'RRI1.eyJkIjoiRCIsImgiOiJIIiwiaWQiOiJkMSIsIm4iOiJEb2MiLCJyIjoiIiwieSI6'
    'MjAyNiwibSI6MTIsInJldiI6MSwiYXAiOjAsInQiOjEsImwiOltdLCJzIjp7fX0.70a827f2';

void main() {
  test('the token is the exact string exact integer arithmetic gives', () {
    expect(_invite.encode(), _exactToken);
  });

  test('that exact token decodes back to the same doctor', () {
    final invite = DoctorInvite.decode(_exactToken);
    expect(invite.doctorId, 'd1');
    expect(invite.doctorName, 'Doc');
    expect(invite.year, 2026);
    expect(invite.month, 12);
    expect(invite.target, 1);
  });

  test('one changed character is refused, not guessed at', () {
    final damaged = _exactToken.replaceRange(6, 7, 'B');
    expect(() => DoctorInvite.decode(damaged), throwsA(isA<InviteError>()));
  });
}
