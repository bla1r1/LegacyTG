#!/bin/sh
# lint_fields.sh - TDLib fields the app is handed and never reads.
#
# Data we had and did not draw is the commonest parity gap: "12 Comments"
# without its arrow, a track with no time, an online dot that never expires
# because userStatusOnline.expires is not read. This walks every object type
# reachable (to full depth) from a request we send or an update we handle
# in td_api.tl, and lists each field nothing in src/ reads.
#
# What counts as a read: the name as a string literal or a ->member, but not
# as the key of a dictionary we build (@"bio" : ...), and not in a statement
# thrown away with (void). A name only one type has needs one read anywhere.
# A name several types share ("date", "bio", "comment") needs a read in a file
# that also names the type, the field or the request it arrives in, or any
# update handler for an update; else one type's read would hide the other's loss.
#
# Every such field has a line in scripts/tdlib_fields.txt:
#   todo  <screen>  type.field  what official shows
#   skip  -         type.field  why we never will
#   open  -         type.field  (nobody has looked yet)
#   read  <File.m>  type.field  read there through a helper that never names
#                               the type; fails once that file stops reading it
# type.* covers every unread field of a type we never draw at all.
# The lint fails on a field missing from the list (a new TDLib field, or a
# type the app has started to reach) and on a line whose field the app now
# reads (drawn: delete the line). `--update` adds the missing ones as open
# and drops the stale ones; run it on purpose, then sort the new lines.
#
# Read means shown. A field copied into a camelCase key that nobody looks up
# again counts as unread, and src/Features/Dev does not count as looking. A
# name many types share (title, cover, user_id) must be read in one function
# next to its own type or that type's other fields; otherwise the lint asks for
# a line, and a `read` line is written only after looking at the place.
# ponytail: a value carried through a local variable or a whole object handed to
# a screen is not followed; add a data-flow pass if such a loss turns up.
#
# A field read only through a computed key shows as unread: give it a skip
# line that says where the key comes from.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

python3 - "$@" <<'PY'
import re, glob, sys, collections

UPDATE = '--update' in sys.argv
LIST = 'scripts/tdlib_fields.txt'
tl = open('tdlib/td/td/generate/scheme/td_api.tl').read()
head, funcs = tl.split('---functions---')
cons, bytype, ret = {}, collections.defaultdict(list), {}
for line in head.splitlines():
    m = re.match(r'^(\w+)\s+(.*?)=\s*(\w+);', line)
    if m:
        cons[m.group(1)] = [a.split(':', 1) for a in m.group(2).split() if ':' in a]
        bytype[m.group(3)].append(m.group(1))
for line in funcs.splitlines():
    m = re.match(r'^(\w+)\s+(.*?)=\s*(\w+);', line)
    if m:
        ret[m.group(1)] = m.group(3)

def strip_comments(text):
    def repl(m):
        s = m.group(0)
        return s if s.startswith(('"', '@"')) else ''
    return re.sub(r'@?"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', repl, text, flags=re.S)

files = {}
for f in sorted(glob.glob('src/**/*.m', recursive=True) + glob.glob('src/**/*.mm', recursive=True)):
    if '/Bridge/' in f:
        continue
    files[f] = strip_comments(open(f, errors='ignore').read())

def expr_end(text, i):
    """Where the value that starts at i ends: its comma, bracket or semicolon."""
    depth = 0
    for m in re.compile(r'"(?:\\.|[^"\\])*"|[\[({]|[\])}]|[,;]').finditer(text, i):
        c = m.group(0)
        if c in '[({':
            depth += 1
        elif c in '])}' or c in ',;':
            if depth == 0:
                return m.start()
            if c in '])}':
                depth -= 1
    return len(text)

WRITE = re.compile(r'(?<=[{,(\[])(\s*)@"([a-z]+[A-Z]\w*)"\s*:(?!:)|\[@"([a-z]+[A-Z]\w*)"\]\s*=(?!=)')

