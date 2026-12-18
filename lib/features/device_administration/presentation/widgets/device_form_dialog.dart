import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/widgets/console_dialog_parts.dart';
import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../../core/presentation/widgets/copy_value_button.dart';
import '../../../auth/presentation/widgets/session_dialog.dart';
import '../../../devices/domain/entities/device.dart';
import '../../domain/entities/device_field.dart';
import '../bloc/device_change/device_change_cubit.dart';
import 'dialog_device_identity.dart';

/// What the form was closed for.
sealed class DeviceFormOutcome {
  const DeviceFormOutcome(this.device);

  final Device device;
}

/// The change was saved.
final class DeviceFormSaved extends DeviceFormOutcome {
  const DeviceFormSaved(super.device);
}

/// The device was created, and GENERAR CÓDIGO DE ACTIVACIÓN was pressed.
final class DeviceFormCodeRequested extends DeviceFormOutcome {
  const DeviceFormCodeRequested(super.device);
}

/// NUEVO DISPOSITIVO, or the edit of [device].
///
/// The fields are the ones `POST /devices` and `PATCH /devices/:id` accept, all
/// optional. The public id is never typed: the backend generates it, and it is
/// shown once the device exists.
///
/// It needs a [DeviceChangeCubit] of its own above it. While the request is on
/// its way the dialog cannot be closed nor sent again; it always ends, because
/// every request of the console has a timeout.
class DeviceFormDialog extends StatefulWidget {
  const DeviceFormDialog({this.device, super.key});

  /// `null` to create one.
  final Device? device;

  @override
  State<DeviceFormDialog> createState() => _DeviceFormDialogState();
}

class _DeviceFormDialogState extends State<DeviceFormDialog> {
  late final Map<DeviceField, TextEditingController> _controllers = {
    for (final field in DeviceField.values)
      field: TextEditingController(text: _stored(field) ?? ''),
  };

  Device? get _editing => widget.device;

  bool get _isEdit => _editing != null;

  String? _stored(DeviceField field) {
    final device = _editing;
    return device == null ? null : field.of(device);
  }

  DeviceFieldValues get _typed => {
    for (final MapEntry(:key, :value) in _controllers.entries) key: value.text,
  };

  bool get _isValid => _typed.entries.every(
    (entry) =>
        entry.key.validate(entry.value, stored: _stored(entry.key)) == null,
  );

  bool get _canSubmit {
    if (!_isValid) return false;
    final device = _editing;
    return device == null || changedDeviceFields(device, _typed).isNotEmpty;
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (!_canSubmit) return;
    final cubit = context.read<DeviceChangeCubit>();
    final device = _editing;
    if (device == null) {
      cubit.create(_typed);
    } else {
      cubit.edit(device, _typed);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<DeviceChangeCubit, DeviceChangeState>(
      listener: (context, state) {
        if (state case DeviceChangeFailed(:final failure)) {
          handleSessionFailure(context, failure);
        }
        if (state case DeviceChangeSaved(:final device) when _isEdit) {
          Navigator.of(context).pop(DeviceFormSaved(device));
        }
      },
      builder: (context, state) => switch (state) {
        DeviceChangeSaved(:final device) when !_isEdit => _Created(
          device: device,
        ),
        _ => _buildForm(context, state),
      },
    );
  }

  Widget _buildForm(BuildContext context, DeviceChangeState state) {
    final theme = Theme.of(context);
    final isSaving = state.isSaving;
    final device = _editing;

    Widget field(DeviceField field, {bool autofocus = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: ValueListenableBuilder(
        valueListenable: _controllers[field]!,
        builder: (context, value, _) => TextField(
          key: Key('device_form_${field.name}'),
          controller: _controllers[field],
          enabled: !isSaving,
          autofocus: autofocus,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            labelText: field.label,
            errorText: field.validate(value.text, stored: _stored(field)),
            errorMaxLines: 2,
          ),
        ),
      ),
    );

    return PopScope(
      canPop: !isSaving,
      child: ConsoleDialogFrame(
        key: Key(_isEdit ? 'device_edit_dialog' : 'device_create_dialog'),
        title: _isEdit ? 'Editar dispositivo' : 'Nuevo dispositivo',
        actions: [
          TextButton(
            key: const Key('device_form_cancel'),
            onPressed: isSaving ? null : () => Navigator.of(context).pop(),
            child: const Text('CANCELAR'),
          ),
          ListenableBuilder(
            listenable: Listenable.merge(_controllers.values),
            builder: (context, _) => FilledButton(
              key: const Key('device_form_submit'),
              onPressed: isSaving || !_canSubmit ? null : _submit,
              child: BusyLabel(
                label: _isEdit ? 'GUARDAR CAMBIOS' : 'CREAR DISPOSITIVO',
                isBusy: isSaving,
              ),
            ),
          ),
        ],
        children: [
          if (device != null) ...[
            DialogDeviceIdentity(device: device),
            const SizedBox(height: 16),
          ],
          if (state case DeviceChangeFailed(
            :final failure,
            :final isOutcomeUnknown,
          )) ...[
            ConsoleBanner(
              key: const Key('device_form_error'),
              message: isOutcomeUnknown
                  ? '${failure.message} ${_unknownOutcome()}'
                  : failure.message,
              isError: true,
            ),
            const SizedBox(height: 16),
          ],
          const SizedBox(height: 4),
          field(DeviceField.deviceName, autofocus: true),
          Text(
            'Datos técnicos (opcionales). La tablet los informa al activarse y '
            'puede reemplazar lo que escribas aquí.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          field(DeviceField.manufacturer),
          field(DeviceField.model),
          field(DeviceField.androidVersion),
          field(DeviceField.appVersion),
        ],
      ),
    );
  }

  /// `POST /devices` is not idempotent: sent twice, it creates two devices.
  String _unknownOutcome() => _isEdit
      ? 'No se sabe si los cambios se guardaron; volver a enviarlos es seguro.'
      : 'No se sabe si el dispositivo llegó a crearse: revisa el listado antes '
            'de volver a intentarlo, o podrías crearlo dos veces.';
}

class _Created extends StatelessWidget {
  const _Created({required this.device});

  final Device device;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConsoleDialogFrame(
      key: const Key('device_created_dialog'),
      icon: const Icon(Icons.check_circle_outline),
      title: 'Dispositivo creado',
      actions: [
        TextButton(
          key: const Key('device_created_close'),
          onPressed: () => Navigator.of(context).pop(DeviceFormSaved(device)),
          child: const Text('CERRAR'),
        ),
        FilledButton(
          key: const Key('device_created_generate_code'),
          onPressed: () =>
              Navigator.of(context).pop(DeviceFormCodeRequested(device)),
          child: const Text('GENERAR CÓDIGO DE ACTIVACIÓN'),
        ),
      ],
      children: [
        if (device.name?.trim().isNotEmpty == true) ...[
          Text(device.name!.trim(), style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
        ],
        DialogValueBox(
          label: 'Identificador del dispositivo',
          value: device.publicId,
          valueKey: const Key('device_created_public_id'),
          copy: CopyValueButton(
            key: const Key('device_created_copy_public_id'),
            value: device.publicId,
            what: 'el identificador',
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Lo asignó el servidor. El dispositivo todavía no puede conectarse: '
          'falta activarlo en la tablet con un código.',
        ),
      ],
    );
  }
}
