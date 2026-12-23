import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/network/api_exception.dart';
import 'package:remote_control_web/core/network/rejected_token_reporter.dart';

import '../support/recording_api.dart';

void main() {
  late List<String> rejected;

  RejectedTokenReporter reporter(int statusCode) => RejectedTokenReporter(
    client: buildRecordingClient(statusCode: statusCode).client,
    onTokenRejected: rejected.add,
  );

  setUp(() => rejected = []);

  test('a 401 says which token it was about, and still fails', () async {
    final client = reporter(401);
    for (final (token, request) in [
      ('a', () => client.get('/x', bearerToken: 'a')),
      ('b', () => client.getList('/x', bearerToken: 'b')),
      ('c', () => client.post('/x', bearerToken: 'c')),
      ('d', () => client.patch('/x', body: const {}, bearerToken: 'd')),
      ('e', () => client.delete('/x', bearerToken: 'e')),
    ]) {
      await expectLater(request(), throwsA(isA<HttpApiException>()));
      expect(rejected.last, token);
    }
    expect(rejected, hasLength(5));
  });

  test('nothing else does: a login, a 403, an answer', () async {
    await expectLater(
      reporter(401).post('/auth/login', body: const {}),
      throwsA(isA<HttpApiException>()),
    );
    await expectLater(
      reporter(403).get('/x', bearerToken: 'a'),
      throwsA(isA<HttpApiException>()),
    );
    await reporter(200).get('/x', bearerToken: 'a');

    expect(rejected, isEmpty);
  });
}
