import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../features/auth/presentation/bloc/user_session/user_session_bloc.dart';
import '../features/auth/presentation/pages/auth_gate.dart';
import 'composition_root.dart';
import 'session_routes.dart';

/// Application root.
///
/// Navigation is driven entirely by [UserSessionBloc]: startup check, login,
/// connection error and authenticated console. When a session ends — or becomes
/// somebody else's, or loses a role — nothing of it may stay over the next page:
/// see [leavesSessionBehind].
class RemoteControlApp extends StatefulWidget {
  const RemoteControlApp({required this.dependencies, super.key});

  final AppDependencies dependencies;

  @override
  State<RemoteControlApp> createState() => _RemoteControlAppState();
}

class _RemoteControlAppState extends State<RemoteControlApp> {
  final SessionRoutes _routes = SessionRoutes();
  final GlobalKey<ScaffoldMessengerState> _messenger = GlobalKey();

  void _clearSessionFromScreen() {
    _routes.closeAll();
    _messenger.currentState
      ?..clearSnackBars()
      ..removeCurrentSnackBar();
    // A tab in the background draws no frames: the console would stay built, and
    // its last picture would be the first thing seen on coming back to the tab.
    final scheduler = SchedulerBinding.instance;
    if (!scheduler.framesEnabled) scheduler.scheduleWarmUpFrame();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<UserSessionBloc>(
      create: (_) => widget.dependencies.createUserSessionBloc(),
      child: BlocListener<UserSessionBloc, UserSessionState>(
        listenWhen: leavesSessionBehind,
        listener: (_, _) => _clearSessionFromScreen(),
        child: MaterialApp(
          title: 'Remote Control — Panel técnico',
          debugShowCheckedModeBanner: false,
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          navigatorObservers: [_routes],
          scaffoldMessengerKey: _messenger,
          home: AuthGate(dependencies: widget.dependencies),
        ),
      ),
    );
  }

  ThemeData _theme(Brightness brightness) => ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF1B6FF3),
      brightness: brightness,
    ),
  );
}
