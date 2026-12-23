# Administration of users and technicians

WEB Prompts 40 and 43, and the administrative deletion of Backend Prompt 52. How an
administrator lists, creates, activates, deactivates, gives a new password to and
deletes accounts from the console, what each operation really does, and what happens
when the session of the administrator ends or changes hands in the middle of it.

The contract is [backend/ENDPOINTS.md](backend/ENDPOINTS.md), "Authentication — Web".
The other half of ADMINISTRACIÓN is in
[DEVICE_ADMINISTRATION.md](DEVICE_ADMINISTRATION.md).

## Endpoints used

| Operation | Request | Sent |
|---|---|---|
| List, search, filter, page | `GET /auth/users` | `page`, `limit`, and `role`, `isActive`, `search` only when they are used |
| Create | `POST /auth/register` | `email`, `password`, `fullName`, `roles` |
| Activate, deactivate | `PATCH /auth/users/:id` | `isActive` alone |
| Change the password | `PATCH /auth/users/:id/password` | `newPassword` alone. Answers `204` with no body |
| Delete | `DELETE /auth/users/:id` | nothing: the administrator who deletes is the owner of the token. Answers `204` with no body |

The five are for `admin` only, in the backend: a technician who calls them without
the console gets `403`. The console not showing them is navigation.

`POST /auth/register` answers the account and **no token** (Backend Prompt 50).
Creating an account signs nobody in, and the administrator goes on with their own
session. If an older backend sends a token it is not read.

## What can be done

* **Usuarios**, the second tab of ADMINISTRACIÓN: name, email, roles, active or not,
  and the action each account allows. A table from 760 px of content, cards below.
* **Search** by name or email, **filters** by role and by state, and **pages** of 20,
  50 or 100. All of it is the backend's, over every account: `jose` finds *José*
  because the backend ignores accents, and the console filters nothing by itself. A
  word being typed is asked for once, 350 ms after the last key.
* **NUEVO USUARIO**, *Técnico* by default. Creating an administrator is asked about a
  second time.
