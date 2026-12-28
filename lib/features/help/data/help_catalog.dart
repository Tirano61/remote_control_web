import '../domain/entities/help_guide.dart';

/// The manual of the console: static content, compiled into the application.
///
/// The text makes no request: it is part of the application. The screenshots
/// are files of the application too (`assets/help/`), downloaded from the site of
/// the console when a guide is shown, never from the backend. Every name in
/// **bold** is the one the console or the Android application shows, taken from
/// their code (`remote_control_device` for the tablet) or, for Android's own
/// screens, from a T10A with Android 16; the rules of the activation code are the
/// ones of `docs/backend/ENDPOINTS.md`.
///
/// `docs/DEVICE_ONBOARDING_GUIDE.md` carries the same text, written from this
/// file by `tool/help/sync_guide_doc.dart`; a test fails while they differ.
/// How to change a guide: that document, "Updating the help".
abstract final class HelpCatalog {
  /// The guides, in the order of the menu. The first one is the one the help
  /// opens on.
  static const List<HelpGuide> guides = [
    addScale,
    reEnrollTablet,
    removeScale,
    troubleshooting,
  ];

  static HelpGuide guide(HelpGuideId id) =>
      guides.firstWhere((guide) => guide.id == id);

  /// What the reader's account can do, at the top of the help.
  static const HelpRoleNote permissions = HelpRoleNote(
    administrator:
        'Tu cuenta es **administradora**: puedes registrar balanzas, generar '
        'códigos de activación, re-enrolar tablets y eliminar balanzas desde '
        '**ADMINISTRACIÓN**, además de atender asistencias.',
    technician:
        'Tu cuenta es de **técnico**: puedes consultar estas guías y atender '
        'asistencias. Crear dispositivos, generar códigos de activación, '
        're-enrolar tablets y eliminar balanzas requiere una cuenta '
        '**administradora**: pide a un administrador que haga esos pasos.',
  );

  // -- Agregar una balanza nueva ----------------------------------------------

