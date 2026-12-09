import 'package:flutter/material.dart';

import '../../domain/entities/remote_session_history_page.dart';
import '../../domain/entities/remote_session_history_request.dart';

/// Pagination of the backend: page, totals, previous, next, page size.
///
/// The figures are those of the response — never counted locally — and the
/// buttons ask the backend for another page.
class HistoryPaginationBar extends StatelessWidget {
  const HistoryPaginationBar({
    required this.result,
    required this.limit,
    required this.isBusy,
    required this.onPageRequested,
    required this.onPageSizeChanged,
    super.key,
  });

  final RemoteSessionHistoryPage result;
  final int limit;

  /// A request is in flight: the buttons wait for it.
  final bool isBusy;
  final ValueChanged<int> onPageRequested;
  final ValueChanged<int> onPageSizeChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canGoBack = !isBusy && result.hasPrevious;
    final canGoForward =
        !isBusy &&
        result.hasNext &&
        result.page < RemoteSessionHistoryRequest.maxPage;

    return Wrap(
      key: const Key('history_pagination'),
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 8,
      children: [
        Text(
          '${result.firstRowNumber}–${result.lastRowNumber} de '
          '${_records(result.total)} · Página ${result.page} de '
          '${result.lastPage}',
          key: const Key('history_pagination_summary'),
          style: theme.textTheme.bodyMedium,
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Filas por página', style: theme.textTheme.bodySmall),
            const SizedBox(width: 8),
            DropdownButton<int>(
              key: const Key('history_page_size'),
              value: limit,
              isDense: true,
              onChanged: isBusy
                  ? null
                  : (value) {
                      if (value != null) onPageSizeChanged(value);
                    },
              items: [
                for (final size in RemoteSessionHistoryRequest.pageSizes)
                  DropdownMenuItem(value: size, child: Text('$size')),
              ],
            ),
            const SizedBox(width: 16),
            OutlinedButton.icon(
              key: const Key('history_previous_page'),
              onPressed: canGoBack
                  ? () => onPageRequested(result.page - 1)
                  : null,
              icon: const Icon(Icons.chevron_left, size: 18),
              label: const Text('ANTERIOR'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              key: const Key('history_next_page'),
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
    );
  }

  static String _records(int total) =>
      total == 1 ? '1 asistencia' : '$total asistencias';
}
