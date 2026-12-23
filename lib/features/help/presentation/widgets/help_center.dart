import 'package:flutter/material.dart';

import '../../domain/entities/help_guide.dart';
import 'help_guide_view.dart';

/// The guides and the one being read.
///
/// Wide: the list of guides on the left and the guide beside it, kept to a
/// width that reads well. Narrow: the guides as chips above the guide. Both
/// lists are made of controls that take the focus and are activated with Enter
/// or Space, so the help is used with the keyboard as with the pointer.
///
/// It holds no state: which guide is open belongs to whoever shows it, so that
/// the console can open one guide from elsewhere and find it again later.
class HelpCenter extends StatelessWidget {
  const HelpCenter({
    required this.guides,
    required this.selected,
    required this.isAdministrator,
    required this.onGuideSelected,
    super.key,
  });

  /// Width from which the guides go beside the guide.
  static const double sideMenuBreakpoint = 900;

  static const double menuWidth = 280;

  /// The guide is not wider than this, however wide the window: long lines
  /// are hard to follow.
  static const double readableWidth = 860;

  /// In the order of the menu.
  final List<HelpGuide> guides;
  final HelpGuideId selected;
  final bool isAdministrator;
  final ValueChanged<HelpGuideId> onGuideSelected;

  @override
  Widget build(BuildContext context) {
    final guide = guides.firstWhere(
      (guide) => guide.id == selected,
      orElse: () => guides.first,
    );
    final view = HelpGuideView(
      key: Key('help_guide_${guide.id.name}'),
      guide: guide,
      isAdministrator: isAdministrator,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < sideMenuBreakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _GuideChips(
                guides: guides,
                selected: guide.id,
                onSelected: onGuideSelected,
              ),
              const SizedBox(height: 20),
              view,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: menuWidth,
              child: _GuideMenu(
                guides: guides,
                selected: guide.id,
                onSelected: onGuideSelected,
              ),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: readableWidth),
                  child: view,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The icon of each guide, in the menu.
IconData helpGuideIcon(HelpGuideId id) => switch (id) {
  HelpGuideId.addScale => Icons.add_circle_outline,
  HelpGuideId.reEnrollTablet => Icons.vpn_key_outlined,
  HelpGuideId.removeScale => Icons.delete_outline,
  HelpGuideId.troubleshooting => Icons.build_outlined,
};

Key helpGuideMenuKey(HelpGuideId id) => Key('help_guide_menu_${id.name}');

class _GuideMenu extends StatelessWidget {
  const _GuideMenu({
    required this.guides,
    required this.selected,
    required this.onSelected,
  });

  final List<HelpGuide> guides;
  final HelpGuideId selected;
  final ValueChanged<HelpGuideId> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: const Key('help_guide_menu'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      // Each guide is its own control for a screen reader.
      semanticContainer: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Semantics(
                header: true,
                child: Text(
                  'GUÍAS',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            for (final guide in guides)
              ListTile(
                key: helpGuideMenuKey(guide.id),
                selected: guide.id == selected,
                selectedTileColor: theme.colorScheme.secondaryContainer,
                leading: Icon(helpGuideIcon(guide.id)),
                title: Text(guide.title),
                onTap: () => onSelected(guide.id),
              ),
          ],
        ),
      ),
    );
  }
}

class _GuideChips extends StatelessWidget {
  const _GuideChips({
    required this.guides,
    required this.selected,
    required this.onSelected,
  });

  final List<HelpGuide> guides;
  final HelpGuideId selected;
  final ValueChanged<HelpGuideId> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    key: const Key('help_guide_menu'),
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final guide in guides)
        ChoiceChip(
          key: helpGuideMenuKey(guide.id),
          avatar: Icon(helpGuideIcon(guide.id), size: 18),
          showCheckmark: false,
          label: Text(guide.title),
          selected: guide.id == selected,
          onSelected: (_) => onSelected(guide.id),
        ),
    ],
  );
}
