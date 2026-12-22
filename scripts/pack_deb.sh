#!/bin/bash
# pack_deb.sh CONTROL_DIR DATA_DIR OUT.deb - a deb without dpkg-deb.
set -euo pipefail
[ $# = 3 ] || { sed -n 2p "$0" >&2; exit 2; }
OUT="$3"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Strip all extended attributes recursively before packaging.
xattr -rc "$1" "$2" 2>/dev/null || true

# Owned by root as dpkg expects, in POSIX ustar format, without macOS extended attributes or PAX headers.
export COPYFILE_DISABLE=1
TAR_FLAGS=(--uid 0 --gid 0 --uname root --gname wheel)
if tar --format ustar --version >/dev/null 2>&1; then
	TAR_FLAGS+=(--format ustar)
fi
if tar --no-xattrs --version >/dev/null 2>&1; then
	TAR_FLAGS+=(--no-xattrs)
fi
if tar --no-mac-metadata --version >/dev/null 2>&1; then
	TAR_FLAGS+=(--no-mac-metadata)
fi

( cd "$1" && tar "${TAR_FLAGS[@]}" -czf "$WORK/control.tar.gz" ./ )
( cd "$2" && tar "${TAR_FLAGS[@]}" -czf "$WORK/data.tar.gz" ./* )
printf '2.0\n' > "$WORK/debian-binary"

# A plain ar archive: macOS ar adds a __.SYMDEF member dpkg has no use for.
python3 - "$OUT" "$WORK/debian-binary" "$WORK/control.tar.gz" "$WORK/data.tar.gz" <<'EOF'
import os, sys, time
out, members = sys.argv[1], sys.argv[2:]
with open(out, "wb") as f:
    f.write(b"!<arch>\n")
    for path in members:
        data = open(path, "rb").read()
        name = os.path.basename(path).encode()
        header = b"%-16s%-12d%-6d%-6d%-8s%-10d`\n" % (name, int(time.time()), 0, 0, b"100644", len(data))
        f.write(header + data + (b"\n" if len(data) % 2 else b""))
EOF
