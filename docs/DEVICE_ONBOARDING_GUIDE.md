# Device onboarding guide and in-console help (WEB Prompt 44)

The console has a help section, **AYUDA**, with a practical manual in Spanish for the
staff of Balanzas Hook. Its first guide explains how to register a new scale, enroll
its Android tablet and check that it is ready for remote assistance, with screenshots
of the console and of a real tablet. This document holds **the same manual**,
generated from the code of the console, and explains how the help is built, where
its screenshots come from and how to change it.

The manual itself is in Spanish, as in the console; the rest of this document is in
English, like the other documents of the repository.

## Where it is

| Place | Who | Opens |
|---|---|---|
| Header switch, **AYUDA** (the `?` icon in narrow windows) | everybody: `admin` and `tecnico` | the help, on the guide it last showed |
| **AYUDA** in the header of **DISPOSITIVOS**, in the panel | everybody | *Agregar una balanza nueva* |
| **AYUDA** in the header of **ADMINISTRACIÓN** > **Dispositivos** | `admin` | *Agregar una balanza nueva* |

The help has a back button at the top that names the place it was opened from
(**VOLVER AL PANEL**, **VOLVER AL HISTORIAL**, **VOLVER A ADMINISTRACIÓN**), and the
usual notice with **VOLVER A LA ASISTENCIA** while an assistance is live.

## The manual

Text in **bold** is a name the console or the Android application really shows.
Examples of names, identifiers and codes are fictitious. The pictures are the files of
`assets/help/` the console shows.

<!-- help-guides:begin. Written by tool/help/sync_guide_doc.dart from lib/features/help/data/help_catalog.dart: do not edit by hand. -->

## Permisos según el rol

La ayuda muestra a cada persona sólo la frase de su rol; aquí están las dos.

- **Administrador:** Tu cuenta es **administradora**: puedes registrar balanzas, generar códigos de activación, re-enrolar tablets y eliminar balanzas desde **ADMINISTRACIÓN**, además de atender asistencias.
- **Técnico:** Tu cuenta es de **técnico**: puedes consultar estas guías y atender asistencias. Crear dispositivos, generar códigos de activación, re-enrolar tablets y eliminar balanzas requiere una cuenta **administradora**: pide a un administrador que haga esos pasos.

Los pasos marcados **Requiere administrador** le muestran a un técnico, además, esta nota: Este paso requiere una cuenta administradora. Con una cuenta de técnico no aparece **ADMINISTRACIÓN**: pide a un administrador que lo haga.

## Agregar una balanza nueva

Cómo registrar una balanza en la consola, activar su tablet Android y comprobar que está lista para recibir asistencia remota.

Antes de empezar, ten a mano:

- La tablet Android de la balanza, cargada y con acceso a Internet.
- El APK de producción de **Asistencia remota** de Balanzas Hook, que se distribuye internamente.
- Una cuenta **administradora** de esta consola, para los pasos 2 y 3.
- Una persona junto a la tablet para los pasos 4 a 7: escribe el código, habilita la accesibilidad y acepta la asistencia de prueba.

> **Nota:** Los nombres en negrita son los que aparecen en la consola y en la tablet. Los ejemplos de nombres y códigos son ficticios. Las capturas de la consola son de un entorno de prueba; las de la tablet, de una T10A con Android 16: en otras tablets los menús de Android pueden verse distintos. Toca una captura para verla más grande.

### Paso 1. Preparar la tablet

1. Instala en la tablet el APK de producción de **Asistencia remota**. Usa sólo el archivo que Balanzas Hook distribuye internamente.
2. Comprueba que la tablet tiene Internet: que está conectada a una red Wi-Fi o de datos y que, por ejemplo, abre una página web en el navegador.
3. Verifica que es la aplicación de producción: en la lista de aplicaciones se llama **Asistencia remota** y tiene el ícono de Balanzas Hook. La de desarrollo se llama **DEV Asistencia remota**; una versión de desarrollo anterior aparece como **remote_control_device**, con el ícono de Flutter.

![Buscador de aplicaciones de Android con la palabra Asistencia y un resultado: Asistencia remota, con el ícono de Balanzas Hook.](../assets/help/tablet-buscar-app.webp)

*En la tablet: el buscador de aplicaciones con **Asistencia remota**, la de producción.*

4. Abre **Asistencia remota**. Si nunca fue activada, muestra la pantalla **Activar dispositivo**: déjala así para el paso 4, «Activar la tablet».

> **Nota:** La activación de la aplicación de desarrollo no sirve para producción: cada aplicación se activa por separado, contra su propio servidor.

> **Importante:** Si la tablet ya tenía **Asistencia remota** de producción, actualízala instalando el APK nuevo encima. No la desinstales antes: desinstalarla borra su activación y habría que re-enrolarla.

### Paso 2. Crear el dispositivo en la web

> **Requiere administrador.**

1. Ingresa a la consola con una cuenta administradora.
2. Abre **ADMINISTRACIÓN** en la barra superior. En pantallas angostas es el ícono del escudo.
3. Entra en la pestaña **Dispositivos**.
4. Pulsa **NUEVO DISPOSITIVO** (en pantallas angostas, **NUEVO**). Se abre el formulario **Nuevo dispositivo**.

![La sección ADMINISTRACIÓN de la consola, pestaña Dispositivos: la lista de balanzas y el botón NUEVO DISPOSITIVO resaltado.](../assets/help/web-01-administracion.webp)

*En la consola: **ADMINISTRACIÓN** > **Dispositivos**, con **NUEVO DISPOSITIVO** arriba a la derecha.*

5. Completa los campos y pulsa **CREAR DISPOSITIVO**.

Los campos del formulario:

- **Nombre** — Cómo se va a ver la balanza en el panel, en el historial y en la pantalla de la tablet. Hasta 100 caracteres. El servidor no lo exige, pero sin nombre la balanza sólo se reconoce por su identificador.
- **Alias** — Cómo llama el cliente a la tablet. Opcional, hasta 60 caracteres en una sola línea. Se ve junto al nombre y al identificador, y no reemplaza a ninguno de los dos.
- **Fabricante** — El de la tablet. Opcional, hasta 100 caracteres.
- **Modelo** — El de la tablet. Opcional, hasta 100 caracteres.
- **Versión de Android** — Opcional, hasta 50 caracteres.
- **Versión de la aplicación** — Opcional, hasta 50 caracteres.

![Ventana Nuevo dispositivo: el campo Nombre con Cliente Demo - Sucursal Sur - Balanza 3, el Alias y los campos técnicos vacíos y el botón CREAR DISPOSITIVO resaltado.](../assets/help/web-02-nuevo-dispositivo.webp)

*El formulario **Nuevo dispositivo** con un nombre de ejemplo, y el alias y los datos técnicos vacíos.*

Los datos técnicos (fabricante, modelo y versiones) pueden quedar vacíos: la tablet los informa al activarse y puede reemplazar lo que escribas. El identificador no se escribe: lo genera el servidor.

Para el nombre, usa uno que diga de quién es la balanza y cuál es, siempre en el mismo orden: cliente, lugar y balanza. Por ejemplo:

- Cliente Demo - Planta Norte - Balanza 1
- Acopio Ejemplo - Báscula de camiones
- Molino Prueba - Sucursal Centro - Tolva 2

