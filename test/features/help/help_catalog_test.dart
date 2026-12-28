import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/device_field.dart';
import 'package:remote_control_web/features/help/data/help_catalog.dart';
import 'package:remote_control_web/features/help/domain/entities/help_guide.dart';

/// Every piece of text of the help, with where it is.
Iterable<({String where, String text})> helpTexts() sync* {
  final permissions = HelpCatalog.permissions;
  yield (where: 'permissions', text: permissions.administrator);
  yield (where: 'permissions', text: permissions.technician);
  yield (where: 'administrator only', text: AdministratorOnlySection.label);
  yield (
    where: 'administrator only',
    text: AdministratorOnlySection.technicianNote,
  );
  for (final guide in HelpCatalog.guides) {
    yield (where: guide.title, text: guide.title);
    yield (where: guide.title, text: guide.summary);
    yield* blockTexts(guide.title, guide.intro);
    for (final section in guide.sections) {
      final where = '${guide.title} / ${section.title}';
      yield (where: where, text: section.title);
      yield* blockTexts(where, section.blocks);
    }
  }
}

Iterable<({String where, String text})> blockTexts(
  String where,
  List<HelpBlock> blocks,
) sync* {
  for (final block in blocks) {
    switch (block) {
      case HelpParagraph(:final text) || HelpCallout(:final text):
        yield (where: where, text: text);
      case HelpSteps(:final items) || HelpBullets(:final items):
        for (final item in items) {
          yield (where: where, text: item);
        }
      case HelpDefinitions(:final items):
        for (final item in items) {
          yield (where: where, text: item.term);
          yield (where: where, text: item.description);
        }
      case HelpRoleNote(:final administrator, :final technician):
        yield (where: where, text: administrator);
        yield (where: where, text: technician);
      case HelpImage(:final caption, :final description):
        yield (where: where, text: caption);
        yield (where: where, text: description);
    }
  }
}

/// What the text marks as `**bold**`.
Iterable<String> boldNames(String text) =>
    RegExp(r'\*\*(.+?)\*\*').allMatches(text).map((match) => match.group(1)!);

String allText(HelpGuide guide) => blockTexts(guide.title, [
  ...guide.intro,
  for (final section in guide.sections) ...section.blocks,
]).map((entry) => entry.text).join('\n');

/// Names the guides quote from the Android application, checked by hand
/// against `remote_control_device` `main` (`0ffa422`), which this repository
/// cannot read in CI. A new one has to be checked there before it is added.
const Set<String> androidNames = {
  // android/app/src/{production,development}/res/values/strings.xml
  'Asistencia remota',
  'DEV Asistencia remota',
  // android/app/src/{main,development}/res/values/strings.xml
  'Control remoto de asistencia',
  'DEV Control remoto de asistencia',
  'DEV',
  // lib/features/device/presentation/pages/enrollment_page.dart
  'Activar dispositivo',
  'Identificador del dispositivo',
  'Código de activación',
  'Activar',
  'Cancelar',
  // lib/features/device/presentation/pages/ready_page.dart (labels in capitals)
  'NOMBRE',
  // lib/features/device/presentation/widgets/device_name_section.dart
  'Nombre de la tablet',
  'DISPOSITIVO',
  'CONEXIÓN',
  'Conectado',
  'Conectando...',
  // lib/features/device/presentation/pages/credential_refused_page.dart
  'Autenticación rechazada',
  'Reintentar',
  'Activar de nuevo',
  // lib/features/support/presentation/widgets/support_panel.dart
  'SOLICITAR ASISTENCIA',
  'Asistencia técnica',
  '¿Desea permitir la asistencia?',
  'PERMITIR',
  // lib/features/remote_session/presentation/widgets/remote_session_panel.dart
  'FINALIZAR ASISTENCIA',
  'Asistencia finalizada',
  'Pantalla:',
  'Pantalla: compartiendo',
  // The launcher name of development builds before DEVICE Prompt 50, still on
  // the T10A on 2026-12-22.
  'remote_control_device',
  // lib/features/remote_control/presentation/widgets/remote_control_status.dart
  'Control remoto:',
  'Control remoto: requiere habilitar accesibilidad',
  'Control remoto: habilitado',
  'HABILITAR CONTROL REMOTO',
};

