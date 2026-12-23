import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../tool/help/guide_markdown.dart';

/// The manual of the repository and the one of the console are the same text.
void main() {
  test('docs/DEVICE_ONBOARDING_GUIDE.md says what the console says', () {
    final document = File(
      guideDocumentPath,
    ).readAsStringSync().replaceAll('\r\n', '\n');

    expect(
      generatedPartOf(document),
      renderHelpMarkdown(),
      reason:
          'The help changed and the document did not: run '
          'dart run tool/help/sync_guide_doc.dart',
    );
  });

  test('the generated part is written between the markers only', () {
    const document = 'before\n$beginMarker\n\nold\n\n$endMarker\nafter\n';
    final updated = replaceGeneratedPart(document, 'new');

    expect(updated, 'before\n$beginMarker\n\nnew\n\n$endMarker\nafter\n');
    expect(generatedPartOf(updated), 'new');
    expect(
      () => replaceGeneratedPart('no markers', 'new'),
      throwsFormatException,
    );
  });

  test('every guide and every step is in the document', () {
    final markdown = renderHelpMarkdown();
    for (final heading in [
      '## Agregar una balanza nueva',
      '### Paso 1. Preparar la tablet',
      '### Paso 7. Finalizar la prueba',
      '## Re-enrolar una tablet',
      '### Antes de empezar',
      '## Eliminar una balanza',
      '### Balanzas duplicadas',
      '## Solución de problemas',
      '### No aparece el video',
      '*Tipo de problema: Consentimiento de captura.*',
      '> **Requiere administrador.**',
      '- **Técnico:**',
    ]) {
      expect(markdown, contains(heading));
    }
  });
}
