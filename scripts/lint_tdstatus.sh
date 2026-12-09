#!/bin/sh
# lint_tdstatus.sh - fail if any uncalled TDLib function is missing from docs/STATUS.md,
# if a listed uncalled function is now called in src/, or if the Overall Summary counts drift.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
exec python3 - "$ROOT" <<'PY'
import collections, pathlib, re, sys

root = pathlib.Path(sys.argv[1])
tl = (root / "tdlib/td/td/generate/scheme/td_api.tl").read_text()
_, funcs_section = tl.split("---functions---", 1)
all_funcs = set(re.findall(r"^([a-z][A-Za-z0-9_]*)\s", funcs_section, re.M))

# Functions referenced in src/ (excluding generated Bridge/ tables)
src_names = set()
for ext in ("*.m", "*.mm", "*.c", "*.h"):
    for path in (root / "src").rglob(ext):
        if "/Bridge/" in path.as_posix():
            continue
        txt = path.read_text(errors="ignore")
        for m in re.finditer(r'"([a-z][A-Za-z0-9_]*)"', txt):
            name = m.group(1)
            if name in all_funcs:
                src_names.add(name)

uncalled = all_funcs - src_names

status_path = root / "docs/STATUS.md"
status_txt = status_path.read_text()

# Parse all status rows and specifically rows inside "## Uncalled TDLib..."
tracked_funcs = set(re.findall(r"^\|\s*`([a-z][A-Za-z0-9_]*)`\s*\|\s*`(?:done|partial|missing|dev-only|n/a)`\s*\|", status_txt, re.M))

uncalled_section_match = re.search(
    r"^## Uncalled TDLib[^\n]*\n(.*?)(?=^## |\Z)",
    status_txt,
    re.M | re.S,
)
listed_uncalled = set()
if uncalled_section_match:
    listed_uncalled = set(
        re.findall(
            r"^\|\s*`([a-z][A-Za-z0-9_]*)`\s*\|\s*`(?:missing|n/a)`\s*\|",
            uncalled_section_match.group(1),
            re.M,
        )
    )

missing_from_status = sorted(uncalled - tracked_funcs)
stale_uncalled = sorted(fn for fn in listed_uncalled if fn in src_names or fn not in all_funcs)

# Verify Overall Summary counts match the actual table rows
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

failed = False
if missing_from_status:
    failed = True
    print(f"\n  {len(missing_from_status)} uncalled TDLib function(s) missing from docs/STATUS.md:")
    for fn in missing_from_status:
        print(f"    {fn}")
if stale_uncalled:
    failed = True
    print(f"\n  {len(stale_uncalled)} function(s) in Uncalled TDLib section are now called or removed from td_api.tl:")
    for fn in stale_uncalled:
        print(f"    {fn}")
if summary_errors:
    failed = True
    print("\n  docs/STATUS.md Overall Summary mismatch:")
    for err in summary_errors:
        print(f"    {err}")

if failed:
    print()
    sys.exit(1)

print(f"  TDLib status coverage: clean ({len(src_names)}/{len(all_funcs)} called, {len(uncalled)} uncalled all tracked in docs/STATUS.md)")
PY