6. Aparece **Dispositivo creado**, con el **Identificador del dispositivo** que asignó el servidor. Sigue con el paso 3 desde ahí mismo, o pulsa **CERRAR** si la tablet todavía no está lista.

![Ventana Dispositivo creado con el nombre de la balanza, su identificador y el botón GENERAR CÓDIGO DE ACTIVACIÓN resaltado.](../assets/help/web-03-dispositivo-creado.webp)

***Dispositivo creado**: el identificador que asignó el servidor y **GENERAR CÓDIGO DE ACTIVACIÓN**.*

> **Importante:** Revisa el nombre antes de crear: se puede corregir después con **EDITAR DATOS**. Un dispositivo creado por error se puede eliminar, pero eliminar es definitivo (guía **Eliminar una balanza**).

> **Nota:** Si aparece un aviso de que no se sabe si el dispositivo llegó a crearse (por ejemplo, por un corte de red), revisa el listado antes de volver a intentarlo, o podrías crearlo dos veces. Si ya pasó, la guía **Eliminar una balanza** explica qué hacer con la balanza duplicada.

### Paso 3. Generar la activación

> **Requiere administrador.**

> **Nota:** Genera el código cuando la tablet ya esté preparada (paso 1) y haya alguien junto a ella: vence a los 30 minutos.

1. Si acabas de crear el dispositivo, pulsa **GENERAR CÓDIGO DE ACTIVACIÓN** en **Dispositivo creado**: el código se genera en ese momento.
2. Si no, busca la balanza en **ADMINISTRACIÓN** > **Dispositivos**, abre su menú **ACCIONES** y elige **GENERAR CÓDIGO DE ACTIVACIÓN** (también está en su ficha, **VER FICHA**, en el bloque **ADMINISTRACIÓN**). Esa ventana primero explica qué hace el código: pulsa **GENERAR CÓDIGO**.
3. La ventana **Activar dispositivo** muestra dos valores: el **Identificador del dispositivo**, tres grupos de tres dígitos (por ejemplo, 000-000-000), y el **Código de activación**, de 6 dígitos, separado en dos grupos de tres para dictarlo.

![Ventana Activar dispositivo con el identificador del dispositivo, el código de activación, la hora en que vence, las instrucciones para la tablet y la presencia Offline.](../assets/help/web-04-codigo.webp)

*La ventana **Activar dispositivo**: identificador, código, vencimiento y si la tablet ya se conectó. El código de la captura es de un entorno de prueba y no sirve.*

4. El identificador es el que se ingresa en la tablet junto con el código. Díctale los dos valores a quien está con la tablet, o cópialos con **COPIAR** si los vas a escribir tú.
5. Deja la ventana abierta: abajo indica si el dispositivo está **Online** u **Offline**, y pasa a **Online** cuando la tablet se activa y se conecta.

Lo que hay que saber del código:

- Dura **30 minutos** desde que se genera: la ventana muestra cuándo vence y cuánto falta.
- Sirve **una sola vez**.
- Se muestra una sola vez: si cierras la ventana, no se puede volver a ver. Genera otro.
- Generar otro código invalida el anterior, aunque no haya vencido.
- Deshabilitar el dispositivo invalida sus códigos pendientes, también si después se vuelve a habilitar.
- Después de 5 intentos fallidos con un código, el servidor lo invalida.
- Sólo se puede generar para un dispositivo habilitado.

> **Importante:** Mientras el código está vigente, cualquier tablet que lo use se activa como esta balanza. No lo publiques en grupos ni en capturas de pantalla, y no lo guardes. El identificador, en cambio, no es una contraseña: sólo dice qué balanza es.

### Paso 4. Activar la tablet

1. Abre **Asistencia remota** en la tablet. Muestra la pantalla **Activar dispositivo**.
2. En **Identificador del dispositivo**, escribe el identificador del paso 3, con sus guiones.
3. En **Código de activación**, escribe los 6 dígitos, sin espacios.
4. Pulsa **Activar**.

![Pantalla de la aplicación Asistencia remota con el logo de Balanzas Hook, el título Activar dispositivo, los campos Identificador del dispositivo y Código de activación, y el botón Activar resaltado.](../assets/help/tablet-activar.webp)

*En la tablet: la pantalla **Activar dispositivo**, con sus dos campos y **Activar**.*

5. La tablet pasa a su pantalla principal. Comprueba que en **NOMBRE** aparece el nombre que pusiste en la web, en **DISPOSITIVO** el identificador, y que **CONEXIÓN** dice **Conectado**.

![Pantalla principal de Asistencia remota: DISPOSITIVO y NOMBRE con sus valores ocultos, CONEXIÓN Conectado resaltado y el botón SOLICITAR ASISTENCIA.](../assets/help/tablet-pantalla-principal.webp)

*La pantalla principal de la tablet activada, con **CONEXIÓN**: **Conectado**. El identificador y el nombre de la tablet real están ocultos en la captura.*

Lo que puede mostrar la tablet:

- **Conectando... o Reconectando...** — Espera unos segundos: la aplicación se conecta sola.
- **Sin conexión** — La tablet no llega al servidor. Revisa su Internet (guía **Solución de problemas**).
- **El identificador o el código no son válidos, o el código ya expiró.** — El servidor rechazó el código. Revisa lo escrito o genera un código nuevo (paso 3).
- **No se pudo contactar al servidor.** — La tablet no tiene Internet o el servidor no responde. Revisa la conexión y vuelve a intentarlo; si el código venció, genera otro.

> **Nota:** Si la tablet ya estaba activada y muestra su pantalla principal, no pide código. Para cambiar su activación, consulta la guía **Re-enrolar una tablet**.

### Paso 5. Habilitar accesibilidad

El servicio de accesibilidad **Control remoto de asistencia** es el que ejecuta en la tablet lo que hace el técnico: toques, gestos, **Atrás**, **Inicio**, **Recientes** y el texto que escribe. Sin él, el técnico puede ver la pantalla compartida, pero no controlarla.

Sólo actúa durante una asistencia que el usuario aceptó en la tablet; fuera de una asistencia no ejecuta nada. Tenerlo habilitado no autoriza a nadie: cada asistencia hay que aceptarla.

1. En la tablet, abre **Configuración** (los ajustes de Android) y entra en **Accesibilidad**.

![La lista de Configuración de Android, con la opción Accesibilidad resaltada.](../assets/help/tablet-configuracion.webp)

*En la tablet: **Configuración**, con **Accesibilidad**.*

2. En **Apps descargadas**, toca **Control remoto de asistencia**, el que tiene el ícono de Balanzas Hook. Según el fabricante y la versión de Android, este apartado puede llamarse de otra forma o estar más abajo.

![Pantalla Accesibilidad de Android: en Apps descargadas hay dos servicios llamados Control remoto de asistencia, uno con el ícono de Flutter y otro, resaltado, con el ícono de Balanzas Hook.](../assets/help/tablet-accesibilidad.webp)

***Accesibilidad** > **Apps descargadas**. El resaltado es el de producción, con el ícono de Balanzas Hook. El de arriba, con el ícono de Flutter, es de una versión de desarrollo anterior: no es ese.*

3. Activa **Usar Control remoto de asistencia**.

![Página Control remoto de asistencia en la configuración de Android, con el interruptor Usar Control remoto de asistencia activado y resaltado, y la descripción del servicio.](../assets/help/tablet-servicio.webp)

