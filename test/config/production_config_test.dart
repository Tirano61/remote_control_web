// config/production.json is the only input of the production build besides
// the code. It is public: everything in it ends up in main.dart.js.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/config/build_configuration.dart';

void main() {
  final file = File('config/production.json');
  final defines = (jsonDecode(file.readAsStringSync()) as Map<String, dynamic>)
      .map((name, value) => MapEntry(name, value as String));

  test('names only public defines, and nothing else', () {
    // A secret here would be published with the bundle. TURN credentials and
    // tokens come from the backend at run time; there is no define for them.
    expect(defines.keys.toSet(), {
      BuildDefines.appEnvironmentName,
      BuildDefines.backendBaseUrlName,
    });
  });

  test('resolves to the production backend over https', () {
    final result = resolveBuildConfiguration(
      BuildDefines(
        appEnvironment: defines[BuildDefines.appEnvironmentName]!,
        backendBaseUrl: defines[BuildDefines.backendBaseUrlName],
      ),
    );

    expect(result, isA<ValidBuildConfiguration>());
    result as ValidBuildConfiguration;
    expect(result.environment, AppEnvironment.production);
    expect(
      result.config.normalizedBackendBaseUrl,
      'https://api-soporte.balanzashook.com.ar',
    );
  });
}
