#!/usr/bin/env python3
# bench_report.py DUMP BINARY [ARCH] - rank functions in a TGSampler dump.
# FOCUS=substring also lists what that function called.
#
# A dump of scripts/hangs.sh also has its freezes: each is one pass of the main
# run loop over budget, listed with the app code most of it was spent in.
#
# "self" is where the main thread was when sampled, "total" counts a function
# once per sample anywhere on the stack. App frames go through atos against
# the unstripped binary; system frames keep the name dladdr found on device.
import collections, os, subprocess, sys

dump, binary = sys.argv[1], sys.argv[2]
app = os.path.basename(binary)
# The build strips local symbols, every method with them; dev builds keep a
# whole copy beside the bundle.
whole = os.path.join(os.path.dirname(os.path.dirname(binary)), app + ".unstripped")
if os.path.exists(whole):
    binary = whole
arch = sys.argv[3] if len(sys.argv) > 3 else "armv7"

samples, others, addrs, hangs, run_ms = [], [], {}, [], 0
for line in open(dump):
    parts = line.split()
    if not parts:
        continue
    if parts[0] == "T":
        run_ms = float(parts[1])
    elif parts[0] == "H":
        hangs.append((float(parts[1]), float(parts[2]), float(parts[3]), " ".join(parts[4:]), len(samples)))
    elif parts[0] == "S":
        samples.append([int(a, 16) for a in parts[1:]])
    elif parts[0] == "B":
        others.append([int(a, 16) for a in parts[1:]])
    elif parts[0] == "A":
        addrs[int(parts[1], 16)] = (int(parts[2], 16), parts[3], " ".join(parts[4:]))

names = {a: f"{img}`{sym}" for a, (base, img, sym) in addrs.items()}
by_base = collections.defaultdict(list)
for a, (base, img, sym) in addrs.items():
    if img == app:
        by_base[base].append(a)
for base, lst in by_base.items():
    # return addresses point after the call; -1 lands on the call's line
    out = subprocess.run(["atos", "-arch", arch, "-o", binary, "-l", hex(base)]
                         + [hex(max(a - 1, base)) for a in lst],
                         capture_output=True, text=True).stdout.splitlines()
    for a, sym in zip(lst, out):
        names[a] = sym.split(" (in ")[0] if " (in " in sym else sym

# SYMS=file: "image-base address name" lines from the phone's shared cache,
# which keeps the names dladdr answers with <redacted>.
if os.environ.get("SYMS"):
    import bisect
    table, bases = [], set()
    for line in open(os.environ["SYMS"]):
        base, value, sym = line.rstrip("\n").split(" ", 2)
        bases.add(int(base, 16))
        table.append((int(value, 16), sym))
    table.sort()
    keys = [t[0] for t in table]
    loaded = {base for base, img, _ in addrs.values() if img != app and base}
    slide = next((s for s in {b - r for b in loaded for r in bases}
                  if sum(b - s in bases for b in loaded) * 2 > len(loaded)), None)
    for a, (base, img, sym) in addrs.items():
        if sym == "<redacted>" and slide is not None and base - slide in bases:
            i = bisect.bisect_right(keys, (a & ~1) - slide) - 1
            if i >= 0 and table[i][0] >= base - slide:
                names[a] = f"{img}`{table[i][1]}"

def name(a):
    n = names.get(a, hex(a))
    return n.split(") (")[0] + ")" if ") (" in n else n

self_c, total_c = collections.Counter(), collections.Counter()
for s in samples:
    self_c[name(s[0])] += 1
    for n in {name(a) for a in s}:
        total_c[n] += 1

def is_app(k):
    return "LegacyTG`" in k or ("`" not in k and not k.startswith("0x"))

if hangs:
    # The deepest app function on most of a freeze's stacks is where it is
    # spent; the calls above it are how it got there.
    rows, by_place = [], collections.defaultdict(list)
    for i, (at, ms, cpu, label, first) in enumerate(hangs):
        last = hangs[i + 1][4] if i + 1 < len(hangs) else len(samples)
        stacks = [[name(a) for a in s] for s in samples[first:last]]
        seen = collections.Counter(f for s in stacks for f in set(s) if is_app(f) and f != "main")
        shared = [f for f, c in seen.items() if c * 2 >= len(stacks)]
        depth = {f: max(len(s) - s.index(f) for s in stacks if f in s) for f in shared}
        path = sorted(shared, key=depth.get, reverse=True)
        leaf = collections.Counter(s[0] for s in stacks).most_common(1)
        by_place[path[0] if path else "(no app code: %s)" % (leaf[0][0] if leaf else "?")].append(ms)
        rows.append((ms, cpu, at, label, path, leaf, len(stacks)))
    total = sum(r[0] for r in rows)
    print(f"{len(hangs)} freezes, {total / 1000:.1f} s of the {run_ms / 1000:.0f} s run")
    print("\n-- where the freezes were spent (sum ms, count, longest)")
    for place, all_ms in sorted(by_place.items(), key=lambda kv: -sum(kv[1])):
        print(f"{sum(all_ms):7.0f} {len(all_ms):4d} {max(all_ms):6.0f}  {place}")
    print("\n-- longest freezes: ms (main's own CPU) @ s [route] innermost < callers")
    for ms, cpu, at, label, path, leaf, count in sorted(rows, reverse=True)[:40]:
        top = f"  | leaf {100 * leaf[0][1] / count:.0f}% {leaf[0][0]}" if leaf else ""
        print(f"{ms:6.0f} ({cpu:5.0f}) @{at / 1000:6.1f} [{label}] {' < '.join(path[:8]) or '(no app code)'}{top}")
    print()

n = len(samples) or 1
step = 10 if hangs else 2
print(f"{len(samples)} samples ({len(samples) * step} ms of main thread at {step} ms)")
print("\n-- self (top 25)")
for k, v in self_c.most_common(25):
    print(f"{100 * v / n:5.1f}%  {k}")
print("\n-- total, app code only (top 40)")
shown = 0
for k, v in total_c.most_common():
    if is_app(k):
        print(f"{100 * v / n:5.1f}%  {k}")
        shown += 1
        if shown == 40:
            break

# FOCUS=name: what the matching function called, one level down, so a heavy
# "total" can be split without opening the dump by hand.
focus = os.environ.get("FOCUS")
if focus:
    kids, hits = collections.Counter(), 0
    for s in samples:
        names_s = [name(a) for a in s]
        idx = next((i for i, x in enumerate(names_s) if focus in x), None)
        if idx is None:
            continue
        hits += 1
        kids[names_s[idx - 1] if idx > 0 else "(self)"] += 1
    print(f"\n-- inside {focus}: {100 * hits / n:.1f}% of samples")
    for k, v in kids.most_common(20):
        print(f"{100 * v / n:5.1f}%  {k}")

# Who ran while the main thread stood in one place for 20 ms and more: on a
# lock, its holder is here.
if others:
    print(f"\n-- other threads while main stood still ({len(others)} stacks, top 5)")
    stacks = collections.Counter(tuple(name(a) for a in s if "redacted" not in name(a)) for s in others if s)
    for stack, n in stacks.most_common(5):
        print(f"{n:5d}  " + " < ".join(f.split("`")[-1] for f in stack[:14]))
