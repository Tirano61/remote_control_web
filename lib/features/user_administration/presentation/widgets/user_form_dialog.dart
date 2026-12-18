import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/widgets/console_dialog_parts.dart';
import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../../auth/presentation/widgets/session_dialog.dart';
import '../../domain/entities/administered_user.dart';
import '../../domain/entities/new_user.dart';
import '../../domain/failures/user_administration_failures.dart';
import '../../domain/validation/new_user_validator.dart';
import '../bloc/user_change/user_change_cubit.dart';

/// What the form was closed for.
sealed class UserFormOutcome {
  const UserFormOutcome();
}

final class UserFormCreated extends UserFormOutcome {
  const UserFormCreated(this.user);

  final AdministeredUser user;
}

/// Look for [email] in the list: the answer of the creation was lost, or there
/// is already an account with it.
final class UserFormLookupRequested extends UserFormOutcome {
  const UserFormLookupRequested(this.email);

  final String email;
}

/// NUEVO USUARIO.
///
/// It needs a [UserChangeCubit] of its own above it. The passwords only exist in
/// the fields of this form: they go to the request and nowhere else, and are
/// wiped when it closes — by the user, after creating the account, or because
/// the session ended.
class UserFormDialog extends StatefulWidget {
  const UserFormDialog({super.key});

  @override
  State<UserFormDialog> createState() => _UserFormDialogState();
}

class _UserFormDialogState extends State<UserFormDialog> {
  static const NewUserValidator _validator = NewUserValidator();

  /// The operational ones first.
  static const List<UserRole> _offeredRoles = [
    UserRole.tecnico,
    UserRole.admin,
    UserRole.sales,
    UserRole.user,
  ];

  final GlobalKey<FormState> _form = GlobalKey();
  final TextEditingController _fullName = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirmation = TextEditingController();

  /// What a new account usually is.
  Set<UserRole> _roles = {UserRole.tecnico};
  bool _isPasswordHidden = true;

  /// CREAR was pressed once: from then on every mistake is shown as it is made.
  bool _wasSubmitted = false;

  /// Asking whether another administrator is really wanted.
  bool _isConfirming = false;

  @override
  void dispose() {
    _password.clear();
    _confirmation.clear();
    for (final controller in [_fullName, _email, _password, _confirmation]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (context.read<UserChangeCubit>().state.isSaving) return;
    setState(() => _wasSubmitted = true);
    final isValid = _form.currentState?.validate() ?? false;
    if (!isValid || _validator.validateRoles(_roles) != null) return;
    if (_roles.contains(UserRole.admin)) {
      setState(() => _isConfirming = true);
    } else {
      _create();
    }
  }

  void _create() => context.read<UserChangeCubit>().create(
    NewUser(
      fullName: _fullName.text,
      email: _email.text,
      password: _password.text,
      roles: _roles,
    ),
  );

  void _close([UserFormOutcome? outcome]) => Navigator.of(context).pop(outcome);

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<UserChangeCubit, UserChangeState>(
      listener: (context, state) {
        if (state case UserChangeFailed(:final failure)) {
          handleSessionFailure(context, failure);
          // The reason is told next to what was typed.
          setState(() => _isConfirming = false);
        }
        if (state case UserChangeSaved(:final user)) {
          _close(UserFormCreated(user));
        }
      },
      builder: (context, state) => PopScope(
        canPop: !state.isSaving,
        child: _isConfirming
            ? _buildConfirmation(context, state)
            : _buildForm(context, state),
      ),
    );
  }

