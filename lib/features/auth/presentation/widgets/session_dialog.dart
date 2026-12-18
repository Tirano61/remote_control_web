import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/user_session/user_session_bloc.dart';

/// A dialog that belongs to the signed-in user, and goes away with the session.
///
/// `showDialog` puts its route on the navigator of the application, above
/// whatever page is there: on its own it would stay on screen over the login
/// page after a sign out, a `401` or a revocation, with whatever it was showing.
/// This one removes itself at that moment, and its future completes with `null`
/// as if it had been closed.
///
/// [barrierDismissible] is `false` by default: these dialogs hold something a
/// stray click would lose.
Future<T?> showSessionDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = false,
}) => showDialog<T>(
  context: context,
  barrierDismissible: barrierDismissible,
  builder: (context) {
    final route = ModalRoute.of(context);
    return BlocConsumer<UserSessionBloc, UserSessionState>(
      listenWhen: (_, current) => current is! UserSessionAuthenticated,
      listener: (context, _) {
        if (route != null && route.isActive) {
          Navigator.of(context).removeRoute(route);
        }
      },
      // Nothing of the session is painted, not even in the frame in between.
      builder: (context, state) => state is UserSessionAuthenticated
          ? builder(context)
          : const SizedBox.shrink(),
    );
  },
);

/// Ends the session when an operation of a dialog is answered `401`, the way
/// every list of the console does.
void endRejectedSession(BuildContext context) =>
    context.read<UserSessionBloc>().add(const UserSessionInvalidated());
