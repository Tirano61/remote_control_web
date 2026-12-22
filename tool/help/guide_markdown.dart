/// The guides of the console's help, as Markdown.
///
/// `docs/DEVICE_ONBOARDING_GUIDE.md` holds this text between [beginMarker] and
/// [endMarker]: `sync_guide_doc.dart` writes it there, and
/// `test/features/help/help_guide_doc_test.dart` fails while the document says
/// something else than the console.
library;

import 'package:remote_control_web/features/help/data/help_catalog.dart';
import 'package:remote_control_web/features/help/domain/entities/help_guide.dart';

const String guideDocumentPath = 'docs/DEVICE_ONBOARDING_GUIDE.md';

const String beginMarker =
    '<!-- help-guides:begin. Written by tool/help/sync_guide_doc.dart from '
    'lib/features/help/data/help_catalog.dart: do not edit by hand. -->';

const String endMarker = '<!-- help-guides:end -->';

/// Everything the help of the console says, in its order.
String renderHelpMarkdown() {
  final out = StringBuffer();
  final permissions = HelpCatalog.permissions;
  out
    ..writeln('## Permisos según el rol')
    ..writeln()
    ..writeln(
      'La ayuda muestra a cada persona sólo la frase de su rol; aquí están las '
      'dos.',
    )
    ..writeln();
  _roleNote(out, permissions);
  out
    ..writeln(
      'Los pasos marcados **${AdministratorOnlySection.label}** le muestran a '
      'un técnico, además, esta nota: '
      '${AdministratorOnlySection.technicianNote}',
    )
    ..writeln();

  for (final guide in HelpCatalog.guides) {
    out
      ..writeln('## ${guide.title}')
      ..writeln()
      ..writeln(guide.summary)
      ..writeln();
    _blocks(out, guide.intro);
    for (var index = 0; index < guide.sections.length; index++) {
      final section = guide.sections[index];
      out
        ..writeln(
          guide.numbered
              ? '### Paso ${index + 1}. ${section.title}'
              : '### ${section.title}',
        )
        ..writeln();
      if (section.category case final category?) {
        out
          ..writeln('*Tipo de problema: ${category.label}.*')
          ..writeln();
      }
      if (section.requiresAdministrator) {
        out
          ..writeln('> **${AdministratorOnlySection.label}.**')
          ..writeln();
      }
      _blocks(out, section.blocks);
    }
  }
  return out.toString().trimRight();
}

/// [document] with the part between the markers replaced by [generated].
///
/// Throws a [FormatException] when the markers are missing or out of order.
String replaceGeneratedPart(String document, String generated) {
  final begin = document.indexOf(beginMarker);
  final end = document.indexOf(endMarker);
  if (begin < 0 || end < 0 || end < begin) {
    throw const FormatException(
      'The guide document has lost its markers: put them back first.',
    );
  }
  return '${document.substring(0, begin + beginMarker.length)}\n\n'
      '$generated\n\n'
      '${document.substring(end)}';
}

/// The part between the markers of [document], as written there.
String generatedPartOf(String document) {
  final begin = document.indexOf(beginMarker);
  final end = document.indexOf(endMarker);
  if (begin < 0 || end < 0 || end < begin) {
    throw const FormatException('The guide document has lost its markers.');
  }
  return document.substring(begin + beginMarker.length, end).trim();
}

void _blocks(StringBuffer out, List<HelpBlock> blocks) {
  for (final block in blocks) {
    switch (block) {
      case HelpParagraph(:final text):
        out.writeln(text);
      case HelpSteps(:final items, :final start):
        for (var index = 0; index < items.length; index++) {
          out.writeln('${start + index}. ${items[index]}');
        }
      case HelpBullets(:final items):
        for (final item in items) {
          out.writeln('- $item');
        }
      case HelpDefinitions(:final items):
        for (final item in items) {
          out.writeln('- **${item.term}** — ${item.description}');
        }
      case HelpCallout(:final kind, :final text):
        out.writeln('> **${kind.label}:** $text');
      case HelpRoleNote():
        _roleNote(out, block, trailingBlankLine: false);
      // The document is in docs/, the picture in assets/help/.
      case HelpImage(:final asset, :final description, :final caption):
        out
          ..writeln('![$description](../$asset)')
          ..writeln()
          ..writeln('*$caption*');
    }
    out.writeln();
  }
}

void _roleNote(
  StringBuffer out,
  HelpRoleNote note, {
  bool trailingBlankLine = true,
}) {
  out
    ..writeln('- **Administrador:** ${note.administrator}')
    ..writeln('- **Técnico:** ${note.technician}');
  if (trailingBlankLine) out.writeln();
}