  static const HelpGuide addScale = HelpGuide(
    id: HelpGuideId.addScale,
    title: 'Agregar una balanza nueva',
    summary:
        'Cómo registrar una balanza en la consola, activar su tablet Android y '
        'comprobar que está lista para recibir asistencia remota.',
    intro: [
      HelpParagraph('Antes de empezar, ten a mano:'),
      HelpBullets([
        'La tablet Android de la balanza, cargada y con acceso a Internet.',
        'El APK de producción de **Asistencia remota** de Balanzas Hook, que '
            'se distribuye internamente.',
        'Una cuenta **administradora** de esta consola, para los pasos 2 y 3.',
        'Una persona junto a la tablet para los pasos 4 a 7: escribe el '
            'código, habilita la accesibilidad y acepta la asistencia de '
            'prueba.',
      ]),
      HelpCallout.note(
        'Los nombres en negrita son los que aparecen en la consola y en la '
        'tablet. Los ejemplos de nombres y códigos son ficticios. Las capturas '
        'de la consola son de un entorno de prueba; las de la tablet, de una '
        'T10A con Android 16: en otras tablets los menús de Android pueden '
        'verse distintos. Toca una captura para verla más grande.',
      ),
    ],
    sections: [
      HelpSection(
        title: 'Preparar la tablet',
        blocks: [
          HelpSteps([
            'Instala en la tablet el APK de producción de **Asistencia '
                'remota**. Usa sólo el archivo que Balanzas Hook distribuye '
                'internamente.',
            'Comprueba que la tablet tiene Internet: que está conectada a una '
                'red Wi-Fi o de datos y que, por ejemplo, abre una página web '
                'en el navegador.',
            'Verifica que es la aplicación de producción: en la lista de '
                'aplicaciones se llama **Asistencia remota** y tiene el ícono '
                'de Balanzas Hook. La de desarrollo se llama **DEV Asistencia '
                'remota**; una versión de desarrollo anterior aparece como '
                '**remote_control_device**, con el ícono de Flutter.',
          ]),
          HelpImage(
            asset: 'assets/help/tablet-buscar-app.webp',
            kind: HelpImageKind.tablet,
            width: 600,
            height: 170,
            caption:
                'En la tablet: el buscador de aplicaciones con **Asistencia '
                'remota**, la de producción.',
            description:
                'Buscador de aplicaciones de Android con la palabra Asistencia '
                'y un resultado: Asistencia remota, con el ícono de Balanzas '
                'Hook.',
          ),
          HelpSteps([
            'Abre **Asistencia remota**. Si nunca fue activada, muestra la '
                'pantalla **Activar dispositivo**: déjala así para el paso 4, '
                '«Activar la tablet».',
          ], start: 4),
          HelpCallout.note(
            'La activación de la aplicación de desarrollo no sirve para '
            'producción: cada aplicación se activa por separado, contra su '
            'propio servidor.',
          ),
          HelpCallout.warning(
            'Si la tablet ya tenía **Asistencia remota** de producción, '
            'actualízala instalando el APK nuevo encima. No la desinstales '
            'antes: desinstalarla borra su activación y habría que re-enrolarla.',
          ),
        ],
      ),
      HelpSection(
        title: 'Crear el dispositivo en la web',
        requiresAdministrator: true,
        blocks: [
          HelpSteps([
            'Ingresa a la consola con una cuenta administradora.',
            'Abre **ADMINISTRACIÓN** en la barra superior. En pantallas '
                'angostas es el ícono del escudo.',
            'Entra en la pestaña **Dispositivos**.',
            'Pulsa **NUEVO DISPOSITIVO** (en pantallas angostas, **NUEVO**). '
                'Se abre el formulario **Nuevo dispositivo**.',
          ]),
          HelpImage(
            asset: 'assets/help/web-01-administracion.webp',
            kind: HelpImageKind.webPage,
            width: 1100,
            height: 489,
            caption:
                'En la consola: **ADMINISTRACIÓN** > **Dispositivos**, con '
                '**NUEVO DISPOSITIVO** arriba a la derecha.',
            description:
                'La sección ADMINISTRACIÓN de la consola, pestaña Dispositivos: '
                'la lista de balanzas y el botón NUEVO DISPOSITIVO resaltado.',
          ),
          HelpSteps([
            'Completa los campos y pulsa **CREAR DISPOSITIVO**.',
          ], start: 5),
          HelpParagraph('Los campos del formulario:'),
          HelpDefinitions([
            HelpDefinition(
              'Nombre',
              'Cómo se va a ver la balanza en el panel, en el historial y en '
                  'la pantalla de la tablet. Hasta 100 caracteres. El servidor '
                  'no lo exige, pero sin nombre la balanza sólo se reconoce '
                  'por su identificador.',
            ),
            HelpDefinition(
              'Alias',
              'Cómo llama el cliente a la tablet. Opcional, hasta 60 '
                  'caracteres en una sola línea. Se ve junto al nombre y al '
                  'identificador, y no reemplaza a ninguno de los dos.',
            ),
            HelpDefinition(
              'Fabricante',
              'El de la tablet. Opcional, hasta 100 caracteres.',
            ),
            HelpDefinition(
              'Modelo',
              'El de la tablet. Opcional, hasta 100 caracteres.',
            ),
            HelpDefinition(
              'Versión de Android',
              'Opcional, hasta 50 caracteres.',
            ),
            HelpDefinition(
              'Versión de la aplicación',
              'Opcional, hasta 50 caracteres.',
            ),
          ]),
          HelpImage(
            asset: 'assets/help/web-02-nuevo-dispositivo.webp',
            kind: HelpImageKind.webDialog,
            width: 572,
            height: 566,
            caption:
                'El formulario **Nuevo dispositivo** con un nombre de ejemplo, y el '
                'alias y los datos técnicos vacíos.',
            description:
                'Ventana Nuevo dispositivo: el campo Nombre con Cliente Demo - '
                'Sucursal Sur - Balanza 3, el Alias y los campos técnicos '
                'vacíos y el botón CREAR DISPOSITIVO resaltado.',
          ),
          HelpParagraph(
            'Los datos técnicos (fabricante, modelo y versiones) pueden quedar '
            'vacíos: la tablet los informa al activarse y puede reemplazar lo '
            'que escribas. El identificador no se escribe: lo genera el '
            'servidor.',
          ),
          HelpParagraph(
            'Para el nombre, usa uno que diga de quién es la balanza y cuál '
            'es, siempre en el mismo orden: cliente, lugar y balanza. Por '
            'ejemplo:',
          ),
          HelpBullets([
            'Cliente Demo - Planta Norte - Balanza 1',
            'Acopio Ejemplo - Báscula de camiones',
            'Molino Prueba - Sucursal Centro - Tolva 2',
          ]),
          HelpSteps([
            'Aparece **Dispositivo creado**, con el **Identificador del '
                'dispositivo** que asignó el servidor. Sigue con el paso 3 '
                'desde ahí mismo, o pulsa **CERRAR** si la tablet todavía no '
                'está lista.',
          ], start: 6),
          HelpImage(
            asset: 'assets/help/web-03-dispositivo-creado.webp',
            kind: HelpImageKind.webDialog,
            width: 572,
            height: 350,
            caption:
                '**Dispositivo creado**: el identificador que asignó el '
                'servidor y **GENERAR CÓDIGO DE ACTIVACIÓN**.',
            description:
                'Ventana Dispositivo creado con el nombre de la balanza, su '
                'identificador y el botón GENERAR CÓDIGO DE ACTIVACIÓN '
                'resaltado.',
          ),
          HelpCallout.warning(
            'Revisa el nombre antes de crear: se puede corregir después con '
            '**EDITAR DATOS**. Un dispositivo creado por error se puede '
            'eliminar, pero eliminar es definitivo (guía **Eliminar una '
            'balanza**).',
          ),
          HelpCallout.note(
            'Si aparece un aviso de que no se sabe si el dispositivo llegó a '
            'crearse (por ejemplo, por un corte de red), revisa el listado '
            'antes de volver a intentarlo, o podrías crearlo dos veces. Si ya '
            'pasó, la guía **Eliminar una balanza** explica qué hacer con la '
            'balanza duplicada.',
          ),
        ],
      ),
      HelpSection(
        title: 'Generar la activación',
        requiresAdministrator: true,
        blocks: [
          HelpCallout.note(
            'Genera el código cuando la tablet ya esté preparada (paso 1) y '
            'haya alguien junto a ella: vence a los 30 minutos.',
          ),
          HelpSteps([
            'Si acabas de crear el dispositivo, pulsa **GENERAR CÓDIGO DE '
                'ACTIVACIÓN** en **Dispositivo creado**: el código se genera '
                'en ese momento.',
            'Si no, busca la balanza en **ADMINISTRACIÓN** > **Dispositivos**, '
                'abre su menú **ACCIONES** y elige **GENERAR CÓDIGO DE '
                'ACTIVACIÓN** (también está en su ficha, **VER FICHA**, en el '
                'bloque **ADMINISTRACIÓN**). Esa ventana primero explica qué '
                'hace el código: pulsa **GENERAR CÓDIGO**.',
            'La ventana **Activar dispositivo** muestra dos valores: el '
                '**Identificador del dispositivo**, tres grupos de tres dígitos '
                '(por ejemplo, 000-000-000), y el **Código de activación**, de '
                '6 dígitos, separado en dos grupos de tres para dictarlo.',
          ]),
          HelpImage(
            asset: 'assets/help/web-04-codigo.webp',
            kind: HelpImageKind.webDialog,
            width: 572,
            height: 570,
            caption:
                'La ventana **Activar dispositivo**: identificador, código, '
                'vencimiento y si la tablet ya se conectó. El código de la '
                'captura es de un entorno de prueba y no sirve.',
            description:
                'Ventana Activar dispositivo con el identificador del '
                'dispositivo, el código de activación, la hora en que vence, '
                'las instrucciones para la tablet y la presencia Offline.',
          ),
          HelpSteps([
            'El identificador es el que se ingresa en la tablet junto con el '
                'código. Díctale los dos valores a quien está con la tablet, o '
                'cópialos con **COPIAR** si los vas a escribir tú.',
            'Deja la ventana abierta: abajo indica si el dispositivo está '
                '**Online** u **Offline**, y pasa a **Online** cuando la tablet '
                'se activa y se conecta.',
          ], start: 4),
          HelpParagraph('Lo que hay que saber del código:'),
          HelpBullets([
            'Dura **30 minutos** desde que se genera: la ventana muestra cuándo '
                'vence y cuánto falta.',
            'Sirve **una sola vez**.',
            'Se muestra una sola vez: si cierras la ventana, no se puede volver '
                'a ver. Genera otro.',
            'Generar otro código invalida el anterior, aunque no haya vencido.',
            'Deshabilitar el dispositivo invalida sus códigos pendientes, '
                'también si después se vuelve a habilitar.',
            'Después de 5 intentos fallidos con un código, el servidor lo '
                'invalida.',
            'Sólo se puede generar para un dispositivo habilitado.',
          ]),
          HelpCallout.warning(
            'Mientras el código está vigente, cualquier tablet que lo use se '
            'activa como esta balanza. No lo publiques en grupos ni en capturas '
            'de pantalla, y no lo guardes. El identificador, en cambio, no es '
            'una contraseña: sólo dice qué balanza es.',
          ),
        ],
      ),
      HelpSection(
        title: 'Activar la tablet',
        blocks: [
          HelpSteps([
            'Abre **Asistencia remota** en la tablet. Muestra la pantalla '
                '**Activar dispositivo**.',
            'En **Identificador del dispositivo**, escribe el identificador del '
                'paso 3, con sus guiones.',
            'En **Código de activación**, escribe los 6 dígitos, sin espacios.',
            'Pulsa **Activar**.',
          ]),
          HelpImage(
            asset: 'assets/help/tablet-activar.webp',
            kind: HelpImageKind.tablet,
            width: 520,
            height: 604,
            caption:
                'En la tablet: la pantalla **Activar dispositivo**, con sus dos '
                'campos y **Activar**.',
            description:
                'Pantalla de la aplicación Asistencia remota con el logo de '
                'Balanzas Hook, el título Activar dispositivo, los campos '
                'Identificador del dispositivo y Código de activación, y el '
                'botón Activar resaltado.',
          ),
          HelpSteps([
            'La tablet pasa a su pantalla principal. Comprueba que en '
                '**NOMBRE** aparece el nombre que pusiste en la web, en '
                '**DISPOSITIVO** el identificador, y que **CONEXIÓN** dice '
                '**Conectado**.',
          ], start: 5),
          HelpImage(
            asset: 'assets/help/tablet-pantalla-principal.webp',
            kind: HelpImageKind.tablet,
            width: 520,
            height: 590,
            caption:
                'La pantalla principal de la tablet activada, con **CONEXIÓN**: '
                '**Conectado**. El identificador y el nombre de la tablet real '
                'están ocultos en la captura.',
            description:
                'Pantalla principal de Asistencia remota: DISPOSITIVO y NOMBRE '
                'con sus valores ocultos, CONEXIÓN Conectado resaltado y el '
                'botón SOLICITAR ASISTENCIA.',
          ),
          HelpParagraph('Lo que puede mostrar la tablet:'),
          HelpDefinitions([
            HelpDefinition(
              'Conectando... o Reconectando...',
              'Espera unos segundos: la aplicación se conecta sola.',
            ),
            HelpDefinition(
              'Sin conexión',
              'La tablet no llega al servidor. Revisa su Internet (guía '
                  '**Solución de problemas**).',
            ),
            HelpDefinition(
              'El identificador o el código no son válidos, o el código ya '
                  'expiró.',
              'El servidor rechazó el código. Revisa lo escrito o genera un '
                  'código nuevo (paso 3).',
            ),
            HelpDefinition(
              'No se pudo contactar al servidor.',
              'La tablet no tiene Internet o el servidor no responde. Revisa '
                  'la conexión y vuelve a intentarlo; si el código venció, '
                  'genera otro.',
            ),
          ]),
          HelpCallout.note(
            'Si la tablet ya estaba activada y muestra su pantalla principal, '
            'no pide código. Para cambiar su activación, consulta la guía '
            '**Re-enrolar una tablet**.',
          ),
        ],
      ),
      HelpSection(
        title: 'Habilitar accesibilidad',
        blocks: [
          HelpParagraph(
            'El servicio de accesibilidad **Control remoto de asistencia** es '
            'el que ejecuta en la tablet lo que hace el técnico: toques, '
            'gestos, **Atrás**, **Inicio**, **Recientes** y el texto que '
            'escribe. Sin él, el técnico puede ver la pantalla compartida, pero '
            'no controlarla.',
          ),
          HelpParagraph(
            'Sólo actúa durante una asistencia que el usuario aceptó en la '
            'tablet; fuera de una asistencia no ejecuta nada. Tenerlo '
            'habilitado no autoriza a nadie: cada asistencia hay que aceptarla.',
          ),
          HelpSteps([
            'En la tablet, abre **Configuración** (los ajustes de Android) y '
                'entra en **Accesibilidad**.',
          ]),
          HelpImage(
            asset: 'assets/help/tablet-configuracion.webp',
            kind: HelpImageKind.tablet,
            width: 560,
            height: 709,
            caption: 'En la tablet: **Configuración**, con **Accesibilidad**.',
            description:
                'La lista de Configuración de Android, con la opción '
                'Accesibilidad resaltada.',
          ),
          HelpSteps([
            'En **Apps descargadas**, toca **Control remoto de asistencia**, el '
                'que tiene el ícono de Balanzas Hook. Según el fabricante y la '
                'versión de Android, este apartado puede llamarse de otra '
                'forma o estar más abajo.',
          ], start: 2),
          HelpImage(
            asset: 'assets/help/tablet-accesibilidad.webp',
            kind: HelpImageKind.tablet,
            width: 600,
            height: 360,
            caption:
                '**Accesibilidad** > **Apps descargadas**. El resaltado es el '
                'de producción, con el ícono de Balanzas Hook. El de arriba, '
                'con el ícono de Flutter, es de una versión de desarrollo '
                'anterior: no es ese.',
            description:
                'Pantalla Accesibilidad de Android: en Apps descargadas hay dos '
                'servicios llamados Control remoto de asistencia, uno con el '
                'ícono de Flutter y otro, resaltado, con el ícono de Balanzas '
                'Hook.',
          ),
          HelpSteps([
            'Activa **Usar Control remoto de asistencia**.',
          ], start: 3),
          HelpImage(
            asset: 'assets/help/tablet-servicio.webp',
            kind: HelpImageKind.tablet,
            width: 600,
            height: 480,
            caption:
                'La página del servicio: el interruptor **Usar Control remoto '
                'de asistencia** (en la captura, ya activado) y, debajo, para '
                'qué se usa.',
            description:
                'Página Control remoto de asistencia en la configuración de '
                'Android, con el interruptor Usar Control remoto de asistencia '
                'activado y resaltado, y la descripción del servicio.',
          ),
          HelpSteps([
            'Android pregunta **¿Deseas permitir que Control remoto de '
                'asistencia tenga el control total del dispositivo?**. Es el '
                'aviso de Android para cualquier servicio de accesibilidad. '
                'Léelo con el usuario y, si está de acuerdo, pulsa '
                '**Permitir**.',
          ], start: 4),
          HelpImage(
            asset: 'assets/help/tablet-aviso.webp',
            kind: HelpImageKind.tablet,
            width: 520,
            height: 535,
            caption:
                'El aviso de Android al activarlo: **Permitir** lo habilita; '
                '**Rechazar** lo deja apagado.',
            description:
                'Aviso de Android: Deseas permitir que Control remoto de '
                'asistencia tenga el control total del dispositivo, con Ver y '
                'controlar la pantalla, Ver y realizar acciones, y los botones '
                'Permitir, resaltado, Rechazar y Desinstalar.',
          ),
          HelpSteps(['Vuelve a **Asistencia remota**.'], start: 5),
          HelpCallout.warning(
            'Lo habilita el usuario de la tablet, a mano. Ni la aplicación ni la '
            'consola pueden hacerlo por él.',
          ),
          HelpCallout.note(
            'Durante una asistencia, si el servicio está apagado, la tablet '
            'muestra **Control remoto: requiere habilitar accesibilidad** y el '
            'botón **HABILITAR CONTROL REMOTO**, que abre los ajustes de '
            'accesibilidad de Android. Con el servicio habilitado y la '
            'asistencia activa dice **Control remoto: habilitado**.',
          ),
          HelpParagraph('Cómo distinguir producción de desarrollo:'),
          HelpDefinitions([
            HelpDefinition(
              'Producción',
              'La aplicación **Asistencia remota** y el servicio **Control '
                  'remoto de asistencia**, los dos con el ícono de Balanzas '
                  'Hook.',
            ),
            HelpDefinition(
              'Desarrollo',
              'La aplicación **DEV Asistencia remota** y el servicio **DEV '
                  'Control remoto de asistencia**. Una versión de desarrollo '
                  'anterior aparece como **remote_control_device**, y su '
                  'servicio con el mismo nombre que el de producción pero con '
                  'el ícono de Flutter. No es para balanzas de clientes.',
            ),
          ]),
          HelpParagraph(
            'Si las dos aplicaciones están en la misma tablet, habilita el '
            'servicio de la que se usa: habilitar el otro deja sin control '
            'remoto a la de producción.',
          ),
          HelpCallout.note(
            'En Android 13 o posterior, si el APK se instaló abriéndolo desde '
            'la propia tablet, el servicio puede aparecer desactivado como '
            'configuración restringida. Abre la información de la aplicación '
            '**Asistencia remota** en **Configuración**, elige en su menú la '
            'opción que permite la configuración restringida y vuelve a '
            'intentarlo. El texto exacto depende del fabricante.',
          ),
          HelpCallout.note(
            'Android puede apagar el servicio cuando se actualiza la '
            'aplicación. Revísalo después de cada actualización.',
          ),
        ],
      ),
      HelpSection(
        title: 'Comprobar desde la web',
        blocks: [
          HelpSteps([
            'Abre **PANEL**. En **DISPOSITIVOS**, busca la balanza por su nombre, '
                'su alias o su identificador.',
            'Verifica que aparece **Online**. Si dice **Offline**, revisa '
                '**CONEXIÓN** en la tablet (guía **Solución de problemas**).',
          ]),
          HelpImage(
            asset: 'assets/help/web-05-panel.webp',
            kind: HelpImageKind.webPage,
            width: 1100,
            height: 489,
            caption:
                'En la consola: **PANEL** > **DISPOSITIVOS**, con la balanza de '
                'ejemplo **Online**, su batería y la versión de la aplicación.',
            description:
                'El panel de la consola: resumen de actividad, la lista '
                'DISPOSITIVOS con una balanza Online y tres Offline, y '
                'SOLICITUDES DE ASISTENCIA sin solicitudes.',
          ),
          HelpSteps([
            'Abre su ficha, con la fila o con **VER FICHA**. En **DATOS DEL '
                'DISPOSITIVO**, revisa el nombre, el alias, el **ID público** y el '
                'fabricante y modelo que informó la tablet.',
            'En **DIAGNÓSTICO ANDROID**, revisa la **Versión instalada** de la '
                'aplicación, la **Batería** y el **Estado de carga**. Si dice '
                'que el servidor no tiene ningún diagnóstico, puede ser una '
                'versión de la aplicación que no lo envía: no impide la '
                'asistencia.',
            'En **APLICACIONES DE BALANZAS HOOK**, revisa las aplicaciones '
                'instaladas, su versión y la fecha de la última comprobación. '
                'Si la tablet todavía no las informó o alguna aparece sin '
                'información, mira **Solución de problemas**: tampoco impide '
                'la asistencia.',
          ], start: 3),
          HelpImage(
            asset: 'assets/help/web-06-ficha.webp',
            kind: HelpImageKind.webPage,
            width: 1100,
            height: 642,
            caption:
                'La ficha de la balanza: **ESTADO ACTUAL**, **DIAGNÓSTICO '
                'ANDROID** y el historial de asistencias.',
            description:
                'Ficha del dispositivo: nombre e identificador, Online, estado '
                'actual, acciones de administración, diagnóstico Android con '
                'versión 1.0.0 y batería al 86 % cargando, e historial de '
                'intervenciones.',
          ),
          HelpSteps([
            'Haz una asistencia de prueba, como se explica a continuación.',
          ], start: 6),
          HelpParagraph(
            'Asistencia de prueba, siempre con el consentimiento de quien está '
            'en la tablet:',
          ),
          HelpSteps([
            'En la tablet, el usuario pulsa **SOLICITAR ASISTENCIA**.',
            'En la consola, la solicitud aparece en **SOLICITUDES DE '
                'ASISTENCIA** y la fila de la balanza dice **SOLICITA '
                'ASISTENCIA**. Pulsa **TOMAR SOLICITUD**.',
          ]),
          HelpImage(
            asset: 'assets/help/web-07-tomar-solicitud.webp',
            kind: HelpImageKind.webPage,
            width: 1100,
            height: 374,
            caption:
                'La balanza pide asistencia: **TOMAR SOLICITUD**, en su fila o '
                'en **SOLICITUDES DE ASISTENCIA**.',
            description:
                'Panel con la fila de la balanza marcada SOLICITA ASISTENCIA y '
                'el botón TOMAR SOLICITUD resaltado, y la solicitud en '
                'Esperando técnico a la derecha.',
          ),
          HelpSteps([
            'La tablet muestra **Asistencia técnica**, la lista de lo que el '
                'técnico podrá hacer y la pregunta **¿Desea permitir la '
                'asistencia?**. El usuario pulsa **PERMITIR**.',
            'En la consola, la fila dice **AUTORIZADA**. Pulsa **INICIAR '
                'ASISTENCIA**.',
          ], start: 3),
          HelpImage(
            asset: 'assets/help/web-08-iniciar-asistencia.webp',
            kind: HelpImageKind.webPage,
            width: 1100,
            height: 374,
            caption:
                'El usuario aceptó: la fila dice **AUTORIZADA** y aparece '
                '**INICIAR ASISTENCIA**.',
            description:
                'Panel con la fila de la balanza marcada AUTORIZADA y el botón '
                'INICIAR ASISTENCIA resaltado; a la derecha, la solicitud '
                'asignada al técnico.',
          ),
          HelpSteps([
            'Android pregunta en la tablet si se permite compartir la pantalla, '
                'y el usuario lo acepta. La línea **Pantalla:** de la tablet '
                'pasa a **Pantalla: compartiendo**.',
            'En la consola, la sección **ASISTENCIA REMOTA** muestra la '
                'pantalla de la tablet. Prueba un toque y el botón **Atrás**.',
          ], start: 5),
          HelpImage(
            asset: 'assets/help/web-09-asistencia.webp',
            kind: HelpImageKind.webPage,
            width: 1100,
            height: 642,
            caption:
                'La asistencia en curso: la pantalla de la tablet, los '
                'controles y **FINALIZAR ASISTENCIA**. En la captura, la tablet '
                'es simulada.',
            description:
                'Sección ASISTENCIA REMOTA en curso: la imagen de una tablet '
                'simulada, los botones Atrás, Inicio, Recientes, Texto y '
                'Acción, y FINALIZAR ASISTENCIA resaltado.',
          ),
          HelpCallout.warning(
            'Sin **PERMITIR** en la tablet, y sin aceptar el aviso de Android '
            'para compartir la pantalla, no hay imagen ni control. Ese '
            'consentimiento no se puede saltear desde la consola.',
          ),
          HelpCallout.note(
            'Sólo se puede tomar la solicitud de una balanza **Online**, y cada '
            'técnico puede tener una sola asistencia abierta a la vez.',
          ),
        ],
      ),
      HelpSection(
        title: 'Finalizar la prueba',
        blocks: [
          HelpSteps([
            'En la consola, pulsa **FINALIZAR ASISTENCIA**. El usuario también '
                'puede finalizarla en la tablet, con su botón **FINALIZAR '
                'ASISTENCIA**.',
            'En la consola, la sección **ASISTENCIA REMOTA** deja de mostrar la '
                'pantalla de la tablet.',
            'En la tablet aparece **Asistencia finalizada**: «El técnico ya no '
                'puede controlar esta tablet ni ver su pantalla.» Android deja '
                'de indicar que la pantalla se está compartiendo.',
            'Si corresponde, abre **HISTORIAL**: la asistencia figura '
                '**Finalizada**, con la balanza, el técnico y quién la '
                'finalizó.',
            'Deja la tablet en su pantalla principal, con **CONEXIÓN**: '
                '**Conectado**.',
          ]),
          HelpCallout.note(
            'Si después de finalizar Android sigue indicando que la pantalla se '
            'comparte, anota la hora y la balanza y reporta el caso.',
          ),
        ],
      ),
    ],
  );