*La página del servicio: el interruptor **Usar Control remoto de asistencia** (en la captura, ya activado) y, debajo, para qué se usa.*

4. Android pregunta **¿Deseas permitir que Control remoto de asistencia tenga el control total del dispositivo?**. Es el aviso de Android para cualquier servicio de accesibilidad. Léelo con el usuario y, si está de acuerdo, pulsa **Permitir**.

![Aviso de Android: Deseas permitir que Control remoto de asistencia tenga el control total del dispositivo, con Ver y controlar la pantalla, Ver y realizar acciones, y los botones Permitir, resaltado, Rechazar y Desinstalar.](../assets/help/tablet-aviso.webp)

*El aviso de Android al activarlo: **Permitir** lo habilita; **Rechazar** lo deja apagado.*

5. Vuelve a **Asistencia remota**.

> **Importante:** Lo habilita el usuario de la tablet, a mano. Ni la aplicación ni la consola pueden hacerlo por él.

> **Nota:** Durante una asistencia, si el servicio está apagado, la tablet muestra **Control remoto: requiere habilitar accesibilidad** y el botón **HABILITAR CONTROL REMOTO**, que abre los ajustes de accesibilidad de Android. Con el servicio habilitado y la asistencia activa dice **Control remoto: habilitado**.

Cómo distinguir producción de desarrollo:

- **Producción** — La aplicación **Asistencia remota** y el servicio **Control remoto de asistencia**, los dos con el ícono de Balanzas Hook.
- **Desarrollo** — La aplicación **DEV Asistencia remota** y el servicio **DEV Control remoto de asistencia**. Una versión de desarrollo anterior aparece como **remote_control_device**, y su servicio con el mismo nombre que el de producción pero con el ícono de Flutter. No es para balanzas de clientes.

Si las dos aplicaciones están en la misma tablet, habilita el servicio de la que se usa: habilitar el otro deja sin control remoto a la de producción.

> **Nota:** En Android 13 o posterior, si el APK se instaló abriéndolo desde la propia tablet, el servicio puede aparecer desactivado como configuración restringida. Abre la información de la aplicación **Asistencia remota** en **Configuración**, elige en su menú la opción que permite la configuración restringida y vuelve a intentarlo. El texto exacto depende del fabricante.

> **Nota:** Android puede apagar el servicio cuando se actualiza la aplicación. Revísalo después de cada actualización.

### Paso 6. Comprobar desde la web

1. Abre **PANEL**. En **DISPOSITIVOS**, busca la balanza por su nombre, su alias o su identificador.
2. Verifica que aparece **Online**. Si dice **Offline**, revisa **CONEXIÓN** en la tablet (guía **Solución de problemas**).

![El panel de la consola: resumen de actividad, la lista DISPOSITIVOS con una balanza Online y tres Offline, y SOLICITUDES DE ASISTENCIA sin solicitudes.](../assets/help/web-05-panel.webp)

*En la consola: **PANEL** > **DISPOSITIVOS**, con la balanza de ejemplo **Online**, su batería y la versión de la aplicación.*

3. Abre su ficha, con la fila o con **VER FICHA**. En **DATOS DEL DISPOSITIVO**, revisa el nombre, el alias, el **ID público** y el fabricante y modelo que informó la tablet.
4. En **DIAGNÓSTICO ANDROID**, revisa la **Versión instalada** de la aplicación, la **Batería** y el **Estado de carga**. Si dice que el servidor no tiene ningún diagnóstico, puede ser una versión de la aplicación que no lo envía: no impide la asistencia.
5. En **APLICACIONES DE BALANZAS HOOK**, revisa las aplicaciones instaladas, su versión y la fecha de la última comprobación. Si la tablet todavía no las informó o alguna aparece sin información, mira **Solución de problemas**: tampoco impide la asistencia.

![Ficha del dispositivo: nombre e identificador, Online, estado actual, acciones de administración, diagnóstico Android con versión 1.0.0 y batería al 86 % cargando, e historial de intervenciones.](../assets/help/web-06-ficha.webp)

*La ficha de la balanza: **ESTADO ACTUAL**, **DIAGNÓSTICO ANDROID** y el historial de asistencias.*

6. Haz una asistencia de prueba, como se explica a continuación.

Asistencia de prueba, siempre con el consentimiento de quien está en la tablet:

1. En la tablet, el usuario pulsa **SOLICITAR ASISTENCIA**.
2. En la consola, la solicitud aparece en **SOLICITUDES DE ASISTENCIA** y la fila de la balanza dice **SOLICITA ASISTENCIA**. Pulsa **TOMAR SOLICITUD**.

![Panel con la fila de la balanza marcada SOLICITA ASISTENCIA y el botón TOMAR SOLICITUD resaltado, y la solicitud en Esperando técnico a la derecha.](../assets/help/web-07-tomar-solicitud.webp)

*La balanza pide asistencia: **TOMAR SOLICITUD**, en su fila o en **SOLICITUDES DE ASISTENCIA**.*

3. La tablet muestra **Asistencia técnica**, la lista de lo que el técnico podrá hacer y la pregunta **¿Desea permitir la asistencia?**. El usuario pulsa **PERMITIR**.
4. En la consola, la fila dice **AUTORIZADA**. Pulsa **INICIAR ASISTENCIA**.

![Panel con la fila de la balanza marcada AUTORIZADA y el botón INICIAR ASISTENCIA resaltado; a la derecha, la solicitud asignada al técnico.](../assets/help/web-08-iniciar-asistencia.webp)

*El usuario aceptó: la fila dice **AUTORIZADA** y aparece **INICIAR ASISTENCIA**.*

5. Android pregunta en la tablet si se permite compartir la pantalla, y el usuario lo acepta. La línea **Pantalla:** de la tablet pasa a **Pantalla: compartiendo**.
6. En la consola, la sección **ASISTENCIA REMOTA** muestra la pantalla de la tablet. Prueba un toque y el botón **Atrás**.

![Sección ASISTENCIA REMOTA en curso: la imagen de una tablet simulada, los botones Atrás, Inicio, Recientes, Texto y Acción, y FINALIZAR ASISTENCIA resaltado.](../assets/help/web-09-asistencia.webp)

*La asistencia en curso: la pantalla de la tablet, los controles y **FINALIZAR ASISTENCIA**. En la captura, la tablet es simulada.*

> **Importante:** Sin **PERMITIR** en la tablet, y sin aceptar el aviso de Android para compartir la pantalla, no hay imagen ni control. Ese consentimiento no se puede saltear desde la consola.

> **Nota:** Sólo se puede tomar la solicitud de una balanza **Online**, y cada técnico puede tener una sola asistencia abierta a la vez.

### Paso 7. Finalizar la prueba

1. En la consola, pulsa **FINALIZAR ASISTENCIA**. El usuario también puede finalizarla en la tablet, con su botón **FINALIZAR ASISTENCIA**.
2. En la consola, la sección **ASISTENCIA REMOTA** deja de mostrar la pantalla de la tablet.
3. En la tablet aparece **Asistencia finalizada**: «El técnico ya no puede controlar esta tablet ni ver su pantalla.» Android deja de indicar que la pantalla se está compartiendo.
4. Si corresponde, abre **HISTORIAL**: la asistencia figura **Finalizada**, con la balanza, el técnico y quién la finalizó.
5. Deja la tablet en su pantalla principal, con **CONEXIÓN**: **Conectado**.

