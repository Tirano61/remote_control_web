import 'package:flutter/material.dart';

/// Says that an administrative operation is done, once its dialog closed.
///
/// [messenger] is captured when the dialog opens, because what opened it may be
/// gone by then.
void announceAdministration(
  ScaffoldMessengerState? messenger,
  String message,
) => messenger
  ?..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
  );
