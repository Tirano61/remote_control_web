import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/network/api_exception.dart';
import 'package:remote_control_web/core/network/dio_api_client.dart';
import 'package:remote_control_web/features/webrtc/data/datasources/ice_configuration_remote_data_source.dart';
import 'package:remote_control_web/features/webrtc/data/models/ice_configuration_dto.dart';
import 'package:remote_control_web/features/webrtc/data/repositories/ice_configuration_repository_impl.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/ice_configuration_answer.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/issued_ice_configuration.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_ice_configuration.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/recording_api.dart';

const _sessionId = '3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10';
const _username = '1797345600:technician-$_sessionId';
const _credential = 'Bem6JkDIklb7VHVg55zY5TCkcag=';

Map<String, dynamic> _stun([String url = 'stun:turn.example.net:3478']) => {
  'urls': [url],
};

Map<String, dynamic> _turn([List<Object?>? urls]) => {
  'urls':
      urls ??
      [
        'turn:turn.example.net:3478?transport=udp',
        'turn:turn.example.net:3478?transport=tcp',
      ],
  'username': _username,
  'credential': _credential,
};

Map<String, dynamic> _body({
  List<Object?>? servers,
  Object? policy = 'all',
  Object? expiresAt = '2026-12-15T14:40:00.000Z',
  Object? ttlSeconds = 3600,
}) => {
  'iceServers': servers ?? [_stun(), _turn()],
  'iceTransportPolicy': policy,
  'expiresAt': expiresAt,
  'ttlSeconds': ttlSeconds,
};

Map<String, dynamic> _bodyWithoutCredentials(List<Object?> servers) =>
    _body(servers: servers, expiresAt: null, ttlSeconds: null);

/// Through a real decode, so that the types are the ones of the wire.
IssuedIceConfiguration _read(Map<String, dynamic> json) =>
    IceConfigurationDto.fromJson(
      jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
      remoteSessionId: _sessionId,
    );

String _fieldRefused(Map<String, dynamic> json) {
  try {
    _read(json);
  } on MalformedResponseApiException catch (exception) {
    return exception.field!;
  }
  fail('accepted');
}

