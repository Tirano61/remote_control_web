# Help of the console (WEB Prompt 44)

Tooling behind [docs/DEVICE_ONBOARDING_GUIDE.md](../../docs/DEVICE_ONBOARDING_GUIDE.md).
**Nothing in `lib/` imports it and it is not part of `flutter build web`.**

## The manual in the repository

```bash
dart run tool/help/sync_guide_doc.dart          # rewrites the manual in the document
dart run tool/help/sync_guide_doc.dart --check  # exit 1 if it differs from the console
```

From the root of the repository. `guide_markdown.dart` turns the guides of
`lib/features/help/data/help_catalog.dart` into Markdown; only the part of the document
between its markers is written.

## In Chrome

`scenarios.js` uses the console in real Chrome as a person would, on the laboratory of
[`tool/device_administration`](../device_administration/README.md) (`lab.js`), whose
safety rules apply: a loopback backend over a disposable database without any `.env`,
its own headless Chrome with throwaway profiles, and no password, token or code printed.
It creates a technician account and devices with the fictitious names of the guide,
re-enrolls one of them for the simulated tablet, opens and closes an assistance with it,
and leaves them there. No activation code is ever on screen, so the screenshots can be
shown.

```bash
# the isolated backend and the console, as in tool/device_administration/README.md
node tool/help/scenarios.js --admin <json: {"admin": {"email": …, "password": …}}> \
  --web-root <web root> --socket-io <socket.io.min.js> --out <dir> \
  [--only A,B] [--widths 360,768,1920] [--theme light|dark]
```

The letters are those of the prompt: A administrator, B technician (and F, what they are
told), C creating the device, D activating on Android, E re-enrolling and
troubleshooting, G AYUDA of the lists of devices, H back to the console as it was (with
an assistance behind), I widths, J keyboard, K SALIR, L no request while reading. They are
independent; a whole run takes about five minutes, most of it I.

Headless Chrome follows the colour scheme of the computer: `--theme` sets it.

How the page is read: Flutter's semantics tree, where a heading is a real `<h1>`–`<h6>`
element and a chip is a `checkbox`. The tree holds a little more than what is seen, so
`scrollTo` waits until the text is inside the window before a screenshot.
