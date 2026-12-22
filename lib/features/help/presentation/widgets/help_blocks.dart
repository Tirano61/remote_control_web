import 'package:flutter/material.dart';

import '../../domain/entities/help_guide.dart';
import 'help_screenshot.dart';

/// Text of the manual. `**bold**` marks the name of a button, a screen or a
/// field, as in Markdown; nothing else is interpreted.
class HelpRichText extends StatelessWidget {
  const HelpRichText(this.text, {this.style, super.key});

  final String text;
  final TextStyle? style;

  /// [text] split at its `**` marks: every other piece is bold. The catalog's
  /// tests keep the marks paired.
  static List<TextSpan> spansOf(String text, {TextStyle? bold}) {
    final pieces = text.split('**');
    return [
      for (var index = 0; index < pieces.length; index++)
        if (pieces[index].isNotEmpty)
          TextSpan(
            text: pieces[index],
            style: index.isOdd
                ? (bold ?? const TextStyle(fontWeight: FontWeight.w700))
                : null,
          ),
    ];
  }

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(children: spansOf(text)),
    style: style ?? Theme.of(context).textTheme.bodyMedium,
  );
}

/// One block of a guide, for a reader whose account is or is not an
/// administrator.
class HelpBlockView extends StatelessWidget {
  const HelpBlockView({
    required this.block,
    required this.isAdministrator,
    super.key,
  });

  final HelpBlock block;
  final bool isAdministrator;

  @override
  Widget build(BuildContext context) => switch (block) {
    HelpParagraph(:final text) => HelpRichText(text),
    HelpSteps(:final items, :final start) => _NumberedList(
      items: items,
      start: start,
    ),
    HelpBullets(:final items) => _BulletList(items: items),
    HelpDefinitions(:final items) => _DefinitionList(items: items),
    HelpCallout(:final kind, :final text) => HelpCalloutBox(
      kind: kind,
      text: text,
    ),
    HelpRoleNote(:final administrator, :final technician) => HelpRoleBox(
      text: isAdministrator ? administrator : technician,
      isAdministrator: isAdministrator,
    ),
    final HelpImage image => HelpScreenshot(image: image),
  };
}

/// The blocks of a section, one under the other.
class HelpBlockColumn extends StatelessWidget {
  const HelpBlockColumn({
    required this.blocks,
    required this.isAdministrator,
    super.key,
  });

  final List<HelpBlock> blocks;
  final bool isAdministrator;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var index = 0; index < blocks.length; index++) ...[
        if (index > 0) const SizedBox(height: 12),
        HelpBlockView(block: blocks[index], isAdministrator: isAdministrator),
      ],
    ],
  );
}

class _NumberedList extends StatelessWidget {
  const _NumberedList({required this.items, required this.start});

  final List<String> items;

  /// The number of the first item.
  final int start;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < items.length; index++)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    '${start + index}.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                Expanded(child: HelpRichText(items[index])),
              ],
            ),
          ),
      ],
    );
  }
}

/// The bullets of `ConsequenceList`, with the bold of the manual.
class _BulletList extends StatelessWidget {
  const _BulletList({required this.items});

  final List<String> items;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var index = 0; index < items.length; index++)
        Padding(
          padding: EdgeInsets.only(top: index == 0 ? 0 : 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 7, left: 4, right: 12),
                child: Icon(Icons.circle, size: 6),
              ),
              Expanded(child: HelpRichText(items[index])),
            ],
          ),
        ),
    ],
  );
}

class _DefinitionList extends StatelessWidget {
  const _DefinitionList({required this.items});

  final List<HelpDefinition> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < items.length; index++)
          Container(
            margin: EdgeInsets.only(top: index == 0 ? 0 : 8),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: theme.colorScheme.outlineVariant,
                  width: 3,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HelpRichText(
                  items[index].term,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                HelpRichText(items[index].description),
              ],
            ),
          ),
      ],
    );
  }
}

/// A note or a warning, in the colours of the console's banners: the warning
/// is `DialogWarning`'s, the note `ConsoleBanner`'s.
class HelpCalloutBox extends StatelessWidget {
  const HelpCalloutBox({required this.kind, required this.text, super.key});

  final HelpCalloutKind kind;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isWarning = kind == HelpCalloutKind.warning;
    final background = isWarning
        ? scheme.errorContainer
        : scheme.secondaryContainer;
    final foreground = isWarning
        ? scheme.onErrorContainer
        : scheme.onSecondaryContainer;
    return _Box(
      background: background,
      foreground: foreground,
      icon: isWarning ? Icons.warning_amber_rounded : Icons.info_outline,
      // Read out first, as a sighted reader sees the colour first.
      semanticsPrefix: kind.label,
      text: text,
    );
  }
}

/// What the reader's own account can do.
class HelpRoleBox extends StatelessWidget {
  const HelpRoleBox({
    required this.text,
    required this.isAdministrator,
    super.key,
  });

  final String text;
  final bool isAdministrator;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _Box(
      background: scheme.primaryContainer,
      foreground: scheme.onPrimaryContainer,
      icon: isAdministrator
          ? Icons.admin_panel_settings_outlined
          : Icons.badge_outlined,
      text: text,
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({
    required this.background,
    required this.foreground,
    required this.icon,
    required this.text,
    this.semanticsPrefix,
  });

  final Color background;
  final Color foreground;
  final IconData icon;
  final String text;
  final String? semanticsPrefix;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: foreground);
    final prefix = semanticsPrefix;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: foreground),
          const SizedBox(width: 10),
          Expanded(
            child: prefix == null
                ? HelpRichText(text, style: style)
                : Semantics(
                    label: '$prefix: ${text.replaceAll('**', '')}',
                    excludeSemantics: true,
                    child: HelpRichText(text, style: style),
                  ),
          ),
        ],
      ),
    );
  }
}
