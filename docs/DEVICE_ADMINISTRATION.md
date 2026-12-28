# Administration of devices and enrollment

WEB Prompt 39, brought up to date in Prompt 40 with Backend Prompt 50, and with the
administrative deletion of Backend Prompt 52 (`DELETE /devices/:id`). How an
administrator creates, edits, enables, disables, enrolls, re-enrolls and deletes devices
from the console, what each operation really does, and what the backend does not (yet)
allow.

The contract is [backend/ENDPOINTS.md](backend/ENDPOINTS.md), "Devices
administration — Web", "Device enrollment" and "Device authentication". The
panel and the device detail are in
[TECHNICIAN_DASHBOARD.md](TECHNICIAN_DASHBOARD.md); the accounts, in
[USER_ADMINISTRATION.md](USER_ADMINISTRATION.md).

## Endpoints used

| Operation | Request | Body |
|---|---|---|
| List | `GET /devices` | — (the read the console already made) |
| Create | `POST /devices` | only the fields that were filled in |
| Edit | `PATCH /devices/:id` | only the fields that changed |
| Enable, disable | `PATCH /devices/:id` | `isActive` alone |
| Activation code, first or new | `POST /devices/:id/enrollment` | none |
| Delete | `DELETE /devices/:id` | none. Answers `204` with no body |

Nothing else was needed, and nothing was invented: there is one endpoint for both
enrolling and re-enrolling. `GET /devices/:id` is not used — the whole list is read
again after each change, because every screen is derived from it.

## Roles

| Role | Console |
|---|---|
| `admin` (alone or with others) | PANEL, HISTORIAL and **ADMINISTRACIÓN**; the detail of a device has an ADMINISTRACIÓN block |
| `tecnico` | PANEL and HISTORIAL, exactly as before: no trace of the administration |
| any other | does not enter the console |

**This is navigation, not security.** The permission is the backend's: since its
Prompt 50 the writes are for `admin` only — the deletion too — and a technician who
calls them without the console gets `403`.