/// Android's own screens, as a T10A with Android 16 in Spanish shows them on
/// 2026-12-22 (the screenshots of assets/help). Other manufacturers word them
/// differently, which the guide says.
const Set<String> androidSystemNames = {
  'Configuración',
  'Accesibilidad',
  'Apps descargadas',
  'Usar Control remoto de asistencia',
  '¿Deseas permitir que Control remoto de asistencia tenga el control total '
      'del dispositivo?',
  'Permitir',
  'Rechazar',
};

/// Bold that is emphasis, not a name.
const Set<String> emphasis = {
  'administradora',
  'técnico',
  '30 minutos',
  'una sola vez',
};

/// Every string literal of the console outside the help, in lower case, with
/// the literals split over several lines put back together.
String consoleLiterals() {
  final buffer = StringBuffer();
  final literal = RegExp(r"'((?:[^'\\\n]|\\.)*)'");
  for (final entity in Directory('lib').listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final path = entity.path.replaceAll(r'\', '/');
    if (path.startsWith('lib/features/help/')) continue;
    final source = entity
        .readAsStringSync()
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r"'\s*\n\s*'"), '');
    for (final match in literal.allMatches(source)) {
      buffer.writeln(match.group(1)!.replaceAll(r"\'", "'").toLowerCase());
    }
  }
  return buffer.toString();
}

/// Every screenshot of the guides.
List<HelpImage> helpImages() => [
  for (final guide in HelpCatalog.guides)
    for (final section in guide.sections)
      ...[...guide.intro, ...section.blocks].whereType<HelpImage>(),
];

/// Width and height of a WebP file, from its header.
(int, int) webpSize(List<int> bytes) {
  String tag(int at) => String.fromCharCodes(bytes.sublist(at, at + 4));
  int little(int at, int length) {
    var value = 0;
    for (var i = length - 1; i >= 0; i--) {
      value = value * 256 + bytes[at + i];
    }
    return value;
  }

  expect(tag(0), 'RIFF');
  expect(tag(8), 'WEBP');
  return switch (tag(12)) {
    'VP8 ' => (little(26, 2) & 0x3fff, little(28, 2) & 0x3fff),
    'VP8L' => (
      (little(21, 4) & 0x3fff) + 1,
      ((little(21, 4) >> 14) & 0x3fff) + 1,
    ),
    'VP8X' => (little(24, 3) + 1, little(27, 3) + 1),
    final other => throw StateError('not a WebP chunk: $other'),
  };
}

