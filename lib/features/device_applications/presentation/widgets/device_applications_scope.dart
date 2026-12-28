import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../auth/presentation/widgets/session_dialog.dart';
import '../bloc/device_applications/device_applications_cubit.dart';

/// Gives [child] the inventory of one device, and the session its due: a `401`
/// ends it and a `403` has the user's roles checked, like everywhere else.
///
/// The cubit is created with the scope and closed with it.
class DeviceApplicationsScope extends StatelessWidget {
  const DeviceApplicationsScope({
    required this.createCubit,
    required this.child,
    super.key,
  });

  final DeviceApplicationsCubit Function() createCubit;
  final Widget child;

  @override
  Widget build(BuildContext context) => BlocProvider<DeviceApplicationsCubit>(
    create: (_) => createCubit(),
    child: BlocListener<DeviceApplicationsCubit, DeviceApplicationsViewState>(
      // Also when the same failure comes again: each one is an answer.
      listenWhen: (previous, current) =>
          previous.isLoading && !current.isLoading && current.failure != null,
      listener: (context, state) =>
          handleSessionFailure(context, state.failure),
      child: child,
    ),
  );
}