> **Nota:** Si después de finalizar Android sigue indicando que la pantalla se comparte, anota la hora y la balanza y reporta el caso.

## Re-enrolar una tablet

Cuándo y cómo volver a activar una balanza que ya existe en la consola: después de reinstalar la aplicación, de borrar sus datos o de reemplazar la tablet.

Re-enrolar es generar un código nuevo para un dispositivo que ya existe y activar con él una tablet. El dispositivo conserva su nombre, su identificador y su historial; la tablet recibe una credencial nueva y la anterior deja de valer.

### Cuándo usarlo

- Se reinstaló **Asistencia remota** o se borraron sus datos: la tablet vuelve a mostrar **Activar dispositivo**.
- Se reemplazó la tablet de una balanza por otra y se quiere conservar el mismo dispositivo, con su nombre y su historial.
- La tablet muestra **Autenticación rechazada**, el dispositivo está habilitado en la consola y **Reintentar** no lo resuelve.

No hace falta re-enrolar:

- Si la balanza sólo aparece **Offline**: es un problema de conexión (guía **Solución de problemas**).
- Si el dispositivo está deshabilitado: un administrador lo habilita con **HABILITAR** y, en la tablet, el usuario pulsa **Reintentar**. La credencial que tenía vuelve a valer.
- Para una balanza nueva: usa la guía **Agregar una balanza nueva**.
- Si la balanza quedó registrada dos veces, o se da de baja para siempre: guía **Eliminar una balanza**.

### Qué hace el servidor

- **Al generar el código** — Los códigos pendientes de ese dispositivo dejan de servir. La tablet actual sigue conectada y su asistencia, si hay una, continúa.
- **Cuando una tablet usa el código** — En una sola operación, el servidor revoca la credencial anterior, corta las conexiones de la tablet que la usaba, finaliza la asistencia abierta con ese dispositivo (figura finalizada por el **Sistema**, y su solicitud queda completada) y entrega la credencial nueva.
- **Después** — La tablet anterior ya no puede conectarse: el servidor rechaza su credencial y muestra **Autenticación rechazada**. Las credenciales de otras balanzas no cambian.

### Antes de empezar

> **Importante:** Cuando la tablet use el código nuevo se corta, sin preguntar, cualquier asistencia abierta con esa balanza, tuya o de otro técnico. Si alguien puede estar atendiéndola, coordina antes. Generar el código, en cambio, no interrumpe nada.

Si tienes una asistencia abierta con esa balanza, la ventana del código te lo avisa: «Tienes una asistencia en curso con este dispositivo: terminará cuando una tablet use el código.» Las asistencias de otros técnicos no se ven en tu consola.

### Generar el código nuevo

> **Requiere administrador.**

1. Abre **ADMINISTRACIÓN** > **Dispositivos** y busca la balanza.
2. En su menú **ACCIONES**, elige **RE-ENROLAR**. Si el dispositivo nunca se vio conectado, la acción se llama **GENERAR CÓDIGO DE ACTIVACIÓN**: es la misma operación.
3. Lee los avisos de la ventana **Re-enrolar dispositivo** y pulsa **GENERAR CÓDIGO**.
4. Pasa a quien está con la tablet el **Identificador del dispositivo**, que es el mismo de siempre (re-enrolar no lo cambia), y el **Código de activación** nuevo.

![Ventana Re-enrolar dispositivo con la balanza de ejemplo, la lista de consecuencias y los botones CANCELAR y GENERAR CÓDIGO, este resaltado.](../assets/help/web-10-reenrolar.webp)

*La ventana **Re-enrolar dispositivo**: qué pasa con los códigos y con la tablet anterior, antes de **GENERAR CÓDIGO**.*

> **Nota:** Valen las mismas reglas que en la primera activación: dura 30 minutos, sirve una sola vez y se muestra una sola vez.

### Activar la tablet con el código nuevo

Primero hay que llegar al formulario **Activar dispositivo**. Depende de cómo esté la tablet:

- **Reinstalada, con los datos borrados, o una tablet nueva** — La aplicación muestra **Activar dispositivo** al abrirla.
- **Muestra Autenticación rechazada** — Pulsa **Activar de nuevo**. La activación guardada se conserva hasta que la nueva se complete, y **Cancelar** vuelve atrás.
- **Activada y funcionando** — La aplicación no pide código. Para re-enrolarla habría que reinstalarla o borrar sus datos; si funciona, normalmente no hace falta.

1. En **Identificador del dispositivo**, escribe el identificador.
2. En **Código de activación**, escribe el código nuevo, sin espacios.
3. Pulsa **Activar**.
4. Comprueba que la tablet muestra el nombre de la balanza y **CONEXIÓN**: **Conectado**, y que en la consola aparece **Online**.
5. Si la aplicación se reinstaló o es una tablet nueva, revisa que **Control remoto de asistencia** esté habilitado (paso 5 de **Agregar una balanza nueva**).
6. Si reemplazaste la tablet, la anterior queda en **Autenticación rechazada**: ya no puede recibir asistencias como esa balanza.

## Eliminar una balanza

Cuándo eliminar una balanza de la consola y cuándo conviene re-enrolarla o deshabilitarla, incluido el caso de una balanza registrada dos veces.

Eliminar un dispositivo lo quita para siempre: deja de figurar en el panel y en **ADMINISTRACIÓN**, su tablet no puede volver a conectarse como esa balanza y no se puede restaurar. Su historial de asistencias se conserva.

> **Importante:** No se puede deshacer. Si dudas, deshabilítalo: un dispositivo deshabilitado se puede volver a habilitar.

### Eliminar, re-enrolar o deshabilitar

- **Re-enrolar** — La balanza sigue existiendo y se va a seguir usando: se cambió su tablet, o se reinstaló la aplicación o se borraron sus datos. Conserva su nombre, su identificador y su historial (guía **Re-enrolar una tablet**).
- **Deshabilitar** — La balanza deja de usarse por un tiempo: mantenimiento, una tablet perdida o una sucursal cerrada. La tablet se desconecta y no puede pedir asistencia hasta que se vuelva a habilitar con **HABILITAR**.
- **Eliminar** — La balanza no tiene que existir más: se registró dos veces, se creó por error o de prueba, o se dio de baja para siempre.

### Balanzas duplicadas

Pasa cuando una misma balanza se registró dos veces: por ejemplo, si se creó de nuevo porque no se sabía si la primera vez había funcionado. En **ADMINISTRACIÓN** > **Dispositivos** aparecen dos con el mismo nombre, o uno parecido, y distinto identificador. No re-enroles la tablet en las dos: deja una sola.

1. Decide cuál se queda: normalmente la que tiene historial o la que usa la tablet. La tablet muestra su identificador en **DISPOSITIVO**.
2. Si la tablet usa la que vas a eliminar, actívala primero en la que se queda: genera un código en esa y úsalo en la tablet (guía **Re-enrolar una tablet**).
3. Elimina la otra con **ELIMINAR DISPOSITIVO**, como se explica más abajo.
4. Comprueba que queda una sola, **Online**, y que la tablet muestra el identificador de la que se quedó.

> **Nota:** Si eliminas primero la que usaba la tablet, no se pierde nada más: la tablet muestra **Autenticación rechazada**. Pulsa **Activar de nuevo** y actívala con un código de la que se quedó.

### Antes de eliminar