  // -- Re-enrolar una tablet -------------------------------------------------

  static const HelpGuide reEnrollTablet = HelpGuide(
    id: HelpGuideId.reEnrollTablet,
    title: 'Re-enrolar una tablet',
    summary:
        'Cuándo y cómo volver a activar una balanza que ya existe en la '
        'consola: después de reinstalar la aplicación, de borrar sus datos o de '
        'reemplazar la tablet.',
    numbered: false,
    intro: [
      HelpParagraph(
        'Re-enrolar es generar un código nuevo para un dispositivo que ya '
        'existe y activar con él una tablet. El dispositivo conserva su nombre, '
        'su identificador y su historial; la tablet recibe una credencial nueva '
        'y la anterior deja de valer.',
      ),
    ],
    sections: [
      HelpSection(
        title: 'Cuándo usarlo',
        blocks: [
          HelpBullets([
            'Se reinstaló **Asistencia remota** o se borraron sus datos: la '
                'tablet vuelve a mostrar **Activar dispositivo**.',
            'Se reemplazó la tablet de una balanza por otra y se quiere '
                'conservar el mismo dispositivo, con su nombre y su historial.',
            'La tablet muestra **Autenticación rechazada**, el dispositivo está '
                'habilitado en la consola y **Reintentar** no lo resuelve.',
          ]),
          HelpParagraph('No hace falta re-enrolar:'),
          HelpBullets([
            'Si la balanza sólo aparece **Offline**: es un problema de conexión '
                '(guía **Solución de problemas**).',
            'Si el dispositivo está deshabilitado: un administrador lo habilita '
                'con **HABILITAR** y, en la tablet, el usuario pulsa '
                '**Reintentar**. La credencial que tenía vuelve a valer.',
            'Para una balanza nueva: usa la guía **Agregar una balanza nueva**.',
            'Si la balanza quedó registrada dos veces, o se da de baja para '
                'siempre: guía **Eliminar una balanza**.',
          ]),
        ],
      ),
      HelpSection(
        title: 'Qué hace el servidor',
        blocks: [
          HelpDefinitions([
            HelpDefinition(
              'Al generar el código',
              'Los códigos pendientes de ese dispositivo dejan de servir. La '
                  'tablet actual sigue conectada y su asistencia, si hay una, '
                  'continúa.',
            ),
            HelpDefinition(
              'Cuando una tablet usa el código',
              'En una sola operación, el servidor revoca la credencial '
                  'anterior, corta las conexiones de la tablet que la usaba, '
                  'finaliza la asistencia abierta con ese dispositivo (figura '
                  'finalizada por el **Sistema**, y su solicitud queda '
                  'completada) y entrega la credencial nueva.',
            ),
            HelpDefinition(
              'Después',
              'La tablet anterior ya no puede conectarse: el servidor rechaza su '
                  'credencial y muestra **Autenticación rechazada**. Las '
                  'credenciales de otras balanzas no cambian.',
            ),
          ]),
        ],
      ),
      HelpSection(
        title: 'Antes de empezar',
        blocks: [
          HelpCallout.warning(
            'Cuando la tablet use el código nuevo se corta, sin preguntar, '
            'cualquier asistencia abierta con esa balanza, tuya o de otro '
            'técnico. Si alguien puede estar atendiéndola, coordina antes. '
            'Generar el código, en cambio, no interrumpe nada.',
          ),
          HelpParagraph(
            'Si tienes una asistencia abierta con esa balanza, la ventana del '
            'código te lo avisa: «Tienes una asistencia en curso con este '
            'dispositivo: terminará cuando una tablet use el código.» Las '
            'asistencias de otros técnicos no se ven en tu consola.',
          ),
        ],
      ),
      HelpSection(
        title: 'Generar el código nuevo',
        requiresAdministrator: true,
        blocks: [
          HelpSteps([
            'Abre **ADMINISTRACIÓN** > **Dispositivos** y busca la balanza.',
            'En su menú **ACCIONES**, elige **RE-ENROLAR**. Si el dispositivo '
                'nunca se vio conectado, la acción se llama **GENERAR CÓDIGO DE '
                'ACTIVACIÓN**: es la misma operación.',
            'Lee los avisos de la ventana **Re-enrolar dispositivo** y pulsa '
                '**GENERAR CÓDIGO**.',
            'Pasa a quien está con la tablet el **Identificador del '
                'dispositivo**, que es el mismo de siempre (re-enrolar no lo '
                'cambia), y el **Código de activación** nuevo.',
          ]),
          HelpImage(
            asset: 'assets/help/web-10-reenrolar.webp',
            kind: HelpImageKind.webDialog,
            width: 558,
            height: 388,
            caption:
                'La ventana **Re-enrolar dispositivo**: qué pasa con los '
                'códigos y con la tablet anterior, antes de **GENERAR '
                'CÓDIGO**.',
            description:
                'Ventana Re-enrolar dispositivo con la balanza de ejemplo, la '
                'lista de consecuencias y los botones CANCELAR y GENERAR '
                'CÓDIGO, este resaltado.',
          ),
          HelpCallout.note(
            'Valen las mismas reglas que en la primera activación: dura 30 '
            'minutos, sirve una sola vez y se muestra una sola vez.',
          ),
        ],
      ),
      HelpSection(
        title: 'Activar la tablet con el código nuevo',
        blocks: [
          HelpParagraph(
            'Primero hay que llegar al formulario **Activar dispositivo**. '
            'Depende de cómo esté la tablet:',
          ),
          HelpDefinitions([
            HelpDefinition(
              'Reinstalada, con los datos borrados, o una tablet nueva',
              'La aplicación muestra **Activar dispositivo** al abrirla.',
            ),
            HelpDefinition(
              'Muestra Autenticación rechazada',
              'Pulsa **Activar de nuevo**. La activación guardada se conserva '
                  'hasta que la nueva se complete, y **Cancelar** vuelve '
                  'atrás.',
            ),
            HelpDefinition(
              'Activada y funcionando',
              'La aplicación no pide código. Para re-enrolarla habría que '
                  'reinstalarla o borrar sus datos; si funciona, normalmente '
                  'no hace falta.',
            ),
          ]),
          HelpSteps([
            'En **Identificador del dispositivo**, escribe el identificador.',
            'En **Código de activación**, escribe el código nuevo, sin '
                'espacios.',
            'Pulsa **Activar**.',
            'Comprueba que la tablet muestra el nombre de la balanza y '
                '**CONEXIÓN**: **Conectado**, y que en la consola aparece '
                '**Online**.',
            'Si la aplicación se reinstaló o es una tablet nueva, revisa que '
                '**Control remoto de asistencia** esté habilitado (paso 5 de '
                '**Agregar una balanza nueva**).',
            'Si reemplazaste la tablet, la anterior queda en **Autenticación '
                'rechazada**: ya no puede recibir asistencias como esa balanza.',
          ]),
        ],
      ),
    ],
  );

