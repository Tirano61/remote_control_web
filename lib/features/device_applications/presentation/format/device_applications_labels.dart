import '../../../remote_session_history/domain/time/local_calendar.dart';
import '../../../remote_session_history/presentation/format/history_labels.dart';
import '../../domain/entities/device_application_inventory.dart';

/// How the application inventory is put into words, wherever it is shown.
///
/// Two things must never be confused: an application the tablet looked for and
/// did not find, and one it did not look for. The first is only what was seen at
/// that moment; about the second nothing is known.

const String kDeviceApplicationsTitle = 'Aplicaciones de Balanzas Hook';

const String kNeverReportedMessage =
    'La tablet todavía no informó sus aplicaciones.';

const String kNeverReportedNote =
    'No se sabe cuáles tiene instaladas. Puede ser una versión de Asistencia '
    'remota que todavía no las informa.';

const String kSnapshotNote =
    'Es el último informe que envió la tablet, no información en tiempo real.';

const String kOfflineSnapshotNote =
    'La tablet está Offline: estos datos son de la última comprobación recibida '
    'y pueden haber cambiado.';

const String kOfflineNeverReportedNote =
    'La tablet está Offline: no puede informarlas hasta que vuelva a '
    'conectarse.';

const String kInstalledTitle = 'Instaladas';

const String kNotDetectedTitle = 'No detectadas';

const String kNotDetectedNote =
    'La tablet las buscó en esa comprobación y no las encontró.';

const String kUnknownTitle = 'Sin información';

const String kUnknownNote =
    'La versión de Asistencia remota de esta tablet no las comprueba. No se '
    'sabe si están instaladas.';

const String kNothingCheckedMessage =
    'El último informe no dice nada de las aplicaciones actuales.';

/// What the *Instaladas* group says when it is empty.
///
/// With applications nobody checked, "none" is only about the checked ones.
String noneInstalledMessage(DeviceApplicationInventory inventory) {
  if (inventory.notDetected.isEmpty) return kNothingCheckedMessage;
  return inventory.unknown.isEmpty
      ? 'No se detectaron aplicaciones instaladas en la última comprobación.'
      : 'No se detectó instalada ninguna de las aplicaciones que esta tablet '
            'comprueba.';
}

String applicationVersionLabel(DeviceApplication application) {
  final version = application.versionName;
  if (version != null) return 'Versión $version';
  final build = application.versionCode;
  if (build != null) return 'Versión desconocida (compilación $build)';
  return 'Versión desconocida';
}

/// `Última comprobación recibida: 28/12/2026 09:35`, on the technician's clock.
String lastCheckLabel(LocalCalendar calendar, DateTime reportedAt) =>
    'Última comprobación recibida: '
    '${historyDateTimeLabel(calendar, reportedAt)}';

/// Over data that a failed refresh left as it was.
String refreshFailedMessage(
  LocalCalendar calendar,
  DeviceApplicationInventory inventory,
  String failureMessage,
) {
  final reportedAt = inventory.reportedAt;
  return 'No se pudo actualizar. $failureMessage '
      '${reportedAt == null ? 'Se muestra la respuesta anterior.' : 'Se '
                'muestran los datos anteriores, de la comprobación del '
                '${historyDateTimeLabel(calendar, reportedAt)}.'}';
}
