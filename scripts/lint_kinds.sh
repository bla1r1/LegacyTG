#!/bin/sh
# lint_kinds.sh - every kind of a TDLib union the app tells apart is either
# named in src/ or has a line in scripts/tdlib_kinds.txt.
#
# lint_fields.sh sees the fields of a type the app handles; it cannot see a
# kind of that type the app never names, which is where t.me/proxy opened a
# chat called "proxy" and "choosing a sticker" showed nothing. A union counts
# once src/ names one of its kinds (a literal "kind" or TG_TYPE_kind).
#
#   sh scripts/lint_kinds.sh            fail on an unlisted kind, or a listed one src/ now names
#   sh scripts/lint_kinds.sh --update   add unlisted kinds as open, drop listed ones now named
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
exec python3 - "$ROOT" "${1:-}" <<'PY'
import collections, pathlib, re, sys

root = pathlib.Path(sys.argv[1])
update = sys.argv[2] == "--update"
tl = (root / "tdlib/td/td/generate/scheme/td_api.tl").read_text().split("---functions---", 1)[0]
listing = root / "scripts/tdlib_kinds.txt"

unions = collections.defaultdict(list)
for m in re.finditer(r"^([a-z]\w*)\b[^=\n]*=\s*([A-Z]\w*);", tl, re.M):
    if m.group(1).lower() != m.group(2).lower():
        unions[m.group(2)].append(m.group(1))
unions = {u: ks for u, ks in unions.items() if len(ks) > 1}


def strip_comments(text):
    def repl(match):
        tok = match.group(0)
        return tok if tok.startswith(('"', '@"')) else ""
    return re.sub(r'@?"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', repl, text, flags=re.S)


named = set()
for path in (root / "src").rglob("*"):
    if path.suffix not in (".m", ".mm", ".c", ".h") or "/Bridge/" in path.as_posix():
        continue
    txt = strip_comments(path.read_text(errors="ignore"))
    named.update(re.findall(r'"([a-z][A-Za-z0-9_]*)"', txt))
    named.update(re.findall(r"TG_TYPE_([A-Za-z0-9_]+)", txt))

whole, listed, lines = set(), {}, []
for line in listing.read_text().splitlines() if listing.exists() else []:
    parts = line.split(None, 3)
    if line.startswith("#") or len(parts) < 3:
        lines.append(line)
        continue
    if parts[0] == "all":
        whole.add(parts[1])
    else:
        listed[parts[2]] = line
    lines.append(line)

missing = {}
for union, kinds in unions.items():
    if union in whole or not any(k in named for k in kinds):
        continue
    for k in kinds:
        if k not in named:
            missing[k] = union

unlisted = sorted(k for k in missing if k not in listed)
stale = sorted(k for k in listed if k not in missing)

if update:
    keep = [l for l in lines if l.startswith("#") or len(l.split(None, 3)) < 3
            or l.split()[0] == "all" or l.split(None, 3)[2] not in stale]
    keep += [f"open  -  {k}" for k in unlisted]
    listing.write_text("\n".join(keep) + "\n")
    print(f"  tdlib_kinds.txt: +{len(unlisted)} open, -{len(stale)} now named")
    sys.exit(0)

for k in unlisted:
    print(f"  unlisted: {k} ({missing[k]}) - name it in src/ or add a line (--update adds it as open)")
for k in stale:
    print(f"  now named or gone: {k} - delete its line in scripts/tdlib_kinds.txt")
if unlisted or stale:
    sys.exit(1)
counts = collections.Counter(l.split()[0] for l in lines if not l.startswith("#") and len(l.split()) >= 3)
print(f"  TDLib union kinds: clean ({counts['todo']} todo, {counts['open']} open, "
      f"{counts['skip']} skip, {len(whole)} whole unions read generically)")
PY
