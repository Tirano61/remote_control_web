import 'package:flutter/material.dart';

import '../../../../core/presentation/widgets/access_state_chip.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../domain/entities/administered_user.dart';

/// The accounts of one page, in the backend's order.
///
/// A table from [tableBreakpoint]; below it, one card per account with the same
/// data, so nothing is cut on a narrow window.
class UserAdminResults extends StatelessWidget {
  const UserAdminResults({
    required this.users,
    required this.ownUserId,
    required this.onChangeAccess,
    super.key,
  });

  static const double tableBreakpoint = 760;

  final List<AdministeredUser> users;

  /// The administrator using the console. Their own account has no action: the
  /// backend refuses a self-deactivation, which is what guarantees that there is
  /// always an administrator left.
  final String ownUserId;

  /// Activate an inactive account, deactivate an active one.
  final ValueChanged<AdministeredUser> onChangeAccess;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final isTable = constraints.maxWidth >= tableBreakpoint;
      return Column(
        key: Key(isTable ? 'user_admin_table' : 'user_admin_cards'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isTable) ...[const _TableHeader(), const Divider(height: 1)],
          for (final user in users)
            if (isTable) ...[
              _TableRow(
                key: ValueKey('user_admin_row_${user.id}'),
                user: user,
                action: _actionOf(context, user),
              ),
              const Divider(height: 1),
            ] else
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _UserCard(
                  key: ValueKey('user_admin_row_${user.id}'),
                  user: user,
                  action: _actionOf(context, user),
                ),
              ),
        ],
      );
    },
  );

  Widget _actionOf(BuildContext context, AdministeredUser user) {
    if (user.id == ownUserId) {
      final theme = Theme.of(context);
      return Text(
        'Tu cuenta',
        key: const Key('user_admin_own_account'),
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    return OutlinedButton(
      key: Key('user_admin_access_${user.id}'),
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      onPressed: () => onChangeAccess(user),
      child: Text(user.isActive ? 'DESACTIVAR' : 'ACTIVAR', softWrap: false),
    );
  }
}

Widget _state(AdministeredUser user) => AccessStateChip(
  isActive: user.isActive,
  activeLabel: 'ACTIVA',
  inactiveLabel: 'INACTIVA',
);

/// Column widths of the table, as flex factors.
class _Columns {
  static const int user = 40;
  static const int roles = 24;
  static const int state = 16;
  static const int action = 20;
}

Widget _cell(int flex, Widget child) => Expanded(
  flex: flex,
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Align(alignment: Alignment.centerLeft, child: child),
  ),
);

class _TableHeader extends StatelessWidget {
  const _TableHeader();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.4,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          _cell(_Columns.user, Text('USUARIO', style: style)),
          _cell(_Columns.roles, Text('ROLES', style: style)),
          _cell(_Columns.state, Text('ESTADO', style: style)),
          _cell(_Columns.action, Text('ACCIÓN', style: style)),
        ],
      ),
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({required this.user, required this.action, super.key});

  final AdministeredUser user;
  final Widget action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        _cell(_Columns.user, _Identity(user: user)),
        _cell(_Columns.roles, Text(user.roles.displayLabel)),
        _cell(_Columns.state, _state(user)),
        _cell(_Columns.action, action),
      ],
    ),
  );
}

class _UserCard extends StatelessWidget {
  const _UserCard({required this.user, required this.action, super.key});

  final AdministeredUser user;
  final Widget action;

  @override
  Widget build(BuildContext context) => Card.outlined(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Identity(user: user),
          const SizedBox(height: 6),
          Text(user.roles.displayLabel),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [_state(user), action],
          ),
        ],
      ),
    ),
  );
}

/// Name over email, both whole however long: they are what tells one account
/// from another.
class _Identity extends StatelessWidget {
  const _Identity({required this.user});

  final AdministeredUser user;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          user.fullName,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          user.email,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