void main() {
  group('screenshots', () {
    test('every one is a file of assets/help with its real size', () {
      final images = helpImages();
      expect(images, isNotEmpty);
      for (final image in images) {
        expect(image.asset, startsWith('assets/help/'), reason: image.asset);
        final file = File(image.asset);
        expect(file.existsSync(), isTrue, reason: image.asset);
        expect(webpSize(file.readAsBytesSync()), (
          image.width,
          image.height,
        ), reason: image.asset);
      }
    });

    test('no file of assets/help is left unused, nor used twice', () {
      final used = helpImages().map((image) => image.asset).toList();
      final files = Directory('assets/help')
          .listSync()
          .whereType<File>()
          .map((file) => 'assets/help/${file.uri.pathSegments.last}')
          .toSet();
      expect(used.toSet(), files);
      expect(used.length, used.toSet().length);
    });

    test('names the server accepts, and light files', () {
      // infra/web/ci/check-bundle.sh refuses any other name.
      final name = RegExp(r'^[a-z0-9-]+\.webp$');
      var total = 0;
      for (final image in helpImages()) {
        final file = File(image.asset);
        expect(name.hasMatch(file.uri.pathSegments.last), isTrue);
        final size = file.lengthSync();
        expect(size, lessThan(60 * 1024), reason: image.asset);
        total += size;
      }
      // Downloaded when a guide is shown: keep the help light.
      expect(total, lessThan(500 * 1024));
    });

    test('the bundle declares them', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('    - assets/help/'));
    });

    test('accessibility, step by step, with the screens of the tablet', () {
      final section = HelpCatalog.addScale.sections[4];
      expect(section.title, 'Habilitar accesibilidad');
      expect(
        section.blocks.whereType<HelpImage>().map((image) => image.asset),
        [
          'assets/help/tablet-configuracion.webp',
          'assets/help/tablet-accesibilidad.webp',
          'assets/help/tablet-servicio.webp',
          'assets/help/tablet-aviso.webp',
        ],
      );
      // The numbers of the steps go on across the screenshots.
      expect(
        section.blocks.whereType<HelpSteps>().map((steps) => steps.start),
        [1, 2, 3, 4, 5],
      );
    });
  });

  group('catalog', () {
    test('four guides, each once, starting with adding a scale', () {
      expect(HelpCatalog.guides.map((guide) => guide.id), [
        HelpGuideId.addScale,
        HelpGuideId.reEnrollTablet,
        HelpGuideId.removeScale,
        HelpGuideId.troubleshooting,
      ]);
      expect(
        HelpCatalog.guides.map((guide) => guide.id).toSet(),
        HelpGuideId.values.toSet(),
      );
      for (final id in HelpGuideId.values) {
        expect(HelpCatalog.guide(id).id, id);
      }
    });

    test('adding a scale: the seven steps, in order', () {
      const guide = HelpCatalog.addScale;
      expect(guide.title, 'Agregar una balanza nueva');
      expect(guide.numbered, isTrue);
      expect(guide.sections.map((section) => section.title), [
        'Preparar la tablet',
        'Crear el dispositivo en la web',
        'Generar la activación',
        'Activar la tablet',
        'Habilitar accesibilidad',
        'Comprobar desde la web',
        'Finalizar la prueba',
      ]);
    });

    test('only creating, generating codes and deleting need an admin', () {
      final byGuide = {
        for (final guide in HelpCatalog.guides)
          guide.id: [
            for (final section in guide.sections)
              if (section.requiresAdministrator) section.title,
          ],
      };
      expect(byGuide, {
        HelpGuideId.addScale: [
          'Crear el dispositivo en la web',
          'Generar la activación',
        ],
        HelpGuideId.reEnrollTablet: ['Generar el código nuevo'],
        HelpGuideId.removeScale: ['Eliminar el dispositivo'],
        HelpGuideId.troubleshooting: <String>[],
      });
    });

    test('the form fields are the ones of the real form', () {
      final fields = [
        for (final section in HelpCatalog.addScale.sections)
          for (final block in section.blocks)
            if (block is HelpDefinitions && section.requiresAdministrator)
              ...block.items.map((item) => item.term),
      ];
      expect(fields, DeviceField.values.map((field) => field.label).toList());
      // And each one with the limit the backend accepts.
      final definitions = {
        for (final section in HelpCatalog.addScale.sections)
          for (final block in section.blocks)
            if (block is HelpDefinitions)
              for (final item in block.items) item.term: item.description,
      };
      for (final field in DeviceField.values) {
        expect(
          definitions[field.label]!.toLowerCase(),
          contains('hasta ${field.maxLength} caracteres'),
          reason: field.label,
        );
      }
    });

    test('the code: 30 minutes, once, and invalidated by a newer one', () {
      final text = allText(HelpCatalog.addScale);
      expect(text, contains('Dura **30 minutos**'));
      expect(text, contains('Sirve **una sola vez**'));
      expect(text, contains('Generar otro código invalida el anterior'));
      expect(text, contains('5 intentos fallidos'));
      expect(
        text,
        contains('Sólo se puede generar para un dispositivo habilitado'),
      );
    });

    test('re-enrolling warns before the steps that can cut an assistance', () {
      const guide = HelpCatalog.reEnrollTablet;
      final titles = guide.sections.map((section) => section.title).toList();
      final warning = titles.indexOf('Antes de empezar');
      expect(warning, greaterThanOrEqualTo(0));
      expect(warning, lessThan(titles.indexOf('Generar el código nuevo')));
      expect(
        warning,
        lessThan(titles.indexOf('Activar la tablet con el código nuevo')),
      );
      final first = guide.sections[warning].blocks.first;
      expect(first, isA<HelpCallout>());
      expect((first as HelpCallout).kind, HelpCalloutKind.warning);

      final text = allText(guide);
      expect(text, contains('Los códigos pendientes de ese dispositivo'));
      expect(text, contains('revoca la credencial'));
      expect(text, contains('finaliza la asistencia abierta'));
      expect(text, contains('**Activar de nuevo**'));
    });

    test('deleting: when to delete, re-enroll or disable, and the '
        'duplicates, before the steps', () {
      const guide = HelpCatalog.removeScale;
      expect(guide.title, 'Eliminar una balanza');
      expect(guide.numbered, isFalse);
      final titles = guide.sections.map((section) => section.title).toList();
      expect(titles, [
        'Eliminar, re-enrolar o deshabilitar',
        'Balanzas duplicadas',
        'Antes de eliminar',
        'Eliminar el dispositivo',
        'Si no se puede eliminar',
      ]);
      // The choice comes first: the three of them, each with when.
      final choice = guide.sections.first.blocks.single as HelpDefinitions;
      expect(choice.items.map((item) => item.term), [
        'Re-enrolar',
        'Deshabilitar',
        'Eliminar',
      ]);
      expect(choice.items.last.description, contains('se registró dos veces'));
      // It is final, and says so before anything else.
      expect(
        guide.intro.whereType<HelpCallout>().single.kind,
        HelpCalloutKind.warning,
      );

      final text = allText(guide);
      // The duplicates: keep one, move the tablet first, then delete.
      final duplicates = allText(
        HelpGuide(
          id: guide.id,
          title: '',
          summary: '',
          sections: [guide.sections[1]],
        ),
      );
      expect(duplicates, contains('Decide cuál se queda'));
      expect(
        duplicates.indexOf('actívala primero en la que se queda'),
        lessThan(duplicates.indexOf('Elimina la otra')),
      );
      expect(duplicates, contains('**Activar de nuevo**'));
      // What the contract says the backend does, and what it refuses.
      for (final fact in [
        'no se puede restaurar',
        'su identificador no se vuelve a usar',
        'asistencia en curso',
        'solicitudes de asistencia abiertas se cancelan',
        'Su historial se conserva',
        '**ELIMINAR DISPOSITIVO**',
        '**COMPROBAR DE NUEVO**',
        '**REPETIR ELIMINACIÓN**',
      ]) {
        expect(text, contains(fact), reason: fact);
      }
    });

    test('the other guides send a duplicate there, and never say that a '
        'device cannot be deleted', () {
      for (final guide in [HelpCatalog.addScale, HelpCatalog.reEnrollTablet]) {
        final text = allText(guide);
        expect(text, contains('**Eliminar una balanza**'), reason: guide.title);
        expect(text, isNot(contains('no permite eliminar')));
      }
      expect(allText(HelpCatalog.troubleshooting), contains('fue eliminado'));
    });

    test('troubleshooting answers the ten problems, each of one kind', () {
      final sections = HelpCatalog.troubleshooting.sections;
      expect(
        {for (final section in sections) section.title: section.category},
        {
          'La tablet no tiene Internet': HelpCategory.connection,
          'El dispositivo aparece Offline': HelpCategory.connection,
          'Falta una aplicación, o la lista está desactualizada':
              HelpCategory.connection,
          'El código de activación venció': HelpCategory.enrollment,
          'El código ya se usó o no es válido': HelpCategory.enrollment,
          'La aplicación sigue mostrando Activar dispositivo':
              HelpCategory.enrollment,
          'La tablet se conecta, pero no permite control remoto':
              HelpCategory.accessibility,
          'No aparece el video': HelpCategory.captureConsent,
          'El alias no es el que esperaba': HelpCategory.permissions,
          'El técnico no encuentra ADMINISTRACIÓN': HelpCategory.permissions,
        },
      );
    });

    test(
      'the applications: a dated report, and no information is not absence',
      () {
        final text = allText(HelpCatalog.troubleshooting);
        expect(text, contains('No es información en tiempo real'));
        expect(text, contains('puede haber cambiado desde entonces'));
        expect(text, contains('No quiere decir que no estén instaladas'));
        expect(text, contains('No hace que la tablet compruebe otra vez'));
      },
    );

    test('the alias: who changes it, and what a lost answer means', () {
      final text = allText(HelpCatalog.troubleshooting);
      expect(text, contains('Un técnico puede verlo, pero no editarlo'));
      expect(text, contains('no los que tenía durante cada asistencia'));
      expect(text, contains('todavía podría llegar con demora'));
    });

    test('the help never suggests changing roles from the console', () {
      // The API cannot change the roles of an existing account
      // (docs/USER_ADMINISTRATION.md).
      final text = allText(HelpCatalog.troubleshooting);
      expect(text, contains('no se pueden cambiar los roles'));
      expect(text, isNot(contains('asigne el rol')));
    });
  });

  group('text', () {
    test('every ** is paired', () {
      for (final entry in helpTexts()) {
        expect(
          '**'.allMatches(entry.text).length.isEven,
          isTrue,
          reason: '${entry.where}: ${entry.text}',
        );
      }
    });

    test('names of definitions carry no marks of their own', () {
      for (final guide in HelpCatalog.guides) {
        for (final section in guide.sections) {
          for (final block in section.blocks.whereType<HelpDefinitions>()) {
            for (final item in block.items) {
              expect(item.term, isNot(contains('**')), reason: item.term);
            }
          }
        }
      }
    });

    test('only characters the console font has', () {
      // Outside Latin-1, Flutter Web may download a fallback font to draw a
      // character: opening the help would then reach the network.
      bool drawable(int rune) =>
          (rune >= 0x20 && rune <= 0x7E) ||
          (rune >= 0xA1 && rune <= 0xFF) ||
          rune == 0x2014;
      for (final entry in helpTexts()) {
        final odd = entry.text.runes.where((rune) => !drawable(rune));
        expect(
          odd.map(String.fromCharCode).toList(),
          isEmpty,
          reason: '${entry.where}: ${entry.text}',
        );
      }
    });

    test('no activation code nor credential, only fictitious examples', () {
      for (final entry in helpTexts()) {
        // Six digits in a row would look like a real code.
        expect(
          RegExp(r'\d{6}').hasMatch(entry.text),
          isFalse,
          reason: entry.text,
        );
        // The only identifier shown is the placeholder.
        for (final match in RegExp(
          r'\d{3}-\d{3}-\d{3}',
        ).allMatches(entry.text)) {
          expect(match.group(0), '000-000-000', reason: entry.text);
        }
        expect(entry.text.toLowerCase(), isNot(contains('http')));
        expect(entry.text, isNot(contains('@')));
      }
    });

    test('every name in bold is one the console or the tablet shows', () {
      final literals = consoleLiterals();
      final guideTitles = HelpCatalog.guides.map((guide) => guide.title);
      final unknown = <String>{};
      for (final entry in helpTexts()) {
        for (final name in boldNames(entry.text)) {
          final known =
              androidNames.contains(name) ||
              androidSystemNames.contains(name) ||
              emphasis.contains(name) ||
              guideTitles.contains(name) ||
              literals.contains(name.toLowerCase());
          if (!known) unknown.add(name);
        }
      }
      expect(unknown, isEmpty);
    });
  });
}
