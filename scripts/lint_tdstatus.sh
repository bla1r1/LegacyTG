#!/bin/sh
# lint_tdstatus.sh - fail if any uncalled TDLib function or wanted/ignored update
# is missing from docs/STATUS.md, if a listed uncalled function is now called or
# wired only in dead code, or if the Overall Summary counts drift.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
exec python3 - "$ROOT" <<'PY'
import collections, pathlib, re, subprocess, sys

root = pathlib.Path(sys.argv[1])
tl = (root / "tdlib/td/td/generate/scheme/td_api.tl").read_text()
types_section, funcs_section = tl.split("---functions---", 1)
all_funcs = set(re.findall(r"^([a-z][A-Za-z0-9_]*)\s", funcs_section, re.M))
all_updates = {
    u for u in re.findall(r"^(update[A-Za-z0-9_]*)\s", types_section, re.M)
    if u != "updates"
}


def strip_comments(text):
    def repl(match):
        tok = match.group(0)
        return tok if tok.startswith(('"', '@"')) else ""
    return re.sub(r'@?"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', repl, text, flags=re.S)


# Functions referenced in src/ (excluding comments and generated Bridge/ tables)
src_names = set()
for ext in ("*.m", "*.mm", "*.c", "*.h"):
    for path in (root / "src").rglob(ext):
        if "/Bridge/" in path.as_posix():
            continue
        txt = strip_comments(path.read_text(errors="ignore"))
        for m in re.finditer(r'"([a-z][A-Za-z0-9_]*)"', txt):
            name = m.group(1)
            if name in all_funcs:
                src_names.add(name)

uncalled = all_funcs - src_names

# Updates handled vs ignored in TGUpdateType.h
upd_hdr = strip_comments((root / "src/Core/Support/TGUpdateType.h").read_text())
handled_updates = set(re.findall(r'"(update[A-Za-z0-9_]+)"', upd_hdr))
ignored_match = re.search(
    r"^#define TG_IGNORED_UPDATES\(X\)(.*?)(?=^[^#\n]*$|\Z)",
    upd_hdr,
    re.M | re.S,
)
ignored_updates = set()
if ignored_match:
    # Stop at the end of the backslash-continued macro block.
    macro_lines = []
    for line in upd_hdr[ignored_match.start():].splitlines():
        macro_lines.append(line)
        if not line.rstrip().endswith("\\"):
            break
    ignored_updates = set(re.findall(r'"(update[A-Za-z0-9_]+)"', "\n".join(macro_lines)))
acted_updates = handled_updates - ignored_updates

status_path = root / "docs/STATUS.md"
status_txt = status_path.read_text()

# Parse all status rows and specifically rows inside "## Uncalled TDLib..."
tracked_rows = re.findall(
    r"^\|\s*`([a-z][A-Za-z0-9_]*)`\s*\|\s*`(done|partial|missing|dev-only|n/a)`\s*\|",
    status_txt,
    re.M,
)
tracked_state = {}
for fn, state in tracked_rows:
    tracked_state[fn] = state

uncalled_section_match = re.search(
    r"^## Uncalled TDLib[^\n]*\n(.*?)(?=^## |\Z)",
    status_txt,
    re.M | re.S,
)
listed_uncalled = []
if uncalled_section_match:
    listed_uncalled = re.findall(
        r"^\|\s*`([a-z][A-Za-z0-9_]*)`\s*\|\s*`(done|partial|missing|dev-only|n/a)`\s*\|",
        uncalled_section_match.group(1),
        re.M,
    )

missing_from_status = sorted(
    fn for fn in uncalled
    if tracked_state.get(fn) not in ("missing", "n/a")
)
stale_uncalled = sorted(
    fn for fn, state in listed_uncalled
    if fn in src_names or fn not in all_funcs or state not in ("missing", "n/a")
)
dup_uncalled = sorted(
    fn for fn, n in collections.Counter(fn for fn, _ in listed_uncalled).items()
    if n > 1
)

