import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/console/administration/device_admin_query.dart';

import '../../../support/console_test_doubles.dart';

void main() {
  final devices = [
    buildDevice(id: 'a', publicId: '111-111-111', name: 'Tolva Ñandú'),
    buildDevice(
      id: 'b',
      publicId: '222-222-222',
      name: 'Bodega',
      model: 'SM-X210',
      isOnline: false,
    ),
    buildDevice(
      id: 'c',
      publicId: '333-333-333',
      name: 'Depósito',
      isActive: false,
      isOnline: false,
    ),
  ];

  List<String> matching(DeviceAdminQuery query) => [
    for (final device in devices)
      if (query.matches(device)) device.id,
  ];

  test('offline and disabled are two different questions', () {
    expect(
      matching(
        const DeviceAdminQuery(presence: DeviceAdminPresenceFilter.offline),
      ),
      ['b', 'c'],
    );
    expect(
      matching(
        const DeviceAdminQuery(status: DeviceAdminStatusFilter.disabled),
      ),
      ['c'],
    );
    expect(
      matching(
        const DeviceAdminQuery(
          status: DeviceAdminStatusFilter.enabled,
          presence: DeviceAdminPresenceFilter.offline,
        ),
      ),
      ['b'],
    );
    expect(
      matching(
        const DeviceAdminQuery(presence: DeviceAdminPresenceFilter.online),
      ),
      ['a'],
    );
  });

  test('searches by name, public id and model, on top of the filters', () {
    expect(matching(const DeviceAdminQuery(text: 'nandu')), ['a']);
    expect(matching(const DeviceAdminQuery(text: '222222')), ['b']);
    expect(matching(const DeviceAdminQuery(text: 'sm-x210')), ['b']);
    expect(
      matching(
        const DeviceAdminQuery(
          text: 'bodega',
          status: DeviceAdminStatusFilter.disabled,
        ),
      ),
      isEmpty,
    );
  });

  test('clearing goes back to everything', () {
    final cubit = DeviceAdminQueryCubit()
      ..searchChanged('x')
      ..statusSelected(DeviceAdminStatusFilter.disabled)
      ..presenceSelected(DeviceAdminPresenceFilter.online);
    addTearDown(cubit.close);
    expect(cubit.state.isNarrowed, isTrue);

    cubit.cleared();

    expect(cubit.state, const DeviceAdminQuery());
    expect(cubit.state.isNarrowed, isFalse);
  });
}
