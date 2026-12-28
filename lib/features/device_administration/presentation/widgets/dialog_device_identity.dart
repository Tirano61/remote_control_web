import 'package:flutter/material.dart';

import '../../../devices/domain/entities/device.dart';
import '../../../devices/presentation/widgets/device_alias_label.dart';

/// Which device the dialog is about: name, public id and alias, as they are now.
class DialogDeviceIdentity extends StatelessWidget {
  const DialogDeviceIdentity({required this.device, super.key});

  final Device device;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasName = device.name?.trim().isNotEmpty == true;
    final identity = Text.rich(
      TextSpan(
        children: [
          if (hasName)
            TextSpan(
              text: '${device.name!.trim()} · ',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          TextSpan(
            text: device.publicId,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
      style: theme.textTheme.titleMedium,
    );
    final alias = device.alias;
    if (alias == null) return identity;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [identity, DeviceAliasLabel(alias)],
    );
  }
}
