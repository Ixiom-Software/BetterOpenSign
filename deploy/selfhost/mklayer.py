#!/usr/bin/env python3
"""Pack a directory into an image layer tarball (build-images.sh).

    mklayer.py <root> <out.tar> [--owner UID:GID --owned PATH] [--mtime EPOCH]

Every entry under <root> goes in with its path relative to <root>, its mode
and symlinks kept, and with --mtime (default SOURCE_DATE_EPOCH, else 0), in
sorted order, so the same tree gives the same bytes. Entries at or under
--owned (relative, e.g. usr/src/app) belong to --owner; the rest, such as
usr and usr/src, to root. The same on macOS and Linux, unlike tar's
ownership flags.
"""
import argparse
import os
import sys
import tarfile


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("root")
    ap.add_argument("out")
    ap.add_argument("--owner", default="0:0")
    ap.add_argument("--owned", default="")
    ap.add_argument("--mtime", type=int, default=int(os.environ.get("SOURCE_DATE_EPOCH", "0")))
    args = ap.parse_args()
    uid, gid = (int(x) for x in args.owner.split(":"))

    paths = []
    for dirpath, dirnames, filenames in os.walk(args.root):
        dirnames.sort()
        for name in dirnames + sorted(filenames):
            paths.append(os.path.join(dirpath, name))
    paths.sort(key=lambda p: os.path.relpath(p, args.root).split(os.sep))

    with tarfile.open(args.out, "w", format=tarfile.PAX_FORMAT) as tar:
        for path in paths:
            rel = os.path.relpath(path, args.root)
            info = tar.gettarinfo(path, arcname=rel)
            owned = not args.owned or rel == args.owned or rel.startswith(args.owned + "/")
            info.uid, info.gid = (uid, gid) if owned else (0, 0)
            info.uname = info.gname = ""
            info.mtime = args.mtime
            if info.isreg():
                with open(path, "rb") as f:
                    tar.addfile(info, f)
            elif info.isdir() or info.issym() or info.islnk():
                tar.addfile(info)
            else:
                print(f"mklayer: skipping {path} (not a file, directory or symlink)", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
