import 'package:flutter/material.dart';

/// Centred, width constrained shell shared by the startup, login and error
/// screens.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Product wordmark used on every unauthenticated screen: the Balanzas Hook
/// logo above the name of the console.
class AppWordmark extends StatelessWidget {
  const AppWordmark({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        const CorporateLogo(),
        const SizedBox(height: 16),
        Text(
          'REMOTE CONTROL',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Panel técnico',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// The Balanzas Hook logo, `assets/logo.png`, at its own proportions.
///
/// The file is a square with transparent bands above and below the oval. Only
/// the oval's height is laid out: those bands are left out of the picture, not
/// squeezed, so the logo does not push the form down with empty space. It
/// narrows with the screen, never past [maxWidth].
class CorporateLogo extends StatelessWidget {
  const CorporateLogo({this.maxWidth = 180, super.key});

  static const asset = 'assets/logo.png';
  static const semanticLabel = 'Balanzas Hook';

  /// Width over height of what is drawn: the whole width of the 1182 × 1182
  /// file over 806 of its rows. [BoxFit.cover] fills that box by cropping 188
  /// rows above and 188 below, all of them transparent: the oval spans rows
  /// 189 to 993.
  static const aspectRatio = 1182 / 806;

  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: Image.asset(
          asset,
          fit: BoxFit.cover,
          semanticLabel: semanticLabel,
        ),
      ),
    );
  }
}

/// Inline, user safe message box.
class AuthMessage extends StatelessWidget {
  const AuthMessage({required this.message, this.isError = true, super.key});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = isError
        ? scheme.errorContainer
        : scheme.secondaryContainer;
    final foreground = isError
        ? scheme.onErrorContainer
        : scheme.onSecondaryContainer;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.info_outline,
            size: 20,
            color: foreground,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}
