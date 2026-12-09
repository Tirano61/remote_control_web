import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/console/device_board/device_board_entry.dart';
import 'package:remote_control_web/app/console/device_board/device_board_query.dart';

import '../../../support/console_test_doubles.dart';

void main() {
  final tolva = DeviceBoardEntry(
    device: buildDevice(
      id: 'tolva',
      publicId: '132-491-092',
      name: 'Tablet Tolva Ñandú',
      manufacturer: 'Samsung',
      model: 'SM-X210',
      isOnline: true,
    ),
  );
  final bodega = DeviceBoardEntry(
    device: buildDevice(
      id: 'bodega',
      publicId: '384-729-142',
      name: 'Bodega',
      manufacturer: 'SKY',
      model: 'SKY_PAD10MAX',
      isOnline: false,
    ),
  );
  final assisted = DeviceBoardEntry(
    device: buildDevice(
      id: 'assisted',
      publicId: '555-000-111',
      name: 'Recepción',
      manufacturer: 'Lenovo',
      model: 'TB-X606',
      isOnline: true,
    ),
    assistance: DeviceAssistance.inAssistance,
  );
  final connecting = DeviceBoardEntry(
    device: buildDevice(
      id: 'connecting',
      publicId: '777-000-111',
      name: null,
      manufacturer: null,
      model: null,
      isOnline: true,
    ),
    assistance: DeviceAssistance.connecting,
  );
  final all = [tolva, bodega, assisted, connecting];

  List<String> ids(DeviceBoardQuery query) =>
      query.apply(all).map((entry) => entry.id).toList();

  group('search', () {
    test('an empty or blank text matches everything', () {
      expect(ids(const DeviceBoardQuery()), [
        'tolva',
        'bodega',
        'assisted',
        'connecting',
      ]);
      expect(ids(const DeviceBoardQuery(text: '   ')), hasLength(4));
      expect(const DeviceBoardQuery(text: '  ').isNarrowed, isFalse);
    });

    test('by name, ignoring case and accents', () {
      expect(ids(const DeviceBoardQuery(text: 'TOLVA')), ['tolva']);
      expect(ids(const DeviceBoardQuery(text: 'nandu')), ['tolva']);
      expect(ids(const DeviceBoardQuery(text: 'recepcion')), ['assisted']);
    });

    test('by publicId, with or without separators', () {
      expect(ids(const DeviceBoardQuery(text: '384-729')), ['bodega']);
      expect(ids(const DeviceBoardQuery(text: '384729142')), ['bodega']);
      expect(ids(const DeviceBoardQuery(text: '384 729')), ['bodega']);
      expect(ids(const DeviceBoardQuery(text: '777')), ['connecting']);
    });

    test('by model and manufacturer', () {
      expect(ids(const DeviceBoardQuery(text: 'sm-x210')), ['tolva']);
      expect(ids(const DeviceBoardQuery(text: 'lenovo')), ['assisted']);
    });

    test('letters mixed with digits are not reduced to the digits', () {
      // "pad10" must not match every publicId containing "10".
      expect(ids(const DeviceBoardQuery(text: 'pad10')), ['bodega']);
    });

    test('no match gives no rows', () {
      expect(ids(const DeviceBoardQuery(text: 'inexistente')), isEmpty);
    });
  });

  group('filters', () {
    test('each filter selects its rows', () {
      expect(ids(const DeviceBoardQuery(filter: DeviceBoardFilter.online)), [
        'tolva',
        'assisted',
        'connecting',
      ]);
      expect(ids(const DeviceBoardQuery(filter: DeviceBoardFilter.offline)), [
        'bodega',
      ]);
      expect(
        ids(const DeviceBoardQuery(filter: DeviceBoardFilter.inAssistance)),
        ['assisted', 'connecting'],
      );
    });

    test('combined with the search, both must match', () {
      expect(
        ids(
          const DeviceBoardQuery(
            text: 'sky',
            filter: DeviceBoardFilter.online,
          ),
        ),
        isEmpty,
      );
      expect(
        ids(
          const DeviceBoardQuery(
            text: 'sky',
            filter: DeviceBoardFilter.offline,
          ),
        ),
        ['bodega'],
      );
      expect(
        ids(
          const DeviceBoardQuery(
            text: 'tb-x606',
            filter: DeviceBoardFilter.inAssistance,
          ),
        ),
        ['assisted'],
      );
    });

    test('counts follow the search', () {
      expect(const DeviceBoardQuery().countsByFilter(all), {
        DeviceBoardFilter.all: 4,
        DeviceBoardFilter.online: 3,
        DeviceBoardFilter.offline: 1,
        DeviceBoardFilter.inAssistance: 2,
      });
      expect(const DeviceBoardQuery(text: 'tolva').countsByFilter(all), {
        DeviceBoardFilter.all: 1,
        DeviceBoardFilter.online: 1,
        DeviceBoardFilter.offline: 0,
        DeviceBoardFilter.inAssistance: 0,
      });
    });
  });
}
