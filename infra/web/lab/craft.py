#!/usr/bin/env python3
"""Artefactos que rc-web-deploy tiene que rechazar. Solo para el laboratorio.

    craft.py RELEASE_BUENA SALIDA.tar.gz CASO

RELEASE_BUENA es una release ya extraida (con .sha256sums). Salvo en los casos que
prueban justamente eso, el manifiesto se recalcula: el servidor tiene que rechazar el
artefacto por lo que contiene, no porque el manifiesto no cuadre.
"""
import hashlib
import io
import os
import sys
import tarfile


def load(base):
    files = {}
    for root, _, names in os.walk(base):
        for name in names:
            full = os.path.join(root, name)
            rel = os.path.relpath(full, base).replace(os.sep, "/")
            if rel not in (".sha256sums", ".artifact-sha256"):
                with open(full, "rb") as handle:
                    files[rel] = handle.read()
    return files


def manifest(files):
    return "".join(
        f"{hashlib.sha256(files[path]).hexdigest()}  {path}\n" for path in sorted(files)
    ).encode()


class Zeros(io.RawIOBase):
    def readable(self):
        return True

    def readinto(self, buffer):
        buffer[:] = bytes(len(buffer))
        return len(buffer)


def entry(name, kind=tarfile.REGTYPE, data=b"", mode=0o644, link="", size=None):
    info = tarfile.TarInfo(name)
    info.type, info.mode, info.linkname, info.mtime = kind, mode, link, 0
    info.size = len(data) if size is None else size
    return info, (io.BytesIO(data) if kind == tarfile.REGTYPE and size is None else None)


def main():
    base, out, case = sys.argv[1:4]
    files = load(base)
    listed = None  # el manifiesto, si no es el de `files`
    extra = []  # entradas que se anaden despues de las normales

    if case == "missing-index":
        del files["index.html"]
    elif case == "wrong-backend":
        files["release.txt"] = files["release.txt"].replace(
            b"backend https://", b"backend http://localhost:3000 #")
    elif case == "dev-url":
        files["main.dart.js"] += b'\nvar lab="http://localhost:3000";\n'
    elif case == "source-map":
        files["main.dart.js.map"] = b"{}"
    elif case == "altered-file":
        listed = dict(files)
        files["main.dart.js"] += b"\n// cambiado despues de calcular el manifiesto\n"
    elif case == "unlisted-file":
        listed = dict(files)
        files["assets/extra.txt"] = b"no esta en el manifiesto\n"
    elif case == "traversal":
        extra.append(entry("./../../../tmp/rc-web-lab-evil", data=b"x"))
    elif case == "absolute":
        extra.append(entry("/tmp/rc-web-lab-evil-absolute", data=b"x"))
    elif case == "symlink":
        extra.append(entry("./assets/link", tarfile.SYMTYPE, link="/etc/shadow"))
    elif case == "hardlink":
        extra.append(entry("./assets/hard", tarfile.LNKTYPE, link="./index.html"))
    elif case == "fifo":
        extra.append(entry("./assets/pipe", tarfile.FIFOTYPE))
    elif case == "device":
        extra.append(entry("./assets/dev", tarfile.CHRTYPE))
    elif case == "setuid":
        extra.append(entry("./assets/suid", data=b"#!/bin/sh\n", mode=0o4755))
    elif case == "hidden":
        extra.append(entry("./.env", data=b"JWT_SECRET_KEY=CANARIO-lab\n"))
    elif case == "space":
        files["assets/con espacio.txt"] = b"x"
    elif case == "duplicate":
        extra.append(entry("./index.html", data=b"<html>otra</html>"))
    elif case == "many-files":
        for n in range(6000):
            files[f"assets/many/{n}.txt"] = b"x"
    elif case == "bomb":
        extra.append(entry("./assets/zeros.bin", size=400 * 1024 * 1024))
    else:
        sys.exit(f"caso desconocido: {case}")

    directories = sorted({"/".join(path.split("/")[:i])
                          for path in files for i in range(1, path.count("/") + 1)})
    with tarfile.open(out, "w:gz", format=tarfile.GNU_FORMAT) as tar:
        tar.addfile(*entry("./", tarfile.DIRTYPE, mode=0o755))
        for directory in directories:
            tar.addfile(*entry(f"./{directory}", tarfile.DIRTYPE, mode=0o755))
        for path in sorted(files):
            tar.addfile(*entry(f"./{path}", data=files[path]))
        tar.addfile(*entry("./.sha256sums", data=manifest(listed or files)))
        for info, data in extra:
            if info.size and data is None and info.type == tarfile.REGTYPE:
                data = io.BufferedReader(Zeros())
            tar.addfile(info, data)


if __name__ == "__main__":
    main()
