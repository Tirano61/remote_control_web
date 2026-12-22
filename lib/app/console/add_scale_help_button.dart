import 'package:flutter/material.dart';

/// AYUDA next to a list of devices: opens the help on "Agregar una balanza
/// nueva". Only the icon where the window is narrow; the tooltip says what it
/// opens either way.
class AddScaleHelpButton extends StatelessWidget {
  const AddScaleHelpButton({
    required this.onPressed,
    required this.buttonKey,
    super.key,
  });

  /// Window width below which only the icon is shown.
  static const double compactBelow = 480;

  static const String tooltip = 'Cómo agregar una balanza';

  final VoidCallback onPressed;
  final Key buttonKey;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < compactBelow) {
      return IconButton(
        key: buttonKey,
        onPressed: onPressed,
        icon: const Icon(Icons.help_outline, size: 20),
        tooltip: tooltip,
      );
    }
    return Tooltip(
      message: tooltip,
      child: TextButton.icon(
        key: buttonKey,
        onPressed: onPressed,
        icon: const Icon(Icons.help_outline, size: 18),
        label: const Text('AYUDA'),
      ),
    );
  }
}
