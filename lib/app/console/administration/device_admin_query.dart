import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../features/devices/domain/entities/device.dart';
import '../../../features/devices/domain/search/device_text_match.dart';

/// Filter by administrative state: `Device.isActive`, persisted and changed only
/// by an administrator.
enum DeviceAdminStatusFilter {
  all('Todos'),
  enabled('Habilitados'),
  disabled('Deshabilitados');

  const DeviceAdminStatusFilter(this.label);

  final String label;

  bool matches(Device device) => switch (this) {
    all => true,
    enabled => device.isActive,
    disabled => !device.isActive,
  };
}

/// Filter by presence: `Device.isOnline`, the connection the backend sees now.
///
/// A separate filter on purpose: an offline device is not a disabled one.
enum DeviceAdminPresenceFilter {
  all('Todas'),
  online('Online'),
  offline('Offline');

  const DeviceAdminPresenceFilter(this.label);

  final String label;

  bool matches(Device device) => switch (this) {
    all => true,
    online => device.isOnline,
    offline => !device.isOnline,
  };
}

/// Search and filters of the administrative list. Pure UI state, applied in
/// memory: `GET /devices` takes no parameters.
class DeviceAdminQuery extends Equatable {
  const DeviceAdminQuery({
    this.text = '',
    this.status = DeviceAdminStatusFilter.all,
    this.presence = DeviceAdminPresenceFilter.all,
  });

  final String text;
  final DeviceAdminStatusFilter status;
  final DeviceAdminPresenceFilter presence;

  bool get isNarrowed =>
      normalizeDeviceSearchText(text).isNotEmpty ||
      status != DeviceAdminStatusFilter.all ||
      presence != DeviceAdminPresenceFilter.all;

  bool matches(Device device) =>
      status.matches(device) &&
      presence.matches(device) &&
      deviceMatchesText(device, text);

  DeviceAdminQuery copyWith({
    String? text,
    DeviceAdminStatusFilter? status,
    DeviceAdminPresenceFilter? presence,
  }) => DeviceAdminQuery(
    text: text ?? this.text,
    status: status ?? this.status,
    presence: presence ?? this.presence,
  );

  @override
  List<Object?> get props => [text, status, presence];
}

/// Keeps what the administrator typed and picked while the console is open. The
/// devices themselves stay in the BLoC that reads them.
class DeviceAdminQueryCubit extends Cubit<DeviceAdminQuery> {
  DeviceAdminQueryCubit() : super(const DeviceAdminQuery());

  void searchChanged(String text) => emit(state.copyWith(text: text));

  void statusSelected(DeviceAdminStatusFilter status) =>
      emit(state.copyWith(status: status));

  void presenceSelected(DeviceAdminPresenceFilter presence) =>
      emit(state.copyWith(presence: presence));

  void cleared() => emit(const DeviceAdminQuery());
}