  // -- Eliminar una balanza --------------------------------------------------

  static const HelpGuide removeScale = HelpGuide(
    id: HelpGuideId.removeScale,
    title: 'Eliminar una balanza',
    summary:
        'Cuándo eliminar una balanza de la consola y cuándo conviene '
        're-enrolarla o deshabilitarla, incluido el caso de una balanza '
        'registrada dos veces.',
    numbered: false,
    intro: [
      HelpParagraph(
        'Eliminar un dispositivo lo quita para siempre: deja de figurar en el '
        'panel y en **ADMINISTRACIÓN**, su tablet no puede volver a conectarse '
        'como esa balanza y no se puede restaurar. Su historial de asistencias '
        'se conserva.',
      ),
      HelpCallout.warning(
        'No se puede deshacer. Si dudas, deshabilítalo: un dispositivo '
        'deshabilitado se puede volver a habilitar.',
      ),
    ],
    sections: [
      HelpSection(
        title: 'Eliminar, re-enrolar o deshabilitar',
        blocks: [
          HelpDefinitions([
            HelpDefinition(
              'Re-enrolar',
              'La balanza sigue existiendo y se va a seguir usando: se cambió '
                  'su tablet, o se reinstaló la aplicación o se borraron sus '
                  'datos. Conserva su nombre, su identificador y su historial '
                  '(guía **Re-enrolar una tablet**).',
            ),
            HelpDefinition(
              'Deshabilitar',
              'La balanza deja de usarse por un tiempo: mantenimiento, una '
                  'tablet perdida o una sucursal cerrada. La tablet se '
                  'desconecta y no puede pedir asistencia hasta que se vuelva '
                  'a habilitar con **HABILITAR**.',
            ),
            HelpDefinition(
              'Eliminar',
              'La balanza no tiene que existir más: se registró dos veces, se '
                  'creó por error o de prueba, o se dio de baja para siempre.',
            ),
          ]),
        ],
      ),
      HelpSection(
        title: 'Balanzas duplicadas',
        blocks: [
          HelpParagraph(
            'Pasa cuando una misma balanza se registró dos veces: por ejemplo, '
            'si se creó de nuevo porque no se sabía si la primera vez había '
            'funcionado. En **ADMINISTRACIÓN** > **Dispositivos** aparecen dos '
            'con el mismo nombre, o uno parecido, y distinto identificador. No '
            're-enroles la tablet en las dos: deja una sola.',
          ),
          HelpSteps([
            'Decide cuál se queda: normalmente la que tiene historial o la que '
                'usa la tablet. La tablet muestra su identificador en '
                '**DISPOSITIVO**.',
            'Si la tablet usa la que vas a eliminar, actívala primero en la '
                'que se queda: genera un código en esa y úsalo en la tablet '
                '(guía **Re-enrolar una tablet**).',
            'Elimina la otra con **ELIMINAR DISPOSITIVO**, como se explica '
                'más abajo.',
            'Comprueba que queda una sola, **Online**, y que la tablet muestra '
                'el identificador de la que se quedó.',
          ]),
          HelpCallout.note(
            'Si eliminas primero la que usaba la tablet, no se pierde nada '
            'más: la tablet muestra **Autenticación rechazada**. Pulsa '
            '**Activar de nuevo** y actívala con un código de la que se quedó.',
          ),
        ],
      ),
      HelpSection(
        title: 'Antes de eliminar',
        blocks: [
          HelpCallout.warning(
            'Un dispositivo eliminado no se puede restaurar, habilitar ni '
            're-enrolar, y su identificador no se vuelve a usar.',
          ),
          HelpBullets([
            'Si la balanza tiene una asistencia en curso, tuya o de otro '
                'técnico, el servidor no la elimina: hay que finalizar la '
                'asistencia primero.',
            'Sus solicitudes de asistencia abiertas se cancelan.',
            'Su historial se conserva: sus asistencias siguen en '
                '**HISTORIAL**, con su nombre, su alias y su identificador.',
            'La tablet se desconecta en el momento. Se puede activar después '
                'en otro dispositivo, con un código nuevo.',
          ]),
        ],
      ),
      HelpSection(
        title: 'Eliminar el dispositivo',
        requiresAdministrator: true,
        blocks: [
          HelpSteps([
            'Abre **ADMINISTRACIÓN** > **Dispositivos** y busca la balanza por '
                'su nombre, su alias o su identificador.',
            'En su menú **ACCIONES**, elige **ELIMINAR DISPOSITIVO**. También '
                'está en su ficha, **VER FICHA**, en el bloque '
                '**ADMINISTRACIÓN**.',
            'En la ventana **¿Eliminar el dispositivo?**, comprueba el nombre '
                'y el identificador, y lee lo que va a pasar.',
            'Pulsa **ELIMINAR DISPOSITIVO**. La ventana se cierra, la consola '
                'avisa que se eliminó y la balanza sale del listado.',
          ]),
        ],
      ),
      HelpSection(
        title: 'Si no se puede eliminar',
        blocks: [
          HelpDefinitions([
            HelpDefinition(
              'Tiene una asistencia en curso',
              'Espera a que termine, o finalízala si es tuya, y vuelve a '
                  'intentarlo. Si la asistencia es tuya, la ventana ya lo avisa '
                  'y no deja eliminar.',
            ),
            HelpDefinition(
              'Ya no existe',
              'Otro administrador la eliminó antes. El listado se actualiza '
                  'solo.',
            ),
            HelpDefinition(
              'No llegó la respuesta del servidor',
              'La consola revisa el listado antes de dejarte intentarlo otra '
                  'vez: si la balanza ya no figura, se eliminó; si sigue, no. '
                  'Si tampoco puede leer el listado, pulsa **COMPROBAR DE '
                  'NUEVO**.',
            ),
            HelpDefinition(
              'Quedó eliminada, pero la tablet no terminó de desconectarse',
              'Pulsa **REPETIR ELIMINACIÓN** para completarlo.',
            ),
          ]),
        ],
      ),
    ],
  );

