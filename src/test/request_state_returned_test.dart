import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/review.dart';

/// A request the head sent back for amendment has to reach the doctor's screen
/// as itself, and a state this build has never heard of must not throw.
///
/// The parse used to be `firstWhere((v) => v.name == j['state'])` with no
/// fallback, so the first new state the server learned was an exception on the
/// client, thrown while reading a request rather than while doing anything.
RosterRequest _request(RequestState state) => RosterRequest(
      id: 'req-1',
      kind: RequestKind.objectionOnDay,
      byDoctorId: 'doc-alpha',
      month: '2026-12',
      createdAt: '2026-12-01T09:00:00.000',
      targetDate: '2026-12-04',
      state: state,
      reason: 'the day is short',
    );

void main() {
  test('a request returned for amendment round-trips as itself', () {
    final back = RosterRequest.fromJson(_request(RequestState.returnedForAmendment).toJson());
    expect(back.state, RequestState.returnedForAmendment);
    expect(back.targetDate, '2026-12-04');
  });

  test('a state this build does not know is read, not thrown', () {
    final json = _request(RequestState.awaitingHead).toJson();
    json['state'] = 'settledByArbitration';
    final back = RosterRequest.fromJson(json);
    expect(back.state, RequestState.awaitingHead,
        reason: 'an unknown state asks nothing of the doctor and claims '
            'neither an approval nor a refusal');
  });
}
