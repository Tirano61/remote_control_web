import 'package:flutter/material.dart';

import '../../domain/entities/help_guide.dart';
import 'help_blocks.dart';

/// A screenshot of a guide, with its caption.
///
/// It is drawn with the proportions of the file from the start, so the guide
/// does not move when it arrives. Pressing it — with the pointer, Enter or
/// Space — shows it as large as the window allows, with zoom.
class HelpScreenshot extends StatelessWidget {
  const HelpScreenshot({required this.image, super.key});

  final HelpImage image;

  /// How wide each kind is drawn, at most: a tablet in portrait would otherwise
  /// take a whole screen.
  static double maxWidthOf(HelpImageKind kind) => switch (kind) {
    HelpImageKind.tablet => 300,
    HelpImageKind.webDialog => 460,
    HelpImageKind.webPage => 860,
  };

  /// `help_image_<file name without extension>`.
  static Key keyOf(HelpImage image) =>
      Key('help_image_${image.asset.split('/').last.split('.').first}');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isTablet = image.kind == HelpImageKind.tablet;
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidthOf(image.kind)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Not excludeSemantics: the label has to stay on the node of the
            // InkWell, which is the one that takes the focus in the browser.
            // The picture itself adds nothing (excludeFromSemantics).
            Semantics(
              button: true,
              label: 'Ampliar captura. ${image.description}',
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: keyOf(image),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _enlarge(context),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: scheme.outlineVariant),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: _Picture(image: image),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    isTablet
                        ? Icons.tablet_android_outlined
                        : Icons.desktop_windows_outlined,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: HelpRichText(
                    image.caption,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _enlarge(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => _EnlargedScreenshot(image: image),
  );
}

class _Picture extends StatelessWidget {
  const _Picture({required this.image});

  final HelpImage image;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: image.width / image.height,
    child: Image.asset(
      image.asset,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (context, _, _) => const _Missing(),
    ),
  );
}

/// The file did not arrive: the guide goes on without it.
class _Missing extends StatelessWidget {
  const _Missing();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            'No se pudo cargar la captura.',
            key: const Key('help_image_missing'),
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

class _EnlargedScreenshot extends StatelessWidget {
  const _EnlargedScreenshot({required this.image});

  final HelpImage image;

  @override
  Widget build(BuildContext context) => Dialog(
    key: const Key('help_image_dialog'),
    insetPadding: const EdgeInsets.all(16),
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: image.width.toDouble()),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: Semantics(
              image: true,
              label: image.description,
              child: InteractiveViewer(
                maxScale: 4,
                child: _Picture(image: image),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                Expanded(child: HelpRichText(image.caption)),
                const SizedBox(width: 8),
                TextButton(
                  key: const Key('help_image_close'),
                  autofocus: true,
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('CERRAR'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
