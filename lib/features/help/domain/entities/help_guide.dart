/// The guides of the help centre, as content.
///
/// Plain Dart on purpose: no Flutter import. The console draws them
/// (`features/help/presentation`) and `tool/help/sync_guide_doc.dart` writes the
/// same guides into `docs/DEVICE_ONBOARDING_GUIDE.md`, so the manual in the
/// browser and the one in the repository cannot say different things.
///
/// Text may mark the name of a button, screen or field as `**bold**`: the same
/// notation in Markdown and in the console. Nothing else is interpreted.
library;

/// Which guide. The order of the values is not the order of the menu: that is
/// the order of the catalog.
enum HelpGuideId { addScale, reEnrollTablet, removeScale, troubleshooting }

/// What kind of problem an answer of the troubleshooting guide is about. They
/// are told apart because each one is solved in a different place: the network,
/// the activation, Android's settings, or the user's consent.
enum HelpCategory {
  connection('Conexión'),
  enrollment('Enrolamiento'),
  accessibility('Accesibilidad'),
  captureConsent('Consentimiento de captura'),
  permissions('Permisos de la consola');

  const HelpCategory(this.label);

  final String label;
}

/// One guide: a title, what it is for, and its sections.
class HelpGuide {
  const HelpGuide({
    required this.id,
    required this.title,
    required this.summary,
    required this.sections,
    this.intro = const [],
    this.numbered = true,
  });

  final HelpGuideId id;
  final String title;

  /// One or two sentences: when to read this guide.
  final String summary;

  /// What comes before the first section, such as what is needed.
  final List<HelpBlock> intro;
  final List<HelpSection> sections;

  /// The sections are steps to follow in order (Paso 1, Paso 2...). Otherwise
  /// they are independent answers.
  final bool numbered;
}

/// A step of a guide, or one answer of the troubleshooting guide.
class HelpSection {
  const HelpSection({
    required this.title,
    required this.blocks,
    this.requiresAdministrator = false,
    this.category,
  });

  final String title;
  final List<HelpBlock> blocks;

  /// Only an `admin` can do what this section describes. The guide still shows
  /// it to a `tecnico`, with who has to do it instead: reading it grants
  /// nothing, and the backend refuses the operation to anybody else anyway.
  final bool requiresAdministrator;

  /// For the answers of the troubleshooting guide.
  final HelpCategory? category;
}

/// What every section only an administrator can carry out says, besides its
/// own content.
abstract final class AdministratorOnlySection {
  /// The mark of such a section, for every reader.
  static const String label = 'Requiere administrador';

  /// What a `tecnico` reads in it.
  static const String technicianNote =
      'Este paso requiere una cuenta administradora. Con una cuenta de técnico '
      'no aparece **ADMINISTRACIÓN**: pide a un administrador que lo haga.';
}

/// A piece of a section.
sealed class HelpBlock {
  const HelpBlock();
}

/// A paragraph.
final class HelpParagraph extends HelpBlock {
  const HelpParagraph(this.text);

  final String text;
}

/// Things to do in this order, numbered.
final class HelpSteps extends HelpBlock {
  const HelpSteps(this.items, {this.start = 1});

  final List<String> items;

  /// The number of the first item: a list goes on after a screenshot.
  final int start;
}

/// A list with no order.
final class HelpBullets extends HelpBlock {
  const HelpBullets(this.items);

  final List<String> items;
}

/// A name and what it means: the fields of a form, the messages of a screen,
/// the moments of an operation.
final class HelpDefinitions extends HelpBlock {
  const HelpDefinitions(this.items);

  final List<HelpDefinition> items;
}

class HelpDefinition {
  const HelpDefinition(this.term, this.description);

  final String term;
  final String description;
}

/// How strongly a callout asks for attention.
enum HelpCalloutKind {
  /// Useful to know.
  note('Nota'),

  /// Read it before going on: it can interrupt something or lose data.
  warning('Importante');

  const HelpCalloutKind(this.label);

  final String label;
}

/// A paragraph set apart from the rest.
final class HelpCallout extends HelpBlock {
  const HelpCallout(this.kind, this.text);

  const HelpCallout.note(this.text) : kind = HelpCalloutKind.note;

  const HelpCallout.warning(this.text) : kind = HelpCalloutKind.warning;

  final HelpCalloutKind kind;
  final String text;
}

/// What a screenshot shows, which decides how wide it is drawn.
enum HelpImageKind {
  /// A screen of the tablet, in portrait.
  tablet,

  /// A dialog of the console.
  webDialog,

  /// A page of the console.
  webPage,
}

/// A screenshot of the tablet or of the console.
///
/// It is a file of the application, `assets/help/`, downloaded from the site of
/// the console when the guide is shown: never from the backend. [width] and
/// [height] are its size in pixels, so that the guide does not move while it
/// loads; a test checks them against the file.
final class HelpImage extends HelpBlock {
  const HelpImage({
    required this.asset,
    required this.kind,
    required this.width,
    required this.height,
    required this.caption,
    required this.description,
  });

  /// Path in the bundle, such as `assets/help/tablet-servicio.webp`.
  final String asset;
  final HelpImageKind kind;
  final int width;
  final int height;

  /// Shown under it.
  final String caption;

  /// What it shows, for whoever cannot see it.
  final String description;
}

/// What the reader can do depends on the role of their account.
///
/// The console shows the reader the sentence for their own role; the document
/// in the repository shows both.
final class HelpRoleNote extends HelpBlock {
  const HelpRoleNote({required this.administrator, required this.technician});

  final String administrator;
  final String technician;
}