  // -- Solución de problemas -------------------------------------------------

  static const HelpGuide troubleshooting = HelpGuide(
    id: HelpGuideId.troubleshooting,
    title: 'Solución de problemas',
    summary:
        'Respuestas breves a los problemas más comunes, separadas por tipo: '
        'conexión, enrolamiento, accesibilidad, consentimiento de captura y '
        'permisos de la consola.',
    numbered: false,
    intro: [
      HelpCallout.note(
        'La consola sólo sabe lo que le informa el servidor: si una tablet '
        'está conectada, sus datos y su último diagnóstico. No ve la red de la '
        'tablet ni sus ajustes de Android; por eso, muchas veces, la respuesta '
        'está en lo que muestra la tablet.',
      ),
    ],
    sections: [
      HelpSection(
        title: 'La tablet no tiene Internet',
        category: HelpCategory.connection,
        blocks: [
          HelpBullets([
            'En la tablet, **CONEXIÓN** dice **Sin conexión**, o '
                '**Conectando...** durante mucho tiempo. Al activar puede '
                'aparecer «No se pudo contactar al servidor. Verificá la '
                'conexión e intentá de nuevo.»',
            'Revisa que la tablet esté conectada a una red Wi-Fi o de datos y '
                'que abra una página web en el navegador.',
            'Cuando vuelve Internet, la aplicación se reconecta sola. No hace '
                'falta re-enrolar.',
          ]),
        ],
      ),
      HelpSection(
        title: 'El dispositivo aparece Offline',
        category: HelpCategory.connection,
        blocks: [
          HelpParagraph(
            '**Offline** quiere decir que ahora la tablet no tiene una conexión '
            'abierta con el servidor. La consola no sabe por qué: mira qué '
            'muestra la tablet.',
          ),
          HelpDefinitions([
            HelpDefinition(
              'Conectado',
              'Espera unos segundos y pulsa **ACTUALIZAR** en la consola.',
            ),
            HelpDefinition(
              'Conectando... o Reconectando...',
              'Hay un problema de red o del servidor; la aplicación reintenta '
                  'sola.',
            ),
            HelpDefinition(
              'Sin conexión',
              'La tablet no tiene Internet (respuesta anterior).',
            ),
            HelpDefinition(
              'Autenticación rechazada',
              'El servidor rechazó su credencial: el dispositivo está '
                  'deshabilitado o fue eliminado, o la balanza se activó en '
                  'otra tablet. Revisa en **ADMINISTRACIÓN**: si dice '
                  '**DESHABILITADO**, habilítalo; si ya no figura, fue '
                  'eliminado y la tablet se activa en otro dispositivo, con un '
                  'código nuevo; si no, re-enrola la tablet.',
            ),
            HelpDefinition(
              'Activar dispositivo',
              'La tablet no está activada (respuestas de enrolamiento).',
            ),
          ]),
          HelpParagraph(
            'Si la tablet está apagada o nadie puede verla, pide que la '
            'enciendan y abran **Asistencia remota**.',
          ),
        ],
      ),
      HelpSection(
        title: 'Falta una aplicación, o la lista está desactualizada',
        category: HelpCategory.connection,
        blocks: [
          HelpParagraph(
            '**APLICACIONES DE BALANZAS HOOK** muestra el último informe que '
            'envió la tablet, con su fecha. No es información en tiempo real: '
            'si la tablet está **Offline**, puede haber cambiado desde '
            'entonces. Está en la ficha del dispositivo, en **VER '
            'APLICACIONES** de cada solicitud abierta y debajo de la pantalla '
            'durante una asistencia.',
          ),
          HelpDefinitions([
            HelpDefinition(
              'Instaladas',
              'La tablet las encontró en esa comprobación. Se muestra la '
                  'versión, si se conoce.',
            ),
            HelpDefinition(
              'No detectadas',
              'La tablet las buscó en esa comprobación y no las encontró.',
            ),
            HelpDefinition(
              'Sin información',
              'La versión de **Asistencia remota** de esa tablet no las '
                  'comprueba. No quiere decir que no estén instaladas: '
                  'pregunta a quien está en la tablet o míralo durante una '
                  'asistencia.',
            ),
            HelpDefinition(
              'La tablet todavía no informó sus aplicaciones',
              'No se sabe cuáles tiene. Puede ser una versión de **Asistencia '
                  'remota** que no las informa.',
            ),
          ]),
          HelpImage(
            asset: 'assets/help/web-11-aplicaciones.webp',
            kind: HelpImageKind.webDialog,
            width: 572,
            height: 674,
            caption:
                '**VER APLICACIONES** en una solicitud: la fecha de la última '
                'comprobación, las instaladas con su versión y, aparte, las no '
                'detectadas y las que están sin información.',
            description:
                'Ventana Aplicaciones de Balanzas Hook: última comprobación '
                'recibida, dos aplicaciones instaladas con su versión, una no '
                'detectada y seis sin información.',
          ),
          HelpParagraph(
            '**ACTUALIZAR**, junto a la lista, vuelve a pedir al servidor el '
            'último informe recibido. No hace que la tablet compruebe otra vez '
            'sus aplicaciones ni afecta a una asistencia en curso.',
          ),
        ],
      ),
      HelpSection(
        title: 'El código de activación venció',
        category: HelpCategory.enrollment,
        blocks: [
          HelpBullets([
            'El código dura 30 minutos. En la consola, la ventana del código lo '
                'indica: «El código venció y ya no sirve. Genera otro para '
                'activar la tablet.»',
            'En la tablet aparece «El identificador o el código no son válidos, '
                'o el código ya expiró.»',
            'Un administrador genera otro con **GENERAR OTRO CÓDIGO**, o desde '
                '**ACCIONES** en **ADMINISTRACIÓN** > **Dispositivos**. Mejor '
                'con la tablet ya preparada.',
          ]),
        ],
      ),
      HelpSection(
        title: 'El código ya se usó o no es válido',
        category: HelpCategory.enrollment,
        blocks: [
          HelpParagraph(
            'Para no dar pistas a quien intente adivinar, el servidor responde '
            'lo mismo a un código equivocado, vencido, ya usado o invalidado, '
            'y la tablet sólo dice «El identificador o el código no son '
            'válidos, o el código ya expiró.» Revisa:',
          ),
          HelpBullets([
            'Que el identificador sea el de esa balanza, con sus guiones, y que '
                'el código tenga 6 dígitos, sin espacios.',
            'Que sea el último código generado: generar otro invalida el '
                'anterior, también si lo generó otro administrador.',
            'Que el dispositivo esté habilitado.',
            'Que no se haya intentado 5 veces con ese código: después se '
                'invalida.',
          ]),
          HelpParagraph('Si hay dudas, genera un código nuevo.'),
        ],
      ),
      HelpSection(
        title: 'La aplicación sigue mostrando Activar dispositivo',
        category: HelpCategory.enrollment,
        blocks: [
          HelpBullets([
            'La activación no se completó. Lee el mensaje que aparece en el '
                'formulario después de pulsar **Activar** y busca aquí su '
                'respuesta.',
            '«No se pudo guardar la activación en este dispositivo. Intentá de '
                'nuevo.»: vuelve a pulsar **Activar**; si el código ya no '
                'sirve, genera otro.',
            'Si la tablet ya funcionaba y vuelve a pedir la activación, '
                'seguramente se reinstaló la aplicación o se borraron sus '
                'datos: re-enrólala (guía **Re-enrolar una tablet**).',
            'Comprueba que abres **Asistencia remota** y no **DEV Asistencia '
                'remota**: cada una tiene su propia activación.',
          ]),
        ],
      ),
      HelpSection(
        title: 'La tablet se conecta, pero no permite control remoto',
        category: HelpCategory.accessibility,
        blocks: [
          HelpParagraph(
            'Durante la asistencia, la tablet muestra una línea **Control '
            'remoto:** que dice qué pasa:',
          ),
          HelpDefinitions([
            HelpDefinition(
              'Control remoto: requiere habilitar accesibilidad',
              'El servicio está apagado. El usuario pulsa **HABILITAR CONTROL '
                  'REMOTO** y lo habilita (paso 5 de **Agregar una balanza '
                  'nueva**, con capturas de cada pantalla).',
            ),
            HelpDefinition(
              'Control remoto: disponible cuando la asistencia esté activa',
              'La asistencia todavía se está conectando: espera.',
            ),
            HelpDefinition(
              'Control remoto: suspendido hasta confirmar con el servidor',
              'La tablet perdió la conexión con el servidor; se reanuda cuando '
                  'vuelve.',
            ),
            HelpDefinition(
              'Control remoto: deshabilitado en esta asistencia',
              'Android detuvo la captura de pantalla y el control se retiró con '
                  'ella. Finaliza la asistencia y empieza otra.',
            ),
          ]),
          HelpParagraph(
            'En la consola, el aviso «El dispositivo no tiene habilitado el '
            'control remoto.» quiere decir lo mismo que la primera línea. '
            'Revisa también que el servicio habilitado sea **Control remoto de '
            'asistencia** con el ícono de Balanzas Hook, y no el de **DEV** ni '
            'el de una versión de desarrollo anterior, y que no se haya apagado '
            'con una actualización.',
          ),
        ],
      ),
      HelpSection(
        title: 'No aparece el video',
        category: HelpCategory.captureConsent,
        blocks: [
          HelpParagraph(
            'La consola muestra **Esperando pantalla del dispositivo...** hasta '
            'recibir la imagen. La línea **Pantalla:** de la tablet indica la '
            'causa:',
          ),
          HelpDefinitions([
            HelpDefinition(
              'Pantalla: esperando autorización',
              'Android pregunta si se permite compartir la pantalla: el usuario '
                  'tiene que aceptarlo.',
            ),
            HelpDefinition(
              'Pantalla: permiso rechazado',
              'El usuario no aceptó compartir la pantalla. Finaliza la '
                  'asistencia y empieza otra: Android vuelve a preguntar.',
            ),
            HelpDefinition(
              'Pantalla: Android detuvo la captura',
              'La captura se detuvo desde Android. Finaliza la asistencia y '
                  'empieza otra.',
            ),
            HelpDefinition(
              'Pantalla: error al compartir',
              'Finaliza la asistencia y empieza otra. Si se repite, reporta el '
                  'caso.',
            ),
            HelpDefinition(
              'Pantalla: compartiendo',
              'La tablet envía la imagen. Si la consola sigue esperando, el '
                  'problema está en la conexión entre las dos.',
            ),
          ]),
          HelpParagraph(
            'Una asistencia nueva empieza otra vez por **SOLICITAR ASISTENCIA** '
            'y **PERMITIR** en la tablet.',
          ),
          HelpParagraph(
            'En la consola, **Conexión WebRTC**, dentro de la asistencia, '
            'muestra el estado de la conexión y si llega video. Avisos como '
            '**Conexión interrumpida** o **Transmisión no disponible** indican '
            'un problema de red, no de permisos. La consola no puede confirmar '
            'la causa exacta.',
          ),
        ],
      ),
      HelpSection(
        title: 'El alias no es el que esperaba',
        category: HelpCategory.permissions,
        blocks: [
          HelpParagraph(
            'Una balanza se reconoce por tres datos distintos. La consola los '
            'muestra juntos en el panel, la ficha, las solicitudes, la '
            'asistencia y el historial:',
          ),
          HelpBullets([
            '**Nombre**: el administrativo. Lo escribe un administrador.',
            '**Alias**: cómo la llama el cliente. Lo puede cambiar quien usa la '
                'tablet, en **Nombre de la tablet** (aplicación 1.2.0 o '
                'posterior), o un administrador. Puede no tener.',
            '**ID público**: el identificador que asignó el servidor. No cambia '
                'nunca: ante la duda, es el que vale.',
          ]),
          HelpParagraph(
            'Para cambiar el alias desde la consola hace falta el rol '
            'Administrador: en **ADMINISTRACIÓN** > **Dispositivos**, menú '
            '**ACCIONES** > **EDITAR DATOS**. Para quitarlo, deja el campo '
            '**Alias** vacío y pulsa **GUARDAR CAMBIOS**. Un técnico puede '
            'verlo, pero no editarlo.',
          ),
          HelpBullets([
            'Un cambio del alias se ve en la consola sin recargar la página, '
                'también durante una asistencia, que sigue como estaba.',
            'El historial muestra el nombre y el alias que la balanza tiene '
                'ahora, no los que tenía durante cada asistencia. Se ve la '
                'próxima vez que se consulta.',
            'Si la tablet y un administrador lo cambian a la vez, queda el '
                'último que se guardó.',
          ]),
          HelpCallout.note(
            'Si al guardar no llega la respuesta, la consola conserva lo que '
            'escribiste y muestra el valor actual del servidor. Lo enviado '
            'todavía podría llegar con demora y aplicarse después: revisa el '
            'valor antes de guardar otra vez.',
          ),
        ],
      ),
      HelpSection(
        title: 'El técnico no encuentra ADMINISTRACIÓN',
        category: HelpCategory.permissions,
        blocks: [
          HelpBullets([
            '**ADMINISTRACIÓN** sólo aparece para cuentas administradoras. Con '
                'una cuenta de técnico no se ve, y el servidor rechaza esas '
                'operaciones aunque se intenten por otro medio.',
            'Para registrar, eliminar una balanza o generar un código, pide a '
                'un administrador que lo haga. Desde la consola no se pueden '
                'cambiar los roles de una cuenta existente.',
            'Si te confirman que tu cuenta ya es administradora, cierra sesión '
                'con **SALIR** y vuelve a ingresar.',
            'En ventanas angostas la barra superior muestra sólo íconos: '
                '**ADMINISTRACIÓN** es el escudo, y su nombre aparece al dejar '
                'el puntero encima.',
          ]),
        ],
      ),
    ],
  );
}
