// The defines this test run was compiled with, through the same const reads
// as main.dart.
//
// * `flutter test` (no define): the development configuration is untouched.
// * `flutter test --dart-define-from-file=config/production.json
//    test/core/this_build_configuration_test.dart`: what the production build
//    of the CI resolves to. The workflow runs it before building.
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/config/build_configuration.dart';

const _environment = String.fromEnvironment('APP_ENVIRONMENT');
const _definesBackend = bool.hasEnvironment('BACKEND_BASE_URL');

void main() {
  final result = resolveBuildConfiguration(BuildDefines.current);

  test(
    'without defines: development and the local backend',
    () {
      expect(result, isA<ValidBuildConfiguration>());
      result as ValidBuildConfiguration;
      expect(result.environment, AppEnvironment.development);
      expect(result.config.backendBaseUrl, 'http://localhost:3000');
      expect(
        result.config.socketNamespaceUrl('/technicians'),
        'http://localhost:3000/technicians',
      );
    },
    skip: _environment.isNotEmpty || _definesBackend,
  );

  test(
    'with config/production.json: the production backend, over https',
    () {
      expect(
        result,
        isA<ValidBuildConfiguration>(),
        reason: result is InvalidBuildConfiguration
            ? result.problems.join('\n')
            : null,
      );
      result as ValidBuildConfiguration;
      expect(result.environment, AppEnvironment.production);
      expect(
        result.config.normalizedBackendBaseUrl,
        'https://api-soporte.balanzashook.com.ar',
      );
      // socket_io_client turns https:// into wss:// for the websocket transport.
      expect(
        result.config.socketNamespaceUrl('/technicians'),
        'https://api-soporte.balanzashook.com.ar/technicians',
      );
      expect(result.config.normalizedWebRtcStunUrl, isNull);
    },
    skip: _environment != 'production',
  );
}