* **DESACTIVAR / ACTIVAR**, after a dialog that says what it does.
* **CAMBIAR CONTRASEÑA**, in every account: technicians, other administrators,
  inactive accounts and the own one ([Changing a password](#changing-a-password)).
* **ELIMINAR USUARIO**, in every account but the own one, active or not
  ([Deleting an account](#deleting-an-account)).
* The administrator's own account says *Tu cuenta* and offers only CAMBIAR
  CONTRASEÑA. The backend refuses a self-deactivation (`409 USER_SELF_DEACTIVATION`)
  and a self-deletion (`409 USER_SELF_DELETION`), which is what guarantees that there is
  always an active administrator.

### Rules of a new account

Those of the backend, checked before the request so that the form can name the one
that fails:

| Field | Rule |
|---|---|
| Nombre completo | not empty |
| Correo electrónico | a valid address. Sent without the spaces around it and in lower case, as the backend stores it |
| Contraseña | 6–50 characters, with an upper case letter, a lower case one, and a digit or a symbol. Sent exactly as typed |
| Roles | at least one of `tecnico`, `admin`, `sales`, `user` |

They were compared with the `class-validator` of the backend over 67 values. The only
difference: an address with a quoted local part (`"ana"@example.com`), which the
backend takes and the form refuses.

With neither `tecnico` nor `admin` the form says that the account will not be able to
enter this console.

The sign-in form sends the email in lower case too: the backend compares it exactly.

### The password

It exists in the two fields of the form and in the body of one request. It is in no
BLoC state, storage, URL or log, and the fields are wiped when the form closes,
whatever closed it. The console never shows it again: whoever creates the account has
to hand it over. Afterwards only an administrator can set another one
([Changing a password](#changing-a-password)).

### Deactivating

A **revocation, carried out by the backend** before it answers: the account cannot
sign in, its tokens stop working, its connections are cut, and a live assistance is
closed with `endedBy: SYSTEM`. The technician's console goes to the login page by
itself and says so ([SESSION_LIFECYCLE.md](SESSION_LIFECYCLE.md)). The tablet stays
online.

Activating lets the person sign in again with the same password. Nothing from before
comes back: not a token, not a session, not an assistance.

## Changing a password

CAMBIAR CONTRASEÑA, in the row of any account, opens a dialog with:

* the name and the email of the account, and *Tu cuenta* or *Cuenta inactiva* when
  it is so;
* **Nueva contraseña** and **Confirmar nueva contraseña**, hidden at first, each with
  its own button to show or hide it;
* the rules of the backend, ticked off while the password is typed;
* what the change does, and for the own account a warning before anything else;
* CANCELAR and CAMBIAR CONTRASEÑA.

Nothing else is asked for: neither the previous password of the account nor the
administrator's. The backend authorizes the change by the `admin` token alone.

### Rules

| Rule | |
|---|---|
| Length | **10**–50 characters |
| Content | an upper case letter, a lower case one, and a digit or a symbol |
| Confirmation | the same, character by character. Checked here and never sent |

The pattern is the one of the creation and the login; only the minimum is higher. A
password that this dialog accepts is one the login accepts. The creation and the login
keep their 6–50: an account whose password is shorter keeps signing in.

They were given to the `ChangeUserPasswordDto` of the backend:
`tool/user_administration/password_rules_check.js`, no difference over the 16 values
of `password_change_test.dart`. The backend stays the authority.

### What it does

The backend applies it as a **revocation**, before it answers `204`: the account signs
in only with the new password, every token it had is refused, its `/technicians`
sockets are closed, and its live assistance, if any, is closed with `endedBy: SYSTEM`
(the tablet stays online). Its name, email, roles and state do not change. No email is
sent: the new password reaches its user by another way.

| Account | Here |
|---|---|
| a technician, another administrator | the dialog closes: *Se cambió la contraseña de … Sus sesiones abiertas se cerraron.* The administrator goes on, with their own session and their own assistance. The list is not read again: nothing in it changed |
| an inactive one | the same. It stays inactive and cannot sign in until it is reactivated; then the new password works and the previous one does not |
| **the own one** | the backend revokes this session too. The console drops its token and goes to the login page: *Cambiaste tu contraseña: el servidor cerró tu sesión en todas partes y, si atendías una asistencia, la finalizó. Inicia sesión con la contraseña nueva.* Nothing signs in on its own |

Whoever had a session of that account sees what a deactivated technician sees: the
console goes to the login page by itself ([SESSION_LIFECYCLE.md](SESSION_LIFECYCLE.md)),
and an assistance in progress ends there.

#### The own account, in detail

The backend closes the sockets of the account **before** it answers `204`, so this
console hears two things about the same change:

```text
socket closed (io server disconnect)  -> GET /auth/check-status, which takes a request
204 to the change                     -> the session ends at once, saying why
```

The `204` normally arrives first. The session that sent the change ends without asking
anything: the token it was sent with is reported as refused and dropped — only that
one, so a login made since in another tab stays — and the verification of the socket,
answered later, is about a session that is gone and is dropped. If the verification
got there first, the session had already ended as refused; the `204` only makes its
notice precise.

The answer is only applied to the session that sent the change. If another one took
its place in the meantime — another account signed in in another tab, or the same
person signed in again — that one is not touched, and the login page keeps saying what
it said.

### Errors of a password change

| Answer | Shown in the dialog | Also |
|---|---|---|
| `400` | the backend refused the new password; the fields keep what was typed | |
| `401` | — | login page, dialog gone, as everywhere |
| `403` | not authorized | the backend is asked who the user is now ([below](#the-account-stops-being-an-administrator)) |
| `404` | the account no longer exists | the list is read again |
| `429 AUTH_RATE_LIMITED` | too many changes in a row, nothing was applied: *Espera N segundos* with the `retryAfterSeconds` of the backend | the list is not read again |
| `429` without a code | too many requests (the reverse proxy) | |
| `500 USER_REVOCATION_INCOMPLETE` | the new password **was** saved, and the server did not finish closing the sessions and connections of the account: repeat the change to complete it | own account: login page, saying so — its token is refused already |
| network, timeout, other `5xx`, unreadable answer | **it is not known whether the password changed**, and it was not sent again. For the own account: if it changed, the session will close and the new password is the one to use | |

Nothing is ever sent again on its own, not even when the answer is lost. Repeating it
is the administrator's decision, and it is safe: the backend stores the password
again and applies the whole revocation again. A double click, Enter or a key held
down send one request; while it is on its way the dialog cannot be closed.

The limit of the backend is 10 changes in a row and then 10 a minute, per address,
counted after the token and the role have been accepted.

### The new password

The same rules as the one of a new account: it lives in the two fields and in the body
of one request (`{"newPassword": …}`, nothing else), in no state, storage, URL, error
message or log, and the fields are wiped when the dialog closes, whatever closed it —
CANCELAR, the change done, or the session that ended.

## Deleting an account

ELIMINAR USUARIO, next to the other actions of an account, for an account that must not
exist any more: a person who left, an account created by mistake, one with a wrong email
or role (the API cannot change them: delete it and create it again). To suspend
somebody for a while, DESACTIVAR, which can be undone. Never the own account: the row
says *Tu cuenta*, there is no button, and the launcher refuses it anyway.

### The confirmation

*¿Eliminar la cuenta?* names it — name, email, roles, and *Cuenta inactiva* when it is —
and says first, apart from everything else, that **it loses the access for good**: it
cannot sign in again and its open sessions stop working at once. Then what the backend
does, each sentence a documented effect of `DELETE /auth/users/:id`:

* its connections are cut; a live assistance is closed by the system, and the requests
  assigned to it without one are cancelled;
* it cannot be undone: the account is never reactivated nor recovered;
* its history is kept: the assistances it handled stay in HISTORIAL, with its name;
* its email is free: an account created with it is a new one, and inherits nothing;
* for an active account, that DESACTIVAR suspends it instead.

For another administrator it adds that the account loses the administration too, and
that the backend always keeps an active administrator and never deletes the account that
asks.

Nothing is sent until ELIMINAR USUARIO is pressed, once, as in every dialog of the
console; CANCELAR sends nothing.

### After it

*Se eliminó la cuenta de Ana Torres (ana@example.com).* and the same query of the list
is read again, with its search and filters; when the page it was on is left empty, the
one before. The administrator goes on with their own session and their own assistance.

Whoever had a session of the deleted account sees what a deactivated technician sees:
the console goes to the login page by itself
([SESSION_LIFECYCLE.md](SESSION_LIFECYCLE.md)), with the general notice — the backend
gives no reason — and an assistance in progress ends there (`SYSTEM`). Its email and
password are refused from then on.

### The last active administrator

The backend keeps an active administrator (`409 LAST_ACTIVE_ADMIN`) and an account
(`409 LAST_USER`). Neither can happen through the API today: the administrator who
deletes is active and is never the account deleted. If they come, the dialog says why,
and nothing changed.

Two administrators deleting each other at the same time: the first one wins. The other
console gets `401` — or, more often, the backend closed its sockets first and it is
already on the login page without having sent anything. An active administrator always
remains.

### Answers

| Answer | Shown | Then |
|---|---|---|
| `204` | the notice | the list without it |
| `404 USER_NOT_FOUND` | another administrator deleted it; the list was read again | only CERRAR |
| `409 USER_SELF_DELETION` | not offered; said if it comes | — |
| `409 LAST_ACTIVE_ADMIN`, `LAST_USER` | the reason; nothing changed | — |
| `400`, `403` | refused / not authorized; a `403` asks the backend who the user is ([below](#the-account-stops-being-an-administrator)) | — |
| `401` | login page, dialog gone (this administrator was deleted, deactivated or got a new password meanwhile) | — |
| `429` | too many requests, nothing applied; nothing is read again | it can be repeated |
| `500 USER_REVOCATION_INCOMPLETE` | it **was** deleted, and its sessions were not all closed | REPETIR ELIMINACIÓN: the backend revokes again and answers `404`, which ends it |
| network, timeout, other `5xx`, unreadable answer | **not known**: the account is looked for by its email before anything is offered — not listed: *quedó eliminada*; still listed: it may be tried again; the list cannot be read: only COMPROBAR DE NUEVO | — |

The search for the email decides by the id, so an account created since with the same
email is not taken for the deleted one. The same dialog, cubit and rules as the devices:
[DEVICE_ADMINISTRATION.md](DEVICE_ADMINISTRATION.md#when-the-answer-is-lost).

## Errors

| Answer | Shown | List read again |
|---|---|---|
| `400 USER_EMAIL_TAKEN` | there is already an account with that email, active or not; BUSCARLA EN EL LISTADO | yes |
| `400` | the backend refused the data or the search | yes |
| `401` | login page, dialog gone | no |
| `403` | not authorized. The backend is asked who the user is now: see below | yes |
| `404` | the account no longer exists | yes |
| `409` | not possible; your own account | yes |
| `429` | too many requests, nothing was applied | no |
| `500 USER_REVOCATION_INCOMPLETE` | the change **was** saved and something is left to revoke: repeat it | yes |
| network, timeout, other `5xx`, unreadable answer | **it is not known whether it was applied** | yes |

Those of a password change are [above](#errors-of-a-password-change), and those of a
deletion [above](#answers).

Nothing is ever sent again on its own. When the answer to a creation is lost, the form
says that the account may exist and offers ACTUALIZAR EL LISTADO, which looks for that
email. Trying again is safe: if it had been created, the backend answers that the
email is taken.

## Architecture

```text
lib/features/user_administration/
  domain/      AdministeredUser, NewUser, UserFilters, NewUserValidator, PasswordRules
               (6–50 for a new account, 10–50 for a change), the failures with a
               code of their own, the use cases, DeleteUser and IsUserListed among
               them
  data/        UserAdministrationRemoteDataSource, AdministeredUserDto, repository
  presentation/
    bloc/user_list/        UserListCubit: one query and its page
    bloc/user_change/      UserChangeCubit: one change, for one dialog
    bloc/password_change/  PasswordChangeCubit: one password, for one dialog
    widgets/               the section, the rows, the four dialogs
lib/core/presentation/deletion/   DeletionCubit and its dialog frame, shared with the
                                  devices
lib/app/console/administration/
  administration_view.dart             the tabs; owns the list of accounts
  user_administration_launcher.dart    opens the dialogs
```

Shared with the devices and the history, in `lib/core`: `PagedResult`,
`ConsolePaginationBar`, `ConsoleDialogFrame` and its parts, `ConsoleFilterGroup`,
`AccessStateChip`, `OperationOutcome`.

* **Late answers.** Each query has a generation; only the answer to the newest one is
  applied. A page that stopped existing gives way to the last one.
* **The accounts live in the administration view** and nowhere else. When it goes, so
  do they.
* **An assistance is not touched.** The administration sits next to the panel: same
  peer connection, same video, no extra read.
* **No polling.** The backend announces nothing about accounts. The list is read when
  the tab is opened, after each operation, and with ACTUALIZAR.

## When the session changes

### Two tabs of the same browser

All the tabs of a browser profile share one stored token. Each tab knows whose session
it shows, and the token is stored together with the id of its user.

| In another tab | Here |
|---|---|
| the token is renewed (an F5), or the same person signs in again | nothing: no request, nothing redrawn |
| somebody signs out | login page: *La sesión se cerró en otra pestaña* |
| somebody signs in **with another account** | login page, saying so and how to use two accounts |

It happens at once, also in a tab nobody is looking at, and without asking the backend.
The accounts, the dialogs and whatever was typed go with it. The details, and what
protects the token of the new session, are in
[SECURITY_TOKEN_STORAGE.md](SECURITY_TOKEN_STORAGE.md#one-token-many-tabs).

A tab that loses its session this way does **not** take the new one over. It would also
take that person's assistance, which is open in the other tab. Reloading it does,
because then it is the user who asks.

### Using two accounts at once

One browser profile, one session. To have an administrator and a technician open at
the same time, use **independent browser profiles**:

* Chrome or Edge: the profile picture, *Añadir perfil* (or *Agregar*). Each profile has
  its own windows and its own session.
* A private window also works, for one extra account: all the private windows share
  theirs.
* Or two different browsers.

### The account stops being an administrator

The API cannot change roles, but the database can. A `403` to an administrative request
makes the console ask `GET /auth/check-status`:

| Answer | Console |
|---|---|
| still `admin` | the `403` stays where it happened |
| `tecnico`, no longer `admin` | the administration disappears with its data and its dialogs, and the history asks again with the scope of a technician. The assistance goes on |
| neither | login page |

### Dialogs

Every dialog of the console goes away when the session ends, becomes somebody else's or
loses a role: the detail of an assistance, the forms and confirmations of devices and
accounts, the activation code, the date picker and the open dropdowns. So do the
notices at the foot of the page.

`SessionRoutes` is what does it: the application keeps track of everything open above
its page and removes it at that moment, without an exit animation. It does not depend
on each dialog remembering. `showSessionDialog` adds the rest: a dialog asked for when
the session is already over never opens, and one that was fading out stops showing what
it showed.

## Limitations

Of the contract. None of them is offered on screen:

1. The **roles** of an existing account cannot be changed.
2. Nor its **name or email**. Both are corrected by deleting the account and creating
   it again.
3. Its **password** is changed only by an administrator: there is no way for the
   account itself, no recovery by email, no temporary password and no change forced
   at the next sign-in. The new password has to reach its user by another way. When
   no administrator can sign in, the backend has a console command
   (`npm run reset:admin-password`) that this console does not offer.
4. Nobody is told when another administrator creates, changes or deletes an account.
5. Nothing says who created, deactivated or deleted one, nor when.
6. A deleted account cannot be restored.

All of them need the backend first, and would be natural next steps.

Of the console:

* **With a screen reader**, the search box can lose the focus when the list changes
  under it, and what is typed next is not received: focus the box again. It is how
  Flutter builds the page while its accessibility tree is on, it happens in the search
  of the devices too, and it does not happen without a screen reader.
* The list shows what there was when it was read. ACTUALIZAR reads it again.
* A tab closes its session when the browser says that the stored one changed. If both
  tabs write in the same instant the last one wins, and the other goes to the login
  page: never a mix of the two.
* After a change of the **own** password, the other tabs of the same browser profile
  go to the login page too, but most of them say *La sesión se cerró en otra pestaña*:
  the tab that asked drops the shared token first. Whatever they say, the new password
  is the one to use.
* A change of the own password answered while the session on screen is a renewed one
  with other roles (an administrator given a role in the database while the dialog
  was open) is taken for another session and does not end it here. The token is
  refused all the same, so the closed socket or the next request ends it, with the
  general notice.

## Validation

### Automated

```bash
flutter test test/features/user_administration test/features/auth \
  test/app/console/administration test/app/session_screen_cleanup_widget_test.dart
```

Requests and answers against the contract, every error of the table, the rules of a new
account, double sending, answers out of order, the password in states, storage and log,
roles, the session of the administrator after creating an account, the tabs, the
dialogs, an assistance in progress and the layout from 1920 to 360 px.

For the password change (WEB Prompt 43), the scenarios of the prompt over the whole
console with fakes — `test/app/console/administration/administration_users_password_widget_test.dart`,
A to V by letter — plus `PATCH /auth/users/:id/password` byte by byte and every answer
of the contract (`password_change_contract_test.dart`), the rules
(`password_change_test.dart`), the cubit (`password_change_cubit_test.dart`) and the
end of the own session, with every order of the `204` and of the closed socket
(`test/features/auth/own_password_change_session_test.dart`).

For the deletion, `user_deletion_contract_test.dart` (`DELETE /auth/users/:id` byte by
byte and every documented answer), `is_user_listed_test.dart`,
`test/core/deletion_cubit_test.dart`, and
`administration_users_delete_widget_test.dart` over the whole console: never on the own
account, the confirmation of an active, an inactive and an administrator account,
CANCELAR, one request, the search kept, the last page left empty, `401`, `403` with the
role gone, `404`, `409 LAST_ACTIVE_ADMIN` and `LAST_USER`, `429`, `500` with the code,
the lost answer in its three outcomes, the session changing under the dialog, names,
contrast, the live region, and 1920 to 360 px.

### In Chrome

`tool/user_administration` ([README](../tool/user_administration/README.md)): real
Chrome, an isolated backend over a disposable PostgreSQL, a simulated tablet, and **a
browser context per identity** — the owner of the stored session is checked before
every administrative operation. Run on 2026-12-18 with Chrome 159 against
`remote_control_backend` `main` (`1a776af`), in a debug build and in a release one:

| | Scenario | Result |
|---|---|---|
| A | an administrator reaches the list | ✔ read when it is opened |
| B | a technician does not | ✔ and the backend answers `403` to the three |
| C | create a technician | ✔ sent once after a double click; the administrator still signed in; the password stored nowhere |
| D | the technician signs in | ✔ with the email in upper case too |
| E | a repeated email | ✔ nothing created, the form kept |
| F | search and filters | ✔ `jose` finds *José*; combined in one query |
| G | pages | ✔ 20 and 2 of 22 |
| H | deactivate a technician who is connected | ✔ their console goes to the login page by itself; the token is refused |
| I | reactivate | ✔ the old token stays refused; a new sign-in gets in |
| J | deactivate during an assistance | ✔ `CLOSED`/`SYSTEM`, peer released, tablet online |
| K | the own account | ✔ no action; `409` if it is asked for anyway |
| L | signing out with each of seven dialogs open | ✔ nothing left over the login page |
| M | another identity in another tab | ✔ with the tab hidden, with an answer still on its way, and in both directions |
| N | activation codes that stop being valid | ✔ see [DEVICE_ADMINISTRATION.md](DEVICE_ADMINISTRATION.md#activation-code) |
| O | administering during an assistance | ✔ same peer connection, video decoded, control works |
| P | 1440, 1024, 768, 420 px | ✔ no overflow |
| X | the answer of a creation is lost | ✔ not sent again; the list shows that it was created |

Not validated: a physical tablet, production, and the `429` of the reverse proxy
(covered by tests only).

#### Password changes (WEB Prompt 43)

`tool/user_administration/password_scenarios.js`, the same laboratory. Run on
2026-12-21 with Chrome 159 against `remote_control_backend` `main` (`f9e9e80`, BACKEND
Prompt 51), in a debug build and in a release one; every scenario passed in both. The
letters are those of the prompt:

| | Scenario | Result |
|---|---|---|
| A | a technician | ✔ both fields hidden at first; `{"newPassword"}` and nothing else, once; `204`; the administrator still signed in; the technician's console goes to the login page by itself; the previous password `401`, the new one `200` |
| B | another administrator | ✔ signed out everywhere; this administrator goes on |
| C | the own account | ✔ warned before; login page saying why; nothing stored; no sign-in attempted; the other tab of the profile signed out too; the new password works from the login page |
| D | an inactive account | ✔ stays inactive and `401` while it is; reactivated, the new password works and the previous one does not |
| E | a technician | ✔ no administration, no action; the backend answers `403` |
| F, G, H | invalid, different, cancelled | ✔ nothing sent; each field shown on its own; opened again, empty and hidden |
| I | `204` with no body | ✔ (in A) |
| J | `400` of the backend | ✔ said in the dialog, nothing changed |
| K | `401`: the administrator got a new password meanwhile | ✔ login page; the held change answered `401` and changed nothing |
| L | `403`: no longer an administrator | ✔ the administration goes, the session stays, nothing changed |
| M | `404` | ✔ said, the list read again |
| N | `429` | ✔ *Espera 6 segundos* from `retryAfterSeconds`; nothing read or sent again |
| O | `500 USER_REVOCATION_INCOMPLETE` (answer replaced, change real) | ✔ *quedó guardada*, not sent again; the own account goes to the login page saying so |
| P | the answer is lost | ✔ *No se sabe si la contraseña cambió*, not sent again; it had been applied |
| Q | a double click | ✔ one request |
| R | signing out in another tab with the dialog open | ✔ login page, nothing of the dialog nor of the password left |
| S | another identity while a change is on its way | ✔ the late answer shows nothing and touches neither the new session nor what the login page says — for another account and for the own one |
| T | an assistance in progress | ✔ `CLOSED`/`SYSTEM`, peer released, tablet online — the technician's, and the administrator's own while changing their own password |
| U | passwords in storage or logs | ✔ none, in every scenario |
| V | 1440, 1024, 768, 420, 360 px | ✔ no overflow, no sideways scroll, every field and button named |

How J, K, M, O and P make their answers is in the
[README](../tool/user_administration/README.md#password-changes-web-prompt-43). The
scenarios of WEB Prompt 40 were run again against the same backend: all of them pass
(X alone: run with the others it counts their creations).

#### Deleting accounts

[`tool/admin_deletion`](../tool/admin_deletion/README.md) against `main` (`3727037`,
Backend Prompt 52), on 2026-12-23, in a debug build and in a release one; every scenario
passed in both. The devices are in
[DEVICE_ADMINISTRATION.md](DEVICE_ADMINISTRATION.md#deleting).

| | Scenario | Result |
|---|---|---|
| A | the own account | ✔ *Tu cuenta*, no ELIMINAR USUARIO; `409 USER_SELF_DELETION` if asked anyway; a technician has no trace of it and the backend answers `403` |
| J | a technician who is signed in | ✔ name, email and the loss of access in the dialog; one `DELETE`, `204`; the administrator still themselves; the technician's console goes to the login page by itself; their password `401`; not listed; the email free: a new account with another id |
| K | another administrator | ✔ told that it is one; signed out; cannot sign in |
| L | a technician during an assistance | ✔ `CLOSED`/`SYSTEM`; the history keeps the session with the technician's name; peer released; tablet online |
| M | two administrators delete each other | ✔ the first `204`; the other console on the login page — in the debug run its `DELETE` got `401`, in the release run the closed socket ended the session before it left; an active administrator remains |
| N | the answer lost after the backend applied it | ✔ looked for by its email; *quedó eliminada*; one `DELETE` |
| P | 1440 to 360 px | ✔ no overflow, no sideways scroll, every button named |

### By hand, after a deployment

With an `admin` account, and an email made for the test — delete it at the end:

1. ADMINISTRACIÓN → Usuarios → NUEVO USUARIO → the account appears in the list, and you
   are still signed in as yourself.
2. In **another browser profile**, sign in with it: PANEL and HISTORIAL, no
   ADMINISTRACIÓN.
3. DESACTIVAR it: the other window goes to the login page.
4. ACTIVAR it: it can sign in again.
5. CAMBIAR CONTRASEÑA of that account, with the other window signed in with it: the
   other window goes to the login page, the previous password is refused and the new
   one works. You are still signed in as yourself.
6. ELIMINAR USUARIO of that account, with the other window signed in with it: the other
   window goes to the login page and the account leaves the list. It cannot be undone.
7. Only if you can afford it: CAMBIAR CONTRASEÑA of your own account. The console goes
   to the login page and asks for the new password.