def drop_unshown(texts, shows):
    """Blanks the value of every camelCase key we flatten a field into and never
    look up again: `@"recentVoterIds" : poll[@"recent_voter_ids"]` with no
    row[@"recentVoterIds"] anywhere is a parsed field, not a shown one. Repeats,
    because a key read only to fill another dropped key is dropped too."""
    texts = dict(texts)
    while True:
        written, used = collections.defaultdict(list), collections.Counter()
        for f, text in texts.items():
            keys = {}
            for m in WRITE.finditer(text):
                key = m.group(2) or m.group(3)
                if key in cons or key in ret:
                    continue   # a table keyed by TDLib type, not a flattened row
                end = expr_end(text, m.end())
                written[key].append((f, m.end(), end))
                keys[text.index('"', m.start()) + 1] = 1
                # Copying a key onto itself shows nothing.
                for own in re.finditer('"(%s)"' % key, text[m.end():end]):
                    keys[m.end() + own.start(1)] = 1
            if shows(f):
                for m in re.finditer(r'"([a-z]+[A-Z]\w*)"', text):
                    used[m.group(1)] += m.start(1) not in keys
        cuts = collections.defaultdict(list)
        for key, places in written.items():
            if not used[key]:
                for f, a, b in places:
                    if '"' in texts[f][a:b]:
                        cuts[f].append((a, b))
        if not cuts:
            return texts
        for f, spans in cuts.items():
            text = list(texts[f])
            for a, b in spans:
                text[a:b] = ' ' * (b - a)
            texts[f] = ''.join(text)

demo = drop_unshown({'a': '@{@"voterIds" : p[@"voter_ids"], @"bigText" : t(p[@"big_text"], 1), @"mid" : r[@"midWay"]};'
                          ' o[@"midWay"] = p[@"mid_way"]; o[@"deadKey"] = @{@"x" : r[@"midWay"]};', 'b': 'r[@"bigText"];'},
                    lambda f: True)['a']
assert 'voter_ids' not in demo and 'big_text' in demo and 'mid_way' in demo

files = drop_unshown(files, lambda f: '/Dev/' not in f)
src = '\n'.join(files.values())

def reads_in(text):
    text = re.sub(r'(?m)^\s*\(void\)[^;]*;', '', text)
    # An option of the server's, not a field: "is_premium" is both.
    text = re.sub(r'\bTGOption\w+\(\s*"\w+"', '', text)
    text = re.sub(r'([{,]\s*)@"[a-z][a-z0-9_]*"(\s*:)', r'\1\2', text)
    return set(re.findall(r'"([a-z][a-z0-9_]*)"', text)) | set(re.findall(r'->([a-z][a-z0-9_]*)\b', text))

assert reads_in('x = @{@"a" : m[@"b"], @"c": d};\n  (void)[m[@"e"] boolValue];\nu->f;') == {'b', 'f'}

upd_hdr = strip_comments(open('src/Core/Support/TGUpdateType.h', errors='ignore').read())
ignored_updates = set()
m_ign = re.search(r'^#define TG_IGNORED_UPDATES\(X\)', upd_hdr, re.M)
if m_ign:
    macro_lines = []
    for line in upd_hdr[m_ign.start():].splitlines():
        macro_lines.append(line)
        if not line.rstrip().endswith('\\'):
            break
    ignored_updates = set(re.findall(r'"(update[A-Za-z0-9_]+)"', '\n'.join(macro_lines)))
handled_updates = set(re.findall(r'"(update[A-Za-z0-9_]+)"', upd_hdr)) - ignored_updates

roots = (set(re.findall(r'"([a-z][A-Za-z0-9_]*)"', src)) & set(ret)) | handled_updates

seen, parents = set(), collections.defaultdict(set)
def walk(c):
    if c not in cons or c in seen:
        return
    seen.add(c)
    for name, typ in cons[c]:
        # A field's type is a class (its constructors) or, written in lower
        # case, one constructor by name.
        t = re.sub(r'vector<|>', '', typ)
        for sub in bytype.get(t, []) + ([t] if t in cons else []):
            parents[sub].add(name)
            walk(sub)
