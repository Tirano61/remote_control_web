import '../../../../core/error/failure.dart';

/// What `404 DEVICE_NOT_FOUND` says to a deletion: no device has that id any
/// more — another administrator deleted it. Nothing was applied by this request.
const NotFoundFailure kDeviceAlreadyDeleted = NotFoundFailure(
  'El dispositivo ya no existe en el servidor: otro administrador pudo '
  'haberlo eliminado.',
);

/// `409` with `DEVICE_ACTIVE_ASSISTANCE`: the device has a remote assistance in
/// progress, of any technician, or one of its support requests was being changed
/// at that very moment. Nothing was applied: repeating once it ends is safe.
final class DeviceActiveAssistanceFailure extends ConflictFailure {
  const DeviceActiveAssistanceFailure([
    super.message =
        'No se eliminó: el dispositivo tiene una asistencia remota en curso, '
        'tuya o de otro técnico, y el servidor no elimina un dispositivo '
        'mientras dura. Cuando termine, vuelve a intentarlo. Si no hay '
        'ninguna, espera un momento y repite: el servidor responde lo mismo si '
        'una de sus solicitudes está cambiando en ese instante.',
  ]);
}

/// `500` with `DEVICE_REVOCATION_INCOMPLETE`: the device **was** deleted, and
/// disconnecting it in realtime did not finish. Repeating the deletion deletes
/// nothing again: it completes the disconnection, and then answers `404`.
final class DeviceRevocationIncompleteFailure
    extends RevocationIncompleteFailure {
  const DeviceRevocationIncompleteFailure([
    super.message =
        'El dispositivo quedó eliminado, pero el servidor no terminó de '
        'desconectar la tablet. Repite la eliminación para completarla.',
  ]);
}
