# Corporate visual identity (WEB Prompt 41)

The console carries the Balanzas Hook logo on its sign-in screens and the
corporate icon in browser tabs, bookmarks, shortcuts and installed apps. Both come
from two files delivered by Balanzas Hook. They are committed **byte for byte as
delivered** and are never edited: everything else is derived from them.

## Graphic resources

```text
assets/logo.png                   Balanzas Hook logo. 1182 × 1182, RGBA: the oval
                                  with transparent margins around it.
                                  Bundled with the app (pubspec.yaml).
assets/icon/icon.png              Corporate icon. 1254 × 1254, RGB, opaque, the
                                  drawing in white over navy #161C43.
                                  Source of the web icons; NOT bundled.

web/favicon.png                   32 × 32       tabs, bookmarks, history
web/icons/Icon-192.png            192 × 192     manifest "any"; apple-touch-icon
web/icons/Icon-512.png            512 × 512     manifest "any"
web/icons/Icon-maskable-192.png   192 × 192     manifest "maskable"
web/icons/Icon-maskable-512.png   512 × 512     manifest "maskable"

tool/web_icons/generate_web_icons.py   writes or checks the five files above
```

Of the corporate files, only `assets/logo.png` is listed under `assets:` in
`pubspec.yaml` (next to `assets/help/`, the screenshots of AYUDA,
[DEVICE_ONBOARDING_GUIDE.md](DEVICE_ONBOARDING_GUIDE.md)). Listing the whole `assets/`
folder would ship the 1 MB `icon.png` to every browser for nothing.

## The logo on the sign-in screens

`CorporateLogo` (`lib/features/auth/presentation/widgets/auth_scaffold.dart`) draws
the logo above **REMOTE CONTROL / Panel técnico**, in the place of the generic monitor
icon that was there. It is part of `AppWordmark`, so the login, startup ("Restaurando
sesión...") and connection error screens show the same header, and nothing moves when
the startup screen gives way to the login.

* **Size.** Up to 180 px wide and 122.7 px high; narrower if the screen is. At 360,
  768 and 1920 px wide the whole form fits in the first screen.
* **Proportions.** Never stretched. The file is square and the oval is not: the widget
  lays out a box of 1182 / 806 and fills it with `BoxFit.cover`, which leaves out 188
  rows above and 188 below. All of them are transparent (the oval spans rows 189 to
  993), so only empty space is left out, and the form is not pushed down by it.
* **If `assets/logo.png` is replaced**, update `CorporateLogo.aspectRatio` to the new
  file: `test/features/auth/presentation/corporate_logo_test.dart` fails while the crop
  would cut a visible row or keep an empty band.
* **Themes.** The theme is unchanged (Material 3, seed `#1B6FF3`, light and dark
  following the system). The logo has a white outer ring: it disappears on the light
  theme and outlines the badge on the dark one.
* **Accessibility.** The image is labelled "Balanzas Hook".
* The authenticated console — header, panels, administration — is unchanged.

## Web icons

Each icon is `assets/icon/icon.png` scaled down (Lanczos), nothing else: no crop, no
padding, no new colour.

* **Maskable icons.** A launcher may cut a maskable icon to any shape that contains the
  circle of radius 40 % of the side around its centre (the "safe zone" of the W3C
  manifest specification). The drawing of `icon.png` reaches 36.7 % from the centre,
  and its navy background reaches every edge, so the whole picture is already a valid
  maskable icon: the "any" and "maskable" files are the same picture. The script
  refuses a source whose drawing leaves the safe zone, or one with transparency.
* **Favicon.** 32 × 32, so that tabs on high density screens get a sharp icon; at 100 %
  zoom the browser shows it at 16 × 16, where the thin lines of the drawing are hard to
  make out. That is the design at that size: a simplified small version would be a new
  design, and has to come from Balanzas Hook.
* **Manifest and `index.html`.** Name "Remote Control — Panel técnico" (the title the
  console already had), short name "Remote Control", description "Consola web de
  asistencia remota de Balanzas Hook.", and `#161C43`, the background of the icon, as
  `theme_color` and `background_color` (title bar and start screen of the installed
  app). Nothing of Flutter's template is left: `test/web/web_resources_test.dart`.

## Regenerating the web icons

When Balanzas Hook delivers a new icon:

1. Replace `assets/icon/icon.png`. It has to be square, at least 512 px, opaque, with
   its drawing inside the safe zone. Do not edit it here: a source that does not fit
   goes back to whoever designed it.
2. Install Pillow, once: `pip install Pillow` (12.3 was used).
3. From the repository root:

   ```bash
   python tool/web_icons/generate_web_icons.py           # writes the five icons
   python tool/web_icons/generate_web_icons.py --check   # they come from the source
   flutter test test/web
   ```

4. If the background colour changed, the script prints the new one: put it in
   `web/manifest.json` (`theme_color`, `background_color`).
5. Commit the source and the five icons together.

Nothing in the build or the CI runs the script: the icons in `web/` are what
`flutter build web` copies.

**After a deployment.** Nginx sends every file with `Cache-Control: no-cache`
([GITHUB_ACTIONS_DEPLOYMENT.md](GITHUB_ACTIONS_DEPLOYMENT.md)), so the next load of the
console gets the new favicon. Bookmarks and history keep the icon they stored until
the page is visited again, and an installed app takes a new icon only when Chrome checks
its manifest again; Chrome may ask the user to confirm the change.

## Limitations

* The 512 px icons weigh about 200 KB each: the navy background of `icon.png` carries some
  noise (values 21 to 24), which PNG cannot compress away. Removing it would mean
  retouching the delivered picture.
* `orientation: portrait-primary` in the manifest is still Flutter's default; it only
  matters for the app installed on a phone, and it is not part of this stage.