> **Importante:** Un dispositivo eliminado no se puede restaurar, habilitar ni re-enrolar, y su identificador no se vuelve a usar.

- Si la balanza tiene una asistencia en curso, tuya o de otro técnico, el servidor no la elimina: hay que finalizar la asistencia primero.
- Sus solicitudes de asistencia abiertas se cancelan.
- Su historial se conserva: sus asistencias siguen en **HISTORIAL**, con su nombre, su alias y su identificador.
- La tablet se desconecta en el momento. Se puede activar después en otro dispositivo, con un código nuevo.

### Eliminar el dispositivo

> **Requiere administrador.**

1. Abre **ADMINISTRACIÓN** > **Dispositivos** y busca la balanza por su nombre, su alias o su identificador.
2. En su menú **ACCIONES**, elige **ELIMINAR DISPOSITIVO**. También está en su ficha, **VER FICHA**, en el bloque **ADMINISTRACIÓN**.
3. En la ventana **¿Eliminar el dispositivo?**, comprueba el nombre y el identificador, y lee lo que va a pasar.
4. Pulsa **ELIMINAR DISPOSITIVO**. La ventana se cierra, la consola avisa que se eliminó y la balanza sale del listado.

### Si no se puede eliminar

- **Tiene una asistencia en curso** — Espera a que termine, o finalízala si es tuya, y vuelve a intentarlo. Si la asistencia es tuya, la ventana ya lo avisa y no deja eliminar.
- **Ya no existe** — Otro administrador la eliminó antes. El listado se actualiza solo.
- **No llegó la respuesta del servidor** — La consola revisa el listado antes de dejarte intentarlo otra vez: si la balanza ya no figura, se eliminó; si sigue, no. Si tampoco puede leer el listado, pulsa **COMPROBAR DE NUEVO**.
- **Quedó eliminada, pero la tablet no terminó de desconectarse** — Pulsa **REPETIR ELIMINACIÓN** para completarlo.

## Solución de problemas

Respuestas breves a los problemas más comunes, separadas por tipo: conexión, enrolamiento, accesibilidad, consentimiento de captura y permisos de la consola.

> **Nota:** La consola sólo sabe lo que le informa el servidor: si una tablet está conectada, sus datos y su último diagnóstico. No ve la red de la tablet ni sus ajustes de Android; por eso, muchas veces, la respuesta está en lo que muestra la tablet.

### La tablet no tiene Internet

*Tipo de problema: Conexión.*

- En la tablet, **CONEXIÓN** dice **Sin conexión**, o **Conectando...** durante mucho tiempo. Al activar puede aparecer «No se pudo contactar al servidor. Verificá la conexión e intentá de nuevo.»
- Revisa que la tablet esté conectada a una red Wi-Fi o de datos y que abra una página web en el navegador.
- Cuando vuelve Internet, la aplicación se reconecta sola. No hace falta re-enrolar.

### El dispositivo aparece Offline

*Tipo de problema: Conexión.*

**Offline** quiere decir que ahora la tablet no tiene una conexión abierta con el servidor. La consola no sabe por qué: mira qué muestra la tablet.

- **Conectado** — Espera unos segundos y pulsa **ACTUALIZAR** en la consola.
- **Conectando... o Reconectando...** — Hay un problema de red o del servidor; la aplicación reintenta sola.
- **Sin conexión** — La tablet no tiene Internet (respuesta anterior).
- **Autenticación rechazada** — El servidor rechazó su credencial: el dispositivo está deshabilitado o fue eliminado, o la balanza se activó en otra tablet. Revisa en **ADMINISTRACIÓN**: si dice **DESHABILITADO**, habilítalo; si ya no figura, fue eliminado y la tablet se activa en otro dispositivo, con un código nuevo; si no, re-enrola la tablet.
- **Activar dispositivo** — La tablet no está activada (respuestas de enrolamiento).

Si la tablet está apagada o nadie puede verla, pide que la enciendan y abran **Asistencia remota**.

### Falta una aplicación, o la lista está desactualizada

*Tipo de problema: Conexión.*

**APLICACIONES DE BALANZAS HOOK** muestra el último informe que envió la tablet, con su fecha. No es información en tiempo real: si la tablet está **Offline**, puede haber cambiado desde entonces. Está en la ficha del dispositivo, en **VER APLICACIONES** de cada solicitud abierta y debajo de la pantalla durante una asistencia.

- **Instaladas** — La tablet las encontró en esa comprobación. Se muestra la versión, si se conoce.
- **No detectadas** — La tablet las buscó en esa comprobación y no las encontró.
- **Sin información** — La versión de **Asistencia remota** de esa tablet no las comprueba. No quiere decir que no estén instaladas: pregunta a quien está en la tablet o míralo durante una asistencia.
- **La tablet todavía no informó sus aplicaciones** — No se sabe cuáles tiene. Puede ser una versión de **Asistencia remota** que no las informa.

![Ventana Aplicaciones de Balanzas Hook: última comprobación recibida, dos aplicaciones instaladas con su versión, una no detectada y seis sin información.](../assets/help/web-11-aplicaciones.webp)

***VER APLICACIONES** en una solicitud: la fecha de la última comprobación, las instaladas con su versión y, aparte, las no detectadas y las que están sin información.*

**ACTUALIZAR**, junto a la lista, vuelve a pedir al servidor el último informe recibido. No hace que la tablet compruebe otra vez sus aplicaciones ni afecta a una asistencia en curso.

### El código de activación venció

*Tipo de problema: Enrolamiento.*

- El código dura 30 minutos. En la consola, la ventana del código lo indica: «El código venció y ya no sirve. Genera otro para activar la tablet.»
- En la tablet aparece «El identificador o el código no son válidos, o el código ya expiró.»
- Un administrador genera otro con **GENERAR OTRO CÓDIGO**, o desde **ACCIONES** en **ADMINISTRACIÓN** > **Dispositivos**. Mejor con la tablet ya preparada.

### El código ya se usó o no es válido

*Tipo de problema: Enrolamiento.*

Para no dar pistas a quien intente adivinar, el servidor responde lo mismo a un código equivocado, vencido, ya usado o invalidado, y la tablet sólo dice «El identificador o el código no son válidos, o el código ya expiró.» Revisa:

- Que el identificador sea el de esa balanza, con sus guiones, y que el código tenga 6 dígitos, sin espacios.
- Que sea el último código generado: generar otro invalida el anterior, también si lo generó otro administrador.
- Que el dispositivo esté habilitado.
- Que no se haya intentado 5 veces con ese código: después se invalida.

Si hay dudas, genera un código nuevo.

### La aplicación sigue mostrando Activar dispositivo

*Tipo de problema: Enrolamiento.*

- La activación no se completó. Lee el mensaje que aparece en el formulario después de pulsar **Activar** y busca aquí su respuesta.
- «No se pudo guardar la activación en este dispositivo. Intentá de nuevo.»: vuelve a pulsar **Activar**; si el código ya no sirve, genera otro.
- Si la tablet ya funcionaba y vuelve a pedir la activación, seguramente se reinstaló la aplicación o se borraron sus datos: re-enrólala (guía **Re-enrolar una tablet**).
- Comprueba que abres **Asistencia remota** y no **DEV Asistencia remota**: cada una tiene su propia activación.

### La tablet se conecta, pero no permite control remoto

*Tipo de problema: Accesibilidad.*

