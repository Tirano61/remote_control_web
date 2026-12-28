import 'package:flutter/material.dart';

/// The alias of a device, always named as such so that it is never taken for its
/// administrative name nor its identifier.
///
/// A device without one shows nothing: whoever builds this has an [alias].
class DeviceAliasLabel extends StatelessWidget {
  const DeviceAliasLabel(
    this.alias, {
    this.style,
    this.maxLines = 2,
    super.key,
  });

  final String alias;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: alias,
    excludeFromSemantics: true,
    child: Text(
      'Alias: $alias',
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: style,
    ),
  );
}
