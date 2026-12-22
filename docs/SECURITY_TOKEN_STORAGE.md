# User JWT persistence on Flutter Web — security decision

Stage: Prompt 1 (technician/admin authentication), extended in Prompt 3
(Socket.IO `/technicians`) and in Prompt 40 (several tabs, several accounts).

## What is persisted

Only the **User JWT** returned by `POST /auth/login` and renewed by
`GET /auth/check-status`, and the **id of its user**, in one value:

```text
key    remote_control_web.user_session
value  { "token": "<user jwt>", "userId": "<user uuid>" }
```

The id comes from the answer of the backend; nothing is read out of the JWT. It is an
identifier, not a credential: it tells a tab whether the stored session is its own.

Up to Prompt 39 the key was `remote_control_web.user_token`, with the token alone. It is
read once, so that updating the console signs nobody out, and removed with the first
save.

Never persisted:

```text
password
user profile (email, fullName, roles, isActive)
Device JWT
```

The user profile is deliberately *not* cached: it is re-fetched from
`GET /auth/check-status` on every application start, so `isActive`, `roles` and
the identity always come from the backend and never from a value the browser
could have been tricked into holding.

## Where it is persisted

`shared_preferences` (`SharedPreferencesAsync`), which on Flutter Web is backed
by `window.localStorage`. It is the maintained, first-party option and it is
what makes the session survive a page refresh — the requirement for this stage.

The implementation is `BrowserUserTokenStorage`, and it is reachable only
through the `UserTokenStorage` port. Domain, BLoCs and widgets do not know that
browser storage exists.

## The same token authenticates Socket.IO

The `/technicians` namespace validates the very same User JWT in its handshake
(`auth.token`). It is read through the same read-only `UserTokenProvider` port,
at connection time and again on every reconnection attempt, so:

* there is **one** stored token and one place that can clear it;
* a token renewed by `GET /auth/check-status` is picked up by the socket without
  any extra bookkeeping, and no copy of it lives in a variable of the realtime
  layer;
* a rejected handshake is treated like a rejected REST call: the session is
  invalidated and the stored token is dropped. Retrying would be pointless —
  there is no refresh token.

* a socket the **server** closed (`io server disconnect`, what a deactivated
  technician sees) is a reason to ask `GET /auth/check-status`, not a reason to
  drop the token: only a `401`, or an account no longer allowed in the console,
  drops it. A network error, a timeout, a `5xx` or a `403` keep it;
* check-status writes or clears the stored token only if it is still the one it
  verified: an answer that comes back after a new login never overwrites or
  clears the newer token (Prompt 28).

Nothing else is persisted for realtime. `remoteSessionId`, the joined state and
the socket state are **not** written to browser storage: after a page reload the
console rebuilds them from `GET /remote-sessions/current`.

## One token, many tabs

`localStorage` belongs to the browser profile. Before Prompt 40 a tab did not notice
that another one had signed in with a different account: it went on showing an
administrator's console while its requests carried the technician's token.

`AuthRepositoryImpl` knows, in memory, whose session its tab shows, and it is the only
one that hands the token to the other features (`UserTokenProvider`):

| Rule | Why |
|---|---|
| The token is only handed out while the stored one is this tab's user's | An operation started as one person never goes out as another. A FINALIZAR still pending would otherwise be answered `404` — "not yours" — and read as already closed |
| A change made by another tab is heard through the browser's `storage` event, and looked for when the tab comes back to the front. Nothing is polled | A frozen tab gets no events |
| Same user, another token: nothing happens, and nothing is asked | Asking would renew it again, and two tabs would answer each other for ever |
| Signed out, or another user: this tab's session ends at once, without asking | Nothing of the previous identity may stay on screen. A tab in the background is redrawn too, although the browser gives it no frames |
| Ending a session drops **the token that was refused**, or this user's on SALIR; never another one | `RejectedTokenReporter` says which token each `401` was about. A late answer cannot end a newer session |
| A sign-in without access to the console stores nothing | It would end the session of the other tab for an account that cannot even enter |

SALIR signs the person out of every tab of the profile. Using two accounts at the same
time takes two browser profiles:
[USER_ADMINISTRATION.md](USER_ADMINISTRATION.md#using-two-accounts-at-once).

## The trade-off

`localStorage` is readable by **any JavaScript running on the origin**. A
successful XSS on this application would therefore be able to read the User JWT
and impersonate the technician until it expires.

The alternative that removes this exposure is an **HttpOnly, Secure, SameSite
cookie** issued by the backend. It is not available today:

* the current contract returns the token inside the JSON body of
  `POST /auth/login`;
* every protected route expects `Authorization: Bearer <user token>`;
* adopting cookies would change `remote_control_backend`, and the backend is
  the source of truth. Changing the contract is not part of this stage.

Accepted, with the following mitigations already in place:

* **Bounded exposure.** User JWTs live 2h and there is no refresh token, so a
  stolen token expires on its own and cannot be silently renewed forever.
* **No password at rest.** The password exists only inside the login form's
  `TextEditingController` while the field is on screen. It never enters a BLoC
  state, never reaches storage and never reaches a log. The same holds for the
  passwords an administrator types to create an account or to give one a new
  password ([USER_ADMINISTRATION.md](USER_ADMINISTRATION.md#changing-a-password)).
* **A password change is a revocation.** When an administrator changes the
  password of their own account, the backend refuses every token the account had,
  this tab's included, before it answers. The console drops that token — only that
  one: a login made since in another tab stays — and goes to the login page. Nothing
  signs in on its own.
* **No secrets in logs.** No Dio logging interceptor is installed, transport
  errors are reduced to a status code before leaving the data layer, and
  `UserSession`, `LoginState` and the session BLoC events/states override
  `toString()` so the token is never printed. The realtime layer logs only
  connection facts and safe identifiers (`remoteSessionId`), never the
  handshake payload. Covered by `test/features/auth/secret_handling_test.dart`
  and `test/features/technician_realtime/realtime_logging_test.dart`.
* **Single storage key, namespaced**, so clearing the session is exact.
* **Backend stays authoritative.** The client-side role check (`admin` or
  `tecnico`) only hides UI; every endpoint is still protected server-side.

## Deferred to later stages

```text
strict Content-Security-Policy in web/index.html
HttpOnly cookie authentication (requires a backend contract change)
```
