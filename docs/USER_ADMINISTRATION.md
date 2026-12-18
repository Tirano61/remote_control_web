# Administration of users and technicians

WEB Prompt 40. How an administrator lists, creates, activates and deactivates
accounts from the console, what each operation really does, and what happens when the
session of the administrator ends or changes hands in the middle of it.

The contract is [backend/ENDPOINTS.md](backend/ENDPOINTS.md), "Authentication — Web".
The other half of ADMINISTRACIÓN is in
[DEVICE_ADMINISTRATION.md](DEVICE_ADMINISTRATION.md).

## Endpoints used

| Operation | Request | Sent |
|---|---|---|
| List, search, filter, page | `GET /auth/users` | `page`, `limit`, and `role`, `isActive`, `search` only when they are used |
| Create | `POST /auth/register` | `email`, `password`, `fullName`, `roles` |
| Activate, deactivate | `PATCH /auth/users/:id` | `isActive` alone |

The three are for `admin` only, in the backend: a technician who calls them without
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
* The administrator's own account says *Tu cuenta* and offers nothing. The backend
  refuses a self-deactivation (`409 USER_SELF_DEACTIVATION`), which is what guarantees
  that there is always an active administrator.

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
to hand it over, and nobody can change it afterwards (see [Limitations](#limitations)).

### Deactivating

A **revocation, carried out by the backend** before it answers: the account cannot
sign in, its tokens stop working, its connections are cut, and a live assistance is
closed with `endedBy: SYSTEM`. The technician's console goes to the login page by
itself and says so ([SESSION_LIFECYCLE.md](SESSION_LIFECYCLE.md)). The tablet stays
online.

Activating lets the person sign in again with the same password. Nothing from before
comes back: not a token, not a session, not an assistance.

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

Nothing is ever sent again on its own. When the answer to a creation is lost, the form
says that the account may exist and offers ACTUALIZAR EL LISTADO, which looks for that
email. Trying again is safe: if it had been created, the backend answers that the
email is taken.

## Architecture

```text
lib/features/user_administration/
  domain/      AdministeredUser, NewUser, UserFilters, NewUserValidator, the failures
               with a code of their own, the three use cases
  data/        UserAdministrationRemoteDataSource, AdministeredUserDto, repository
  presentation/
    bloc/user_list/     UserListCubit: one query and its page
    bloc/user_change/   UserChangeCubit: one change, for one dialog
    widgets/            the section, the rows, the two dialogs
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

1. An account **cannot be deleted**.
2. The **roles** of an existing account cannot be changed.
3. Nor its **name or email**.
4. Nor its **password**, by anybody: there is no reset and no change. If one is lost or
   leaks, deactivate the account and create another, with another email.
5. Nobody is told when another administrator creates or changes an account.
6. Nothing says who created or deactivated one, nor when.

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

### By hand, after a deployment

With an `admin` account, and an email made for the test — it cannot be deleted
afterwards, only deactivated:

1. ADMINISTRACIÓN → Usuarios → NUEVO USUARIO → the account appears in the list, and you
   are still signed in as yourself.
2. In **another browser profile**, sign in with it: PANEL and HISTORIAL, no
   ADMINISTRACIÓN.
3. DESACTIVAR it: the other window goes to the login page.
4. ACTIVAR it: it can sign in again. DESACTIVAR it to finish.
