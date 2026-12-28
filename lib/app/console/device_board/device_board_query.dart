import 'package:equatable/equatable.dart';

import '../../../features/devices/domain/search/device_text_match.dart';
import 'device_board_entry.dart';

/// Quick filters of the device board.
enum DeviceBoardFilter {
  all('Todos'),

  /// `isOnline: true` in the last `GET /devices`.
  online('Conectados'),

  /// `isOnline: false` in the last `GET /devices`.
  offline('Desconectados'),

  /// A live session of this technician is on the device. The backend exposes
  /// no one else's sessions, so this is "my assistance", never a global view.
  inAssistance('En asistencia');

  const DeviceBoardFilter(this.label);

  final String label;

  bool matches(DeviceBoardEntry entry) => switch (this) {
    DeviceBoardFilter.all => true,
    DeviceBoardFilter.online => entry.isOnline,
    DeviceBoardFilter.offline => !entry.isOnline,
    DeviceBoardFilter.inAssistance => entry.hasLiveSession,
  };
}

/// What the technician typed and picked. Pure UI state: it never triggers a
/// request — the whole list comes from the one `GET /devices` the console
/// already makes, and the backend offers no search or paging parameters.
class DeviceBoardQuery extends Equatable {
  const DeviceBoardQuery({this.text = '', this.filter = DeviceBoardFilter.all});

  final String text;
  final DeviceBoardFilter filter;

  bool get hasText => normalizeDeviceSearchText(text).isNotEmpty;

  bool get isNarrowed => hasText || filter != DeviceBoardFilter.all;

  /// Rows matching both the text and the filter, in the order given.
  List<DeviceBoardEntry> apply(List<DeviceBoardEntry> entries) => entries
      .where((entry) => filter.matches(entry) && matchesText(entry))
      .toList(growable: false);

  /// How many rows each filter would show with the current text.
  Map<DeviceBoardFilter, int> countsByFilter(List<DeviceBoardEntry> entries) {
    final matching = entries.where(matchesText).toList(growable: false);
    return {
      for (final filter in DeviceBoardFilter.values)
        filter: matching.where(filter.matches).length,
    };
  }

  /// Case and accent insensitive match on the fields `GET /devices` really
  /// returns: name, alias, `publicId`, model and manufacturer.
  ///
  /// The `publicId` also matches without its separators, so `132491` finds
  /// `132-491-092` — it is the number a user reads out over the phone.
  bool matchesText(DeviceBoardEntry entry) =>
      deviceMatchesText(entry.device, text);

  DeviceBoardQuery copyWith({String? text, DeviceBoardFilter? filter}) =>
      DeviceBoardQuery(text: text ?? this.text, filter: filter ?? this.filter);

  @override
  List<Object?> get props => [text, filter];
}