Durante la asistencia, la tablet muestra una línea **Control remoto:** que dice qué pasa:

- **Control remoto: requiere habilitar accesibilidad** — El servicio está apagado. El usuario pulsa **HABILITAR CONTROL REMOTO** y lo habilita (paso 5 de **Agregar una balanza nueva**, con capturas de cada pantalla).
- **Control remoto: disponible cuando la asistencia esté activa** — La asistencia todavía se está conectando: espera.
- **Control remoto: suspendido hasta confirmar con el servidor** — La tablet perdió la conexión con el servidor; se reanuda cuando vuelve.
- **Control remoto: deshabilitado en esta asistencia** — Android detuvo la captura de pantalla y el control se retiró con ella. Finaliza la asistencia y empieza otra.

En la consola, el aviso «El dispositivo no tiene habilitado el control remoto.» quiere decir lo mismo que la primera línea. Revisa también que el servicio habilitado sea **Control remoto de asistencia** con el ícono de Balanzas Hook, y no el de **DEV** ni el de una versión de desarrollo anterior, y que no se haya apagado con una actualización.

### No aparece el video

*Tipo de problema: Consentimiento de captura.*

La consola muestra **Esperando pantalla del dispositivo...** hasta recibir la imagen. La línea **Pantalla:** de la tablet indica la causa:

- **Pantalla: esperando autorización** — Android pregunta si se permite compartir la pantalla: el usuario tiene que aceptarlo.
- **Pantalla: permiso rechazado** — El usuario no aceptó compartir la pantalla. Finaliza la asistencia y empieza otra: Android vuelve a preguntar.
- **Pantalla: Android detuvo la captura** — La captura se detuvo desde Android. Finaliza la asistencia y empieza otra.
- **Pantalla: error al compartir** — Finaliza la asistencia y empieza otra. Si se repite, reporta el caso.
- **Pantalla: compartiendo** — La tablet envía la imagen. Si la consola sigue esperando, el problema está en la conexión entre las dos.

Una asistencia nueva empieza otra vez por **SOLICITAR ASISTENCIA** y **PERMITIR** en la tablet.

En la consola, **Conexión WebRTC**, dentro de la asistencia, muestra el estado de la conexión y si llega video. Avisos como **Conexión interrumpida** o **Transmisión no disponible** indican un problema de red, no de permisos. La consola no puede confirmar la causa exacta.

### El alias no es el que esperaba

*Tipo de problema: Permisos de la consola.*

Una balanza se reconoce por tres datos distintos. La consola los muestra juntos en el panel, la ficha, las solicitudes, la asistencia y el historial:

- **Nombre**: el administrativo. Lo escribe un administrador.
- **Alias**: cómo la llama el cliente. Lo puede cambiar quien usa la tablet, en **Nombre de la tablet** (aplicación 1.2.0 o posterior), o un administrador. Puede no tener.
- **ID público**: el identificador que asignó el servidor. No cambia nunca: ante la duda, es el que vale.

Para cambiar el alias desde la consola hace falta el rol Administrador: en **ADMINISTRACIÓN** > **Dispositivos**, menú **ACCIONES** > **EDITAR DATOS**. Para quitarlo, deja el campo **Alias** vacío y pulsa **GUARDAR CAMBIOS**. Un técnico puede verlo, pero no editarlo.

- Un cambio del alias se ve en la consola sin recargar la página, también durante una asistencia, que sigue como estaba.
- El historial muestra el nombre y el alias que la balanza tiene ahora, no los que tenía durante cada asistencia. Se ve la próxima vez que se consulta.
- Si la tablet y un administrador lo cambian a la vez, queda el último que se guardó.

> **Nota:** Si al guardar no llega la respuesta, la consola conserva lo que escribiste y muestra el valor actual del servidor. Lo enviado todavía podría llegar con demora y aplicarse después: revisa el valor antes de guardar otra vez.

### El técnico no encuentra ADMINISTRACIÓN

*Tipo de problema: Permisos de la consola.*

- **ADMINISTRACIÓN** sólo aparece para cuentas administradoras. Con una cuenta de técnico no se ve, y el servidor rechaza esas operaciones aunque se intenten por otro medio.
- Para registrar, eliminar una balanza o generar un código, pide a un administrador que lo haga. Desde la consola no se pueden cambiar los roles de una cuenta existente.
- Si te confirman que tu cuenta ya es administradora, cierra sesión con **SALIR** y vuelve a ingresar.
- En ventanas angostas la barra superior muestra sólo íconos: **ADMINISTRACIÓN** es el escudo, y su nombre aparece al dejar el puntero encima.

<!-- help-guides:end -->

## What was verified on Android, and how

Every name the guides quote from the application was read in the code of
`remote_control_device` `main` (`0ffa422`, the same as its `origin/main` on
2026-12-22) and is listed with its file in `androidNames` of
`test/features/help/help_catalog_test.dart`. Android's own screens were then seen on
the **T10A** (LUCKYSTAR, Android 16, in Spanish) connected to this computer, with the
production application installed and activated, and the names of those screens are
in `androidSystemNames` of the same test.

