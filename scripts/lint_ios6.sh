#!/bin/sh
# lint_ios6.sh - four things that look right on iOS 7+ and are wrong on iOS 6.
#
# 1. A UILabel created with no backgroundColor in the 40 lines after it.
#    iOS 6 labels are opaque white by default, so the label is a white box
#    on any background that is not white. The audit of 2026-11-14 fixed 27.
# 2. -addObserverForName:object:queue:usingBlock: in a screen whose token is
#    thrown away. removeObserver:self does not remove a block observer, so
#    every opening of the screen leaves one behind (34 found). A screen uses
#    [TGObservers observe:owner:usingBlock:], or keeps the token.
# 3. A view or player kept in a property whose delegate is self and is never
#    set back to nil. Before iOS 9 those delegates are not weak: a list still
#    scrolling, or a sound still ending, calls an owner that is gone.
# 4. Two deallocs of one class, in its file and in a category: only one runs,
#    and what the other one clears or removes stays.
#
# There is no baseline.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

python3 - <<'PY'
import os, re, sys

WINDOW = 40
label = re.compile(r'\[\[UILabel\s+alloc\]|\[UILabel\s+new\]')
bad = []

for root, _, names in os.walk('src'):
    for name in sorted(names):
        if not name.endswith(('.m', '.mm')):
            continue
        path = os.path.join(root, name)
        src = open(path, errors='replace').read()
        lines = src.split('\n')

        for i, line in enumerate(lines):
            if line.lstrip().startswith('//') or not label.search(line):
                continue
            if 'backgroundColor' not in '\n'.join(lines[i:i + WINDOW + 1]):
                bad.append(f'  {path}:{i + 1}: UILabel with no backgroundColor (white box on iOS 6)')

        if not root.startswith(('src/Features', 'src/UI')):
            continue    # stores and the app delegate live as long as the process
        for m in re.finditer(r'addObserverForName:', src):
            # The statement up to the call: kept means assigned, returned or
            # passed on as an argument.
            start = max(src.rfind(c, 0, m.start()) for c in ';{}') + 1
            head = src[start:m.start()]
            if re.search(r'=|\breturn\b|\w+:\s*\[[^\]]*$', head):
                continue
            n = src.count('\n', 0, m.start()) + 1
            bad.append(f'  {path}:{n}: block observer token not kept: use [TGObservers observe:owner:usingBlock:]')

# Process-lived owners never go away.
SHARED = {'RootViewController', 'TGMusicPlayer'}
sets, cleared, deallocs = {}, set(), {}
for root, _, names in os.walk('src'):
    for name in names:
        if not name.endswith(('.m', '.mm')):
            continue
        path = os.path.join(root, name)
        owner = ''
        for n, line in enumerate(open(path, errors='replace'), 1):
            m = re.match(r'@implementation\s+(\w+)', line)
            if m:
                owner = m.group(1)
            if re.match(r'-\s*\(void\)\s*dealloc\b', line):
                deallocs.setdefault(owner, []).append(f'{path}:{n}')
            m = re.search(r'(?:self\.|\b_)(\w+)\.(delegate|dataSource)\s*=\s*(self|nil)\b', line)
            if m and m.group(3) == 'self':
                sets.setdefault((owner, m.group(1), m.group(2)), f'{path}:{n}')
            elif m:
                cleared.add((owner, m.group(1), m.group(2)))
for key, where in sets.items():
    if key not in cleared and key[0] not in SHARED:
        bad.append(f'  {where}: {key[1]}.{key[2]} is never cleared (dangling before iOS 9): set it to nil in dealloc')

for owner, where in deallocs.items():
    if len(where) > 1:
        bad.append(f'  {where[0]}: {owner} has another dealloc at {where[1]}, only one of them runs')

if bad:
    print('\n'.join(sorted(bad)))
    print(f'\n  {len(bad)} iOS 6 hazards\n')
    sys.exit(1)
print('  ios6: clean (labels have a background, block observers are owned, delegates are cleared)')
PY
