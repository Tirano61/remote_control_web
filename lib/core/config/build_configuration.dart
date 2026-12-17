import 'app_config.dart';

/// Build profile, chosen at compile time with `--dart-define=APP_ENVIRONMENT=`.
///
/// * `development` — the default when the define is absent. Everything works
///   as it always did: no define means `http://localhost:3000`, and any URL
///   (a LAN address, a Dev Tunnel) is accepted.
/// * `production` — what `config/production.json` builds. Nothing is assumed:
///   the backend URL has to be given, and it has to be a public `https://`
///   origin.
enum AppEnvironment { development, production }

/// The compile-time defines this application reads, exactly as the build got
/// them.
///
/// Kept apart from [AppConfig] so that the rules of [resolveBuildConfiguration]
/// can be tested with any combination, not only with the one this test run was
/// compiled with.
class BuildDefines {
  const BuildDefines({
    this.appEnvironment = '',
    this.backendBaseUrl,
    this.webRtcStunUrl = '',
  });

  /// The defines of this very build.
  static const BuildDefines current = BuildDefines(
    appEnvironment: String.fromEnvironment(appEnvironmentName),
    backendBaseUrl: bool.hasEnvironment(backendBaseUrlName)
        ? String.fromEnvironment(backendBaseUrlName)
        : null,
    webRtcStunUrl: String.fromEnvironment(webRtcStunUrlName),
  );

  static const String appEnvironmentName = 'APP_ENVIRONMENT';
  static const String backendBaseUrlName = 'BACKEND_BASE_URL';
  static const String webRtcStunUrlName = 'WEBRTC_STUN_URL';

  /// Raw `APP_ENVIRONMENT`; empty when the build was not given one.
  final String appEnvironment;

  /// Raw `BACKEND_BASE_URL`, or `null` when the build was not given one at
  /// all — which is not the same as being given an empty one.
  final String? backendBaseUrl;

  /// Raw `WEBRTC_STUN_URL`; empty when absent.
  final String webRtcStunUrl;
}

/// The outcome of reading the defines: a configuration the application can
/// run with, or the reasons why there is none.
sealed class BuildConfiguration {
  const BuildConfiguration();
}

final class ValidBuildConfiguration extends BuildConfiguration {
  const ValidBuildConfiguration({
    required this.environment,
    required this.config,
  });

  final AppEnvironment environment;
  final AppConfig config;
}

/// The build cannot run. [problems] are written for whoever built it, in the
/// language of the console; they name defines, never a secret, because a
/// define is never a secret.
final class InvalidBuildConfiguration extends BuildConfiguration {
  const InvalidBuildConfiguration(this.problems);

  final List<String> problems;
}

/// Turns the defines into the configuration of the application.
///
/// A production build never falls back to anything: a missing or unsuitable
/// `BACKEND_BASE_URL` is a configuration error shown on screen, not a silent
/// `http://localhost:3000` that would make every technician's browser try to
/// reach its own machine.
BuildConfiguration resolveBuildConfiguration(BuildDefines defines) {
  final environmentName = defines.appEnvironment.trim();
  final AppEnvironment environment;
  switch (environmentName) {
    case '' || 'development':
      environment = AppEnvironment.development;
    case 'production':
      environment = AppEnvironment.production;
    default:
      // A typo must not quietly produce a development build.
      return InvalidBuildConfiguration([
        '${BuildDefines.appEnvironmentName}="$environmentName" no es un '
            'entorno conocido: tiene que ser development o production.',
      ]);
  }

  if (environment == AppEnvironment.development) {
    return ValidBuildConfiguration(
      environment: environment,
      config: AppConfig(
        backendBaseUrl:
            defines.backendBaseUrl ?? AppConfig.defaultBackendBaseUrl,
        webRtcStunUrl: defines.webRtcStunUrl,
      ),
    );
  }

  final problems = <String>[
    ..._productionBackendProblems(defines.backendBaseUrl),
    if (defines.webRtcStunUrl.trim().isNotEmpty)
      '${BuildDefines.webRtcStunUrlName} es una ayuda de desarrollo: en '
          'producción los servidores ICE los da el backend en cada '
          'negociación.',
  ];
  if (problems.isNotEmpty) {
    return InvalidBuildConfiguration(problems);
  }
  return ValidBuildConfiguration(
    environment: environment,
    config: AppConfig(backendBaseUrl: defines.backendBaseUrl!.trim()),
  );
}

List<String> _productionBackendProblems(String? raw) {
  const name = BuildDefines.backendBaseUrlName;
  final value = raw?.trim() ?? '';
  if (value.isEmpty) {
    return [
      'Falta $name: una compilación de producción no tiene ninguna URL por '
          'defecto.',
    ];
  }

  final uri = Uri.tryParse(value);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    return ['$name="$value" no es una URL absoluta.'];
  }

  return [
    if (uri.scheme != 'https')
      '$name tiene que usar https:// (Socket.IO irá entonces por wss://).',
    if (uri.userInfo.isNotEmpty) '$name no puede llevar usuario ni contraseña.',
    if (uri.hasQuery || uri.hasFragment)
      '$name no puede llevar parámetros ni fragmento.',
    // The backend mounts its routes and its Socket.IO namespaces at the root.
    if (uri.path.isNotEmpty && uri.path != '/')
      '$name tiene que ser solo el origen, sin ruta: el backend no usa '
          'prefijo.',
    if (_isLocalHost(uri.host))
      '$name apunta a la propia máquina de cada técnico (${uri.host}).',
  ];
}

bool _isLocalHost(String host) {
  final h = host.toLowerCase();
  return h == 'localhost' ||
      h.endsWith('.localhost') ||
      h == '0.0.0.0' ||
      h.startsWith('127.') ||
      h == '::1' ||
      h == '[::1]';
}
