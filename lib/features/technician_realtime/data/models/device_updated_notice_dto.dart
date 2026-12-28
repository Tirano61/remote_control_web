import '../../domain/entities/device_updated_notice.dart';
import '../realtime_contract.dart';

/// Parses the `device:updated` payload: `{ "deviceId": "..." }`.
///
/// A payload without a usable `deviceId` is dropped, never thrown on. Any other
/// field, an `alias` included, is ignored: nothing the event carries can
/// become state.
class DeviceUpdatedNoticeDto {
  const DeviceUpdatedNoticeDto._();

  static DeviceUpdatedNotice? fromEvent(Object? data) {
    if (data is! Map<Object?, Object?>) return null;
    final id = data[TechnicianRealtimeContract.deviceIdField];
    if (id is! String || id.trim().isEmpty) return null;
    return DeviceUpdatedNotice(deviceId: id);
  }
}
