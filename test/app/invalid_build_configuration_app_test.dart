import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/invalid_build_configuration_app.dart';

void main() {
  testWidgets('shows every problem and no way to log in', (tester) async {
    await tester.pumpWidget(
      const InvalidBuildConfigurationApp(
        problems: [
          'Falta BACKEND_BASE_URL: una compilación de producción no tiene '
              'ninguna URL por defecto.',
          'WEBRTC_STUN_URL es una ayuda de desarrollo.',
        ],
      ),
    );

    expect(
      find.text('Esta versión del panel está mal compilada'),
      findsOneWidget,
    );
    expect(find.textContaining('Falta BACKEND_BASE_URL'), findsOneWidget);
    expect(find.textContaining('WEBRTC_STUN_URL'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });
}