  /// Takes the place of the form, which finds its fields as they were.
  Widget _buildConfirmation(BuildContext context, UserChangeState state) {
    final isSaving = state.isSaving;
    return ConsoleDialogFrame(
      key: const Key('user_form_confirm_admin'),
      icon: const Icon(Icons.admin_panel_settings_outlined),
      title: '¿Crear otro administrador?',
      actions: [
        TextButton(
          key: const Key('user_form_confirm_back'),
          onPressed: isSaving
              ? null
              : () => setState(() => _isConfirming = false),
          child: const Text('VOLVER'),
        ),
        FilledButton(
          key: const Key('user_form_confirm_create'),
          onPressed: isSaving ? null : _create,
          child: BusyLabel(label: 'CREAR ADMINISTRADOR', isBusy: isSaving),
        ),
      ],
      children: [
        Text(
          NewUserValidator.normalizeFullName(_fullName.text),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(NewUserValidator.normalizeEmail(_email.text)),
        const SizedBox(height: 16),
        const ConsequenceList(
          items: [
            'Podrá crear, deshabilitar y volver a enrolar cualquier '
                'dispositivo.',
            'Podrá crear cuentas y desactivar las de otros, la tuya incluida.',
            'El rol no se puede quitar después: para retirarlo hay que '
                'desactivar la cuenta.',
          ],
        ),
      ],
    );
  }

  Widget _buildForm(BuildContext context, UserChangeState state) {
    final theme = Theme.of(context);
    final isSaving = state.isSaving;
    final rolesError = _wasSubmitted ? _validator.validateRoles(_roles) : null;

    return ConsoleDialogFrame(
      key: const Key('user_create_dialog'),
      title: 'Nuevo usuario',
      actions: [
        TextButton(
          key: const Key('user_form_cancel'),
          onPressed: isSaving ? null : _close,
          child: const Text('CANCELAR'),
        ),
        if (state case UserChangeFailed(
          :final failure,
          :final isOutcomeUnknown,
        ) when isOutcomeUnknown || failure is UserEmailTakenFailure)
          OutlinedButton(
            key: const Key('user_form_look_up'),
            onPressed: () => _close(
              UserFormLookupRequested(
                NewUserValidator.normalizeEmail(_email.text),
              ),
            ),
            child: Text(
              isOutcomeUnknown
                  ? 'ACTUALIZAR EL LISTADO'
                  : 'BUSCARLA EN EL LISTADO',
            ),
          ),
        FilledButton(
          key: const Key('user_form_submit'),
          onPressed: isSaving ? null : _submit,
          child: BusyLabel(label: 'CREAR USUARIO', isBusy: isSaving),
        ),
      ],
      children: [
        if (state case UserChangeFailed(
          :final failure,
          :final isOutcomeUnknown,
        )) ...[
          ConsoleBanner(
            key: const Key('user_form_error'),
            message: isOutcomeUnknown
                ? '${failure.message} La cuenta pudo haberse creado: actualiza '
                      'el listado antes de volver a intentarlo.'
                : failure.message,
            isError: true,
          ),
          const SizedBox(height: 16),
        ],
        const SizedBox(height: 4),
        Form(
          key: _form,
          autovalidateMode: _wasSubmitted
              ? AutovalidateMode.always
              : AutovalidateMode.onUnfocus,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Field(
                key: const Key('user_form_full_name'),
                label: 'Nombre completo',
                controller: _fullName,
                validator: _validator.validateFullName,
                isEnabled: !isSaving,
                autofocus: true,
              ),
              _Field(
                key: const Key('user_form_email'),
                label: 'Correo electrónico',
                controller: _email,
                validator: _validator.validateEmail,
                isEnabled: !isSaving,
                keyboardType: TextInputType.emailAddress,
              ),
              _Field(
                key: const Key('user_form_password'),
                label: 'Contraseña',
                helper: NewUserValidator.passwordRules,
                controller: _password,
                validator: _validator.validatePassword,
                isEnabled: !isSaving,
                isObscured: _isPasswordHidden,
              ),
              _Field(
                key: const Key('user_form_confirmation'),
                label: 'Repetir contraseña',
                controller: _confirmation,
                validator: (value) =>
                    _validator.validateConfirmation(value, of: _password.text),
                isEnabled: !isSaving,
                isObscured: _isPasswordHidden,
                onSubmitted: _submit,
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('user_form_toggle_password'),
            onPressed: () =>
                setState(() => _isPasswordHidden = !_isPasswordHidden),
            icon: Icon(
              _isPasswordHidden
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 18,
            ),
            label: Text(
              _isPasswordHidden ? 'MOSTRAR CONTRASEÑAS' : 'OCULTAR CONTRASEÑAS',
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text('Roles', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final role in _offeredRoles)
              FilterChip(
                key: Key('user_form_role_${role.wireValue}'),
                label: Text(role.displayName),
                selected: _roles.contains(role),
                onSelected: isSaving
                    ? null
                    : (isSelected) => setState(
                        () => _roles = isSelected
                            ? {..._roles, role}
                            : _roles.difference({role}),
                      ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          rolesError ?? _rolesNote(),
          key: const Key('user_form_roles_note'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: rolesError == null
                ? theme.colorScheme.onSurfaceVariant
                : theme.colorScheme.error,
          ),
        ),
      ],
    );
  }

  String _rolesNote() {
    if (_roles.contains(UserRole.admin)) {
      return 'Atiende asistencias y administra dispositivos y usuarios.';
    }
    if (_roles.contains(UserRole.tecnico)) {
      return 'Atiende asistencias. No administra dispositivos ni usuarios.';
    }
    return _roles.isEmpty
        ? 'Elige al menos un rol.'
        : 'Con estos roles no podrá entrar a esta consola.';
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    required this.validator,
    required this.isEnabled,
    this.helper,
    this.keyboardType,
    this.isObscured,
    this.autofocus = false,
    this.onSubmitted,
    super.key,
  });

  final String label;
  final TextEditingController controller;
  final FormFieldValidator<String> validator;
  final bool isEnabled;
  final String? helper;
  final TextInputType? keyboardType;

  /// `null` for a field that is not a password.
  final bool? isObscured;
  final bool autofocus;

  /// The last field of the form sends it; the others go to the next one.
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      controller: controller,
      enabled: isEnabled,
      autofocus: autofocus,
      autocorrect: false,
      enableSuggestions: isObscured == null,
      obscureText: isObscured ?? false,
      keyboardType: keyboardType,
      textInputAction: onSubmitted == null
          ? TextInputAction.next
          : TextInputAction.done,
      onFieldSubmitted: (_) => onSubmitted?.call(),
      validator: validator,
      decoration: InputDecoration(
        isDense: true,
        border: const OutlineInputBorder(),
        labelText: label,
        helperText: helper,
        helperMaxLines: 3,
        errorMaxLines: 3,
      ),
    ),
  );
}