# Check wanted dropped updates, ignored updates, and bare (unreachable) calls.
wanted_dropped_updates = [
    u for u in subprocess.check_output(
        ["sh", str(root / "scripts/tdlib_coverage.sh"), "--updates"],
        cwd=root,
        text=True,
    ).splitlines()
    if u.strip()
]
untracked_ignored_updates = sorted(
    u for u in ignored_updates if tracked_state.get(u) not in ("missing", "n/a")
)
bare_calls = [
    fn for fn in subprocess.check_output(
        [sys.executable, str(root / "scripts/tdlib_wired.py"), "--bare"],
        cwd=root,
        text=True,
    ).splitlines()
    if fn.strip()
]

# Verify Overall Summary counts and TDLib headline counts match reality
counts = collections.Counter(re.findall(r"\|\s*`(done|partial|missing|dev-only|n/a)`\s*\|", status_txt))
expected_summary = {
    "Done": counts["done"],
    "Partial": counts["partial"],
    "Missing": counts["missing"],
    "Dev-only": counts["dev-only"],
    "n/a": counts["n/a"],
    "Total tracked features": sum(counts.values()),
}
summary_errors = []
for label, expected in expected_summary.items():
    m = re.search(rf"^- \*\*{re.escape(label)}:\*\*\s*(\d+)\s*$", status_txt, re.M)
    if not m:
        summary_errors.append(f"Overall Summary missing '{label}'")
    elif int(m.group(1)) != expected:
        summary_errors.append(f"Overall Summary '{label}' says {m.group(1)}, table has {expected}")

tdlib_line = re.search(
    r"^- \*\*TDLib version:\*\*.*?`(\d+)\s*/\s*(\d+)`\s*`td_api` functions called.*?`(\d+)\s*/\s*(\d+)`\s*updates acted on",
    status_txt,
    re.M,
)
if not tdlib_line:
    summary_errors.append("Overall Summary missing TDLib function/update counts")
else:
    fc, ft, uc, ut = map(int, tdlib_line.groups())
    if (fc, ft) != (len(src_names), len(all_funcs)):
        summary_errors.append(
            f"Overall Summary TDLib functions say {fc}/{ft}, actual {len(src_names)}/{len(all_funcs)}"
        )
    if (uc, ut) != (len(acted_updates), len(all_updates)):
        summary_errors.append(
            f"Overall Summary TDLib updates say {uc}/{ut}, actual {len(acted_updates)}/{len(all_updates)}"
        )

failed = False
if missing_from_status:
    failed = True
    print(f"\n  {len(missing_from_status)} uncalled TDLib function(s) missing or marked implemented in docs/STATUS.md:")
    for fn in missing_from_status:
        print(f"    {fn} (state={tracked_state.get(fn, 'unlisted')})")
if stale_uncalled:
    failed = True
    print(f"\n  {len(stale_uncalled)} function(s) in Uncalled TDLib section are now called, invalid state, or removed from td_api.tl:")
    for fn in stale_uncalled:
        print(f"    {fn}")
if dup_uncalled:
    failed = True
    print(f"\n  {len(dup_uncalled)} duplicate function(s) in Uncalled TDLib section:")
    for fn in dup_uncalled:
        print(f"    {fn}")
if wanted_dropped_updates:
    failed = True
    print(f"\n  {len(wanted_dropped_updates)} wanted TDLib update(s) dropped:")
    for u in wanted_dropped_updates:
        print(f"    {u}")
if untracked_ignored_updates:
    failed = True
    print(f"\n  {len(untracked_ignored_updates)} ignored TDLib update(s) missing from docs/STATUS.md:")
    for u in untracked_ignored_updates:
        print(f"    {u}")
if bare_calls:
    failed = True
    print(f"\n  {len(bare_calls)} TDLib function(s) named only in unreachable methods:")
    for fn in bare_calls:
        print(f"    {fn}")
if summary_errors:
    failed = True
    print("\n  docs/STATUS.md Overall Summary mismatch:")
    for err in summary_errors:
        print(f"    {err}")

if failed:
    print()
    sys.exit(1)

print(
    f"  TDLib status coverage: clean ({len(src_names)}/{len(all_funcs)} called, "
    f"{len(acted_updates)}/{len(all_updates)} updates, {len(uncalled)} uncalled all tracked in docs/STATUS.md)"
)
PY
