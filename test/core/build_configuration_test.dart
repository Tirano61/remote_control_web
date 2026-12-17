import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/config/build_configuration.dart';

const _production = 'production';
const _api = 'https://api-soporte.balanzashook.com.ar';

AppConfig _valid(BuildDefines defines, AppEnvironment environment) {
  final result = resolveBuildConfiguration(defines);
  expect(result, isA<ValidBuildConfiguration>());
  result as ValidBuildConfiguration;
  expect(result.environment, environment);
  return result.config;
}

List<String> _problems(BuildDefines defines) {
  final result = resolveBuildConfiguration(defines);
  expect(result, isA<InvalidBuildConfiguration>());
  return (result as InvalidBuildConfiguration).problems;
}

void main() {
  group('development, as it always was', () {
    test('no define at all: the local backend', () {
      final config = _valid(const BuildDefines(), AppEnvironment.development);

      expect(config.backendBaseUrl, 'http://localhost:3000');
      expect(config.normalizedWebRtcStunUrl, isNull);
    });

    test('APP_ENVIRONMENT=development is the same as no define', () {
      final config = _valid(
        const BuildDefines(appEnvironment: 'development'),
        AppEnvironment.development,
      );

      expect(config.backendBaseUrl, AppConfig.defaultBackendBaseUrl);
    });

    test('any URL is accepted: LAN over http, a Dev Tunnel, a STUN aid', () {
      for (final url in [
        'http://192.168.1.50:3000',
        'http://127.0.0.1:3201',
        'https://w4qb7jsw-3000.brs.devtunnels.ms/',
      ]) {
        final config = _valid(
          BuildDefines(
            backendBaseUrl: url,
            webRtcStunUrl: 'stun:stun.l.google.com:19302',
          ),
          AppEnvironment.development,
        );
        expect(config.backendBaseUrl, url);
        expect(config.normalizedWebRtcStunUrl, 'stun:stun.l.google.com:19302');
      }
    });
  });

  group('production', () {
    test('an https origin is the whole configuration', () {
      final config = _valid(
        const BuildDefines(appEnvironment: _production, backendBaseUrl: _api),
        AppEnvironment.production,
      );

      expect(config.normalizedBackendBaseUrl, _api);
      expect(config.socketNamespaceUrl('/technicians'), '$_api/technicians');
      expect(config.normalizedWebRtcStunUrl, isNull);
    });

    test('surrounding blanks and a final slash are tolerated', () {
      final config = _valid(
        const BuildDefines(
          appEnvironment: ' production ',
          backendBaseUrl: ' $_api/ ',
        ),
        AppEnvironment.production,
      );

      expect(config.normalizedBackendBaseUrl, _api);
    });

    test('without BACKEND_BASE_URL there is no fallback to localhost', () {
      final problems = _problems(
        const BuildDefines(appEnvironment: _production),
      );

      expect(problems.single, contains('Falta BACKEND_BASE_URL'));
      expect(problems.join(), isNot(contains('localhost')));
    });

    test('an empty BACKEND_BASE_URL counts as missing', () {
      expect(
        _problems(
          const BuildDefines(appEnvironment: _production, backendBaseUrl: ' '),
        ).single,
        contains('Falta BACKEND_BASE_URL'),
      );
    });

    test('http is refused: REST over https, Socket.IO over wss', () {
      expect(
        _problems(
          const BuildDefines(
            appEnvironment: _production,
            backendBaseUrl: 'http://api-soporte.balanzashook.com.ar',
          ),
        ).single,
        contains('https://'),
      );
    });

    test('the technician\'s own machine is refused', () {
      for (final url in [
        'https://localhost:3000',
        'https://LOCALHOST',
        'https://api.localhost',
        'https://127.0.0.1:3000',
        'https://127.1.2.3',
        'https://0.0.0.0',
        'https://[::1]:3000',
      ]) {
        expect(
          _problems(
            BuildDefines(appEnvironment: _production, backendBaseUrl: url),
          ),
          [contains('propia máquina')],
          reason: url,
        );
      }
    });

    test('only an origin: no path, query, fragment or credentials', () {
      for (final url in [
        '$_api/api',
        '$_api/?x=1',
        '$_api/#a',
        'https://user:secret@api-soporte.balanzashook.com.ar',
      ]) {
        expect(
          _problems(
            BuildDefines(appEnvironment: _production, backendBaseUrl: url),
          ),
          hasLength(1),
          reason: url,
        );
      }
    });

    test('a relative or unparsable URL is refused', () {
      for (final url in ['api-soporte.balanzashook.com.ar', 'https://', '::']) {
        expect(
          _problems(
            BuildDefines(appEnvironment: _production, backendBaseUrl: url),
          ),
          isNotEmpty,
          reason: url,
        );
      }
    });

    test('the STUN development aid is refused: ICE comes from the backend', () {
      expect(
        _problems(
          const BuildDefines(
            appEnvironment: _production,
            backendBaseUrl: _api,
            webRtcStunUrl: 'stun:stun.l.google.com:19302',
          ),
        ).single,
        contains('WEBRTC_STUN_URL'),
      );
    });

    test('every problem is reported at once', () {
      expect(
        _problems(
          const BuildDefines(
            appEnvironment: _production,
            backendBaseUrl: 'http://localhost:3000/api',
            webRtcStunUrl: 'stun:x',
          ),
        ),
        hasLength(4),
      );
    });
  });

  test('an unknown environment is an error, not a development build', () {
    for (final name in ['prod', 'Production', 'staging']) {
      expect(
        _problems(BuildDefines(appEnvironment: name, backendBaseUrl: _api)),
        [contains('no es un entorno conocido')],
        reason: name,
      );
    }
  });
}
