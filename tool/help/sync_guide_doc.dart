/// Writes the guides of the console's help into
/// `docs/DEVICE_ONBOARDING_GUIDE.md`, between its markers.
///
/// ```bash
/// dart run tool/help/sync_guide_doc.dart          # writes the document
/// dart run tool/help/sync_guide_doc.dart --check  # exit 1 if it differs
/// ```
///
/// Run from the root of the repository. Only the part between the markers is
/// touched; what is around it is written by hand.
library;

import 'dart:io';

import 'guide_markdown.dart';

void main(List<String> arguments) {
  final check = arguments.contains('--check');
  final file = File(guideDocumentPath);
  if (!file.existsSync()) {
    stderr.writeln(
      '$guideDocumentPath not found: run from the repository root.',
    );
    exitCode = 2;
    return;
  }
  final document = file.readAsStringSync().replaceAll('\r\n', '\n');
  final generated = renderHelpMarkdown();

  if (check) {
    if (generatedPartOf(document) == generated) {
      stdout.writeln('$guideDocumentPath matches the help of the console.');
    } else {
      stderr.writeln(
        '$guideDocumentPath differs from the help of the console: run '
        'dart run tool/help/sync_guide_doc.dart',
      );
      exitCode = 1;
    }
    return;
  }

  final updated = replaceGeneratedPart(document, generated);
  if (updated == document) {
    stdout.writeln('$guideDocumentPath was already up to date.');
    return;
  }
  file.writeAsStringSync(updated);
  stdout.writeln('$guideDocumentPath updated.');
}
