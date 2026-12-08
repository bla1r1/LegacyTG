#!/bin/sh
# lint_tdtypes.sh - fail on a TDLib "@type" the scheme does not have.
#
# TDLib answers an unknown name with nothing at all: the request is dropped
# with "cannot encode" in the log and its completion never runs, so a screen
# that waits for it stays empty (the wallpaper gallery sat on getBackgrounds).
# src/CallEngine is skipped: its "@type" literals are call signalling, not TDLib.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
exec python3 - "$ROOT" <<'PY'
import pathlib, re, sys
root = pathlib.Path(sys.argv[1])
tl = (root / "tdlib/td/td/generate/scheme/td_api.tl").read_text()
names = set(re.findall(r"^([a-zA-Z][A-Za-z0-9_]*) ", tl, re.M))
# ponytail: known broken, each one a bug to fix, never a place to park a new one.
known = {
    "inputGroupCall": "video chats must join with joinVideoChat group_call_id",
}
bad = []
for path in sorted((root / "src").rglob("*.m*")):
    rel = path.relative_to(root).as_posix()
    if rel.startswith("src/CallEngine/"):
        continue
    for m in re.finditer(r'@"@type"\s*:\s*@"([A-Za-z0-9_]+)"', path.read_text(errors="ignore")):
        name = m.group(1)
        if name not in names and name not in known:
            bad.append(f"{rel}: {name}")
for name in known:
    if name in names:
        bad.append(f"known list: {name} is in the scheme now, drop it")
if bad:
    print("\n  TDLib types the scheme does not have:\n    " + "\n    ".join(bad) + "\n")
    sys.exit(1)
print("  TDLib request types: clean")
PY
