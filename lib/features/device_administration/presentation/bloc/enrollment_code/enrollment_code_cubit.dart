import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/error/failure.dart';
import '../../../../../core/error/operation_outcome.dart';
import '../../../../../core/error/result.dart';
import '../../../../../core/time/monotonic_clock.dart';
import '../../../domain/entities/enrollment_code.dart';
import '../../../domain/services/enrollment_code_validity.dart';
import '../../../domain/usecases/issue_enrollment_code.dart';

part 'enrollment_code_state.dart';

/// Holds one activation code for as long as its dialog is open.
///
/// The code is only ever in [state], so it is gone from the console as soon as
/// it expires, the dialog closes or the session ends: each of the three replaces
/// the state. An answer that arrives after the dialog closed is discarded.
///
/// The one-second tick only updates the time left; it makes no request.
class EnrollmentCodeCubit extends Cubit<EnrollmentCodeState> {
  EnrollmentCodeCubit({
    required String deviceId,
    required IssueEnrollmentCode issueEnrollmentCode,
    required void Function() onDevicesChanged,
    DateTime Function() now = DateTime.now,
    MonotonicClock monotonicClock = systemMonotonicClock,
  }) : _deviceId = deviceId,
       _issueEnrollmentCode = issueEnrollmentCode,
       _onDevicesChanged = onDevicesChanged,
       _now = now,
       _monotonicClock = monotonicClock,
       super(const EnrollmentCodeNotRequested());

  final String _deviceId;
  final IssueEnrollmentCode _issueEnrollmentCode;
  final void Function() _onDevicesChanged;
  final DateTime Function() _now;
  final MonotonicClock _monotonicClock;

  Timer? _ticker;

  /// Asks for a code. Ignored while one is being issued, and while one is on
  /// screen: a new one would silently revoke it.
  Future<void> issue() async {
    if (isClosed ||
        state is EnrollmentCodeIssuing ||
        state is EnrollmentCodeAvailable) {
      return;
    }
    emit(const EnrollmentCodeIssuing());
    final requestedAt = _monotonicClock();
    final result = await _issueEnrollmentCode(deviceId: _deviceId);

    switch (result) {
      case Success<EnrollmentCode>(:final value):
        if (isClosed) return;
        final validity = EnrollmentCodeValidity.of(
          value,
          requestedAt: requestedAt,
          now: _now(),
          monotonicNow: _monotonicClock(),
        );
        _show(value, validity);
        if (state is EnrollmentCodeAvailable) {
          _ticker = Timer.periodic(
            const Duration(seconds: 1),
            (_) => _show(value, validity),
          );
        }
      case Failed<EnrollmentCode>(:final failure):
        // Only the list can say why: the device was disabled, or is gone.
        if (failure.callsForReload) _onDevicesChanged();
        if (!isClosed) emit(EnrollmentCodeFailed(failure));
    }
  }

  void _show(EnrollmentCode code, EnrollmentCodeValidity validity) {
    if (isClosed) return;
    final remaining = validity.remaining(
      now: _now(),
      monotonicNow: _monotonicClock(),
    );
    if (remaining > Duration.zero) {
      emit(EnrollmentCodeAvailable(code: code, remaining: remaining));
      return;
    }
    _stopTicking();
    emit(const EnrollmentCodeExpired());
  }

  void _stopTicking() {
    _ticker?.cancel();
    _ticker = null;
  }

  @override
  Future<void> close() {
    _stopTicking();
    // A closed cubit keeps its last state, so it must not be the code.
    if (!isClosed && state is EnrollmentCodeAvailable) {
      emit(const EnrollmentCodeNotRequested());
    }
    return super.close();
  }
}
