import 'package:flutter/material.dart';

import '../../domain/entities/help_guide.dart';
import 'help_blocks.dart';

/// One guide: its title, what it is for, and its sections as cards.
///
/// Whoever reads it sees every section. The ones only an administrator can
/// carry out say so, and a `tecnico` also reads who has to do them: the guide
/// explains, it never offers to do anything.
class HelpGuideView extends StatelessWidget {
  const HelpGuideView({
    required this.guide,
    required this.isAdministrator,
    super.key,
  });

  final HelpGuide guide;
  final bool isAdministrator;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            guide.title,
            key: const Key('help_guide_title'),
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 6),
        HelpRichText(
          guide.summary,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (guide.intro.isNotEmpty) ...[
          const SizedBox(height: 16),
          HelpBlockColumn(
            blocks: guide.intro,
            isAdministrator: isAdministrator,
          ),
        ],
        for (var index = 0; index < guide.sections.length; index++) ...[
          const SizedBox(height: 16),
          HelpSectionCard(
            key: Key('help_section_${guide.id.name}_$index'),
            section: guide.sections[index],
            number: guide.numbered ? index + 1 : null,
            isAdministrator: isAdministrator,
          ),
        ],
      ],
    );
  }
}

/// A step, or an answer of the troubleshooting guide.
class HelpSectionCard extends StatelessWidget {
  const HelpSectionCard({
    required this.section,
    required this.number,
    required this.isAdministrator,
    super.key,
  });

  final HelpSection section;

  /// `Paso` [number], or `null` when the sections are not steps.
  final int? number;
  final bool isAdministrator;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final number = this.number;
    final category = section.category;
    final heading = number == null
        ? section.title
        : 'Paso $number. ${section.title}';

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      // Not one node for the whole step: a screen reader reaches its heading,
      // then each instruction on its own.
      semanticContainer: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              label: heading,
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (number != null) ...[
                    CircleAvatar(
                      radius: 15,
                      backgroundColor: scheme.primary,
                      foregroundColor: scheme.onPrimary,
                      child: Text(
                        '$number',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(top: number == null ? 0 : 4),
                      child: Text(
                        number == null
                            ? section.title
                            : 'PASO $number. ${section.title.toUpperCase()}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: number == null ? null : 0.6,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (section.requiresAdministrator || category != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (section.requiresAdministrator)
                    _Tag(
                      key: const Key('help_admin_required'),
                      icon: Icons.admin_panel_settings_outlined,
                      label: AdministratorOnlySection.label,
                      background: scheme.tertiaryContainer,
                      foreground: scheme.onTertiaryContainer,
                    ),
                  if (category != null)
                    _Tag(
                      key: Key('help_category_${category.name}'),
                      icon: _categoryIcon(category),
                      label: category.label,
                      background: scheme.surfaceContainerHighest,
                      foreground: scheme.onSurfaceVariant,
                    ),
                ],
              ),
            ],
            if (section.requiresAdministrator && !isAdministrator) ...[
              const SizedBox(height: 12),
              const HelpCalloutBox(
                key: Key('help_admin_required_note'),
                kind: HelpCalloutKind.note,
                text: AdministratorOnlySection.technicianNote,
              ),
            ],
            const SizedBox(height: 14),
            HelpBlockColumn(
              blocks: section.blocks,
              isAdministrator: isAdministrator,
            ),
          ],
        ),
      ),
    );
  }

  static IconData _categoryIcon(HelpCategory category) => switch (category) {
    HelpCategory.connection => Icons.wifi_off_outlined,
    HelpCategory.enrollment => Icons.vpn_key_outlined,
    HelpCategory.accessibility => Icons.accessibility_new_outlined,
    HelpCategory.captureConsent => Icons.screen_share_outlined,
    HelpCategory.permissions => Icons.lock_outline,
  };
}

/// A label that is not a button: what a section is about, or who can do it.
class _Tag extends StatelessWidget {
  const _Tag({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    super.key,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: foreground),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}
