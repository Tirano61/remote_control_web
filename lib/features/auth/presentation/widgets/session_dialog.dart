import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../bloc/user_session/user_session_bloc.dart';

/// A dialog that belongs to the signed-in user. Every dialog of the console is
/// opened through here.
///
/// The application removes it when the session ends, and its future completes
/// with `null` as if it had been closed. What this adds are the two moments that
/// leaves open: a dialog asked for when the session is already over never opens,
/// and one that was fading out stops showing what it showed.
///
/// [barrierDismissible] is `false` by default: most of these dialogs hold
/// something a stray click would lose.
Future<T?> showSessionDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = false,
}) {
  final session = context.read<UserSessionBloc>().state;
  if (session is! UserSessionAuthenticated) return Future<T?>.value();
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (context) => BlocBuilder<UserSessionBloc, UserSessionState>(
      builder: (context, state) => leavesSessionBehind(session, state)
          ? const SizedBox.shrink()
          : builder(context),
    ),
  );
}

/// What a failed operation may say about the session itself.
///
/// * `401`: it is over, the way every list of the console ends it.
/// * `403`: it is not — but an account that lost a role looks like this, so the
///   backend is asked who the user is now. If nothing changed, nothing happens.
void handleSessionFailure(BuildContext context, Failure? failure) {
  final session = context.read<UserSessionBloc>();
  switch (failure) {
    case AuthFailure():
      session.add(const UserSessionInvalidated());
    case ForbiddenFailure():
      session.add(const UserSessionVerificationRequested());
    default:
  }
}
