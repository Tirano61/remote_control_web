import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/widgets/console_dialog_parts.dart';
import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../../core/presentation/widgets/copy_value_button.dart';
import '../../../auth/presentation/widgets/session_dialog.dart';
import '../../../devices/domain/entities/device.dart';
import '../../../devices/presentation/widgets/device_alias_label.dart';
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
/// An edit is written against what the backend holds, which may move while the
/// form is open: the tablet changes its own alias. [changes] brings it, and so
/// does the read that follows an edit left unknown. A field the administrator
/// did not touch follows it; one they wrote in is never overwritten, and says
/// what the server has now. An older answer changes nothing.
///
/// It needs a [DeviceChangeCubit] of its own above it. While the request is on
/// its way the dialog cannot be closed nor sent again; it always ends, because
/// every request of the console has a timeout.
class DeviceFormDialog extends StatefulWidget {
  const DeviceFormDialog({this.device, this.changes, super.key});

  /// `null` to create one.
  final Device? device;

  /// [device] as the console reads it again while the form is open.
  final Stream<Device>? changes;

  @override
  State<DeviceFormDialog> createState() => _DeviceFormDialogState();
}

class _DeviceFormDialogState extends State<DeviceFormDialog> {
  late final Map<DeviceField, TextEditingController> _controllers = {
    for (final field in DeviceField.values)
      field: TextEditingController(text: _stored(field) ?? ''),
  };

  /// The newest version of the device being edited that is known here.
  late Device? _editing = widget.device;

  /// Fields the administrator wrote in, and those whose stored value moved
  /// under what they wrote.
  final Set<DeviceField> _touched = {};
  final Set<DeviceField> _moved = {};

  /// What the last GUARDAR sent.
  DeviceFieldValues _sent = const {};

  StreamSubscription<Device>? _changes;

  @override
  void initState() {
    super.initState();
    _changes = widget.changes?.listen(_follow);
  }

  bool get _isEdit => _editing != null;

  String? _stored(DeviceField field) {
    final device = _editing;
    return device == null ? null : field.of(device);
  }

  void _onTyped(DeviceField field, String text) => setState(() {
    if (text.trim() == (_stored(field) ?? '').trim()) {
      _touched.remove(field);
      _moved.remove(field);
    } else {
      _touched.add(field);
    }
  });

  /// Takes [latest] as what the backend holds now.
  void _follow(Device latest) {
    final known = _editing;
    if (!mounted || known == null || latest == known) return;
    final knownAt = known.updatedAt;
    final latestAt = latest.updatedAt;
    if (knownAt != null && latestAt != null && latestAt.isBefore(knownAt)) {
      return;
    }
    setState(() {
      _editing = latest;
      for (final field in DeviceField.values) {
        final value = field.of(latest) ?? '';
        if (value == (field.of(known) ?? '')) continue;
        if (_touched.contains(field)) {
          _moved.add(field);
        } else {
          _controllers[field]!.value = TextEditingValue(
            text: value,
            selection: TextSelection.collapsed(offset: value.length),
          );
        }
      }
    });
  }

