# Alias of a device

The alias is what the customer calls the tablet. It is shown next to the administrative
name and the public id, and replaces neither of them.

The contract is [backend/ENDPOINTS.md](backend/ENDPOINTS.md) and
[backend/REALTIME.md](backend/REALTIME.md).

| Datum | Who writes it | Can be empty |
|---|---|---|
| `name` | an administrator | only if it never had one: the form does not empty it |
| `alias` | whoever uses the tablet (`PUT /device/alias`) or an administrator (`POST /devices`, `PATCH /devices/:id`) | yes: `null` |
| `publicId` | the backend, once | no, and it never changes |

## Where it is shown

Always as *Alias: …*, never alone. A device without one shows nothing, except in the lists
of data (detail of the device and of a history row), which say *Sin alias*.

| Place | Read |
|---|---|
| Board, detail, list and dialogs of the administration | `GET /devices` |
| Requests, waiting and closed | `GET /support-requests` |
| Assistance in progress, its notice, and its end | `GET /remote-sessions/current` |
| History: rows, cards, detail | `GET /remote-sessions/history` |

**The history shows the current alias**, not the one the device had during each assistance:
the backend keeps no earlier one. The page says so. It is read again when the history is
(see "Freshness" in [REMOTE_SESSION_HISTORY.md](REMOTE_SESSION_HISTORY.md)), not on a change.

The search of the board, of the administration and of the device filter of the history finds
a device by its alias, ignoring case and accents.

## Who changes it

An `admin`, in **EDITAR DATOS** or when creating. A `tecnico` sees it and has nothing to edit
it with; the backend answers `403` to one who tries.

One line of up to 60 characters, counted as the backend does (Unicode code points, trimmed),
none of them invisible. That excludes emojis made of several joined ones. Emptying the field
removes the alias: the console sends `null`.

If the tablet and an administrator change it at once, the last one saved stays.

## `device:updated`

It carries `{ deviceId }` and says that a datum of the device changed. As every event, it is
an invalidation ([REALTIME.md](REALTIME.md)): the console reads `GET /devices` and
`GET /support-requests`, and `GET /remote-sessions/current` only if that device is the one
being assisted. Repeated events during a read cost one more read, not one each.

### During an assistance

That last read is made only to paint a text, so its answers mean something else than when the
console doubts the session:

| Answer | What happens |
|---|---|
| the same session, in the same state | the text changes. Video, peer connection, control and dialogs are not touched |
| network, timeout, `5xx`, `429` | nothing. **Control is not suspended**; the old text stays until the next read |
| `401` | the login page, as always |
| `403`, `404`, another session or none | what it means anywhere else: the session on screen is no longer taken as good |

If a read that does check the session coincides with it, the strict rule applies.

### While an administrator is writing

The form follows the device while it is open. A field nobody touched takes the new value; one
that was written in **is never overwritten**, and says *Valor actual en el servidor: …* below.
An answer older than what the form already knows (`updatedAt`) is ignored. Only what the
administrator changed is sent.

## When the answer to a save is lost

The form keeps what was written and reads `GET /devices` once. It says whether the backend had
what was sent, shows the current value of each field that differs, and offers **CONSULTAR EL
VALOR ACTUAL**.

That read does **not** settle it: the request may still be on its way and be applied after the
read. The form says so, and never sends it again by itself.

## Files

```text
lib/features/devices/data/models/device_alias_json.dart             the field, read once for all
lib/features/devices/presentation/widgets/device_alias_label.dart   how it is shown
lib/features/device_administration/presentation/widgets/device_form_dialog.dart
lib/features/remote_session/presentation/bloc/remote_session/       the read of the table above
tool/device_alias/                                                  the Chrome laboratory
```

## Limitations

* After a failed read during an assistance, the old alias stays there until the next one: there
  is no automatic retry.
* The contract accepts `name: null`; the form still does not empty a name.
* The chip of the device filter of the history shows name and public id, not the alias.
* The screenshots of the help other than the one of the form predate the alias.

## Validation (2026-12-28)

Automated: data of the four reads, limits, search, event, coordinator, the read during an
assistance answer by answer, races, form, roles, widths. The files are
`device_alias_test.dart`, `device_alias_widget_test.dart` and the ones of each BLoC.

In Chrome 159, over the backend of `main` (`3f4ebb3`) with a disposable PostgreSQL and a
simulated tablet: `tool/device_alias/scenarios.js`, A to F, and A, C to K, M and X of
`tool/device_administration`. During the assistance the peer connection was the same one and
frames kept arriving after each change, also with `GET /remote-sessions/current` cut.

**Not** tried: a physical tablet, its 1.2.0 application, a real screen reader, other browsers.