/// `GET /remote-sessions/:id/ice-config` against `docs/backend/ENDPOINTS.md`.
void main() {
  group('what is accepted', () {
    test('nothing configured: the default of the backend', () {
      final issued = _read(_bodyWithoutCredentials([]));

      expect(issued.configuration, const WebRtcIceConfiguration());
      expect(issued.configuration.isLanOnly, isTrue);
      expect(issued.validity, isNull);
      expect(issued.remoteSessionId, _sessionId);
    });

    test('only STUN', () {
      final servers = _read(
        _bodyWithoutCredentials([_stun(), _stun('stuns:192.0.2.1:5349')]),
      ).configuration.iceServers;

      expect(servers.map((server) => server.urls), [
        ['stun:turn.example.net:3478'],
        ['stuns:192.0.2.1:5349'],
      ]);
      expect(servers.map((server) => server.credentials), [null, null]);
    });

    test('only TURN', () {
      expect(
        _read(
          _body(servers: [_turn()]),
        ).configuration.iceServers.single.credentials,
        const WebRtcIceCredentials(
          username: _username,
          credential: _credential,
        ),
      );
    });

    test('STUN and TURN, as they come and in their order', () {
      final issued = _read(_body());

      expect(issued.configuration.iceServers, hasLength(2));
      expect(issued.configuration.iceServers.first.credentials, isNull);
      expect(issued.configuration.iceServers.last.urls, [
        'turn:turn.example.net:3478?transport=udp',
        'turn:turn.example.net:3478?transport=tcp',
      ]);
      expect(
        issued.configuration.transportPolicy,
        WebRtcIceTransportPolicy.all,
      );
      expect(issued.validity!.ttl, const Duration(hours: 1));
      expect(issued.validity!.expiresAt, DateTime.utc(2026, 12, 15, 14, 40));
    });

    for (final url in [
      'turn:turn.example.net:3478?transport=udp',
      'turn:turn.example.net:3478?transport=tcp',
      'turns:turn.example.net:443?transport=tcp',
      'turns:turn.example.net',
      'turn:192.0.2.7',
      'turn:[2001:db8::7]:3478',
    ]) {
      test('TURN at $url', () {
        final issued = _read(
          _body(
            servers: [
              _turn([url]),
            ],
          ),
        );
        expect(issued.configuration.iceServers.single.urls, [url]);
      });
    }

    test('the relay policy, with a relay', () {
      expect(
        _read(_body(policy: 'relay')).configuration.transportPolicy,
        WebRtcIceTransportPolicy.relay,
      );
    });

    test('a field the contract may add later is ignored', () {
      final json = _body()..['region'] = 'eu';
      expect(_read(json).configuration.iceServers, hasLength(2));
    });
  });

  group('what is refused, whole', () {
    final cases = <String, (Map<String, dynamic>, String)>{
      'no iceServers': (_body()..remove('iceServers'), 'iceServers'),
      'iceServers that is an object': (
        _body()..['iceServers'] = _stun(),
        'iceServers',
      ),
      'a server that is a string': (
        _body(servers: ['stun:turn.example.net']),
        'iceServers[0]',
      ),
      'a server without urls': (
        _bodyWithoutCredentials([<String, dynamic>{}]),
        'iceServers[0].urls',
      ),
      'no url at all': (
        _bodyWithoutCredentials([
          {'urls': <Object?>[]},
        ]),
        'iceServers[0].urls',
      ),
      'urls that is a string': (
        _bodyWithoutCredentials([
          {'urls': 'stun:turn.example.net'},
        ]),
        'iceServers[0].urls',
      ),
      'a url that is a number': (
        _bodyWithoutCredentials([
          {
            'urls': [3478],
          },
        ]),
        'iceServers[0].urls[0]',
      ),
      'a TURN entry without username': (
        _body(servers: [_turn()..remove('username')]),
        'iceServers[0].username',
      ),
      'a blank username': (
        _body(servers: [_turn()..['username'] = '  ']),
        'iceServers[0].username',
      ),
      'a username that is a number': (
        _body(servers: [_turn()..['username'] = 1797345600]),
        'iceServers[0].username',
      ),
      'a TURN entry without credential': (
        _body(servers: [_stun(), _turn()..remove('credential')]),
        'iceServers[1].credential',
      ),
      'credentials on a STUN entry': (
        _body(servers: [_stun()..['credential'] = _credential]),
        'iceServers[0].credential',
      ),
      'one bad TURN url among good ones': (
        _body(
          servers: [
            _stun(),
            _turn(['turn:turn.example.net', 'turn:']),
          ],
        ),
        'iceServers[1].urls[1]',
      ),
      'no policy': (
        _body()..remove('iceTransportPolicy'),
        'iceTransportPolicy',
      ),
      'another policy': (_body(policy: 'nohost'), 'iceTransportPolicy'),
      'relay without a relay': (
        _bodyWithoutCredentials([_stun()])..['iceTransportPolicy'] = 'relay',
        'iceTransportPolicy',
      ),
      'credentials without ttl': (_body(ttlSeconds: null), 'ttlSeconds'),
      'credentials without expiry': (_body(expiresAt: null), 'expiresAt'),
      'a ttl with nothing that expires': (
        _bodyWithoutCredentials([_stun()])..['ttlSeconds'] = 3600,
        'ttlSeconds',
      ),
      'an expiry with nothing that expires': (
        _bodyWithoutCredentials([_stun()])
          ..['expiresAt'] = '2026-12-15T14:40:00.000Z',
        'expiresAt',
      ),
      'a ttl of zero': (_body(ttlSeconds: 0), 'ttlSeconds'),
      'a negative ttl': (_body(ttlSeconds: -1), 'ttlSeconds'),
      'a ttl in text': (_body(ttlSeconds: '3600'), 'ttlSeconds'),
      'a ttl with decimals': (_body(ttlSeconds: 3600.5), 'ttlSeconds'),
      'a ttl no credential has': (
        _body(ttlSeconds: 60 * 60 * 24 * 365),
        'ttlSeconds',
      ),
      'an expiry that is not a date': (_body(expiresAt: 'soon'), 'expiresAt'),
      'an expiry in seconds': (_body(expiresAt: 1797345600), 'expiresAt'),
    };
    cases.forEach((what, refused) {
      test(what, () => expect(_fieldRefused(refused.$1), refused.$2));
    });

    for (final url in [
      '',
      ' ',
      'turn.example.net:3478',
      'http://turn.example.net',
      'STUN:turn.example.net',
      'stun://turn.example.net',
      'stun:turn.example.net?transport=udp',
      'stun:turn.example.net:0',
      'stun:turn.example.net:65536',
      'stun:user:pass@turn.example.net',
      'stun:999.1.1.1',
      'stun:[not-an-address]',
      'stun:turn..example.net',
      'stun:-turn.example.net',
      'stun:turn.example.net/path',
      'stun:a b',
    ]) {
      test('the url "$url"', () {
        expect(
          _fieldRefused(_bodyWithoutCredentials([_stun(url)])),
          'iceServers[0].urls[0]',
        );
      });
    }

    test('the reason names the field and never what it held', () {
      try {
        _read(
          _body(
            servers: [
              _turn(['turn:user:hunter2@turn.example.net']),
            ],
          ),
        );
        fail('accepted');
      } on MalformedResponseApiException catch (exception) {
        expect('$exception', contains('iceServers[0].urls[0]'));
        expect('$exception', isNot(contains('hunter2')));
        expect('$exception', isNot(contains('example.net')));
      }
    });
  });

  group('the request', () {
    late InMemoryUserTokenProvider tokens;

    setUp(() => tokens = InMemoryUserTokenProvider('the-user-jwt'));

    Future<(IceConfigurationAnswer, RecordingAdapter)> ask({
      int statusCode = 200,
      String? answer,
    }) async {
      final (:client, :adapter) = buildRecordingClient(
        statusCode: statusCode,
        body: answer ?? jsonEncode(_body()),
      );
      final repository = IceConfigurationRepositoryImpl(
        remoteDataSource: IceConfigurationRemoteDataSourceImpl(
          apiClient: client,
        ),
        tokenProvider: tokens,
      );
      return (
        await repository.request(
          _sessionId,
          abandoned: Completer<void>().future,
        ),
        adapter,
      );
    }

    test("is the technician's, with the User JWT and nothing else", () async {
      final (answer, adapter) = await ask();

      expect(answer, isA<IceConfigurationIssued>());
      final request = adapter.captured!;
      expect(request.method, 'GET');
      expect(request.uri.path, '/remote-sessions/$_sessionId/ice-config');
      expect(request.uri.query, isEmpty);
      expect(adapter.capturedBody, anyOf(isNull, isEmpty));
      expect(request.headers['Authorization'], 'Bearer the-user-jwt');
      // The token is in its header and nowhere a URL would leak it.
      expect('${request.uri}', isNot(contains('the-user-jwt')));
      expect(adapter.callCount, 1);
    });

    test('carries the token stored at that moment: the one check-status '
        'renewed is the one used', () async {
      tokens.token = 'the-renewed-jwt';
      final (_, adapter) = await ask();
      expect(
        adapter.captured!.headers['Authorization'],
        'Bearer the-renewed-jwt',
      );
    });

    test('is not made without a token', () async {
      tokens.token = null;
      final (answer, adapter) = await ask();

      expect(
        answer,
        const IceConfigurationRefused(IceConfigurationRefusal.unauthorized),
      );
      expect(adapter.callCount, 0);
    });

    test('what was issued to a user who signed out meanwhile is '
        'dropped', () async {
      final (:client, adapter: _) = buildRecordingClient(
        body: jsonEncode(_body()),
      );
      final answer = await IceConfigurationRepositoryImpl(
        remoteDataSource: IceConfigurationRemoteDataSourceImpl(
          apiClient: client,
        ),
        tokenProvider: _SignsOutAfterReading(),
      ).request(_sessionId, abandoned: Completer<void>().future);

      expect(
        answer,
        const IceConfigurationRefused(IceConfigurationRefusal.unauthorized),
      );
    });

    const refusals = {
      400: IceConfigurationRefusal.rejected,
      401: IceConfigurationRefusal.unauthorized,
      403: IceConfigurationRefusal.forbidden,
      404: IceConfigurationRefusal.notFound,
      409: IceConfigurationRefusal.sessionClosed,
      422: IceConfigurationRefusal.rejected,
    };
    refusals.forEach((statusCode, refusal) {
      test('$statusCode is a refusal, asked once', () async {
        final (answer, adapter) = await ask(
          statusCode: statusCode,
          answer: '{"statusCode":$statusCode,"message":"no"}',
        );
        expect(answer, IceConfigurationRefused(refusal));
        expect(adapter.callCount, 1);
      });
    });

    for (final statusCode in [408, 500, 502, 503, 504]) {
      test('$statusCode is temporary, and asked once', () async {
        final (answer, adapter) = await ask(
          statusCode: statusCode,
          answer: '{"statusCode":$statusCode}',
        );
        expect(answer, const IceConfigurationUnavailable());
        expect(adapter.callCount, 1);
      });
    }

    test('429 says until when', () async {
      final (answer, _) = await ask(
        statusCode: 429,
        answer: jsonEncode({
          'statusCode': 429,
          'code': 'ICE_CONFIG_RATE_LIMITED',
          'message': 'Too many ICE configuration requests',
          'error': 'Too Many Requests',
          'retryAfterSeconds': 3,
        }),
      );
      expect(
        answer,
        const IceConfigurationUnavailable(retryAfter: Duration(seconds: 3)),
      );
    });

    for (final other in [
      '{"statusCode":429}',
      '{"code":"ICE_CONFIG_RATE_LIMITED","retryAfterSeconds":"3"}',
      '{"code":"ICE_CONFIG_RATE_LIMITED","retryAfterSeconds":0}',
      '"slow down"',
    ]) {
      test('a 429 that does not say it is only temporary: $other', () async {
        final (answer, _) = await ask(statusCode: 429, answer: other);
        expect(answer, const IceConfigurationUnavailable());
      });
    }

    test('a 200 that is not the documented one is not used', () async {
      for (final answer in ['{}', '[]', '"ok"', jsonEncode(_body(policy: 1))]) {
        expect(
          (await ask(answer: answer)).$1,
          const IceConfigurationMalformed(),
          reason: answer,
        );
      }
    });

    test('a connection that fails is temporary', () async {
      for (final type in [
        DioExceptionType.connectionError,
        DioExceptionType.connectionTimeout,
        DioExceptionType.receiveTimeout,
      ]) {
        final answer = await _repositoryOver(
          _FailingAdapter(type),
          tokens,
        ).request(_sessionId, abandoned: Completer<void>().future);
        expect(answer, const IceConfigurationUnavailable());
      }
    });

    test('giving it up aborts the HTTP request', () async {
      final adapter = _HangingAdapter();
      final abandoned = Completer<void>();
      final answer = _repositoryOver(
        adapter,
        tokens,
      ).request(_sessionId, abandoned: abandoned.future);
      await adapter.started.future;
      expect(adapter.isAborted, isFalse);

      abandoned.complete();

      expect(await answer, const IceConfigurationUnavailable());
      expect(adapter.isAborted, isTrue);
    });

    test('nothing of it is ever printed', () async {
      final printed = <String>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) => printed.add(message ?? '');
      addTearDown(() => debugPrint = original);

      final (answer, _) = await ask();
      await ask(
        answer: jsonEncode(_body(servers: [_turn()..['username'] = null])),
      );
      await ask(statusCode: 500, answer: jsonEncode(_body()));

      final issued = (answer as IceConfigurationIssued).issued;
      final server = issued.configuration.iceServers.last;
      final described = [...printed, '$answer', '$issued', '$server'];
      // `props` too: it is what a generic printer of an Equatable would show.
      final everything = [
        ...described,
        '${server.credentials}',
        '${server.props}',
        '${issued.configuration.props}',
        '${issued.props}',
      ].join('\n');
      expect(printed, isNotEmpty);
      for (final secret in [_credential, _username, 'the-user-jwt']) {
        expect(everything, isNot(contains(secret)));
      }
      expect(described.join(), isNot(contains('example.net')));
    });
  });
}

IceConfigurationRepositoryImpl _repositoryOver(
  HttpClientAdapter adapter,
  InMemoryUserTokenProvider tokens,
) => IceConfigurationRepositoryImpl(
  remoteDataSource: IceConfigurationRemoteDataSourceImpl(
    apiClient: DioApiClient(
      config: const AppConfig(backendBaseUrl: 'http://localhost:3000'),
      dio: Dio()..httpClientAdapter = adapter,
    ),
  ),
  tokenProvider: tokens,
);

class _SignsOutAfterReading extends InMemoryUserTokenProvider {
  @override
  Future<String?> currentToken() async {
    final token = await super.currentToken();
    this.token = null;
    return token;
  }
}

class _FailingAdapter implements HttpClientAdapter {
  _FailingAdapter(this.type);

  final DioExceptionType type;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => throw DioException(requestOptions: options, type: type);

  @override
  void close({bool force = false}) {}
}

class _HangingAdapter implements HttpClientAdapter {
  final Completer<void> started = Completer<void>();
  bool isAborted = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    started.complete();
    cancelFuture?.then((_) => isAborted = true);
    return Completer<ResponseBody>().future;
  }

  @override
  void close({bool force = false}) {}
}