A `403` is shown where it happened and the session goes on; the console also asks the
backend who the user is now, in case the account lost the role
([USER_ADMINISTRATION.md](USER_ADMINISTRATION.md#the-account-stops-being-an-administrator)).
A `401` ends it through the same event as every other list
(`UserSessionInvalidated`).

## Architecture

```text
lib/features/device_administration/
  domain/      DeviceField (what may be written, its limits), EnrollmentCode,
               EnrollmentCodeValidity, the failures with a code of their own
               (DeviceActiveAssistanceFailure, DeviceRevocationIncompleteFailure),
               the use cases, DeleteDevice and IsDeviceListed among them
  data/        DeviceAdministrationRemoteDataSource, EnrollmentCodeDto, repository
  presentation/
    bloc/device_change/     DeviceChangeCubit: one change, for one dialog
    bloc/enrollment_code/   EnrollmentCodeCubit: one code, for one dialog
    widgets/                the four dialogs
lib/core/presentation/deletion/
  deletion_cubit.dart          DeletionCubit: one deletion, for one dialog (also the
                               accounts')
  deletion_dialog_frame.dart   its buttons and what it says, from the state
lib/app/console/administration/
  administration_view.dart             the destination; AdministrationArea
  device_administration_launcher.dart  opens the dialogs, reads REST afterwards
  device_admin_query.dart              search and filters
  widgets/                             list, row actions, block of the detail
lib/features/auth/presentation/widgets/session_dialog.dart
```

* **One source of devices.** `DevicesBloc` (`GET /devices`). The administrative list,
  the board and the detail are all derived from it. What an operation answers is
  shown in its dialog and then forgotten: after it, `DevicesRefreshRequested`.
* **No new listener and no polling.** Presence reaches the list through the reloads
  the coordinator already does on `device:presence-updated`.
* **Nothing is unmounted.** The administration is the fourth child of the console's
  `IndexedStack`. An assistance, its video, its peer connection and the coordinator
  go on behind it, with the notice and VOLVER A LA ASISTENCIA on top.
* **Only an `admin` gets a `DeviceAdministrationLauncher`.** Without it there is no
  destination, no block in the detail and no dialog.
* **The detail belongs to where it was opened from.** VER FICHA in the administration
  comes back to the administration, with its search and filters.

### Another tab

`AdministrationArea` lists what can be administered, one tab each: *Dispositivos* and
*Usuarios*. Adding a value makes the `switch` of `ConsoleAdministrationView` stop
compiling until it has its section. Each tab keeps its search and filters while the
other one is on screen.

## List

Name, alias, public id, manufacturer, model, administrative state, presence, last
connection, last detected disconnection, version reported by Android (the app
version of the diagnostics, never the registered one), and the actions. A table from
1080 px of content, cards below.

Search matches name, alias, public id (also by its digits), model and manufacturer. There
are **two** filters, because they are two questions:

| Filter | Field | Who decides |
|---|---|---|
| Estado: Habilitados / Deshabilitados | `isActive`, persisted | an administrator |
| Presencia: Online / Offline | `isOnline`, computed on each read | the connection of the tablet |

## Creating a device

**AYUDA**, next to NUEVO DISPOSITIVO (*Cómo agregar una balanza*), opens the guide of the
console that goes through the whole of it — creating the device, the code, the tablet,
accessibility and a test assistance — and comes back to this tab as it was left:
[DEVICE_ONBOARDING_GUIDE.md](DEVICE_ONBOARDING_GUIDE.md).

Name, alias (up to 60 characters, see [DEVICE_ALIAS.md](DEVICE_ALIAS.md)), manufacturer,
model (1–100 characters), Android version and application version
(1–50). **All optional**, as in the contract; a blank field is not sent. The tablet
may overwrite the technical ones when it is activated.

The backend generates the public id, and it is shown once the device exists, next to
GENERAR CÓDIGO DE ACTIVACIÓN. No code is generated without pressing it.

`POST /devices` is **not idempotent**. When its answer is lost (network, timeout,
`5xx`) the form stays, says that the device may exist, and the list is read again so
that it can be checked before trying again.

## Activation code

1. The dialog opens and asks for nothing. It says what the code is for and what it
   replaces.
2. GENERAR CÓDIGO makes one request and shows the public id, the code, its expiry and
   a countdown, each value with its own COPIAR.
3. Presence is shown there too. The backend does not announce that a code was used:
   what can be seen is the tablet going online.

| Rule | Where it comes from |
|---|---|
| Lasts 30 minutes (`expiresAt`), works once | backend |
| Invalidated after 5 failed attempts against it | backend; the console cannot know |
| Issuing one **revokes the pending ones** of that device | backend; the dialog says it |
| Disabling the device **invalidates them for good**; enabling it does not bring them back | backend; both dialogs say it |
| Cannot be read again | the backend only keeps a hash |
| Refused while the device is disabled (`400`) | backend; the action is also disabled |

### A code that has not expired may not work

The countdown says when a code stops working at the latest, not that it works. The
console takes it off the screen as soon as `GET /devices` says that the device is
disabled — also if the code was still being issued — and does not bring it back when
the device is enabled: GENERAR OTRO CÓDIGO.

What it **cannot** know, because the backend does not announce it:

* that another administrator issued a newer code for the same device;
* that another administrator disabled a device that was offline. Disabling one that is
  online cuts its connection, which is announced, and the list is read again;
* that somebody used it, or failed five times.

The dialog says so next to the code. If the tablet refuses it, issue another. Nothing
is polled to find out sooner.

### What happens to the code in the browser

* It lives in the state of the dialog's cubit and nowhere else: not in
  `localStorage`, not in another BLoC, not in the URL. `toString` does not include
  it and nothing logs it.
* Closing the dialog, its expiry, the device being disabled and the end of the session
  each replace that state.
  An answer that arrives after closing is discarded.
* COPIAR puts it on the **clipboard**, because the user asked for it. The console
  does not clear the clipboard afterwards.
* An expired code is never shown as good, whatever the clock of the computer says:
  `expiresAt` is bounded by the 30 documented minutes since the request, and the time
  elapsed is the longer of what the wall clock and the monotonic clock measured. A
  clock that is wrong can make the countdown shorter than it really is, never longer.

Every dialog of the console goes away with the session:
[USER_ADMINISTRATION.md](USER_ADMINISTRATION.md#dialogs).

## Enrolling the tablet

On the tablet, with the application **Asistencia remota** installed:

1. Open it. Without an activation it shows **Activar dispositivo**.
2. Enter the *Identificador del dispositivo* and the *Código de activación*.
3. Press **Activar**. The tablet gets its own permanent credential, connects, and
   appears *Online*.

The tablet asks for a code only when it has no valid activation:

| Situation of the tablet | How it gets to the form |
|---|---|
| Just installed, or its data was cleared | directly |
| The server refused its credential (*Autenticación rechazada*) | **Activar de nuevo** |
| Activated and working | it does not: reinstall it or clear its data first |

## Editing

The same six fields, from the list or from the detail. Only what changed is sent, so
an untouched field never undoes somebody else's edit. Public id, presence, dates,
diagnostics and credentials are not in the form; the backend refuses them anyway.

A value that is already registered **cannot be emptied** from the form, only replaced.
The alias is the exception: emptying it removes it.

While it is open the form follows the changes of the device without touching what was
written, and a save whose answer was lost is read, never sent again:
[DEVICE_ALIAS.md](DEVICE_ALIAS.md).

## Disabling and enabling

Disabling is a **revocation, carried out by the backend** before it answers. The
dialog asks first and says so:

* the tablet is disconnected and cannot authenticate nor ask for assistance;
* every live assistance with it is closed with `endedBy: SYSTEM`, whoever its
  technician is;
* its pending activation codes stop working for good;
* its history and its credential are kept.

With the user's own assistance on that device the dialog warns that it ends now. It
then ends like any other `SYSTEM` close ([SESSION_LIFECYCLE.md](SESSION_LIFECYCLE.md)):
the console does not close it itself. If `remote-session:closed` never arrived, the
console also reads `GET /remote-sessions/current` after the operation.

Enabling only lets the device in again:

* the credential it already had is accepted again. The console does not promise that
  the tablet will reconnect: it may never have been activated, or no longer have it;
* a tablet in *Autenticación rechazada* does not retry by itself: **Reintentar**;
* no session comes back. A new assistance needs a new request and a new consent;
* no activation code comes back either.

## Re-enrolling

The action is called RE-ENROLAR when the device was seen activated before: it
connected some time, or published diagnostics. The backend does not say whether a
device has a credential, so for any other device the dialog still warns that an
existing activation would be replaced.

| Moment | Effect |
|---|---|
| The code is issued | pending codes revoked. The tablet, its connection and its assistance **go on** |
| A tablet uses it | the previous credential is revoked, its connections are cut, the live assistance is closed (`SYSTEM`), and the new credential is issued — all or nothing |

The previous credential is then answered `401 DEVICE_CREDENTIAL_REJECTED`.

## Deleting

ELIMINAR DISPOSITIVO, the last action of ACCIONES — set apart and in the colour of
errors — and in the ADMINISTRACIÓN block of the detail. It is for a device that must not
exist any more: one registered twice, created by mistake or for a test, or given up for
good. To stop one for a while, DESHABILITAR; to change its tablet or after reinstalling
the application, RE-ENROLAR. Both keep the device; deleting does not.

### The confirmation

*¿Eliminar el dispositivo?* names the device — its name, or *Sin nombre*, and
*Identificador: 000-000-000* — says first that **it is final**, and then what the backend
does, each sentence a documented effect of `DELETE /devices/:id`:

* the tablet is disconnected at once; its credential and its pending codes stop working
  for good, so it never connects again as that scale;
* its open support requests are cancelled;
* it leaves the panel and the administration, and its identifier is never given to
  another device;
* its history is kept: its assistances stay in HISTORIAL, with its name and identifier;
* the tablet can be activated later into another device, with a new code;
* when to disable or re-enroll instead.

CANCELAR sends nothing. Nothing is sent until ELIMINAR DISPOSITIVO is pressed, and it
is sent once: a double click, Enter or a key held down make one request, and the dialog
cannot be closed while it is on its way.

### An assistance in progress

The backend does not delete a device with a remote session `CONNECTING` or `ACTIVE`
(`409 DEVICE_ACTIVE_ASSISTANCE`):

| Whose | Here |
|---|---|
| the user's own, on that device | the dialog says why and ELIMINAR DISPOSITIVO is disabled: nothing is sent. It follows the board, so when the assistance ends — the tablet ends it, for instance — the button is enabled with the dialog still open |
| another technician's request (`ASSIGNED`/`ACCEPTED`) | the dialog says that, if their assistance started, the backend will refuse; if not, the request is cancelled. Nothing more can be known here |
| another technician's live session | the `409` is shown: *tuya o de otro técnico*, repeat once it ends. The same code answers, rarely, while one of its requests is being changed: repeating after a moment gives the real answer |

### After it

The dialog closes, *Se eliminó Tablet Tolva (000-000-000).*, and the console reads
`GET /devices` and `GET /support-requests` again — the requests, because only some
consoles are told that they were cancelled. From the detail, it goes back to where the
detail was opened from. Every other console learns it from `device:presence-updated` (if
the tablet was online), the support request events, its next `GET /devices`, or the
`404` of any operation on it: the backend announces no deletion.

### Answers

| Answer | Shown | Then |
|---|---|---|
| `204` | the notice | the list without it |
| `404 DEVICE_NOT_FOUND` | another administrator deleted it; the list was read again | only CERRAR |
| `409 DEVICE_ACTIVE_ASSISTANCE` | the reason | ELIMINAR DISPOSITIVO again, once it ends |
| `400`, `403` | refused / not authorized; a `403` asks the backend who the user is | it can be repeated |
| `401` | login page, dialog gone | — |
| `429` | too many requests, nothing applied; nothing is read again | it can be repeated |
| `500 DEVICE_REVOCATION_INCOMPLETE` | it **was** deleted, and the tablet was not fully disconnected | REPETIR ELIMINACIÓN: the backend disconnects it again and answers `404`, which ends it as *Se eliminó …* |
| network, timeout, other `5xx`, unreadable answer | **not known**: see below | — |

### When the answer is lost

Nothing is ever sent again on its own. The dialog says that it is not known whether it
was deleted and reads `GET /devices` **before** offering anything:

* not listed any more: it was deleted — the dialog closes, *No llegó la respuesta del
  servidor, pero … ya no figura en el listado: quedó eliminado.*;
* still listed: it was not — *Sigue en el listado, así que no se eliminó*, and
  ELIMINAR DISPOSITIVO may be pressed again;
* the list cannot be read either: only COMPROBAR DE NUEVO, which reads it again. The
  deletion is not offered while nobody knows.

A deleted device is never listed again, so the list decides. Repeating is safe anyway:
had it been deleted in the meantime, the backend would answer `404`.

## Errors

The deletion has its own answers, above. Those of the other operations:

| Answer | Shown | List read again |
|---|---|---|
| `400` | the data, the change or the code was refused (for a code: the device is disabled) | yes |
| `401` | login page, dialog gone | no |
| `403` | not authorized; the session goes on | yes |
| `404` | the device no longer exists | yes |
| `409` | not possible in its current state (not documented for these endpoints) | yes |
| `429` | too many requests, nothing was applied | no |
| network, timeout, `5xx`, unreadable answer | **it is not known whether it was applied** | yes |

Repeating is safe in every case but creating. While a request is on its way it cannot
be sent twice and the dialog cannot be closed; it always ends, because
every request has a timeout (10 s to connect, 15 s to answer).

## Limitations

Of the contract, to be solved in `remote_control_backend`:

1. A registered value cannot be emptied, except the alias. The contract now accepts
   `name: null`; the form does not offer it yet.
2. Nothing says whether a device has a credential or a pending code, nor announces
   that a code was used, replaced or invalidated.
3. No audit: the API does not say who created, edited or disabled a device.
4. No `If-Match` or version: two edits of the same field, the last one wins.
5. `GET /devices` is neither paginated nor filtered by the server.
6. `POST /devices` has no idempotency key.

Solved by Backend Prompt 50: a `tecnico` is no longer authorized to administer
devices, and a code issued before disabling a device no longer works after enabling it.
Solved by Backend Prompt 52: a device can be deleted.

Of the deletion:

* A deleted device cannot be restored through the API, and the console offers no way to.
* The assistances of other technicians are not visible: the dialog can only say that a
  request of another technician exists, and the backend answers `409` if its session is
  live.
* Nobody is told that a device was deleted: another console keeps showing it until it
  reads `GET /devices` again (presence changes and ACTUALIZAR do that).

Of the console:

* The assistances of other technicians are not visible, so the dialogs can only say
  that they *would* end.
* With the form open, the assistance is one click further away: CANCELAR first.

## Validation

### Automated

```bash
flutter test test/features/device_administration test/app/console/administration \
  test/core/deletion_cubit_test.dart
```

Requests and answers against the contract, every error of the table, validation,
double sending, the life of a code on a fake clock, secrets in the log, roles, late
answers, an assistance in progress and the layout from 1920 to 360 px.

The deletion: `DELETE /devices/:id` byte by byte and every documented answer
(`device_deletion_contract_test.dart`), `IsDeviceListed`, the `DeletionCubit` — one
request, the list read after a lost answer and nothing sent meanwhile, the revocation
left incomplete, the dialog gone before the answer (`test/core/deletion_cubit_test.dart`)
— and the whole console over fakes
(`administration_devices_delete_widget_test.dart`): who has it, the confirmation,
CANCELAR, the keyboard, one request, the detail, an assistance (own and another
technician's), `400`, `401`, `403`, `404`, `409`, `429`, `500` with the code, the lost
answer in its three outcomes, the session ending or changing hands under the dialog,
names, contrast, the live region, and 1920 to 360 px.

### In Chrome

`tool/device_administration` ([README](../tool/device_administration/README.md)): real
Chrome, an isolated backend over a disposable PostgreSQL, and a simulated tablet that
enrolls through the real API with the code read **from the screen**. Run on
2026-12-18 with Chrome 159 against `remote_control_backend` `main` (`57caff2`), in a
debug build and in a release one, and again in Prompt 40 against `1a776af`:

| | Scenario | Result |
|---|---|---|
| A | an administrator reaches the administration | ✔ with no read of its own |
| B | a technician does not | ✔ and the backend answers `403` |
| C | create a device | ✔ one device after a double click |
| D | generate the code | ✔ one request; not stored nor printed |
| E | enroll a simulated tablet | ✔ works once; a wrong code is refused |
| F | see it online | ✔ in the dialog and in the list, by itself |
| G | edit | ✔ only the changed field sent |
| H | disable | ✔ connection cut, credential refused |
| I | enable | ✔ same credential accepted, back online |
| J | re-enroll | ✔ nothing cut until the code is used; old credential refused |
| K | disable during its own assistance | ✔ `CLOSED`/`SYSTEM`, peer released, nothing came back |
| L | 1920, 1440, 1280, 1024, 768, 420 px | ✔ no overflow |
| M | create during the assistance of another device | ✔ same peer connection, video decoded, control works |
| X | network lost while creating | ✔ says it does not know |
| Y | a code expires on screen | ✔ |
| Z | session revoked with a code on screen | ✔ nothing left over the login page |

The codes invalidated by somebody else are scenario N of
[`tool/user_administration`](../tool/user_administration/README.md): taken off the
screen when the device is disabled, not brought back, and the limitation above.

Not validated: a physical tablet, production, and the `429` of the reverse proxy
(covered by tests only).

#### Deleting

[`tool/admin_deletion`](../tool/admin_deletion/README.md), the same laboratory, against
an isolated `remote_control_backend` `main` (`3727037`, Backend Prompt 52) over a
disposable PostgreSQL, with Chrome 159, on 2026-12-23. Every scenario passed in a debug
build and again in a release one. The devices:

| | Scenario | Result |
|---|---|---|
| A | who has it | ✔ the last item of ACCIONES of an admin, the other actions kept; a technician has no trace of it, and the backend answers `403` to them |
| B | a device never enrolled | ✔ name and identifier in the dialog; CANCELAR sends nothing; one `DELETE`, `204`; `GET /devices` read again, without it; `404 DEVICE_NOT_FOUND` afterwards |
| C | an enrolled tablet, online, asking for help | ✔ disconnected; `401 DEVICE_CREDENTIAL_REJECTED` for good; its request `CANCELLED`; neither in the panel |
| D | an assistance | ✔ the own one, with video: the reason, ELIMINAR disabled, nothing sent, the assistance untouched; ended by the tablet, the dialog let it go. Another technician's session: `409 DEVICE_ACTIVE_ASSISTANCE` on screen, nothing deleted; repeated once it ended: `204` |
| E | two administrators, the same device | ✔ `204` to one, `404` to the other, said, nothing to repeat |
| F | the answer lost after the backend applied it | ✔ the list read, *quedó eliminado*, one `DELETE` |
| G | the answer lost before it reached the backend | ✔ *Sigue en el listado*; tried again by the user: `204` |
| H | `500 DEVICE_REVOCATION_INCOMPLETE` (applied, answer replaced) | ✔ REPETIR ELIMINACIÓN, not sent by itself; the repetition answered `404` and ended it |
| I | a `429` in between | ✔ said, nothing read again, nothing deleted |
| O | the session changes under the dialog | ✔ signed out in another tab: nothing of it left, nothing sent; another account while the `DELETE` was held: the late answer shows nothing and touches nothing |
| P | 1440, 1024, 768, 420, 360 px, and Tab | ✔ no overflow, no sideways scroll, every button named; Tab reaches CANCELAR before ELIMINAR DISPOSITIVO |
| Q | AYUDA | ✔ *Eliminar una balanza*, its sections as headings |

The accounts are in [USER_ADMINISTRATION.md](USER_ADMINISTRATION.md#deleting-an-account).
No token, password or secret was printed, and no exception was thrown.

Not validated: a physical tablet, production (the backend's migration
`20261222_admin_deletion` has to be applied there first), and the `429` of the reverse
proxy against a real proxy.

### By hand, after a deployment

With an `admin` account and a device made for the test:

1. ADMINISTRACIÓN → NUEVO DISPOSITIVO → CREAR → the public id appears in the list.
2. GENERAR CÓDIGO DE ACTIVACIÓN → activate a spare tablet → it turns *Online*.
3. EDITAR DATOS → the name changes in the list, the panel and the detail.
4. DESHABILITAR → the tablet shows *Autenticación rechazada*.
5. HABILITAR → **Reintentar** on the tablet → *Online*.
6. With a `tecnico` account: no ADMINISTRACIÓN.
7. ELIMINAR DISPOSITIVO on the device made for the test → it leaves the list; the
   tablet shows *Autenticación rechazada* and has to be activated into another device.

Steps 4, 5 and 7 interrupt the tablet: not on one that is in use. Step 7 cannot be
undone.