for t in sorted(roots):
    if t in ret:
        for c in bytype.get(ret[t], []):
            parents[c].add(t)
            walk(c)
    elif t in cons:
        walk(t)

units = []
for f, text in files.items():
    names = set(re.findall(r'"([A-Za-z][A-Za-z0-9_]*)"', text))
    if '/TGUpdateHandlers' in f:
        names |= handled_updates
    units.append((names, reads_in(text)))
base = collections.defaultdict(set)
for (f, _), (_, reads) in zip(files.items(), units):
    base[f.rsplit('/', 1)[1]] |= reads
owners = collections.Counter(n for c in seen for n, _ in cons[c])
readers = collections.defaultdict(list)
for names, reads in units:
    for n in reads:
        readers[n].append(names)
unread = set()
for c in seen:
    for n, _ in cons[c]:
        near = {c} | parents[c]
        if not any(owners[n] == 1 or near & names for names in readers[n]):
            unread.add(c + '.' + n)

# A shared name read somewhere in the right file may still be another type's:
# story.music hid behind audio's. So one function has to read it next to the
# type's own name or the type's other fields; if none does, the field needs a
# `read` line that names the file, written after looking.
parts = collections.defaultdict(list)
for f, text in files.items():
    for part in re.split(r'(?m)^(?=[-+] ?\(|static |[A-Z]\w+ \*?\w+\()', text):
        names = set(re.findall(r'"([A-Za-z]\w*)"', part))
        found = reads_in(part)
        for n in found:
            parts[n].append((found, names))
weak = set()
for c in seen:
    fields = {n for n, _ in cons[c]}
    for n in fields:
        near = {c} | (parents[c] if len(fields) == 1 else set())
        if owners[n] > 1 and c + '.' + n not in unread and not any(
                near & names or len(fields & found) > min(2, len(fields) - 1)
                for found, names in parts[n]):
            weak.add(c + '.' + n)

lines, listed, bad = [], {}, []
for n, line in enumerate(open(LIST).read().splitlines(), 1):
    lines.append(line)
    if not line.strip() or line.startswith('#'):
        continue
    parts = line.split(None, 3)
    if len(parts) < 3 or parts[0] not in ('todo', 'skip', 'open', 'read'):
        bad.append('%s:%d: expected "todo|skip|open|read screen type.field note"' % (LIST, n))
        continue
    listed[parts[2]] = parts[0]
    if parts[0] == 'read' and parts[2].split('.')[1] not in base[parts[1]]:
        bad.append('%s:%d: %s does not read %s' % (LIST, n, parts[1], parts[2]))

whole = {k[:-2] for k in listed if k.endswith('.*')}
missing = sorted(f for f in (unread | weak) - set(listed) if f.split('.')[0] not in whole)
unread_types = {f.split('.')[0] for f in unread}
stale = sorted(f for f in listed
               if (f[:-2] not in unread_types if f.endswith('.*')
                   else f not in unread | weak))

if UPDATE:
    keep = [l for l in lines if not (l.split(None, 3)[2:3] and l.split(None, 3)[2] in stale)]
    keep += ['open  -  %s' % f for f in missing]
    open(LIST, 'w').write('\n'.join(keep) + '\n')
    print('  %d added as open, %d stale removed' % (len(missing), len(stale)))
    sys.exit(0)

for b in bad:
    print('  ' + b)
for f in missing:
    print('  %s: %s and not in %s' % (f, 'read only next to other types' if f in weak else 'not shown', LIST))
for f in stale:
    print('  %s: read now - delete its line in %s' % (f, LIST))
count = collections.Counter(listed.values())
print('  fields: %d todo, %d open, %d skip, %d read by hand' %
      (count['todo'], count['open'], count['skip'], count['read']))
sys.exit(1 if bad or missing or stale else 0)
PY
