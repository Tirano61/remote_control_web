# User administration scenarios (WEB Prompts 40 and 43)

Test tooling behind [docs/USER_ADMINISTRATION.md](../../docs/USER_ADMINISTRATION.md).
**Nothing in `lib/` imports it and it is not part of `flutter build web`.** It uses the
console in real Chrome as a person would, against an **isolated** backend, and checks
the result in the backend.

The laboratory itself — the pages it serves, the console it drives, the simulated
tablet — is [`tool/device_administration/lab.js`](../device_administration/lab.js).

## One browser context per identity

A browser profile holds one session, shared by all its tabs. Opening a technician's
console next to the administrator's in the same one replaces the administrator's token,
and what comes next is not a test of anything. So:

* `open(token, …)` gives each console a **context of its own**, like an incognito
  window. Only L and M share one, because two tabs of the same profile are what they
  test;
* `users(c, who)` checks whose session the console really has before anything is
  administered, and stops the scenario if it is not `who`;
* in M, `c.front()` before using a tab: a person can only use the one in front, and the
  one behind draws no frames.

## Safety rules

Those of [`tool/device_administration`](../device_administration/README.md): a loopback
address only, a disposable database without any `.env`, its own headless Chrome, and no
password, token or code printed. It creates accounts, **deactivates** some of them, and
leaves them there.

## Run

With the isolated backend and the console built as in the README above:

```bash
node tool/user_administration/scenarios.js --serve \
  --web-root <web root> --socket-io <socket.io.min.js> --out <dir>

node tool/user_administration/scenarios.js --admin <json file> \
  --web-root <web root> --socket-io <socket.io.min.js> --out <dir> \
  [--only A,C] [--widths 1440,420]
```

`A,C,D,E,H,I` is a chain: the technician created in C is the one of D, E, H and I. The
others are independent, so with the first command left running they can go at the same
time: `A,C,D,E,H,I`, `B,F,K,G`, `J`, `L`, `M`, `N`, `O`, `P`, `X`, under a minute each.
The backend allows ten sign-ins in a row and then ten a minute; a `token` next to the
email and password in the `--admin` file saves one to each run.

## Password changes (WEB Prompt 43)

`password_scenarios.js` takes the same arguments. Its letters are those of the
prompt: A–T, and V for the widths; U (nothing left in storage or printed) is checked
in each of them. N spends what the address has left of the limit of
`PATCH /auth/users/:id/password` (ten in a row, then ten a minute) and then uses the
console at once: run it **alone and last**, or the other scenarios meet the `429`.
Many of them check a password with `POST /auth/login`, which has its own ten a
minute: a run of all of them takes a few minutes of waiting.

Some answers are made in the page, because a real backend does not give them on
demand. The request still reaches the backend unless it says otherwise:

| | How |
|---|---|
| J `400` | the body is replaced by an invalid password before it leaves |
| M `404` | the id in the path is replaced by one that does not exist |
| O `500 USER_REVOCATION_INCOMPLETE` | the change is applied, then its answer is replaced |
| P answer lost | the change is applied, then the connection is reset |
| K `401` | held before it leaves while another administrator changes this one's password |

L takes the `admin` role away in the database, which the API cannot. It only runs with
`LAB_DATABASE_URL` (the disposable database) in the environment and `--pg <path to
the pg package>`, and says so otherwise.

```bash
LAB_DATABASE_URL=<disposable database> node tool/user_administration/password_scenarios.js \
  --admin <json file> --web-root <web root> --socket-io <socket.io.min.js> \
  --pg <backend>/node_modules/pg --out <dir> [--only A,C] [--widths 1440,420]
```

`password_rules_check.js --backend <compiled backend>` gives the passwords of
`test/features/user_administration/domain/password_change_test.dart` to the
`ChangeUserPasswordDto` of the backend, and says whether it agrees with the console.
