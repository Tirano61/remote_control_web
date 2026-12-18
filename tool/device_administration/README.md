# Device administration scenarios (WEB Prompt 39)

Test tooling behind [docs/DEVICE_ADMINISTRATION.md](../../docs/DEVICE_ADMINISTRATION.md).
**Nothing in `lib/` imports it and it is not part of `flutter build web`.** It uses the
console in real Chrome as a person would — it finds what is on screen, types and
clicks — against an **isolated** backend, and checks the result in the backend.

`scenarios.js` is what is tested and `lab.js` what it takes to test it, shared with
[`tool/user_administration`](../user_administration/README.md). They borrow `cdp.js`,
`console_page.js` and `device_simulator.html` from
[`tool/webrtc_watchdog`](../webrtc_watchdog/README.md).

## Safety rules

* It refuses a backend that is not a loopback address. Use one of its own over a
  disposable PostgreSQL, without any `.env`: it registers users and devices,
  **disables devices and deactivates an administrator** (Z).
* It launches its own headless Chrome with throwaway profiles; the browser you use is
  never touched.
* It prints no password, token, device secret or activation code. The **screenshots do
  show codes**, of devices that only exist in that database: keep them out of the
  repository.

## Run

```bash
# the isolated backend on 127.0.0.1:3200, with CORS_ORIGINS and
# SOCKET_IO_CORS_ORIGINS=http://127.0.0.1:5173,http://127.0.0.1:5180, and a first
# administrator (npm run bootstrap:admin)

# the console. --debug, so that what it logs can be looked at
flutter build web --debug --no-web-resources-cdn \
  --dart-define=BACKEND_BASE_URL=http://127.0.0.1:3200 --output=<web root>

node tool/device_administration/scenarios.js \
  --admin <json: {"admin": {"email": …, "password": …}}> \
  --web-root <web root> \
  --socket-io <path to socket.io-client/dist/socket.io.min.js> \
  --out <results dir> [--only A,B] [--widths 1440,420] [--chrome <path to chrome.exe>]
```

C to J are a chain: each one starts where the previous one ended, and the run stops if
one fails. `A,…,J`, `K,M`, `L` and `X,Y,Z` are independent: with `--serve` running
apart, they can run at the same time (under a minute). A counts the reads of the
devices, and the tablets of the other groups cause some: when it is the one that fails,
run it alone. The backend allows ten sign-ins in a row; the script waits when it is told
to.
