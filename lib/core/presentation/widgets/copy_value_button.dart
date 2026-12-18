import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// COPIAR, and for a moment COPIADO.
///
/// It answers on the button itself, so it also works inside a dialog, where a
/// snack bar would come up behind the barrier. It never shows nor logs [value].
class CopyValueButton extends StatefulWidget {
  const CopyValueButton({required this.value, required this.what, super.key});

  final String value;

  /// What is copied, for the tooltip and screen readers: "el identificador".
  final String what;

  @override
  State<CopyValueButton> createState() => _CopyValueButtonState();
}

class _CopyValueButtonState extends State<CopyValueButton> {
  static const Duration _answerTime = Duration(seconds: 2);

  bool? _wasCopied;
  Timer? _timer;

  Future<void> _copy() async {
    bool wasCopied;
    try {
      await Clipboard.setData(ClipboardData(text: widget.value));
      wasCopied = true;
    } on PlatformException {
      // The browser refused: the value is selectable text next to this button.
      wasCopied = false;
    }
    if (!mounted) return;
    _timer?.cancel();
    setState(() => _wasCopied = wasCopied);
    _timer = Timer(_answerTime, () => setState(() => _wasCopied = null));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (_wasCopied) {
      null => (Icons.copy, 'COPIAR'),
      true => (Icons.check, 'COPIADO'),
      false => (Icons.error_outline, 'NO SE PUDO COPIAR'),
    };
    return Tooltip(
      message: 'Copiar ${widget.what}',
      child: TextButton.icon(
        onPressed: _copy,
        icon: Icon(icon, size: 18),
        label: Text(label),
      ),
    );
  }
}
