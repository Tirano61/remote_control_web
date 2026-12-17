import 'package:flutter/material.dart';

import 'app/composition_root.dart';
import 'app/invalid_build_configuration_app.dart';
import 'app/remote_control_app.dart';
import 'core/config/build_configuration.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(switch (resolveBuildConfiguration(BuildDefines.current)) {
    ValidBuildConfiguration(:final config) => RemoteControlApp(
      dependencies: AppDependencies.production(config: config),
    ),
    // Nothing is built: no HTTP client, no socket, no token storage.
    InvalidBuildConfiguration(:final problems) => InvalidBuildConfigurationApp(
      problems: problems,
    ),
  });
}
