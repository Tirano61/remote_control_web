# User administration scenarios (WEB Prompt 40)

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
