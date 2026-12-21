import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/widgets/console_dialog_parts.dart';
import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../../auth/presentation/widgets/session_dialog.dart';
import '../../domain/entities/administered_user.dart';
import '../../domain/validation/password_rules.dart';
import '../bloc/password_change/password_change_cubit.dart';

/// CAMBIAR CONTRASEÑA of one account.
///
/// It needs a [PasswordChangeCubit] of its own above it, which says whose
/// password it is. Only the new password is asked for, twice: neither the
/// previous one of the account nor the administrator's.
///
/// The password only exists in the two fields: it goes to the request and
/// nowhere else, and they are wiped when the dialog closes — by the user, after
/// the change, or because the session ended. It closes with `true` once the
/// backend applied the change.
class UserPasswordDialog extends StatefulWidget {
  const UserPasswordDialog({super.key});

  static const PasswordRules rules = PasswordRules.administrativeChange;

  @override
  State<UserPasswordDialog> createState() => _UserPasswordDialogState();
}

class _UserPasswordDialogState extends State<UserPasswordDialog> {
  final GlobalKey<FormState> _form = GlobalKey();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirmation = TextEditingController();

  bool _isPasswordHidden = true;
  bool _isConfirmationHidden = true;

  /// CAMBIAR CONTRASEÑA was pressed once: from then on every mistake is shown as
  /// it is made.
  bool _wasSubmitted = false;

