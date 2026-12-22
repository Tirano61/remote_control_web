import 'package:flutter/material.dart';

import '../../features/help/data/help_catalog.dart';
import '../../features/help/domain/entities/help_guide.dart';
import '../../features/help/presentation/widgets/help_blocks.dart';
import '../../features/help/presentation/widgets/help_center.dart';
import 'live_assistance_notice.dart';

/// The help destination of the console, for every role.
///
/// Static content compiled into the application (`HelpCatalog`): opening it, or
/// moving between its guides, reads nothing from the network. Like the history,
/// it sits next to the panel, so the assistance goes on behind it, and the
/// back button returns to the place it was opened from as it was left.
///
/// It grants nothing: [isAdministrator] only chooses which sentences the reader
/// gets about their own permissions. No button here opens an administrative
/// dialog.
class ConsoleHelpView extends StatefulWidget {
  const ConsoleHelpView({
    required this.isAdministrator,
    required this.guide,
    required this.onGuideSelected,
    required this.maxContentWidth,
    required this.backLabel,
    required this.onBack,
    required this.onBackToAssistance,
    super.key,
  });

  final bool isAdministrator;

  /// The guide on screen.
  final HelpGuideId guide;
  final ValueChanged<HelpGuideId> onGuideSelected;
  final double maxContentWidth;

  /// Names the place [onBack] returns to.
  final String backLabel;
  final VoidCallback onBack;
  final VoidCallback onBackToAssistance;

  @override
  State<ConsoleHelpView> createState() => _ConsoleHelpViewState();
}

class _ConsoleHelpViewState extends State<ConsoleHelpView> {
  final ScrollController _scroll = ScrollController();

  /// Another guide starts at its title, wherever the previous one was left.
  /// After the frame: scrolling notifies its listeners, which may not be
  /// rebuilt while this is.
  @override
  void didUpdateWidget(covariant ConsoleHelpView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.guide == oldWidget.guide) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      key: const Key('help_scroll_view'),
      controller: _scroll,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widget.maxContentWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('help_back'),
                  onPressed: widget.onBack,
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: Text(widget.backLabel),
                ),
              ),
              const SizedBox(height: 12),
              LiveAssistanceNotice(
                noticeKey: const Key('help_live_assistance_notice'),
                backButtonKey: const Key('help_back_to_assistance'),
                onBackToAssistance: widget.onBackToAssistance,
                whileDoing: 'mientras consultas la ayuda',
              ),
              Semantics(
                header: true,
                child: Text(
                  'AYUDA',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              HelpRoleBox(
                key: Key(
                  widget.isAdministrator
                      ? 'help_permissions_administrator'
                      : 'help_permissions_technician',
                ),
                text: widget.isAdministrator
                    ? HelpCatalog.permissions.administrator
                    : HelpCatalog.permissions.technician,
                isAdministrator: widget.isAdministrator,
              ),
              const SizedBox(height: 20),
              HelpCenter(
                guides: HelpCatalog.guides,
                selected: widget.guide,
                isAdministrator: widget.isAdministrator,
                onGuideSelected: widget.onGuideSelected,
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
