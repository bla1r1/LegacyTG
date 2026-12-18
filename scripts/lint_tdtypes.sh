#!/bin/sh
# lint_tdtypes.sh - fail on a TDLib "@type" the scheme does not have.
#
# TDLib answers an unknown name with nothing at all: the request is dropped
# with "cannot encode" in the log and its completion never runs, so a screen
# that waits for it stays empty (the wallpaper gallery sat on getBackgrounds).
# src/CallEngine is skipped: its "@type" literals are call signalling, not TDLib.
#
# It also fails on a key inside @{@"@type" : @"name", ...} that the scheme's
# name does not have. TDLib drops an unknown key without a word, so a renamed
# field (message_thread_id -> topic_id, input_message_text -> content) sent
# forum messages to General and saved every draft empty.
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
fields = {m.group(1): set(re.findall(r" (\w+):", m.group(2)))
          for m in re.finditer(r"^([a-zA-Z]\w*)((?: \w+:[^ =]+)*) = \w+;", tl, re.M)}
for path in sorted((root / "src").rglob("*.m*")):
    rel = path.relative_to(root).as_posix()
    if rel.startswith("src/CallEngine/") or "/Bridge/" in rel:
        continue
    t = path.read_text(errors="ignore")
    for m in re.finditer(r'@\{\s*@"@type"\s*:\s*@"([A-Za-z0-9_]+)"', t):
        name = m.group(1)
        if name not in fields:
            continue
        j, depth = m.end(), 1
        while j < len(t) and depth > 0:
            c = t[j]
            if c == '"':
                k = j + 1
                while k < len(t) and t[k] != '"':
                    k += 2 if t[k] == "\\" else 1
                key = t[j + 1:k]
                if (depth == 1 and t[j - 1] == "@" and re.match(r"\s*:", t[k + 1:k + 4])
                        and re.fullmatch(r"[a-z][a-z0-9_]*", key) and key not in fields[name]):
                    bad.append(f"{rel}:{t.count(chr(10), 0, j) + 1}: {name} has no field {key}")
                j = k + 1
                continue
            depth += c in "{[("
            depth -= c in "}])"
            j += 1
for name in known:
    if name in names:
        bad.append(f"known list: {name} is in the scheme now, drop it")
if bad:
    print("\n  TDLib types the scheme does not have:\n    " + "\n    ".join(bad) + "\n")
    sys.exit(1)
print("  TDLib request types and fields: clean")
PY
