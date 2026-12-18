import 'package:flutter/material.dart';

import '../../../devices/domain/entities/device.dart';

/// Frame of the administrative dialogs.
///
/// The content scrolls when the window is short, the buttons stack when it is
/// narrow, and nothing overflows down to 320 px.
class AdministrationDialogFrame extends StatelessWidget {
  const AdministrationDialogFrame({
    required this.title,
    required this.children,
    required this.actions,
    this.icon,
    super.key,
  });

  static const double contentWidth = 520;

  final String title;
  final Widget? icon;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final isNarrow = MediaQuery.sizeOf(context).width < 600;
    return AlertDialog(
      scrollable: true,
      insetPadding: EdgeInsets.symmetric(
        horizontal: isNarrow ? 12 : 40,
        vertical: 24,
      ),
      icon: icon,
      title: Text(title),
      content: SizedBox(
        width: contentWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
      actionsOverflowButtonSpacing: 8,
      actions: actions,
    );
  }
}

/// Which device the dialog is about: name and public id, never editable.
class DialogDeviceIdentity extends StatelessWidget {
  const DialogDeviceIdentity({required this.device, super.key});

  final Device device;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasName = device.name?.trim().isNotEmpty == true;
    return Text.rich(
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
  }
}

/// A value the user reads out or copies, big and selectable.
class DialogValueBox extends StatelessWidget {
  const DialogValueBox({
    required this.label,
    required this.value,
    required this.copy,
    this.valueKey,
    this.isProminent = false,
    super.key,
  });

  final String label;
  final String value;
  final Widget copy;
  final Key? valueKey;
  final bool isProminent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: isProminent ? scheme.primaryContainer : null,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            // On the web a selectable text reaches assistive technology as a
            // disabled field with no name nor value: it is said here instead.
            child: Semantics(
              container: true,
              excludeSemantics: true,
              label: '$label: $value',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isProminent
                          ? scheme.onPrimaryContainer
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                  SelectableText(
                    value,
                    key: valueKey,
                    maxLines: 1,
                    style:
                        (isProminent
                                ? theme.textTheme.headlineMedium
                                : theme.textTheme.titleLarge)
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                              color: isProminent
                                  ? scheme.onPrimaryContainer
                                  : null,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                  ),
                ],
              ),
            ),
          ),
          copy,
        ],
      ),
    );
  }
}

/// What an operation will really do, one fact per line.
class ConsequenceList extends StatelessWidget {
  const ConsequenceList({required this.items, super.key});

  final List<String> items;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final item in items)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 7, right: 10),
                child: Icon(Icons.circle, size: 6),
              ),
              Expanded(child: Text(item)),
            ],
          ),
        ),
    ],
  );
}

/// The technician's own live assistance is about to be affected.
class OwnAssistanceWarning extends StatelessWidget {
  const OwnAssistanceWarning({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 20,
            color: scheme.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// The label of a button, or that its operation is on its way.
class BusyLabel extends StatelessWidget {
  const BusyLabel({required this.label, required this.isBusy, super.key});

  final String label;
  final bool isBusy;

  @override
  Widget build(BuildContext context) => isBusy
      ? Semantics(
          label: 'En curso',
          child: const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        )
      : Text(label);
}
