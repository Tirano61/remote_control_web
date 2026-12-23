import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../../core/presentation/widgets/console_filter_group.dart';
import '../../../../core/presentation/widgets/console_pagination_bar.dart';
import '../../../../core/presentation/widgets/console_search_field.dart';
import '../../../../core/presentation/widgets/console_section.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../domain/entities/administered_user.dart';
import '../../domain/entities/user_list_request.dart';
import '../bloc/user_list/user_list_cubit.dart';
import 'user_admin_results.dart';

/// The users tab of the administration: search, filters, NUEVO USUARIO and the
/// page of accounts the backend answers.
///
/// It only shows. What a failure says about the session is for whoever owns the
/// [UserListCubit], who hears it also while this is not on screen.
class UserAdminSection extends StatelessWidget {
  const UserAdminSection({
    required this.ownUserId,
    required this.onCreate,
    required this.onChangeAccess,
    required this.onChangePassword,
    required this.onDelete,
    super.key,
  });

  /// The administrator using the console.
  final String ownUserId;
  final VoidCallback onCreate;
  final ValueChanged<AdministeredUser> onChangeAccess;
  final ValueChanged<AdministeredUser> onChangePassword;
  final ValueChanged<AdministeredUser> onDelete;

  @override
  Widget build(BuildContext context) {
    final isNarrow = MediaQuery.sizeOf(context).width < 480;
    return BlocBuilder<UserListCubit, UserListState>(
      builder: (context, state) {
        final cubit = context.read<UserListCubit>();
        return ConsoleSection(
          key: const Key('user_admin_section'),
          title: 'USUARIOS',
          subtitle: 'Cuentas de técnicos y administradores',
          trailing: FilledButton.icon(
            key: const Key('user_admin_create'),
            onPressed: onCreate,
            icon: const Icon(Icons.person_add_alt, size: 18),
            label: Text(isNarrow ? 'NUEVO' : 'NUEVO USUARIO'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Always there, so the list does not jump on each reload.
              SizedBox(
                height: 3,
                child: state.isRefreshing
                    ? const LinearProgressIndicator(
                        key: Key('user_admin_refreshing'),
                      )
                    : null,
              ),
              ConsoleSearchField(
                text: state.searchText,
                hintText: 'Buscar por nombre o correo',
                maxLength: UserFilters.maxSearchLength,
                onChanged: cubit.searchChanged,
                fieldKey: const Key('user_admin_search'),
                clearKey: const Key('user_admin_search_clear'),
              ),
              const SizedBox(height: 12),
              _Filters(filters: state.request.filters),
              const SizedBox(height: 14),
              ..._rows(state, cubit),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _rows(UserListState state, UserListCubit cubit) {
    final UserListState(:result, :failure) = state;
    if (result == null) {
      return [
        if (failure == null)
          const ConsoleLoadingState()
        else
          ConsoleErrorState(
            key: const Key('user_admin_error'),
            message: 'No se pudieron cargar los usuarios. ${failure.message}',
            onRetry: cubit.refresh,
          ),
      ];
    }
    return [
      if (failure != null) ...[
        ConsoleErrorState(
          key: const Key('user_admin_refresh_error'),
          message:
              'No se pudo actualizar la lista; se muestra la última recibida. '
              '${failure.message}',
          onRetry: cubit.refresh,
        ),
        const SizedBox(height: 12),
      ],
      if (result.isEmpty)
        _NoResults(onClear: cubit.filtersCleared)
      else ...[
        UserAdminResults(
          users: result.items,
          ownUserId: ownUserId,
          onChangeAccess: onChangeAccess,
          onChangePassword: onChangePassword,
          onDelete: onDelete,
        ),
        const SizedBox(height: 16),
        ConsolePaginationBar(
          keyPrefix: 'user_admin',
          result: result,
          limit: state.request.limit,
          itemsLabel: (total) => total == 1 ? '1 usuario' : '$total usuarios',
          isBusy: state.isBusy,
          onPageRequested: cubit.pageRequested,
          onPageSizeChanged: cubit.pageSizeChanged,
        ),
      ],
    ];
  }
}

class _Filters extends StatelessWidget {
  const _Filters({required this.filters});

  final UserFilters filters;

  static const List<(String key, String label, UserRole? role)> _roles = [
    ('all', 'Todos', null),
    ('tecnico', 'Técnico', UserRole.tecnico),
    ('admin', 'Administrador', UserRole.admin),
    ('sales', 'Ventas', UserRole.sales),
    ('user', 'Usuario', UserRole.user),
  ];

  static const List<(String key, String label, bool? isActive)> _states = [
    ('all', 'Todas', null),
    ('active', 'Activas', true),
    ('inactive', 'Inactivas', false),
  ];

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<UserListCubit>();
    return Wrap(
      spacing: 28,
      runSpacing: 10,
      children: [
        ConsoleFilterGroup(
          label: 'Rol',
          chips: [
            for (final (key, label, role) in _roles)
              ChoiceChip(
                key: Key('user_admin_role_$key'),
                label: Text(label),
                selected: filters.role == role,
                onSelected: (_) => cubit.roleSelected(role),
              ),
          ],
        ),
        ConsoleFilterGroup(
          label: 'Cuentas',
          chips: [
            for (final (key, label, isActive) in _states)
              ChoiceChip(
                key: Key('user_admin_state_$key'),
                label: Text(label),
                selected: filters.isActive == isActive,
                onSelected: (_) => cubit.activitySelected(isActive),
              ),
          ],
        ),
      ],
    );
  }
}

/// Only a search or a filter can leave nobody: the administrator looking at the
/// list is an account of it.
class _NoResults extends StatelessWidget {
  const _NoResults({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('user_admin_no_results'),
    children: [
      const ConsoleEmptyState(
        icon: Icons.search_off,
        message: 'Ninguna cuenta coincide con la búsqueda y los filtros.',
      ),
      TextButton.icon(
        key: const Key('user_admin_clear_query'),
        onPressed: onClear,
        icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
        label: const Text('LIMPIAR FILTROS'),
      ),
    ],
  );
}
