# Applications installed on a device

What the console shows about the Balanzas Hook applications of a tablet, where it comes
from, and what it does not say.

## Contract

`GET /devices/:id/applications` ([backend/ENDPOINTS.md](backend/ENDPOINTS.md#get-devicesidapplications)),
with the User JWT of an `admin` or a `tecnico`. The tablet writes it with
`PUT /device/applications`; the console never does. No realtime event announces a new
inventory.

`docs/backend/ENDPOINTS.md` is a copy with one difference: the backend's private catalog,
`APPLICATION_CATALOG.md`, is **not** copied here, so the links to it are plain mentions.
The note at the top of the copy lists them. The console needs nothing from the catalog:
the names come in each answer, and no answer carries an Android package id.

## Where it is

| Place | How | Read |
|---|---|---|
| Device detail | section *APLICACIONES DE BALANZAS HOOK* | when the detail opens |
| Every open request | **VER APLICACIONES**, a dialog | each time it opens |
| Live assistance | *Aplicaciones de Balanzas Hook*, folded under the picture | the first time it is unfolded |

It is read again only with **ACTUALIZAR**: not on presence changes, not on a timer, not
on a resize nor when coming back to an open detail. One request at a time per place.

## What it says

| Answer | On screen |
|---|---|
| `NEVER_REPORTED` | *La tablet todavía no informó sus aplicaciones.* Nothing about having none |
| `INSTALLED` | **Instaladas**, always first: name and version, or *Versión desconocida* |
| `NOT_DETECTED` | **No detectadas**, a group of its own: looked for in that check and not found |
| `UNKNOWN` | **Sin información**, a group of its own: that version of Asistencia remota does not check it, so nobody knows |
| `REPORTED` with none installed | that none was detected; if some were not checked, only *among the ones this tablet checks* |
| a `state` this console does not know | **Sin información**, never *not detected* |
| no `status`, date, list or name | the answer is refused: *no pudo interpretarse* |

The date is always there, *Última comprobación recibida*, with a note that it is not live.
While the device is Offline the note says that the data are of that check and may have
changed.

## When it fails

* **First read:** the reason and **REINTENTAR**. Nothing is said about applications.
* **ACTUALIZAR:** the previous data stay, under a notice with the date of their check.
* `401` ends the session and `403` has the roles of the account checked, as everywhere in
  the console. A `403`, a `404`, a timeout or a `5xx` stay inside the block.

None of it touches the assistance: the panel is in the page, under the picture, and
nothing it does reaches the session, the peer connection or the control channel. The
dialog of another request covers the picture until it is closed, like any other dialog,
and the assistance goes on behind it.

## Accessibility

Each group is a heading; its explanation comes before the names; a name and its version
are one stop. Loading, errors and a failed refresh are live regions. **ACTUALIZAR** stays
enabled while it works, so the keyboard keeps its place. Escape closes the dialog. From
1440 to 360 px nothing overflows.

## Files

```text
lib/features/device_applications/     data, domain, cubit and widgets
lib/app/console/device_applications_launcher.dart
                                      brings it to the requests and the assistance,
                                      which do not know about it
tool/device_applications/             the Chrome laboratory (README there)
```

## Limitations

* The console cannot ask a tablet to check again: there is no such message in the
  contract. **ACTUALIZAR** reads what the backend already has.
* There is no history: each report replaces the previous one.
* After a re-enrollment the backend keeps the inventory of the previous installation
  until the first report of the new one; the console can only show its date.
* The names are the ones of the backend's catalog, still to be confirmed there as
  commercial names.

## Validation (2026-12-28)

In Chrome 159, against the backend of `main` (`141925b`) over a disposable PostgreSQL, with
a simulated tablet: `tool/device_applications/scenarios.js`, A to F. The assistance was
followed with the frames its video decodes. **Not** tried on a physical tablet, nor with a
real screen reader: what was read is the semantics tree Flutter gives to one.
