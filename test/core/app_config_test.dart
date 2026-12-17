import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/config/app_config.dart';

void main() {
  // How the defines become an AppConfig, the default included:
  // build_configuration_test.dart and this_build_configuration_test.dart.
  test('the development default is the local backend', () {
    expect(AppConfig.defaultBackendBaseUrl, 'http://localhost:3000');
  });

  test('normalises trailing slashes so paths are appended once', () {
    expect(
      const AppConfig(
        backendBaseUrl: 'https://w4qb7jsw-3000.brs.devtunnels.ms/',
      ).normalizedBackendBaseUrl,
      'https://w4qb7jsw-3000.brs.devtunnels.ms',
    );
    expect(
      const AppConfig(
        backendBaseUrl: '  http://localhost:3000//  ',
      ).normalizedBackendBaseUrl,
      'http://localhost:3000',
    );
  });

  test('carries the HTTP timeouts used by the client', () {
    const config = AppConfig(backendBaseUrl: 'http://localhost:3000');

    expect(config.connectTimeout, AppConfig.defaultConnectTimeout);
    expect(config.receiveTimeout, AppConfig.defaultReceiveTimeout);
    expect(config.sendTimeout, AppConfig.defaultSendTimeout);
  });
}
