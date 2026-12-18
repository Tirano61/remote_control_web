import 'package:flutter/material.dart';

import '../../pagination/paged_result.dart';

/// Pagination of the backend: page, totals, previous, next, page size.
///
/// The figures are those of the response — never counted locally — and the
/// buttons ask the backend for another page.
class ConsolePaginationBar extends StatelessWidget {
  const ConsolePaginationBar({
    required this.keyPrefix,
    required this.result,
    required this.limit,
    required this.itemsLabel,
    required this.isBusy,
    required this.onPageRequested,
    required this.onPageSizeChanged,
    super.key,
  });

  /// Tells the keys of one bar from those of another: `history_next_page`.
  final String keyPrefix;

  final PagedResult<Object?> result;
  final int limit;

  /// How many there are, in words: "1 asistencia", "57 usuarios".
  final String Function(int total) itemsLabel;

  /// A request is in flight: the buttons wait for it.
  final bool isBusy;
  final ValueChanged<int> onPageRequested;
  final ValueChanged<int> onPageSizeChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canGoBack = !isBusy && result.hasPrevious;
    final canGoForward = !isBusy && result.hasNext;

    return Wrap(
      key: Key('${keyPrefix}_pagination'),
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 8,
      children: [
        Text(
          '${result.firstRowNumber}–${result.lastRowNumber} de '
          '${itemsLabel(result.total)} · Página ${result.page} de '
          '${result.lastPage}',
          key: Key('${keyPrefix}_pagination_summary'),
          style: theme.textTheme.bodyMedium,
        ),
        // Two groups, so that on a narrow window they wrap instead of
        // overflowing: the page size, then the page buttons.
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    'Filas por página',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                const SizedBox(width: 8),
                DropdownButton<int>(
                  key: Key('${keyPrefix}_page_size'),
                  value: limit,
                  isDense: true,
                  onChanged: isBusy
                      ? null
                      : (value) {
                          if (value != null) onPageSizeChanged(value);
                        },
                  items: [
                    for (final size in PagedResult.pageSizes)
                      DropdownMenuItem(value: size, child: Text('$size')),
                  ],
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: Key('${keyPrefix}_previous_page'),
                  style: _compact,
                  onPressed: canGoBack
                      ? () => onPageRequested(result.page - 1)
                      : null,
                  icon: const Icon(Icons.chevron_left, size: 18),
                  label: const Text('ANTERIOR'),
                ),
                OutlinedButton.icon(
                  key: Key('${keyPrefix}_next_page'),
                  style: _compact,
                  onPressed: canGoForward
                      ? () => onPageRequested(result.page + 1)
                      : null,
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(Icons.chevron_right, size: 18),
                  label: const Text('SIGUIENTE'),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  static final ButtonStyle _compact = OutlinedButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    visualDensity: VisualDensity.compact,
  );
}
