# Administrative deletion scenarios

Test tooling behind the deletion of devices and accounts
([docs/DEVICE_ADMINISTRATION.md](../../docs/DEVICE_ADMINISTRATION.md#deleting) and
[docs/USER_ADMINISTRATION.md](../../docs/USER_ADMINISTRATION.md#deleting-an-account)).
**Nothing in `lib/` imports it and it is not part of `flutter build web`.** It uses the
console in real Chrome as a person would, against an **isolated** backend, and checks the
result in the backend.

The laboratory itself — the pages it serves, the console it drives, the simulated tablet
— is [`tool/device_administration/lab.js`](../device_administration/lab.js), as for the
other administration scenarios.

## Safety rules

Those of [`tool/device_administration`](../device_administration/README.md): a loopback
address only, a disposable database without any `.env`, its own headless Chrome, and no
password, token or code printed. It **deletes** devices and accounts, which cannot be
undone: never point it at a backend whose data matters.

## Run

With the isolated backend (`remote_control_backend` `main` from `3727037` on, which has
both `DELETE` endpoints) and the console built as in the README above:

```bash
node tool/admin_deletion/scenarios.js --serve \
  --web-root <web root> --socket-io <socket.io.min.js> --out <dir>

node tool/admin_deletion/scenarios.js --admin <json file> \
  --web-root <web root> --socket-io <socket.io.min.js> --out <dir> \
  [--only A,B] [--widths 1440,420]
```

Every scenario makes what it needs — its own devices, accounts and assistances — so any
of them can run alone or with the others. With `--serve` running apart they can also run
in parallel processes; C, D, H and L start a simulated tablet each. The backend allows
ten sign-ins in a row and then ten a minute; the script waits when it is told to.

| | Scenario |
|---|---|
| A | who has it: the menu of an admin, the own account without it, a technician without it, `403` to a technician, `409 USER_SELF_DELETION` if asked anyway |
| B | a device never enrolled: name and identifier, CANCELAR sends nothing, one `DELETE` answered `204`, the list read again, `404 DEVICE_NOT_FOUND` afterwards |
| C | an enrolled tablet, online, asking for help: disconnected, `401 DEVICE_CREDENTIAL_REJECTED`, its request `CANCELLED`, gone from the panel |
| D | an assistance: the own one blocks the deletion (and lets it go when the tablet ends it); another technician's answers `409 DEVICE_ACTIVE_ASSISTANCE`, repeated once it ends |
| E | two administrators delete the same device: `404`, said, nothing to repeat |
| F | the answer is lost after the backend applied it: the list is read, *quedó eliminado*, one `DELETE` |
| G | the answer is lost before it reached the backend: *Sigue en el listado*, tried again by the user |
| H | `500 DEVICE_REVOCATION_INCOMPLETE`: REPETIR ELIMINACIÓN, whose `404` ends it |
| I | a `429` of something in between: said, nothing read again, nothing deleted |
| J | a technician who is signed in: their console goes to the login page, `401` with their password, the email free again |
| K | another administrator |
| L | a technician during an assistance: `CLOSED`/`SYSTEM`, peer released, tablet online, the history keeps the name |
| M | two administrators delete each other: `204` and `401`, an active administrator remains |
| N | an account whose answer is lost: looked for by its email |
| O | the session changes under the dialog: signed out in another tab; another account while the `DELETE` is on its way |
| P | 1440, 1024, 768, 420 and 360 px, names, and Tab: CANCELAR before the deletion |
| Q | AYUDA, *Eliminar una balanza* |

Some answers are made in the page, because a real backend does not give them on demand:

| | How |
|---|---|
| F, N answer lost | the `DELETE` reaches the backend, then the connection is reset |
| G not sent | the connection is reset before it leaves the browser |
| H `500 DEVICE_REVOCATION_INCOMPLETE` | the deletion is applied, then its answer is replaced |
| I `429` | answered in the page; the backend never sees it |
| O | held before it leaves while the other tab signs in as somebody else |