  @override
  void dispose() {
    _password.clear();
    _confirmation.clear();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _submit() {
    final cubit = context.read<PasswordChangeCubit>();
    final state = cubit.state;
    if (state.isSending || state is PasswordChangeDone) return;
    setState(() => _wasSubmitted = true);
    if (!(_form.currentState?.validate() ?? false)) return;
    cubit.submit(_password.text);
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<PasswordChangeCubit>();
    return BlocConsumer<PasswordChangeCubit, PasswordChangeState>(
      listener: (context, state) {
        if (state case PasswordChangeFailed(:final failure)) {
          handleSessionFailure(context, failure);
        }
        if (state is PasswordChangeDone) Navigator.of(context).pop(true);
      },
      builder: (context, state) => PopScope(
        canPop: !state.isSending,
        child: _build(
          context,
          state,
          user: cubit.user,
          isOwnAccount: cubit.isOwnAccount,
        ),
      ),
    );
  }

  Widget _build(
    BuildContext context,
    PasswordChangeState state, {
    required AdministeredUser user,
    required bool isOwnAccount,
  }) {
    final theme = Theme.of(context);
    final isBusy = state.isSending || state is PasswordChangeDone;
    const rules = UserPasswordDialog.rules;

    return ConsoleDialogFrame(
      key: const Key('user_password_dialog'),
      icon: const Icon(Icons.key_outlined),
      title: 'Cambiar contraseña',
      actions: [
        TextButton(
          key: const Key('user_password_cancel'),
          onPressed: isBusy ? null : () => Navigator.of(context).pop(),
          child: const Text('CANCELAR'),
        ),
        FilledButton(
          key: const Key('user_password_submit'),
          onPressed: isBusy ? null : _submit,
          child: BusyLabel(label: 'CAMBIAR CONTRASEÑA', isBusy: isBusy),
        ),
      ],
      children: [
        Text(
          user.fullName,
          key: const Key('user_password_full_name'),
          style: theme.textTheme.titleMedium,
        ),
        Text(
          '${user.email} · ${user.roles.displayLabel}',
          key: const Key('user_password_email'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (isOwnAccount || !user.isActive) ...[
          const SizedBox(height: 4),
          Text(
            isOwnAccount ? 'Tu cuenta' : 'Cuenta inactiva',
            key: const Key('user_password_account_note'),
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (isOwnAccount) ...[
          const DialogWarning(
            key: Key('user_password_own_warning'),
            message:
                'Es tu cuenta: al cambiar la contraseña, el servidor cierra tu '
                'sesión en todas partes, también aquí. Después tendrás que '
                'iniciar sesión con la contraseña nueva.',
          ),
          const SizedBox(height: 16),
        ],
        if (state case PasswordChangeFailed(
          :final failure,
          :final isOutcomeUnknown,
        )) ...[
          // Read out as soon as it appears: the fields above stay as they were.
          Semantics(
            liveRegion: true,
            child: ConsoleBanner(
              key: const Key('user_password_error'),
              message: isOutcomeUnknown
                  ? '${failure.message} ${_unknownOutcome(isOwnAccount)}'
                  : failure.message,
              isError: true,
            ),
          ),
          const SizedBox(height: 16),
        ],
        Form(
          key: _form,
          autovalidateMode: _wasSubmitted
              ? AutovalidateMode.always
              : AutovalidateMode.onUnfocus,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PasswordField(
                key: const Key('user_password_new'),
                toggleKey: const Key('user_password_new_visibility'),
                label: 'Nueva contraseña',
                controller: _password,
                validator: rules.validate,
                isEnabled: !isBusy,
                isHidden: _isPasswordHidden,
                onToggle: () =>
                    setState(() => _isPasswordHidden = !_isPasswordHidden),
                autofocus: true,
              ),
              _PasswordField(
                key: const Key('user_password_confirmation'),
                toggleKey: const Key('user_password_confirmation_visibility'),
                label: 'Confirmar nueva contraseña',
                controller: _confirmation,
                validator: (value) =>
                    rules.validateConfirmation(value, of: _password.text),
                isEnabled: !isBusy,
                isHidden: _isConfirmationHidden,
                onToggle: () => setState(
                  () => _isConfirmationHidden = !_isConfirmationHidden,
                ),
                onSubmitted: _submit,
              ),
            ],
          ),
        ),
        _Requirements(password: _password, rules: rules),
        const SizedBox(height: 16),
        ConsequenceList(
          items: isOwnAccount
              ? const [
                  'Las sesiones que tengas abiertas, en esta y en otras '
                      'pestañas o equipos, dejan de valer en el momento.',
                  'Si estás atendiendo una asistencia, el sistema la finaliza.',
                  'Tu nombre, correo y roles no cambian.',
                ]
              : [
                  'Sus sesiones abiertas dejan de valer en el momento y el '
                      'servidor corta sus conexiones: tendrá que iniciar sesión '
                      'con la contraseña nueva.',
                  'Si está atendiendo una asistencia, el sistema la finaliza.',
                  if (!user.isActive)
                    'La cuenta sigue inactiva: podrá usar la contraseña nueva '
                        'cuando se reactive.',
                  'Su nombre, correo, roles y estado no cambian.',
                  'El servidor no envía ningún correo: entrégale la '
                      'contraseña nueva por un medio seguro.',
                ],
        ),
      ],
    );
  }

  static String _unknownOutcome(bool isOwnAccount) => isOwnAccount
      ? 'No se sabe si la contraseña cambió, y no se volvió a enviar. Si '
            'cambió, tu sesión se cerrará y tendrás que entrar con la nueva.'
      : 'No se sabe si la contraseña cambió, y no se volvió a enviar. '
            'Repetir el cambio es seguro: queda la contraseña que envíes.';
}

class _PasswordField extends StatelessWidget {
  const _PasswordField({
    required this.toggleKey,
    required this.label,
    required this.controller,
    required this.validator,
    required this.isEnabled,
    required this.isHidden,
    required this.onToggle,
    this.autofocus = false,
    this.onSubmitted,
    super.key,
  });

  final Key toggleKey;
  final String label;
  final TextEditingController controller;
  final FormFieldValidator<String> validator;
  final bool isEnabled;
  final bool isHidden;
  final VoidCallback onToggle;
  final bool autofocus;

  /// The last field sends the form; the first goes to the next one.
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      controller: controller,
      enabled: isEnabled,
      autofocus: autofocus,
      autocorrect: false,
      enableSuggestions: false,
      obscureText: isHidden,
      textInputAction: onSubmitted == null
          ? TextInputAction.next
          : TextInputAction.done,
      onFieldSubmitted: (_) => onSubmitted?.call(),
      validator: validator,
      decoration: InputDecoration(
        isDense: true,
        border: const OutlineInputBorder(),
        labelText: label,
        errorMaxLines: 3,
        suffixIcon: IconButton(
          key: toggleKey,
          tooltip: isHidden
              ? 'Mostrar ${label.toLowerCase()}'
              : 'Ocultar ${label.toLowerCase()}',
          onPressed: onToggle,
          icon: Icon(
            isHidden
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
          ),
        ),
      ),
    ),
  );
}

/// The rules of the backend, ticked off while the password is typed.
class _Requirements extends StatelessWidget {
  const _Requirements({required this.password, required this.rules});

  final TextEditingController password;
  final PasswordRules rules;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: password,
      builder: (context, value, _) => Column(
        key: const Key('user_password_requirements'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('La contraseña necesita', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          for (final requirement in rules.requirementsOf(value.text))
            Semantics(
              container: true,
              excludeSemantics: true,
              label:
                  '${requirement.label}: '
                  '${requirement.isMet ? 'cumplido' : 'pendiente'}',
              child: Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Icon(
                      requirement.isMet
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      size: 18,
                      color: requirement.isMet
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        requirement.label,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
