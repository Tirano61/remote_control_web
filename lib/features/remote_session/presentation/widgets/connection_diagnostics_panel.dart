import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../technician_realtime/presentation/bloc/signaling_join/signaling_join_bloc.dart';
import '../../../technician_realtime/presentation/bloc/technician_realtime/technician_realtime_bloc.dart';
import '../../../webrtc/presentation/bloc/webrtc_session/webrtc_session_bloc.dart';
import '../../../webrtc/presentation/bloc/webrtc_transport/webrtc_transport_cubit.dart';
import '../bloc/remote_transmission/remote_transmission_cubit.dart';
import '../format/transport_labels.dart';

/// Said when a connection was tried and did not work.
const String kWebRtcTransportFailedNotice =
    'No fue posible establecer el transporte WebRTC.';

/// "Conexión WebRTC": how the assistance on screen is connected, for a
/// technician who wants to know why it is slow or does not work.
///
/// Closed until it is opened. Four facts that fail independently are told
/// apart, each one from where it is really known:
///
/// ```text
/// Transporte      the pair ICE selected, from getStats()
/// Señalización    this browser's socket and room
/// Video           a picture is really painted
/// Control remoto  what the console allows right now
/// ```
///
/// A transport that works proves none of the other three. The browser is only
/// asked while this is open and on screen: not with the panel closed, another
/// view in front, the tab hidden or no connection. Nothing reads what it says.
class ConnectionDiagnosticsPanel extends StatefulWidget {
  const ConnectionDiagnosticsPanel({required this.remoteSessionId, super.key});

  final String remoteSessionId;

  @override
  State<ConnectionDiagnosticsPanel> createState() =>
      _ConnectionDiagnosticsPanelState();
}

class _ConnectionDiagnosticsPanelState extends State<ConnectionDiagnosticsPanel>
    with WidgetsBindingObserver {
  late final WebRtcTransportCubit _transport;
  bool _isOpen = false;
  bool _isTabVisible = true;
  bool _isViewVisible = true;

  @override
  void initState() {
    super.initState();
    _transport = WebRtcTransportCubit(
      remoteSessionId: widget.remoteSessionId,
      webRtcSessionBloc: context.read<WebRtcSessionBloc>(),
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // PANEL, FICHA and HISTORIAL stay in the tree: only one of them is seen.
    _isViewVisible = Visibility.of(context);
    _watchIfSeen();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // `inactive` is a window without focus, still in view.
    _isTabVisible =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    _watchIfSeen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _transport.close();
    super.dispose();
  }

  void _watchIfSeen() =>
      _transport.watch(isVisible: _isOpen && _isViewVisible && _isTabVisible);

  void _toggle() {
    setState(() => _isOpen = !_isOpen);
    _watchIfSeen();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          key: const Key('connection_diagnostics_toggle'),
          onPressed: _toggle,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            visualDensity: VisualDensity.compact,
            foregroundColor: theme.colorScheme.onSurfaceVariant,
          ),
          icon: Icon(_isOpen ? Icons.expand_less : Icons.expand_more, size: 18),
          label: const Text('Conexión WebRTC'),
        ),
        if (_isOpen)
          Padding(
            padding: const EdgeInsets.only(left: 26, top: 2),
            child: BlocProvider.value(
              value: _transport,
              child: _Diagnostics(remoteSessionId: widget.remoteSessionId),
            ),
          ),
      ],
    );
  }
}

class _Diagnostics extends StatelessWidget {
  const _Diagnostics({required this.remoteSessionId});

  final String remoteSessionId;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<WebRtcSessionBloc>().state;
    final transport = context.watch<WebRtcTransportCubit>().state;
    final isRecovering = context
        .watch<RemoteTransmissionCubit>()
        .state
        .isNoticeFor(remoteSessionId);
    final isSignaling =
        context.watch<TechnicianRealtimeBloc>().state.isConnected &&
        context.watch<SignalingJoinBloc>().state is SignalingJoined;
    // A WebRTC state about another session says nothing about this one.
    final webRtc = session.remoteSessionId == remoteSessionId
        ? session
        : const WebRtcIdle();

    final protocol = transport.protocol;
    final roundTripTime = transport.roundTripTime;
    final bitsPerSecond = transport.bitsPerSecond;
    final packetLoss = transport.packetLoss;

    return Column(
      key: const Key('connection_diagnostics'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Fact(
          id: 'state',
          label: 'Estado',
          value: _stateLabel(webRtc, isRecovering: isRecovering),
        ),
        _Fact(
          id: 'route',
          label: 'Transporte',
          value: transportRouteLabel(transport.route),
        ),
        if (protocol != null)
          _Fact(
            id: 'protocol',
            label: 'Protocolo',
            value: transportProtocolLabel(protocol),
          ),
        if (roundTripTime != null)
          _Fact(
            id: 'rtt',
            label: 'RTT',
            value: roundTripTimeLabel(roundTripTime),
          ),
        if (bitsPerSecond != null)
          _Fact(
            id: 'bitrate',
            label: 'Bitrate recibido',
            value: bitrateLabel(bitsPerSecond),
          ),
        if (packetLoss != null)
          _Fact(
            id: 'loss',
            label: 'Paquetes perdidos',
            value: packetLossLabel(packetLoss),
          ),
        _Fact(
          id: 'signaling',
          label: 'Señalización',
          value: isSignaling ? 'Conectada' : 'Sin conexión',
        ),
        _Fact(
          id: 'video',
          label: 'Video',
          value: webRtc.remoteControl.isPictureDisplayed
              ? 'Con imagen'
              : webRtc.hasRemoteVideo
              ? 'Esperando la primera imagen'
              : 'Sin video',
        ),
        _Fact(
          id: 'control',
          label: 'Control remoto',
          value: webRtc.canSendRemoteNavigation
              ? 'Habilitado'
              : 'No habilitado',
        ),
      ],
    );
  }

  static String _stateLabel(
    WebRtcSessionState state, {
    required bool isRecovering,
  }) => switch (state) {
    WebRtcConnected() => 'Conectado',
    WebRtcInterrupted() => 'Recuperando',
    WebRtcFailed(isRecoveryScheduled: true) => 'Recuperando',
    WebRtcFailed(lacksIceConfiguration: true) =>
      'Error. No se pudo obtener la configuración de red.',
    WebRtcFailed() => 'Error. $kWebRtcTransportFailedNotice',
    WebRtcNegotiation() =>
      isRecovering || state.hasStalled ? 'Recuperando' : 'Conectando',
    WebRtcIdle() || WebRtcClosed() => 'Sin conexión',
  };
}

class _Fact extends StatelessWidget {
  const _Fact({required this.id, required this.label, required this.value});

  final String id;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Text.rich(
        key: Key('connection_diagnostics_$id'),
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
            TextSpan(text: value),
          ],
        ),
        style: theme.textTheme.bodySmall,
      ),
    );
  }
}
