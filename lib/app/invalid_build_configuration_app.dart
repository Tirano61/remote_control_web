import 'package:flutter/material.dart';

/// What a build with unusable defines shows instead of the console.
///
/// It replaces the whole application: no login form, no request, no socket.
/// The problems name defines and are meant for whoever built and deployed the
/// bundle; a technician who sees this can only report it.
class InvalidBuildConfigurationApp extends StatelessWidget {
  const InvalidBuildConfigurationApp({required this.problems, super.key});

  final List<String> problems;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Remote Control — Panel técnico',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1B6FF3)),
      ),
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Builder(
                builder: (context) {
                  final theme = Theme.of(context);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.build_circle_outlined,
                        size: 48,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Esta versión del panel está mal compilada',
                        style: theme.textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'No se conectó con ningún servidor. Avisá a quien '
                        'administra el panel: hay que compilarlo y '
                        'desplegarlo de nuevo.',
                      ),
                      const SizedBox(height: 16),
                      for (final problem in problems)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            '• $problem',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
