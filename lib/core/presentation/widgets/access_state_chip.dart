import 'package:flutter/material.dart';

/// Whether something is allowed in by an administrator: icon and word, never the
/// colour alone, and nothing that looks like presence.
class AccessStateChip extends StatelessWidget {
  const AccessStateChip({
    required this.isActive,
    required this.activeLabel,
    required this.inactiveLabel,
    super.key,
  });

  final bool isActive;
  final String activeLabel;
  final String inactiveLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = isActive
        ? (scheme.secondaryContainer, scheme.onSecondaryContainer)
        : (scheme.errorContainer, scheme.onErrorContainer);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isActive ? Icons.verified_user_outlined : Icons.block,
            size: 14,
            color: foreground,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              isActive ? activeLabel : inactiveLabel,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: TextStyle(
                color: foreground,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
