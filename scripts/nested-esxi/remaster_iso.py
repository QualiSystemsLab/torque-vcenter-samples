#!/usr/bin/env python3
"""Add a kickstart to an ESXi installer ISO without root or xorriso.

    remaster_iso.py SRC_ISO DST_ISO KS_FILE BOOT_SUFFIX

- appends BOOT_SUFFIX (e.g. " ks=cdrom:/KS.CFG") to the kernelopt= line of the
  BIOS (/BOOT.CFG) and EFI (/EFI/BOOT/BOOT.CFG) boot configs
- adds KS_FILE to the ISO root as /KS.CFG
- keeps the El Torito boot catalog (BIOS and EFI entries) as it is

Needs the pure-Python pycdlib package (pip install --user pycdlib).
"""
import io
import sys

import pycdlib


def read(iso, iso_path):
    buf = io.BytesIO()
    iso.get_file_from_iso_fp(buf, iso_path=iso_path)
    return buf.getvalue()


def names(iso, iso_path):
    """Extra names (Rock Ridge / Joliet) the ISO keeps for a file, so the
    replacement shows up under the same names in every directory tree."""
    kw = {}
    base = iso_path.rsplit("/", 1)[1].split(";")[0]
    if iso.has_rock_ridge():
        kw["rr_name"] = base.lower()
    if iso.has_joliet():
        kw["joliet_path"] = iso_path.split(";")[0].lower()
    return kw


def replace(iso, iso_path, data):
    kw = names(iso, iso_path)
    iso.rm_file(iso_path=iso_path, **{k: v for k, v in kw.items() if k == "rr_name"})
    iso.add_fp(io.BytesIO(data), len(data), iso_path=iso_path, **kw)


def find(iso, candidates):
    for p in candidates:
        try:
            iso.get_record(iso_path=p)
            return p
        except pycdlib.pycdlibexception.PyCdlibInvalidInput:
            continue
    return None


def patch_kernelopt(text, suffix):
    out, patched = [], False
    for line in text.splitlines(keepends=True):
        if not patched and line.startswith("kernelopt="):
            body = line.rstrip("\r\n")
            if "ks=" not in body:
                body += suffix
            line = body + line[len(line.rstrip("\r\n")):]
            patched = True
        out.append(line)
    if not patched:
        raise SystemExit("no kernelopt= line in boot.cfg")
    return "".join(out)


def main(src, dst, ks_file, suffix):
    iso = pycdlib.PyCdlib()
    iso.open(src)

    cfgs = [p for p in (find(iso, ["/BOOT.CFG;1"]), find(iso, ["/EFI/BOOT/BOOT.CFG;1"])) if p]
    if not cfgs:
        raise SystemExit("no BOOT.CFG in the ISO - is this an ESXi installer ISO?")
    for p in cfgs:
        new = patch_kernelopt(read(iso, p).decode(), suffix)
        replace(iso, p, new.encode())
        print(f"  {p}: {[l for l in new.splitlines() if l.startswith('kernelopt=')][0]}")

    ks = open(ks_file, "rb").read()
    if find(iso, ["/KS.CFG;1"]):
        replace(iso, "/KS.CFG;1", ks)
    else:
        iso.add_fp(io.BytesIO(ks), len(ks), iso_path="/KS.CFG;1", **names(iso, "/KS.CFG;1"))

    iso.write(dst)
    iso.close()


if __name__ == "__main__":
    if len(sys.argv) != 5:
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