  /// Whether what the last GUARDAR sent is what the backend holds now.
  bool get _isSentStored => _sent.entries.every(
    (entry) => (_stored(entry.key) ?? '').trim() == entry.value,
  );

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
    _changes?.cancel();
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
      _sent = changedDeviceFields(device, _typed);
      cubit.edit(device, _typed);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<DeviceChangeCubit, DeviceChangeState>(
      listener: (context, state) {
        if (state case DeviceChangeFailed(:final failure, :final reading)) {
          switch (reading) {
            case DeviceReadingNotAsked():
              handleSessionFailure(context, failure);
            case DeviceReadingFailed(:final failure):
              handleSessionFailure(context, failure);
            case DeviceReadingDone(:final device):
              _follow(device);
            case DeviceReadingInProgress() || DeviceReadingNotListed():
          }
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
    final reading = state is DeviceChangeFailed ? state.reading : null;
    final isReading = reading is DeviceReadingInProgress;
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
          onChanged: (text) => _onTyped(field, text),
          onSubmitted: (_) => isReading ? null : _submit(),
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            labelText: field.label,
            errorText: field.validate(value.text, stored: _stored(field)),
            errorMaxLines: 2,
            helperText: _helperOf(field, value.text, reading),
            helperMaxLines: 4,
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
            child: Text(
              reading is DeviceReadingDone && _isSentStored
                  ? 'CERRAR'
                  : 'CANCELAR',
            ),
          ),
          ListenableBuilder(
            listenable: Listenable.merge(_controllers.values),
            builder: (context, _) => FilledButton(
              key: const Key('device_form_submit'),
              onPressed: isSaving || isReading || !_canSubmit ? null : _submit,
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
            // Said when it appears and when the read ends: focus is elsewhere.
            Semantics(
              liveRegion: true,
              child: ConsoleBanner(
                key: const Key('device_form_error'),
                message: isOutcomeUnknown
                    ? '${failure.message} ${_unknownOutcome(state.reading)}'
                    : failure.message,
                isError: true,
              ),
            ),
            if (_isEdit && isOutcomeUnknown) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('device_form_read_current'),
                  onPressed: isReading
                      ? null
                      : () => context.read<DeviceChangeCubit>().readCurrent(
                          _editing!.id,
                        ),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('CONSULTAR EL VALOR ACTUAL'),
                ),
              ),
            ],
            const SizedBox(height: 16),
          ],
          const SizedBox(height: 4),
          field(DeviceField.deviceName, autofocus: true),
          field(DeviceField.alias),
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

  /// What helps to decide about [field]: what the server has, when it is not
  /// what is written and the difference is not the administrator's doing alone.
  String? _helperOf(DeviceField field, String text, DeviceReading? reading) {
    final stored = _stored(field)?.trim() ?? '';
    final isAlias = field == DeviceField.alias;
    if (_touched.contains(field) &&
        text.trim() != stored &&
        (_moved.contains(field) || reading is DeviceReadingDone)) {
      final value = stored.isNotEmpty
          ? stored
          : isAlias
          ? 'sin alias'
          : 'sin dato';
      return 'Valor actual en el servidor: $value';
    }
    if (!isAlias) return null;
    return text.trim().isEmpty && stored.isNotEmpty
        ? 'Al guardar se quitará el alias.'
        : 'Opcional. Es el nombre que usa el cliente para la tablet, y también '
              'se puede cambiar desde ella.';
  }

  /// `POST /devices` is not idempotent: sent twice, it creates two devices. A
  /// `PATCH` is, but it may arrive late, or land on a newer change of the
  /// tablet: a read says what there is, never what is still to come.
  String _unknownOutcome(DeviceReading reading) => _isEdit
      ? 'No se sabe si los cambios se guardaron. ${switch (reading) {
          DeviceReadingNotAsked() || DeviceReadingInProgress() => 'Consultando el valor actual...',
          DeviceReadingDone() when _isSentStored => 'Al consultar, el servidor ya tenía lo que enviaste.',
          DeviceReadingDone() => 'Al consultar, el servidor no tenía lo que enviaste: debajo de cada '
              'campo está su valor actual. $_lateRequest',
          DeviceReadingNotListed() => 'Al consultar, el dispositivo ya no figuraba en el listado.',
          DeviceReadingFailed() => 'Tampoco se pudo consultar el valor actual. $_lateRequest',
        }}'
      : 'No se sabe si el dispositivo llegó a crearse: revisa el listado antes '
            'de volver a intentarlo, o podrías crearlo dos veces.';

  static const String _lateRequest =
      'Lo que enviaste todavía podría llegar con demora y aplicarse después. '
      'No se vuelve a enviar solo: revisa antes de guardar otra vez.';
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
        if (device.alias != null) ...[
          DeviceAliasLabel(device.alias!),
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
