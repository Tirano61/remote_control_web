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
an assistance behind), I widths, J keyboard, K SALIR, L nothing to the backend and
nothing but the screenshots of the help (from the site, once each, `200`) while
reading, M the screenshots (enlarged with the pointer and with Tab + Enter, Escape,
narrow windows). They are independent; a whole run takes about six minutes, most of
it I. `page.js` is how they read and use the page.

Headless Chrome follows the colour scheme of the computer: `--theme` sets it.

How the page is read: Flutter's semantics tree, where a heading is a real `<h1>`–`<h6>`
element and a chip is a `checkbox`. The tree holds a little more than what is seen, so
`scrollTo` waits until the text is inside the window before a screenshot.

## The screenshots of the guides

`assets/help/*.webp` come from two places, and `make_help_images.py` turns both into
what the help shows: cropped, an orange frame around what has to be pressed, what
identifies a real tablet pixelated, WebP.

```bash
# the console, on a database that does not have them yet (it creates a device):
node tool/help/capture_web.js --admin <json> --web-root <web root> \
  --socket-io <socket.io.min.js> --out <web dir> [--from panel]

# the tablet: adb exec-out screencap -p > <tablet dir>/<name>.png, with the names of
# TABLET in make_help_images.py; never press the accessibility toggle or its dialog
# through adb: the user does (remote_control_device, docs/webrtc/CONTROL_CHANNEL.md)

python tool/help/make_help_images.py [--tablet <tablet dir>] --web <web dir> [--check]
```

`capture_web.js` goes through the real flow with fictitious data and writes each
screenshot with where its button is (`boxes.json`). The activation code it shows only
ever existed in the disposable database, and is replaced right after the screenshot.
How each screenshot was taken, and what to hide in a new one:
[docs/DEVICE_ONBOARDING_GUIDE.md](../../docs/DEVICE_ONBOARDING_GUIDE.md#screenshots).