| What the guide says | Where it comes from | Verified |
|---|---|---|
| Names of the two applications and of their accessibility services | `android/app/src/{main,production,development}/res/values/strings.xml` | in code, and on the T10A |
| *Activar dispositivo*, its fields, **Activar**, the error messages | `enrollment_page.dart`, `failure_messages.dart` | in code; the screen, on an emulator (below) |
| *DISPOSITIVO*, *NOMBRE*, *CONEXIÓN* and its four states | `ready_page.dart` | in code, and on the T10A |
| *Autenticación rechazada*, **Reintentar**, **Activar de nuevo** | `credential_refused_page.dart` | in code |
| **SOLICITAR ASISTENCIA**, *Asistencia técnica*, **PERMITIR** | `support_panel.dart` | in code |
| *Control remoto: …*, **HABILITAR CONTROL REMOTO** (opens Android's accessibility settings) | `remote_control_status.dart`, device `docs/webrtc/CONTROL_CHANNEL.md` | in code |
| *Pantalla: …*, *Asistencia finalizada*, **FINALIZAR ASISTENCIA** | `remote_session_panel.dart` | in code |
| **Configuración** > **Accesibilidad** > **Apps descargadas** > **Control remoto de asistencia** > **Usar Control remoto de asistencia** | Android | **on the T10A**; other manufacturers word it differently, which the guide says |
| The warning *¿Deseas permitir que Control remoto de asistencia tenga el control total del dispositivo?* with **Permitir**, **Rechazar**, **Desinstalar** | Android | **on the T10A**, quoted and in a screenshot |
| Two services with the same name on one tablet: the production one with the Balanzas Hook icon, an old development one with the Flutter icon | Android | **on the T10A**: its development build predates the *DEV* names, and its launcher name is *remote_control_device* |
| No notification *Compartiendo pantalla* | `MediaProjectionForegroundService.kt` posts it, but the application does not ask for `POST_NOTIFICATIONS` (device `docs/webrtc/SCREEN_SHARING.md`) | **on the T10A**: *Notificaciones: No* and `POST_NOTIFICATIONS: ignore`. The guide speaks of Android's own indicator instead |
| *Restricted settings* on Android 13+ when the APK was opened on the tablet | device `docs/ANDROID_PRODUCTION_BUILD.md` | **no**: the production APK of the T10A was installed with `adb`, so nothing is restricted there |
| Android's question to share the screen | Android | **no**: there was no assistance on the T10A in this prompt (its application talks to the production backend) |
| Android may turn the service off when the app is updated; uninstalling deletes the activation | device `docs/ANDROID_PRODUCTION_BUILD.md` | documented there, not tried here |
| A reinstalled app has to be given the accessibility service again | Android | **no**: the guide only says to check it |

The rule of the device project held throughout: the toggle of the accessibility
service and its *control total* dialog were pressed **by the user, by hand**. Nothing
pressed them through `adb`, and mobile-mcp (whose `UiAutomation` suppresses the
service) was not used. Settings were opened with `am start` and navigated with
`adb shell input tap`; the screen was read with `adb exec-out screencap`. At the end
both services were enabled and bound again, as before.

## Screenshots

18 WebP files in `assets/help/`, about 310 KB in all, each with a caption, a description for
screen readers, and an orange frame around what has to be pressed.

| File | What | Taken |
|---|---|---|
| `tablet-buscar-app` | the launcher search with *Asistencia remota* | T10A |
| `tablet-activar` | *Activar dispositivo* | Android emulator of the T10A's size with the development APK of `remote_control_device` `0ffa422`: the production application of the T10A is activated, and its activation was not touched. The screen is the same in both applications |
| `tablet-pantalla-principal` | the main screen, *CONEXIÓN: Conectado* | T10A; its public id and name are pixelated |
| `tablet-configuracion`, `tablet-accesibilidad`, `tablet-servicio`, `tablet-aviso` | Configuración, Accesibilidad, the service, the *control total* warning | T10A |
| `web-01` … `web-11` | administration, new device, created, code, panel, detail, take the request, start, the assistance, re-enroll, the applications of a device | `tool/help/capture_web.js` in the isolated laboratory, with fictitious data. The code of `web-04` only existed in a disposable database and was replaced right after the screenshot; the video of `web-09` is the simulated tablet |

* **Downloaded from the site of the console, never from the backend.** A screenshot is
  a file of the application, fetched when a guide is shown (`GET
  /assets/assets/help/*.webp`, same origin). Embedding them in `main.dart.js` would
  have kept the help at zero requests, but would have made every load of the console
  about half a megabyte heavier for people who never open the help. The text itself
  is still compiled in. CSP (`img-src 'self'`), Nginx (`image/webp`) and
  `check-bundle.sh` (names) accept them as they are.
* **The guide does not move while they arrive:** each one is drawn with the size of
  its file from the start (`HelpImage.width` / `height`, checked by a test).
* **Pressing one** — pointer, Enter or Space — shows it as large as the window allows,
  with zoom; **CERRAR** or Escape close it. If a file does not arrive, the guide goes on
  and says *No se pudo cargar la captura.*
* **Width:** 300 px for the tablet, 460 for a dialog, up to 860 for a page.

### Taking them again

```bash
# The tablet, 1200 x 1920, with the names TABLET of make_help_images.py:
adb exec-out screencap -p > <dir>/t05-accesibilidad.png        # and the others

# The console, in the laboratory of tool/device_administration (README there):
node tool/help/capture_web.js --admin <json> --web-root <web root> \
  --socket-io <socket.io.min.js> --out <dir>      # on a database without them

# Crop, frame, hide, convert. Without --tablet, the ones of the tablet stay as they are:
python tool/help/make_help_images.py [--tablet <dir>] --web <dir>
```

`capture_web.js` creates *Cliente Demo - Sucursal Sur - Balanza 3*: run it on a fresh
database, or with `--from panel` to keep the first four screenshots. The crops of the
tablet are coordinates of a 1200 × 1920 screen; another tablet needs them measured
again. Before adding a screenshot of a real tablet, hide what identifies it and its
owner (the T10A shows a real public id and a person's name), and never one with a
valid activation code.

## Where the rules come from

| Rule in the guides | Source |
|---|---|
| The code: 30 minutes, once, shown once, five failed attempts, a new one revokes the pending ones, disabling invalidates them for good, only for an enabled device | [backend/ENDPOINTS.md](backend/ENDPOINTS.md), `POST /devices/:id/enrollment` |
| From *Dispositivo creado* the code is issued at once; from ACCIONES the dialog explains it first | `device_administration_launcher.dart` (`startNow`), seen in Chrome |
| Re-enrollment: nothing stops when the code is issued; when it is used, credential revoked, sockets cut, live session closed by `SYSTEM` and its request `COMPLETED`, all in one transaction | [backend/ENDPOINTS.md](backend/ENDPOINTS.md), `POST /device-enrollment/activate` |
| The tablet answers the same to a wrong, expired, used or invalidated code | the same, the undifferentiated `401` |
| The form fields and their limits | `DeviceField` (checked by the catalog test), `POST /devices` |
| Deleting: final (no restore, no enabling, no re-enrolling), the identifier never reused, open requests cancelled, history kept, refused with a live assistance; the duplicated device: enroll the tablet in the one that stays, then delete the other | [backend/ENDPOINTS.md](backend/ENDPOINTS.md), `DELETE /devices/:id`, and [DEVICE_ADMINISTRATION.md](DEVICE_ADMINISTRATION.md#deleting) |
| The applications: the last report, not live; *no information* is not *not installed*; refreshing does not make the tablet check again | [backend/ENDPOINTS.md](backend/ENDPOINTS.md), `GET /devices/:id/applications` |
| A registered value cannot be emptied | [DEVICE_ADMINISTRATION.md](DEVICE_ADMINISTRATION.md#limitations) |
| The roles of an account cannot be changed from the console | [USER_ADMINISTRATION.md](USER_ADMINISTRATION.md) |
| Only an online device's request can be taken; one live assistance per technician | the console (`support_request_card.dart`) and the backend |
| Production and development apps, signatures, updating | device `docs/ANDROID_PRODUCTION_BUILD.md` |

## How the help is built

```text
lib/features/help/
  domain/entities/help_guide.dart        the guides as data; plain Dart
  data/help_catalog.dart                 the four guides and the role sentences
  presentation/widgets/help_blocks.dart  paragraphs, steps, lists, notes, **bold**
  presentation/widgets/help_screenshot.dart   a screenshot, its caption, enlarged
  presentation/widgets/help_guide_view.dart   a guide, its steps as cards
  presentation/widgets/help_center.dart  list of guides + the guide
lib/app/console/help_view.dart           the AYUDA destination of the console
lib/app/console/add_scale_help_button.dart   AYUDA of the lists of devices
assets/help/                             the screenshots
tool/help/guide_markdown.dart            the guides as Markdown (this document)
tool/help/sync_guide_doc.dart            writes / checks this document
tool/help/capture_web.js                 screenshots of the console, in the laboratory
tool/help/make_help_images.py            crops, frames and converts the screenshots
tool/help/scenarios.js, page.js          the Chrome laboratory (README there)
```

* **The text is compiled into the application;** the screenshots are its files (see
  above). The text only uses Latin-1 and the em dash: a character outside the font of
  the console could make Flutter Web download a fallback font. A test keeps it that
  way.
* **Steps around a screenshot keep their numbers:** `HelpSteps.start` goes on where the
  list before the picture stopped.
* **A destination like the others.** `ConsoleDestination.help` is the fifth child of
  the console's `IndexedStack`. It is built the first time it is opened and then kept,
  with the guide it shows; the panel, the assistance, its video and the coordinator
  stay mounted behind it, and the history, the administration (search, filters, tab)
  and an open device detail are found as they were left. **VOLVER AL PANEL / AL
  HISTORIAL / A ADMINISTRACIÓN** returns to the place it was opened from. If the
  account stops being an administrator while the help is open, it returns to the panel.
* **ACTUALIZAR is disabled in the help:** there is nothing to read again.
* **It grants nothing.** The role only chooses sentences. Every reader sees every
  step; the steps of an administrator are marked *Requiere administrador* and, to a
  `tecnico`, say who has to do them. Besides the back button, the list of guides and
  the screenshots, the help has nothing to press: none of it opens an administrative
  dialog, and the backend refuses those operations to a `tecnico` anyway.
* **Accessibility.** Titles and steps are headings (real `<h1>`–`<h6>` elements in
  the browser); the cards of the guide do not merge their text into one node, so a
  screen reader reaches each instruction; notes and warnings are read with *Nota:* /
  *Importante:* first; a screenshot is read as *Ampliar captura.* and what it shows.
  Everything is reachable with Tab and activated with Enter or Space. A screenshot
  first wrapped its button in `excludeSemantics`: Flutter gave it the focus but the
  browser did not, so a screen reader would not have announced it. The laboratory
  found it.
* **Layout.** From 900 px of content the guides are listed on the left; below, they
  are chips above the guide. The guide is never wider than 860 px.

### The header switch

AYUDA is a fourth segment for an administrator and a third one for a technician. A
`SegmentedButton` makes every segment as wide as the widest, so it added a segment as
wide as ADMINISTRACIÓN, and the fixed widths the header used to choose between labels
and icons overflowed. The header now **measures** the labels and the product name with
the font it is drawn with (`TextPainter`), so the same rule holds for Roboto in the
browser, for the square font of the widget tests and for any text size:

* labels when the labelled switch fits, icons otherwise;
* the product name when it fits **whole** next to that switch: it is the first thing
  to give way.

In Chrome a labelled segment of the administrator is 170 px wide (680 px the switch),
and at 1440 px of window an administrator still sees the brand and the four labels.
For a technician the order changed slightly: in the narrow band where the brand and
the labels do not fit together, the labels now win, as they already did for an
administrator.

## Updating the help

1. Change the text in `lib/features/help/data/help_catalog.dart`. Spanish, addressing
   the reader as *tú*, as the rest of the console.
2. A name of a button, a screen or a field goes in `**bold**` and has to be the real
   one. `help_catalog_test.dart` checks every bold name of the console against the
   string literals of `lib/`. Names of the Android application are checked against
   `androidNames`, and those of Android's own screens against `androidSystemNames`, in
   that test: read a new one in `remote_control_device` or on the tablet and add it
   there with where it comes from. When the Android application changes a text,
   nothing here fails: look for it in the catalog.
3. A screenshot is a `HelpImage` with its file in `assets/help/` (lower case, digits
   and `-`, `.webp`), its size in pixels, a caption and a description. The tests check
   the file, its size, that every file is used once, under 60 KB each and 500 KB in
   all. Take it as in *Taking them again*.
4. Rewrite the manual of this document:

   ```bash
   dart run tool/help/sync_guide_doc.dart          # writes it
   dart run tool/help/sync_guide_doc.dart --check  # exit 1 if it differs
   ```

   `test/features/help/help_guide_doc_test.dart` fails while this document and the
   console say different things. Only the part between the markers is generated.
5. A new guide: a value of `HelpGuideId`, its `HelpGuide` in the catalog and in
   `HelpCatalog.guides` (in the order of the menu), and its icon in `helpGuideIcon`
   (the `switch` does not compile without it). The tests that expect four guides
   say what else changed. *Eliminar una balanza* was added this way, after the
   administrative deletion of the backend.
6. Examples are fictitious: no client, no email, no URL, and no six digits in a row
   in the text (the tests refuse them).

## Validation (2026-12-22)

### Automated

```bash
flutter test test/features/help test/app/console/help_widget_test.dart
```

| File | Tests | What |
|---|---|---|
| `test/features/help/help_catalog_test.dart` | 18 | the seven steps in order; which steps need an administrator; the form fields are `DeviceField`'s, with their limits; the rules of the code; the warning of re-enrolling before its steps; the eight problems and their kinds; no role change suggested; paired `**`; Latin-1 only; no codes, URLs or emails; every bold name is real; every screenshot exists with its real size, is used once, has a name the server accepts and a light file; the bundle declares them; the step of accessibility has its four screens and its numbers go on |
| `test/features/help/help_guide_doc_test.dart` | 3 | this document says what the console says; only the generated part is rewritten |
| `test/app/console/help_widget_test.dart` | 28 | the scenarios A–L of the prompt on the whole console over fakes, the history as origin, the role lost with the help open, and the screenshots: proportions, a file of the bundle that decodes, enlarged and closed with CERRAR and Escape, read by a screen reader |

`flutter analyze`: no issues. The whole suite: 3280 tests passed, 1 skipped, in four
groups. Production build with `infra/web/ci/build-web.sh` and
`infra/web/ci/build-artifact.sh`: *Bundle correcto: 49 ficheros*, the 17 screenshots
included.

### In Chrome

[`tool/help`](../tool/help/README.md), with Chrome 159 against an isolated
`remote_control_backend` `main` (`f9e9e80`) over a disposable PostgreSQL, fictitious
devices and a simulated tablet:

| | Scenario | Result |
|---|---|---|
| A | an administrator opens AYUDA | ✔ their permissions, two steps marked |
| B, F | a technician opens AYUDA | ✔ no ADMINISTRACIÓN; told who creates devices and codes; no administrative action in the help; the backend still answers `403` to `POST /devices` |
| C | creating the device | ✔ buttons, the five fields, the rules of the code |
| D | activating on Android | ✔ form, **Activar**, *Conectado*, the accessibility service step by step |
| E | re-enrolling | ✔ its guide; the warning read before the steps; troubleshooting by kind |
| G | AYUDA of **DISPOSITIVOS** (panel and administration) | ✔ opens *Agregar una balanza nueva*, also after reading another guide |
| H | back | ✔ search and filter kept; an assistance behind the help: same peer connection, video still decoding, session still `ACTIVE` |
| I | 360, 768 and 1920 px, both roles, the three guides | ✔ no overflow, no horizontal scroll |
| J | keyboard | ✔ Tab to AYUDA, Enter; Tab to a guide, Enter; Tab to the back button, Space; headings in the page |
| K | SALIR from the help | ✔ login page, nothing of the session kept; the next sign-in starts on the panel |
| L | network | ✔ while opening the help, changing guides and scrolling them to the end, **nothing to the backend** and nothing but the 17 screenshots, each fetched once from the site and answered `200`; ACTUALIZAR disabled there |
| M | the screenshots | ✔ in the step of accessibility; enlarged with a click and with Tab + Enter; Escape closes; 360 and 768 px |

All of them in a debug build with the light theme (12/12), and A, J, L and M again in a
release build with the dark theme (4/4). No exception, overflow, token or password in
the console of the page.

Not validated: the production backend, a real screen reader (the semantics tree and
the focus of the browser were checked), and browsers other than Chrome. The T10A was
used for the screenshots of Android, not for an assistance.
