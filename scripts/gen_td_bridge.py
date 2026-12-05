#!/usr/bin/env python3
"""
gen_td_bridge.py - Generate pure C structs (TGNativeTypes.h) and C++17
arena packers/unpackers (TGNativePack.inc) from tdlib's td_api.tl.

Scans src/ for all used td_api functions and update/object types, plus their
return types and transitive field dependencies, so the entire client can
migrate off JSON/NSDictionary without rebuilding libtdjson.dylib per file.
"""
import collections
import glob
import os
import zlib
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TL_PATH = os.path.join(ROOT, "tdlib/td/td/generate/scheme/td_api.tl")
BRIDGE_DIR = os.path.join(ROOT, "src/Core/Client/Bridge")
OUT_H = os.path.join(BRIDGE_DIR, "TGNativeTypes.h")
OUT_INC = os.path.join(BRIDGE_DIR, "TGNativePack.inc")
OUT_DICT_H = os.path.join(BRIDGE_DIR, "TGNativeDict.h")
OUT_PACK_H = os.path.join(BRIDGE_DIR, "TGNativeFuncPack.h")

DOMAINS = [
    "Auth", "Sessions", "Security", "Settings", "Network",
    "VoiceCalls", "GroupCalls",
    "ChatCore", "ChatList", "ChatMembers", "ChatSettings", "Groups", "Forum",
    "Stars", "Gifts", "Payments",
    "Files", "Photos", "AudioVideo",
    "Stickers", "Emoji", "Animations",
    "MessageInput", "MessageContent", "MessageInteractive", "MessageMeta", "MessageCore",
    "StoryCore", "StoryLive",
    "UpdateCore", "UpdateChat", "UpdateMessage", "UpdateMisc",
    "UserCore", "Contacts", "Bots", "Business",
    "Search", "Location", "WebApp", "Misc",
]


def domain_for_name(name):
    lo = name.lower()
    if name.startswith("update"):
        if "message" in lo or "poll" in lo or "reaction" in lo:
            return "UpdateMessage"
        if "chat" in lo or "forum" in lo or "topic" in lo or "folder" in lo:
            return "UpdateChat"
        if any(k in lo for k in ("auth", "connection", "option", "user", "file")):
            return "UpdateCore"
        return "UpdateMisc"
    if "story" in lo or "stories" in lo:
        if any(k in lo for k in ("post", "list", "stealth", "active", "interaction", "send")):
            return "StoryLive"
        return "StoryCore"
    if "groupcall" in lo or "rtmp" in lo:
        return "GroupCalls"
    if lo.startswith("call") or "call" in lo:
        return "VoiceCalls"
    if "sticker" in lo:
        return "Stickers"
    if "emoji" in lo:
        return "Emoji"
    if "animation" in lo or "dice" in lo:
        return "Animations"
    if "star" in lo:
        return "Stars"
    if "gift" in lo:
        return "Gifts"
    if any(k in lo for k in ("payment", "invoice", "premium", "boost", "revenue", "affiliate", "giveaway")):
        return "Payments"
    if "auth" in lo:
        return "Auth"
    if "session" in lo:
        return "Sessions"
    if any(k in lo for k in ("password", "privacy", "account", "freeze", "ageverification", "recaptcha")):
        return "Security"
    if any(k in lo for k in ("proxy", "terms", "network", "connection")):
        return "Network"
    if any(k in lo for k in ("option", "language", "notification", "scope", "autosave", "sound", "theme", "background")):
        return "Settings"
    if "inputmessage" in lo or lo.startswith("send") or "draft" in lo:
        return "MessageInput"
    if any(k in lo for k in ("replymarkup", "keyboard", "inline")):
        return "MessageInteractive"
    if any(k in lo for k in ("formattedtext", "textentity", "reaction", "linkpreview", "poll", "checklist", "factcheck", "effect")):
        return "MessageMeta"
    if lo.startswith("message") and not lo.startswith("messages"):
        return "MessageContent"
    if "message" in lo:
        return "MessageCore"
    if any(k in lo for k in ("supergroup", "basicgroup")):
        return "Groups"
    if "forum" in lo or "topic" in lo:
        return "Forum"
    if any(k in lo for k in ("folder", "chatlist", "position", "archive")):
        return "ChatList"
    if any(k in lo for k in ("member", "join", "admin", "ban", "invite")):
        return "ChatMembers"
    if any(k in lo for k in ("permission", "accent", "welcome", "autodelete", "actionbar", "available")):
        return "ChatSettings"
    if "chat" in lo:
        return "ChatCore"
    if "business" in lo:
        return "Business"
    if "bot" in lo:
        return "Bots"
    if "contact" in lo:
        return "Contacts"
    if any(k in lo for k in ("user", "profile", "birthdate", "username")):
        return "UserCore"
    if "photo" in lo or "thumbnail" in lo:
        return "Photos"
    if any(k in lo for k in ("video", "audio", "voice", "document")):
        return "AudioVideo"
    if "file" in lo:
        return "Files"
    if "search" in lo:
        return "Search"
    if "location" in lo or "venue" in lo:
        return "Location"
    if "webapp" in lo or "web" in lo:
        return "WebApp"
    return "Misc"


def write_domain_chunks(out_dir, prefix, ext, blocks_by_domain, header_text, max_lines=1500):
    os.makedirs(out_dir, exist_ok=True)
    for old in glob.glob(os.path.join(out_dir, f"{prefix}_*.{ext}")):
        os.remove(old)
    sub_tags = ["A", "B", "C", "D", "E", "F", "G", "H"]
    written = []
    for dom in list(blocks_by_domain.keys()):
        blks = blocks_by_domain[dom]
        if not blks:
            continue
        parts = []
        cur = []
        for blk in blks:
            if cur and len(cur) + len(blk) > max_lines:
                parts.append(cur)
                cur = []
            cur.extend(blk)
        if cur:
            parts.append(cur)
        for idx, plines in enumerate(parts):
            suffix = dom if len(parts) == 1 else f"{dom}_{sub_tags[idx]}"
            fname = f"{prefix}_{suffix}.{ext}"
            fpath = os.path.join(out_dir, fname)
            with open(fpath, "w", encoding="utf-8") as f:
                f.write(header_text)
                f.write("\n".join(plines))
                if not plines[-1].endswith("\n"):
                    f.write("\n")
            written.append(fname)
    return written

DICT_ROOTS = [
    "updateActiveNotifications",
    "updateCall",
    "updateChatActionBar",
    "updateChatActiveStories",
    "updateChatBusinessBotManageBar",
    "updateChatDraftMessage",
    "updateChatLastMessage",
    "updateChatReplyMarkup",
    "updateChatWelcomeMessages",
    "updateCommunity",
    "updateCommunityFullInfo",
    "updateDefaultBackground",
    "updateDirectMessagesChatTopic",
    "updateEmojiChatThemes",
    "updateGroupCall",
    "updateGroupCallParticipant",
    "updateGroupCallParticipants",
    "updateMessageSendFailed",
    "updateMessageSendSucceeded",
    "updateNewChat",
    "updateNewGroupCallMessage",
    "updateNewMessage",
    "updateNotification",
    "updateNotificationGroup",
    "updateQuickReplyShortcut",
    "updateQuickReplyShortcutMessages",
    "updateSavedMessagesTags",
    "updateSavedMessagesTopic",
    "updateStory",
    "updateStoryPostFailed",
    "updateStoryPostSucceeded",
    "updateSuggestedActions",
    "updateUser",
]

PRIMITIVES = {
    "Bool": ("uint8_t", "bool", "0"),
    "int32": ("int32_t", "int32_t", "0"),
    "int53": ("int64_t", "int64_t", "0"),
    "int64": ("int64_t", "int64_t", "0"),
    "double": ("double", "double", "0.0"),
    "string": ("const char *", "string", "NULL"),
    "bytes": ("TGNativeBytes", "bytes", "{NULL, 0}"),
}


def parse_tl(path):
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()
    head, funcs_part = text.split("---functions---", 1)

    constructors = {}
    by_abstract = collections.defaultdict(list)
    functions = {}
    nullable_fields = set()

    def parse_section(section, is_func):
        field_docs = {}
        last_field = None
        for raw in section.splitlines():
            line = raw.strip()
            if not line:
                field_docs.clear()
                last_field = None
                continue
            if line.startswith("//@"):
                for tag_m in re.finditer(r"@(\w+)\s+([^@]*)", line[2:]):
                    tag_name = tag_m.group(1)
                    tag_body = tag_m.group(2)
                    field_docs[tag_name] = field_docs.get(tag_name, "") + " " + tag_body
                    last_field = tag_name
                continue
            if line.startswith("//-") and last_field:
                field_docs[last_field] = field_docs.get(last_field, "") + " " + line[3:]
                continue
            if line.startswith("//"):
                continue
            m = re.match(r"^(\w+)\s*(.*?)=\s*(\w+);$", line)
            if not m:
                field_docs.clear()
                last_field = None
                continue
            name, args_str, ret_type = m.group(1), m.group(2).strip(), m.group(3)
            fields = []
            if args_str:
                for tok in args_str.split():
                    if ":" not in tok:
                        continue
                    fname, ftype = tok.split(":", 1)
                    fields.append((fname, ftype))
                    doc = field_docs.get(fname, "").lower()
                    if "may be null" in doc or "pass null" in doc:
                        nullable_fields.add((name, fname))
            field_docs.clear()
            last_field = None
            if is_func:
                functions[name] = (fields, ret_type)
            else:
                constructors[name] = (fields, ret_type)
                by_abstract[ret_type].append(name)

    parse_section(head, False)
    parse_section(funcs_part, True)
    return constructors, by_abstract, functions, nullable_fields


def scan_used_roots(constructors, by_abstract, functions):
    src = "\n".join(
        open(f, errors="ignore").read()
        for f in glob.glob(os.path.join(ROOT, "src/**/*.[mh]*"), recursive=True)
    )
    at_types = set(re.findall(r'@?"@type"\s*:\s*@?"(\w+)"', src))
    updates = set(re.findall(r'"(update\w+)"', src))

    # A name picked at run time (a ternary, a parameter) still sits in the
    # source as a quoted string; missing from the table, its request is never
    # sent and its completion never runs.
    named = set(re.findall(r'"(\w+)"', src))
    target_funcs = sorted((at_types | named) & set(functions.keys()))
    target_types = set((at_types | updates) & set(constructors.keys()))
    target_types.update(["ok", "error"])

    # Include all return constructors of used functions so responses can be packed too.
    for fn in target_funcs:
        ret = functions[fn][1]
        if ret in constructors:
            target_types.add(ret)
        elif ret in by_abstract:
            target_types.update(by_abstract[ret])

    return sorted(target_types), target_funcs


def strip_vec(t):
    is_vec = False
    while t.startswith("vector<") and t.endswith(">"):
        t = t[7:-1]
        is_vec = True
    return t, is_vec


def collect_deps(constructors, by_abstract, functions, target_types, target_funcs):
    needed_cons = set()
    needed_abs = set()
    unpack_cons = set()
    unpack_abs = set()

    def walk_pack(roots):
        q = list(roots)
        while q:
            t, _ = strip_vec(q.pop(0))
            if t in PRIMITIVES:
                continue
            if t in constructors:
                if t not in needed_cons:
                    needed_cons.add(t)
                    for _, ft in constructors[t][0]:
                        q.append(ft)
            elif t in by_abstract:
                if t not in needed_abs:
                    needed_abs.add(t)
                    for sub in by_abstract[t]:
                        q.append(sub)

    def walk_unpack(roots):
        q = list(roots)
        while q:
            t, _ = strip_vec(q.pop(0))
            if t in PRIMITIVES:
                continue
            if t in constructors:
                if t not in unpack_cons:
                    unpack_cons.add(t)
                    for _, ft in constructors[t][0]:
                        q.append(ft)
            elif t in by_abstract:
                if t not in unpack_abs:
                    unpack_abs.add(t)
                    for sub in by_abstract[t]:
                        q.append(sub)

    walk_pack(target_types)
    fn_arg_types = []
    for fn in target_funcs:
        for _, ft in functions[fn][0]:
            fn_arg_types.append(ft)
    walk_unpack(fn_arg_types)

    all_cons = sorted(needed_cons | unpack_cons)
    all_abs = sorted(needed_abs | unpack_abs)
    return (
        all_cons,
        all_abs,
        sorted(needed_cons),
        sorted(needed_abs),
        sorted(unpack_cons),
        sorted(unpack_abs),
    )


def topo_order_with_cycle_breaks(all_cons, all_abs, constructors, by_abstract):
    """
    Order structs/unions so value members have complete types.
    Any edge (parent -> child) that would close a cycle is marked as a
    pointer-field edge (`ptr_edges`) instead of a value-member edge.
    """
    ordered = []
    state = {}  # 0=visiting, 1=done
    ptr_edges = set()

    def direct_deps(t):
        if t in constructors:
            deps = []
            for fname, ft in constructors[t][0]:
                if not ft.startswith("vector<"):
                    inner, _ = strip_vec(ft)
                    if inner not in PRIMITIVES:
                        deps.append((fname, inner))
            return deps
        if t in by_abstract:
            return [(sub, sub) for sub in by_abstract[t]]
        return []

    def dfs(t):
        st = state.get(t)
        if st == 1:
            return
        state[t] = 0
        for fname, dep in direct_deps(t):
            if state.get(dep) == 0:
                ptr_edges.add((t, fname))
            elif state.get(dep) is None:
                dfs(dep)
        state[t] = 1
        ordered.append(("cons" if t in constructors else "abs", t))

    for t in all_cons + all_abs:
        if state.get(t) is None:
            dfs(t)
    return ordered, ptr_edges


def c_field_decl(parent_name, fname, ftype, ptr_edges):
    if ftype.startswith("vector<"):
        inner = ftype[7:-1]
        if inner.startswith("vector<"):
            # Nested vector: vector<vector<T>> -> opaque/flattened array of inner slices
            inner2, _ = strip_vec(inner)
            ct2 = PRIMITIVES[inner2][0] if inner2 in PRIMITIVES else f"TGNative_{inner2}"
            return f"const {ct2} *const *{fname};\n\tconst size_t *{fname}_counts;\n\tsize_t {fname}_count;"
        if inner == "string":
            return f"const char *const *{fname};\n\tsize_t {fname}_count;"
        ct = PRIMITIVES[inner][0] if inner in PRIMITIVES else f"TGNative_{inner}"
        return f"const {ct} *{fname};\n\tsize_t {fname}_count;"
    if ftype in PRIMITIVES:
        return f"{PRIMITIVES[ftype][0]} {fname};"
    if (parent_name, fname) in ptr_edges:
        return f"const TGNative_{ftype} *{fname};"
    return f"TGNative_{ftype} {fname};"


def emit_pack_field(out, parent_name, var_dst, expr_src, fname, ftype, ptr_edges, indent="\t"):
    if ftype.startswith("vector<"):
        inner = ftype[7:-1]
        if inner.startswith("vector<"):
            inner2, _ = strip_vec(inner)
            ct2 = PRIMITIVES[inner2][0] if inner2 in PRIMITIVES else f"TGNative_{inner2}"
            out.append(f"{indent}{{")
            out.append(f"{indent}\tauto &vec = {expr_src};")
            out.append(f"{indent}\t{var_dst}->{fname}_count = vec.size();")
            out.append(f"{indent}\tif (!vec.empty()) {{")
            out.append(f"{indent}\t\tauto **outer = arena->alloc_array<const {ct2} *>(vec.size());")
            out.append(f"{indent}\t\tauto *counts = arena->alloc_array<size_t>(vec.size());")
            out.append(f"{indent}\t\tfor (size_t i = 0; i < vec.size(); ++i) {{")
            out.append(f"{indent}\t\t\tcounts[i] = vec[i].size();")
            out.append(f"{indent}\t\t\tif (!vec[i].empty()) {{")
            out.append(f"{indent}\t\t\t\tauto *sub = arena->alloc_array<{ct2}>(vec[i].size());")
            out.append(f"{indent}\t\t\t\tfor (size_t j = 0; j < vec[i].size(); ++j) {{")
            if inner2 == "string":
                out.append(f"{indent}\t\t\t\t\tsub[j] = arena->copy_str(vec[i][j]);")
            elif inner2 == "bytes":
                out.append(f"{indent}\t\t\t\t\tsub[j] = arena->copy_bytes(vec[i][j]);")
            elif inner2 in PRIMITIVES:
                out.append(f"{indent}\t\t\t\t\tsub[j] = vec[i][j];")
            else:
                out.append(f"{indent}\t\t\t\t\tif (vec[i][j]) pack_{inner2}(arena, *vec[i][j], &sub[j]);")
            out.append(f"{indent}\t\t\t\t}}")
            out.append(f"{indent}\t\t\t\touter[i] = sub;")
            out.append(f"{indent}\t\t\t}}")
            out.append(f"{indent}\t\t}}")
            out.append(f"{indent}\t\t{var_dst}->{fname} = outer;")
            out.append(f"{indent}\t\t{var_dst}->{fname}_counts = counts;")
            out.append(f"{indent}\t}}")
            out.append(f"{indent}}}")
            return

        ct = PRIMITIVES[inner][0] if inner in PRIMITIVES else f"TGNative_{inner}"
        out.append(f"{indent}{{")
        out.append(f"{indent}\tauto &vec = {expr_src};")
        out.append(f"{indent}\t{var_dst}->{fname}_count = vec.size();")
        out.append(f"{indent}\tif (!vec.empty()) {{")
        out.append(f"{indent}\t\tauto *arr = arena->alloc_array<{ct}>(vec.size());")
        out.append(f"{indent}\t\tfor (size_t i = 0; i < vec.size(); ++i) {{")
        if inner == "string":
            out.append(f"{indent}\t\t\tarr[i] = arena->copy_str(vec[i]);")
        elif inner == "bytes":
            out.append(f"{indent}\t\t\tarr[i] = arena->copy_bytes(vec[i]);")
        elif inner in PRIMITIVES:
            out.append(f"{indent}\t\t\tarr[i] = vec[i];")
        else:
            out.append(f"{indent}\t\t\tif (vec[i]) pack_{inner}(arena, *vec[i], &arr[i]);")
        out.append(f"{indent}\t\t}}")
        out.append(f"{indent}\t\t{var_dst}->{fname} = arr;")
        out.append(f"{indent}\t}}")
        out.append(f"{indent}}}")
        return

    if ftype == "string":
        out.append(f"{indent}{var_dst}->{fname} = arena->copy_str({expr_src});")
    elif ftype == "bytes":
        out.append(f"{indent}{var_dst}->{fname} = arena->copy_bytes({expr_src});")
    elif ftype in PRIMITIVES:
        out.append(f"{indent}{var_dst}->{fname} = {expr_src};")
    elif (parent_name, fname) in ptr_edges:
        out.append(f"{indent}if ({expr_src}) {{")
        out.append(f"{indent}\tauto *sub = arena->alloc_struct<TGNative_{ftype}>();")
        out.append(f"{indent}\tpack_{ftype}(arena, *{expr_src}, sub);")
        out.append(f"{indent}\t{var_dst}->{fname} = sub;")
        out.append(f"{indent}}}")
    else:
        out.append(f"{indent}if ({expr_src}) {{")
        out.append(f"{indent}\tpack_{ftype}(arena, *{expr_src}, &{var_dst}->{fname});")
        out.append(f"{indent}}}")


def emit_unpack_arg(out, parent_name, src_expr, fname, ftype, ptr_edges, var_name, indent="\t", constructors=None, nullable_fields=None):
    if ftype.startswith("vector<"):
        inner = ftype[7:-1]
        if inner.startswith("vector<"):
            inner2, _ = strip_vec(inner)
            if inner2 == "string":
                cpp_inner2 = "std::string"
            elif inner2 == "bytes":
                cpp_inner2 = "std::string"
            elif inner2 in PRIMITIVES:
                cpp_inner2 = PRIMITIVES[inner2][1]
            else:
                cpp_inner2 = f"td::td_api::object_ptr<td::td_api::{inner2}>"
            out.append(f"{indent}std::vector<std::vector<{cpp_inner2}>> {var_name};")
            out.append(f"{indent}if ({src_expr}.{fname} && {src_expr}.{fname}_counts) {{")
            out.append(f"{indent}\t{var_name}.resize({src_expr}.{fname}_count);")
            out.append(f"{indent}\tfor (size_t i = 0; i < {src_expr}.{fname}_count; ++i) {{")
            out.append(f"{indent}\t\tsize_t n = {src_expr}.{fname}_counts[i];")
            out.append(f"{indent}\t\tif ({src_expr}.{fname}[i]) {{")
            out.append(f"{indent}\t\t\t{var_name}[i].reserve(n);")
            out.append(f"{indent}\t\t\tfor (size_t j = 0; j < n; ++j) {{")
            if inner2 == "string":
                out.append(f"{indent}\t\t\t\t{var_name}[i].emplace_back({src_expr}.{fname}[i][j] ? {src_expr}.{fname}[i][j] : \"\");")
            elif inner2 == "bytes":
                out.append(f"{indent}\t\t\t\tauto &b = {src_expr}.{fname}[i][j];")
                out.append(f"{indent}\t\t\t\t{var_name}[i].emplace_back(b.data ? reinterpret_cast<const char *>(b.data) : \"\", b.len);")
            elif inner2 == "Bool":
                out.append(f"{indent}\t\t\t\t{var_name}[i].push_back({src_expr}.{fname}[i][j] != 0);")
            elif inner2 in PRIMITIVES:
                out.append(f"{indent}\t\t\t\t{var_name}[i].push_back({src_expr}.{fname}[i][j]);")
            else:
                out.append(f"{indent}\t\t\t\t{var_name}[i].push_back(unpack_{inner2}(&{src_expr}.{fname}[i][j]));")
            out.append(f"{indent}\t\t\t}}")
            out.append(f"{indent}\t\t}}")
            out.append(f"{indent}\t}}")
            out.append(f"{indent}}}")
            return f"std::move({var_name})"

        if inner == "string":
            cpp_inner = "std::string"
        elif inner == "bytes":
            cpp_inner = "std::string"
        elif inner in PRIMITIVES:
            cpp_inner = PRIMITIVES[inner][1]
        else:
            cpp_inner = f"td::td_api::object_ptr<td::td_api::{inner}>"
        out.append(f"{indent}std::vector<{cpp_inner}> {var_name};")
        out.append(f"{indent}if ({src_expr}.{fname}) {{")
        out.append(f"{indent}\t{var_name}.reserve({src_expr}.{fname}_count);")
        out.append(f"{indent}\tfor (size_t i = 0; i < {src_expr}.{fname}_count; ++i) {{")
        if inner == "string":
            out.append(f"{indent}\t\t{var_name}.emplace_back({src_expr}.{fname}[i] ? {src_expr}.{fname}[i] : \"\");")
        elif inner == "bytes":
            out.append(f"{indent}\t\tauto &b = {src_expr}.{fname}[i];")
            out.append(f"{indent}\t\t{var_name}.emplace_back(b.data ? reinterpret_cast<const char *>(b.data) : \"\", b.len);")
        elif inner == "Bool":
            out.append(f"{indent}\t\t{var_name}.push_back({src_expr}.{fname}[i] != 0);")
        elif inner in PRIMITIVES:
            out.append(f"{indent}\t\t{var_name}.push_back({src_expr}.{fname}[i]);")
        else:
            out.append(f"{indent}\t\t{var_name}.push_back(unpack_{inner}(&{src_expr}.{fname}[i]));")
        out.append(f"{indent}\t}}")
        out.append(f"{indent}}}")
        return f"std::move({var_name})"

    if ftype == "Bool":
        return f"({src_expr}.{fname} != 0)"
    if ftype in PRIMITIVES:
        if ftype == "string":
            return f"std::string({src_expr}.{fname} ? {src_expr}.{fname} : \"\")"
        if ftype == "bytes":
            return f"({src_expr}.{fname}.data ? std::string(reinterpret_cast<const char *>({src_expr}.{fname}.data), {src_expr}.{fname}.len) : std::string())"
        return f"{src_expr}.{fname}"

    if (parent_name, fname) in ptr_edges:
        return f"({src_expr}.{fname} ? unpack_{ftype}({src_expr}.{fname}) : nullptr)"
    if nullable_fields and constructors and (parent_name, fname) in nullable_fields and ftype in constructors:
        return f"(tg_is_zero(&{src_expr}.{fname}, sizeof({src_expr}.{fname})) ? nullptr : unpack_{ftype}(&{src_expr}.{fname}))"
    return f"unpack_{ftype}(&{src_expr}.{fname})"


def generate():
    constructors, by_abstract, functions, nullable_fields = parse_tl(TL_PATH)
    target_types, target_funcs = scan_used_roots(constructors, by_abstract, functions)
    all_cons, all_abs, pack_cons, pack_abs, unpack_cons, unpack_abs = collect_deps(
        constructors, by_abstract, functions, target_types, target_funcs
    )
    ordered, ptr_edges = topo_order_with_cycle_breaks(all_cons, all_abs, constructors, by_abstract)

    # Write TGNativeTypes.h (chunked under src/Core/Client/Generated/)
    h = [
        "typedef struct TGNativeBytes {",
        "\tconst uint8_t *data;",
        "\tsize_t len;",
        "} TGNativeBytes;",
        "",
        "typedef int32_t TGNativeTypeId;",
        "#define TG_TYPE_NONE 0",
        "",
    ]
    next_id = 1
    for idx, c in enumerate(all_cons):
        h.append(f"#define TG_TYPE_{c} {next_id}")
        next_id += 1
        if (idx + 1) % 500 == 0:
            h.append("")
    h.append("")
    for idx, fn in enumerate(target_funcs):
        h.append(f"#define TG_FN_{fn} {next_id}")
        next_id += 1
        if (idx + 1) % 500 == 0:
            h.append("")
    h.append("")

    for idx, c in enumerate(all_cons):
        h.append(f"typedef struct TGNative_{c} TGNative_{c};")
        if (idx + 1) % 500 == 0:
            h.append("")
    for a in all_abs:
        h.append(f"typedef struct TGNative_{a} TGNative_{a};")
    h.append("")

    for kind, name in ordered:
        if kind == "cons":
            fields, _ = constructors[name]
            h.append(f"struct TGNative_{name} {{")
            if not fields:
                h.append("\tuint8_t _unused;")
            else:
                for fname, ftype in fields:
                    h.append(f"\t{c_field_decl(name, fname, ftype, ptr_edges)}")
            h.append("};")
            h.append("")
        else:
            subs = by_abstract[name]
            h.append(f"struct TGNative_{name} {{")
            h.append("\tTGNativeTypeId type_id;")
            h.append("\tunion {")
            for sub in subs:
                if (name, sub) in ptr_edges:
                    h.append(f"\t\tconst TGNative_{sub} *{sub};")
                else:
                    h.append(f"\t\tTGNative_{sub} {sub};")
            h.append("\t} as;")
            h.append("};")
            h.append("")

    fn_blocks_by_dom = collections.OrderedDict((d, []) for d in DOMAINS)
    for fn in target_funcs:
        fields, _ = functions[fn]
        blk = [f"typedef struct TGNative_fn_{fn} {{"]
        if not fields:
            blk.append("\tuint8_t _unused;")
        else:
            for fname, ftype in fields:
                blk.append(f"\t{c_field_decl(fn, fname, ftype, ptr_edges)}")
        blk.append(f"}} TGNative_fn_{fn};")
        blk.append("")
        fn_blocks_by_dom[domain_for_name(fn)].append(blk)

    types_dir = os.path.join(BRIDGE_DIR, "Types")
    os.makedirs(types_dir, exist_ok=True)
    for old in glob.glob(os.path.join(types_dir, "TGNativeTypes_*.h")):
        os.remove(old)

    # Group struct/enum lines into atomic blocks so we never split inside a struct/enum.
    blocks = []
    cur = []
    for line in h:
        cur.append(line)
        if line == "":
            blocks.append(cur)
            cur = []
    if cur:
        blocks.append(cur)

    parts = []
    part_lines = []
    for blk in blocks:
        if part_lines and len(part_lines) + len(blk) > 1400:
            parts.append(part_lines)
            part_lines = []
        part_lines.extend(blk)
    if part_lines:
        parts.append(part_lines)

    umbrella = [
        "//",
        "// TGNativeTypes.h - AUTO-GENERATED by scripts/gen_td_bridge.py from td_api.tl.",
        "// Do not edit by hand.",
        "//",
        "#ifndef TG_NATIVE_TYPES_H",
        "#define TG_NATIVE_TYPES_H",
        "",
        "#include <stddef.h>",
        "#include <stdint.h>",
        "",
        "#ifdef __cplusplus",
        'extern "C" {',
        "#endif",
        "",
    ]
    for idx, plines in enumerate(parts, 1):
        pname = f"TGNativeTypes_Structs_{idx:02d}.h"
        ppath = os.path.join(types_dir, pname)
        with open(ppath, "w", encoding="utf-8") as pf:
            pf.write("// AUTO-GENERATED by scripts/gen_td_bridge.py\n")
            pf.write("\n".join(plines))
            pf.write("\n")
        umbrella.append(f'#include "Types/{pname}"')

    fn_files = write_domain_chunks(
        types_dir, "TGNativeTypes_Functions", "h", fn_blocks_by_dom,
        "// AUTO-GENERATED by scripts/gen_td_bridge.py\n", max_lines=1400,
    )
    for fname in fn_files:
        umbrella.append(f'#include "Types/{fname}"')

    # The app and libtdjson.dylib are built apart; ids or a struct that moved
    # between them read one object as another and crash. Both halves carry
    # this, and TGTransport refuses a dylib whose answer differs.
    layout = zlib.crc32(open(os.path.join(BRIDGE_DIR, "TGNativeBridge.h"), "rb").read())
    for line in umbrella:
        if line.startswith('#include "Types/'):
            with open(os.path.join(BRIDGE_DIR, line[10:-1]), "rb") as lf:
                layout = zlib.crc32(lf.read(), layout)
    umbrella.extend([
        "",
        f"#define TG_NATIVE_LAYOUT_HASH 0x{layout & 0xffffffff:08x}u",
        "",
        "#ifdef __cplusplus",
        "}",
        "#endif",
        "",
        "#endif // TG_NATIVE_TYPES_H",
        "",
    ])

    os.makedirs(BRIDGE_DIR, exist_ok=True)
    with open(OUT_H, "w", encoding="utf-8") as f:
        f.write("\n".join(umbrella))

    # Write TGNativePack.inc
    inc = [
        "//",
        "// TGNativePack.inc - AUTO-GENERATED by scripts/gen_td_bridge.py from td_api.tl.",
        "// Included inside TGNativeBridge.cpp.",
        "//",
        "static inline bool tg_is_zero(const void *p, size_t n) {",
        "\tconst uint8_t *b = static_cast<const uint8_t *>(p);",
        "\tfor (size_t i = 0; i < n; ++i) {",
        "\t\tif (b[i]) return false;",
        "\t}",
        "\treturn true;",
        "}",
        "",
    ]
    for name in pack_cons:
        inc.append(f"static void pack_{name}(TGNativeArena *arena, const td::td_api::{name} &src, TGNative_{name} *dst);")
    for name in pack_abs:
        inc.append(f"static void pack_{name}(TGNativeArena *arena, const td::td_api::{name} &src, TGNative_{name} *dst);")
    for name in unpack_cons:
        inc.append(f"static td::td_api::object_ptr<td::td_api::{name}> unpack_{name}(const TGNative_{name} *src);")
    for name in unpack_abs:
        inc.append(f"static td::td_api::object_ptr<td::td_api::{name}> unpack_{name}(const TGNative_{name} *src);")
    inc.append("")

    pack_set = set(pack_cons) | set(pack_abs)
    unpack_set = set(unpack_cons) | set(unpack_abs)

    for kind, name in ordered:
        if name not in pack_set:
            continue
        if kind == "cons":
            fields, _ = constructors[name]
            inc.append(f"static void pack_{name}(TGNativeArena *arena, const td::td_api::{name} &src, TGNative_{name} *dst) {{")
            if not fields:
                inc.append("\t(void)arena; (void)src; dst->_unused = 0;")
            else:
                for fname, ftype in fields:
                    emit_pack_field(inc, name, "dst", f"src.{fname}_", fname, ftype, ptr_edges)
            inc.append("}")
            inc.append("")
        else:
            subs = by_abstract[name]
            inc.append(f"static void pack_{name}(TGNativeArena *arena, const td::td_api::{name} &src, TGNative_{name} *dst) {{")
            inc.append("\tswitch (src.get_id()) {")
            for sub in subs:
                inc.append(f"\t\tcase td::td_api::{sub}::ID:")
                inc.append(f"\t\t\tdst->type_id = TG_TYPE_{sub};")
                if (name, sub) in ptr_edges:
                    inc.append(f"\t\t\t{{ auto *sub = arena->alloc_struct<TGNative_{sub}>(); pack_{sub}(arena, static_cast<const td::td_api::{sub} &>(src), sub); dst->as.{sub} = sub; }}")
                else:
                    inc.append(f"\t\t\tpack_{sub}(arena, static_cast<const td::td_api::{sub} &>(src), &dst->as.{sub});")
                inc.append("\t\t\tbreak;")
            inc.append("\t\tdefault:")
            inc.append("\t\t\tdst->type_id = TG_TYPE_NONE;")
            inc.append("\t\t\tbreak;")
            inc.append("\t}")
            inc.append("}")
            inc.append("")

    for kind, name in ordered:
        if name not in unpack_set:
            continue
        if kind == "cons":
            fields, _ = constructors[name]
            inc.append(f"static td::td_api::object_ptr<td::td_api::{name}> unpack_{name}(const TGNative_{name} *src) {{")
            inc.append("\tif (!src) return nullptr;")
            if not fields:
                inc.append(f"\treturn td::td_api::make_object<td::td_api::{name}>();")
            else:
                args = []
                for idx, (fname, ftype) in enumerate(fields):
                    args.append(emit_unpack_arg(inc, name, "(*src)", fname, ftype, ptr_edges, f"_a{idx}", "\t", constructors, nullable_fields))
                inc.append(f"\treturn td::td_api::make_object<td::td_api::{name}>({', '.join(args)});")
            inc.append("}")
            inc.append("")
        else:
            subs = by_abstract[name]
            inc.append(f"static td::td_api::object_ptr<td::td_api::{name}> unpack_{name}(const TGNative_{name} *src) {{")
            inc.append("\tif (!src) return nullptr;")
            inc.append("\tswitch (src->type_id) {")
            for sub in subs:
                inc.append(f"\t\tcase TG_TYPE_{sub}:")
                if (name, sub) in ptr_edges:
                    inc.append(f"\t\t\treturn unpack_{sub}(src->as.{sub});")
                else:
                    inc.append(f"\t\t\treturn unpack_{sub}(&src->as.{sub});")
            inc.append("\t\tdefault:")
            inc.append("\t\t\treturn nullptr;")
            inc.append("\t}")
            inc.append("}")
            inc.append("")

    inc.append("static bool pack_native_object(const td::td_api::Object &object, TGNativeEvent *out_event) {")
    inc.append("\tswitch (object.get_id()) {")
    for name in target_types:
        inc.append(f"\t\tcase td::td_api::{name}::ID: {{")
        inc.append("\t\t\tauto *arena = new TGNativeArena();")
        inc.append(f"\t\t\tauto *dst = arena->alloc_struct<TGNative_{name}>();")
        inc.append(f"\t\t\tpack_{name}(arena, static_cast<const td::td_api::{name} &>(object), dst);")
        inc.append(f"\t\t\tout_event->type_id = TG_TYPE_{name};")
        inc.append("\t\t\tout_event->data = dst;")
        inc.append("\t\t\tout_event->_arena = arena;")
        inc.append("\t\t\treturn true;")
        inc.append("\t\t}")
    inc.append("\t\tdefault:")
    inc.append("\t\t\treturn false;")
    inc.append("\t}")
    inc.append("}")
    inc.append("")

    inc.append("static td::td_api::object_ptr<td::td_api::Function> unpack_native_function(int32_t fn_id, const void *args) {")
    inc.append("\tswitch (fn_id) {")
    for fn in target_funcs:
        fields, _ = functions[fn]
        inc.append(f"\t\tcase TG_FN_{fn}: {{")
        if not fields:
            inc.append("\t\t\t(void)args;")
            inc.append(f"\t\t\treturn td::td_api::make_object<td::td_api::{fn}>();")
        else:
            inc.append("\t\t\tif (!args) return nullptr;")
            inc.append(f"\t\t\tconst auto &a = *static_cast<const TGNative_fn_{fn} *>(args);")
            arg_exprs = []
            for idx, (fname, ftype) in enumerate(fields):
                arg_exprs.append(emit_unpack_arg(inc, fn, "a", fname, ftype, ptr_edges, f"_a{idx}", "\t\t\t", constructors, nullable_fields))
            inc.append(f"\t\t\treturn td::td_api::make_object<td::td_api::{fn}>({', '.join(arg_exprs)});")
        inc.append("\t\t}")
    inc.append("\t\tdefault:")
    inc.append("\t\t\treturn nullptr;")
    inc.append("\t}")
    inc.append("}")
    inc.append("")

    with open(OUT_INC, "w", encoding="utf-8") as f:
        f.write("\n".join(inc))

    emit_dict_converters(constructors, by_abstract, ordered, ptr_edges, target_types)
    emit_func_packers(constructors, by_abstract, functions, target_funcs, unpack_cons, unpack_abs, ordered, ptr_edges)

    print(
        f"[+] Generated {OUT_H} and {OUT_INC} "
        f"({len(all_cons)} structs, {len(all_abs)} unions, {len(target_funcs)} funcs, "
        f"{len(ptr_edges)} cycle-break ptrs)"
    )


def write_domain_header(main_path, sub_dir, sub_rel, prefix, preamble, decls_by_dom, max_lines=1200):
    os.makedirs(sub_dir, exist_ok=True)
    for old in glob.glob(os.path.join(sub_dir, f"{prefix}_Decls_*.h")):
        os.remove(old)
    written = write_domain_chunks(
        sub_dir, f"{prefix}_Decls", "h", decls_by_dom,
        "// AUTO-GENERATED by scripts/gen_td_bridge.py\n#import <Foundation/Foundation.h>\n#import \"TGNativeTypes.h\"\n\n",
        max_lines=max_lines,
    )
    imports = [f'#import "{sub_rel}/{h}"' for h in written]
    with open(main_path, "w", encoding="utf-8") as mf:
        mf.write("\n".join(preamble + imports + [""]))


def emit_dict_converters(constructors, by_abstract, ordered, ptr_edges, target_types):
    dict_cons = set()
    dict_abs = set()
    dict_roots = sorted(set(DICT_ROOTS) | set(target_types))
    q = [r for r in dict_roots if r in constructors]
    while q:
        t, _ = strip_vec(q.pop(0))
        if t in PRIMITIVES:
            continue
        if t in constructors:
            if t not in dict_cons:
                dict_cons.add(t)
                for _, ft in constructors[t][0]:
                    q.append(ft)
        elif t in by_abstract:
            if t not in dict_abs:
                dict_abs.add(t)
                for sub in by_abstract[t]:
                    q.append(sub)

    dict_set = dict_cons | dict_abs
    dict_dir = os.path.join(BRIDGE_DIR, "Dict")
    preamble = [
        "//",
        "// TGNativeDict.h - AUTO-GENERATED by scripts/gen_td_bridge.py.",
        "// Direct C-struct -> NSDictionary bridge for tree consumers.",
        "//",
        "#import <Foundation/Foundation.h>",
        "#import \"TGNativeTypes.h\"",
        "",
        "static inline BOOL TGNativeIsZero(const void *p, size_t len) {",
        "\tconst uint8_t *b = (const uint8_t *)p;",
        "\tfor (size_t i = 0; i < len; ++i) {",
        "\t\tif (b[i]) return NO;",
        "\t}",
        "\treturn YES;",
        "}",
        "",
        "FOUNDATION_EXPORT NSDictionary *TGNativeObjectToDict(TGNativeTypeId typeId, const void *data);",
        "",
    ]
    decls_by_dom = collections.OrderedDict((d, []) for d in DOMAINS)
    for c in sorted(dict_cons):
        decls_by_dom[domain_for_name(c)].append([f"FOUNDATION_EXPORT NSDictionary *TGNativeDictFrom_{c}(const TGNative_{c} *s);"])
    for a in sorted(dict_abs):
        decls_by_dom[domain_for_name(a)].append([f"FOUNDATION_EXPORT NSDictionary *TGNativeDictFrom_{a}(const TGNative_{a} *s);"])
    write_domain_header(OUT_DICT_H, dict_dir, "Dict", "TGNativeDict", preamble, decls_by_dom)

    def objc_expr(inner_type, expr):
        if inner_type == "Bool":
            return f"@({expr} != 0)"
        if inner_type in ("int32", "int53", "int64", "double"):
            return f"@({expr})"
        if inner_type == "string":
            return f"({expr} ? @({expr}) : @\"\")"
        if inner_type == "bytes":
            return f"({expr}.data && {expr}.len ? (TGBase64Encode([NSData dataWithBytes:{expr}.data length:{expr}.len]) ?: @\"\") : @\"\")"
        return f"TGNativeDictFrom_{inner_type}(&({expr}))"

    blocks_by_dom = collections.OrderedDict((d, []) for d in DOMAINS)
    blocks_by_dom["Dispatch"] = []
    for kind, name in ordered:
        if name not in dict_set:
            continue
        lines = []
        if kind == "cons":
            fields, _ = constructors[name]
            lines.append(f"NSDictionary *TGNativeDictFrom_{name}(const TGNative_{name} *s) {{")
            lines.append("\tif (!s) return nil;")
            if not fields:
                lines.append(f"\treturn @{{@\"@type\" : @\"{name}\"}};")
            else:
                lines.append(f"\tNSMutableDictionary *d = [NSMutableDictionary dictionaryWithCapacity:{len(fields) + 1}];")
                lines.append(f"\td[@\"@type\"] = @\"{name}\";")
                for fname, ftype in fields:
                    if ftype.startswith("vector<"):
                        inner = ftype[7:-1]
                        if inner.startswith("vector<"):
                            inner2, _ = strip_vec(inner)
                            lines.append(f"\tif (s->{fname} && s->{fname}_counts) {{")
                            lines.append(f"\t\tNSMutableArray *outer = [NSMutableArray arrayWithCapacity:s->{fname}_count];")
                            lines.append(f"\t\tfor (size_t i = 0; i < s->{fname}_count; ++i) {{")
                            lines.append(f"\t\t\tNSMutableArray *sub = [NSMutableArray arrayWithCapacity:s->{fname}_counts[i]];")
                            lines.append(f"\t\t\tif (s->{fname}[i]) {{")
                            lines.append(f"\t\t\t\tfor (size_t j = 0; j < s->{fname}_counts[i]; ++j) {{")
                            lines.append(f"\t\t\t\t\tid val = {objc_expr(inner2, f's->{fname}[i][j]')};")
                            lines.append("\t\t\t\t\tif (val) [sub addObject:val];")
                            lines.append("\t\t\t\t}")
                            lines.append("\t\t\t}")
                            lines.append("\t\t\t[outer addObject:sub];")
                            lines.append("\t\t}")
                            lines.append(f"\t\td[@\"{fname}\"] = outer;")
                            lines.append("\t} else {")
                            lines.append(f"\t\td[@\"{fname}\"] = @[];")
                            lines.append("\t}")
                        else:
                            lines.append(f"\tif (s->{fname}) {{")
                            lines.append(f"\t\tNSMutableArray *arr = [NSMutableArray arrayWithCapacity:s->{fname}_count];")
                            lines.append(f"\t\tfor (size_t i = 0; i < s->{fname}_count; ++i) {{")
                            lines.append(f"\t\t\tid val = {objc_expr(inner, f's->{fname}[i]')};")
                            lines.append("\t\t\tif (val) [arr addObject:val];")
                            lines.append("\t\t}")
                            lines.append(f"\t\td[@\"{fname}\"] = arr;")
                            lines.append("\t} else {")
                            lines.append(f"\t\td[@\"{fname}\"] = @[];")
                            lines.append("\t}")
                    elif ftype in PRIMITIVES:
                        lines.append(f"\td[@\"{fname}\"] = {objc_expr(ftype, f's->{fname}')};")
                    elif (name, fname) in ptr_edges:
                        lines.append(f"\tif (s->{fname}) {{")
                        lines.append(f"\t\tNSDictionary *sub = TGNativeDictFrom_{ftype}(s->{fname});")
                        lines.append(f"\t\tif (sub) d[@\"{fname}\"] = sub;")
                        lines.append("\t}")
                    elif ftype in by_abstract:
                        lines.append(f"\tif (s->{fname}.type_id != TG_TYPE_NONE) {{")
                        lines.append(f"\t\tNSDictionary *sub = TGNativeDictFrom_{ftype}(&s->{fname});")
                        lines.append(f"\t\tif (sub) d[@\"{fname}\"] = sub;")
                        lines.append("\t}")
                    else:
                        lines.append(f"\tif (!TGNativeIsZero(&s->{fname}, sizeof(s->{fname}))) {{")
                        lines.append(f"\t\tNSDictionary *sub = TGNativeDictFrom_{ftype}(&s->{fname});")
                        lines.append(f"\t\tif (sub) d[@\"{fname}\"] = sub;")
                        lines.append("\t}")
                lines.append("\treturn d;")
            lines.append("}")
            lines.append("")
        else:
            subs = by_abstract[name]
            lines.append(f"NSDictionary *TGNativeDictFrom_{name}(const TGNative_{name} *s) {{")
            lines.append("\tif (!s) return nil;")
            lines.append("\tswitch (s->type_id) {")
            for sub in subs:
                lines.append(f"\t\tcase TG_TYPE_{sub}:")
                if (name, sub) in ptr_edges:
                    lines.append(f"\t\t\treturn TGNativeDictFrom_{sub}(s->as.{sub});")
                else:
                    lines.append(f"\t\t\treturn TGNativeDictFrom_{sub}(&s->as.{sub});")
            lines.append("\t\tdefault:")
            lines.append("\t\t\treturn nil;")
            lines.append("\t}")
            lines.append("}")
            lines.append("")
        blocks_by_dom[domain_for_name(name)].append(lines)

    root_cons = [r for r in dict_roots if r in dict_cons]
    batch_size = 700
    batch_names = []
    for bidx in range(0, len(root_cons), batch_size):
        bname = f"TGNativeObjectToDictBatch_{bidx // batch_size}"
        batch_names.append(bname)
        b_lines = [
            f"NSDictionary *{bname}(TGNativeTypeId typeId, const void *data) {{",
            "\tswitch (typeId) {",
        ]
        for r in root_cons[bidx:bidx + batch_size]:
            b_lines.append(f"\t\tcase TG_TYPE_{r}: return TGNativeDictFrom_{r}((const TGNative_{r} *)data);")
        b_lines.extend([
            "\t\tdefault: return nil;",
            "\t}",
            "}",
            "",
        ])
        blocks_by_dom["Dispatch"].append(b_lines)

    dispatch = []
    for bname in batch_names:
        dispatch.append(f"extern NSDictionary *{bname}(TGNativeTypeId typeId, const void *data);")
    dispatch.extend([
        "NSDictionary *TGNativeObjectToDict(TGNativeTypeId typeId, const void *data) {",
        "\tif (!data) return nil;",
    ])
    for bname in batch_names:
        dispatch.append(f"\t{{ NSDictionary *res = {bname}(typeId, data); if (res) return res; }}")
    dispatch.extend([
        "\treturn nil;",
        "}",
        "",
    ])
    blocks_by_dom["Dispatch"].append(dispatch)

    written_m = write_domain_chunks(
        dict_dir, "TGNativeDict", "m", blocks_by_dom,
        "// AUTO-GENERATED by scripts/gen_td_bridge.py\n#import \"TGNativeDict.h\"\n#import \"TGBase64.h\"\n\n",
        max_lines=1300,
    )
    print(f"[+] Generated {OUT_DICT_H} and {len(written_m)} Bridge/Dict/TGNativeDict_*.m files ({len(dict_cons)} structs, {len(dict_abs)} unions)")


def emit_func_packers(constructors, by_abstract, functions, target_funcs, unpack_cons, unpack_abs, ordered, ptr_edges):
    pack_dir = os.path.join(BRIDGE_DIR, "Pack")
    preamble = [
        "//",
        "// TGNativeFuncPack.h - AUTO-GENERATED by scripts/gen_td_bridge.py.",
        "// Direct NSDictionary -> TGNative_fn_* packer for C-ABI outgoing requests.",
        "//",
        "#import <Foundation/Foundation.h>",
        "#import \"TGNativeTypes.h\"",
        "",
        "@interface TGNativePackArena : NSObject",
        "- (void *)allocBytes:(size_t)size;",
        "- (const char *)copyString:(id)val;",
        "- (TGNativeBytes)copyDataBytes:(id)val;",
        "@end",
        "",
        "FOUNDATION_EXPORT BOOL TGNativePackFunctionFromDict(NSDictionary *dict,",
        "                                                    int32_t *outFnId,",
        "                                                    const void **outArgs,",
        "                                                    TGNativePackArena *arena);",
        "",
    ]
    decls_by_dom = collections.OrderedDict((d, []) for d in DOMAINS)
    for c in sorted(unpack_cons):
        decls_by_dom[domain_for_name(c)].append([f"FOUNDATION_EXPORT void TGNativePackFromDict_{c}(NSDictionary *d, TGNative_{c} *dst, TGNativePackArena *arena);"])
    for a in sorted(unpack_abs):
        decls_by_dom[domain_for_name(a)].append([f"FOUNDATION_EXPORT void TGNativePackAbsFromDict_{a}(NSDictionary *d, TGNative_{a} *dst, TGNativePackArena *arena);"])
    for fn in target_funcs:
        if functions[fn][0]:
            decls_by_dom[domain_for_name(fn)].append([f"FOUNDATION_EXPORT void TGNativePackFnFromDict_{fn}(NSDictionary *d, TGNative_fn_{fn} *dst, TGNativePackArena *arena);"])
    write_domain_header(OUT_PACK_H, pack_dir, "Pack", "TGNativeFuncPack", preamble, decls_by_dom)

    def pack_elem(inner, dst_expr, val_expr, indent):
        lines = []
        if inner == "Bool":
            lines.append(f"{indent}{dst_expr} = [{val_expr} boolValue] ? 1 : 0;")
        elif inner == "int32":
            lines.append(f"{indent}{dst_expr} = (int32_t)[{val_expr} intValue];")
        elif inner in ("int53", "int64"):
            lines.append(f"{indent}{dst_expr} = (int64_t)[{val_expr} longLongValue];")
        elif inner == "double":
            lines.append(f"{indent}{dst_expr} = [{val_expr} doubleValue];")
        elif inner == "string":
            lines.append(f"{indent}{dst_expr} = [arena copyString:{val_expr}];")
        elif inner == "bytes":
            lines.append(f"{indent}{dst_expr} = [arena copyDataBytes:{val_expr}];")
        elif inner in by_abstract:
            lines.append(f"{indent}if ([{val_expr} isKindOfClass:NSDictionary.class]) TGNativePackAbsFromDict_{inner}({val_expr}, &({dst_expr}), arena);")
        else:
            lines.append(f"{indent}if ([{val_expr} isKindOfClass:NSDictionary.class]) TGNativePackFromDict_{inner}({val_expr}, &({dst_expr}), arena);")
        return lines

    def pack_field_lines(parent_name, fname, ftype):
        lines = []
        lines.append(f"\t{{")
        lines.append(f"\t\tid val = d[@\"{fname}\"];")
        lines.append(f"\t\tif (val && val != [NSNull null]) {{")
        if ftype.startswith("vector<"):
            inner = ftype[7:-1]
            if inner.startswith("vector<"):
                inner2, _ = strip_vec(inner)
                ct2 = PRIMITIVES[inner2][0] if inner2 in PRIMITIVES else f"TGNative_{inner2}"
                lines.append("\t\t\tif ([val isKindOfClass:NSArray.class] && [(NSArray *)val count] > 0) {")
                lines.append("\t\t\t\tNSArray *outerArr = (NSArray *)val;")
                lines.append("\t\t\t\tsize_t n = outerArr.count;")
                lines.append(f"\t\t\t\tconst {ct2} **outer = (const {ct2} **)[arena allocBytes:sizeof(const {ct2} *) * n];")
                lines.append("\t\t\t\tsize_t *counts = (size_t *)[arena allocBytes:sizeof(size_t) * n];")
                lines.append("\t\t\t\tfor (size_t i = 0; i < n; ++i) {")
                lines.append("\t\t\t\t\tid rowObj = outerArr[i];")
                lines.append("\t\t\t\t\tif ([rowObj isKindOfClass:NSArray.class] && [(NSArray *)rowObj count] > 0) {")
                lines.append("\t\t\t\t\t\tNSArray *row = (NSArray *)rowObj;")
                lines.append("\t\t\t\t\t\tsize_t m = row.count;")
                lines.append("\t\t\t\t\t\tcounts[i] = m;")
                lines.append(f"\t\t\t\t\t\t{ct2} *sub = ({ct2} *)[arena allocBytes:sizeof({ct2}) * m];")
                lines.append("\t\t\t\t\t\tfor (size_t j = 0; j < m; ++j) {")
                lines.append("\t\t\t\t\t\t\tid elem = row[j];")
                lines.extend(pack_elem(inner2, "sub[j]", "elem", "\t\t\t\t\t\t\t"))
                lines.append("\t\t\t\t\t\t}")
                lines.append("\t\t\t\t\t\touter[i] = sub;")
                lines.append("\t\t\t\t\t}")
                lines.append("\t\t\t\t}")
                lines.append(f"\t\t\t\tdst->{fname} = outer;")
                lines.append(f"\t\t\t\tdst->{fname}_counts = counts;")
                lines.append(f"\t\t\t\tdst->{fname}_count = n;")
                lines.append("\t\t\t}")
            else:
                ct = PRIMITIVES[inner][0] if inner in PRIMITIVES else f"TGNative_{inner}"
                lines.append("\t\t\tif ([val isKindOfClass:NSArray.class] && [(NSArray *)val count] > 0) {")
                lines.append("\t\t\t\tNSArray *arrObj = (NSArray *)val;")
                lines.append("\t\t\t\tsize_t n = arrObj.count;")
                lines.append(f"\t\t\t\t{ct} *arr = ({ct} *)[arena allocBytes:sizeof({ct}) * n];")
                lines.append("\t\t\t\tfor (size_t i = 0; i < n; ++i) {")
                lines.append("\t\t\t\t\tid elem = arrObj[i];")
                lines.extend(pack_elem(inner, "arr[i]", "elem", "\t\t\t\t\t"))
                lines.append("\t\t\t\t}")
                lines.append(f"\t\t\t\tdst->{fname} = arr;")
                lines.append(f"\t\t\t\tdst->{fname}_count = n;")
                lines.append("\t\t\t}")
        elif ftype in PRIMITIVES:
            lines.extend(pack_elem(ftype, f"dst->{fname}", "val", "\t\t\t"))
        elif (parent_name, fname) in ptr_edges:
            lines.append("\t\t\tif ([val isKindOfClass:NSDictionary.class]) {")
            lines.append(f"\t\t\t\tTGNative_{ftype} *sub = (TGNative_{ftype} *)[arena allocBytes:sizeof(TGNative_{ftype})];")
            if ftype in by_abstract:
                lines.append(f"\t\t\t\tTGNativePackAbsFromDict_{ftype}(val, sub, arena);")
            else:
                lines.append(f"\t\t\t\tTGNativePackFromDict_{ftype}(val, sub, arena);")
            lines.append(f"\t\t\t\tdst->{fname} = sub;")
            lines.append("\t\t\t}")
        elif ftype in by_abstract:
            lines.append(f"\t\t\tif ([val isKindOfClass:NSDictionary.class]) TGNativePackAbsFromDict_{ftype}(val, &dst->{fname}, arena);")
        else:
            lines.append(f"\t\t\tif ([val isKindOfClass:NSDictionary.class]) TGNativePackFromDict_{ftype}(val, &dst->{fname}, arena);")
        lines.append("\t\t}")
        lines.append("\t}")
        return lines

    blocks_by_dom = collections.OrderedDict()
    blocks_by_dom["Arena"] = []
    for d in DOMAINS:
        blocks_by_dom[d] = []
    blocks_by_dom["Dispatch"] = []
    fn_blocks = blocks_by_dom["Arena"]
    arena_impl = [
        "@implementation TGNativePackArena {",
        "\tNSMutableArray<NSMutableData *> *_chunks;",
        "\tsize_t _cursor;",
        "}",
        "- (instancetype)init {",
        "\tself = [super init];",
        "\tif (self) _chunks = [NSMutableArray arrayWithCapacity:4];",
        "\treturn self;",
        "}",
        "- (void *)allocBytes:(size_t)size {",
        "\tif (size == 0) return NULL;",
        "\tsize_t off = (_cursor + 7) & ~(size_t)7;",
        "\tNSMutableData *cur = _chunks.lastObject;",
        "\tif (!cur || off + size > cur.length) {",
        "\t\tsize_t cap = size > 4096 ? size : 4096;",
        "\t\tcur = [NSMutableData dataWithLength:cap];",
        "\t\t[_chunks addObject:cur];",
        "\t\toff = 0;",
        "\t}",
        "\t_cursor = off + size;",
        "\treturn (uint8_t *)cur.mutableBytes + off;",
        "}",
        "- (const char *)copyString:(id)val {",
        "\tNSString *s = [val isKindOfClass:NSString.class] ? val : ([val isKindOfClass:NSNumber.class] ? [val stringValue] : nil);",
        "\tif (!s) return NULL;",
        "\tconst char *u = s.UTF8String;",
        "\tif (!u) return NULL;",
        "\tsize_t len = strlen(u) + 1;",
        "\tchar *p = (char *)[self allocBytes:len];",
        "\tmemcpy(p, u, len);",
        "\treturn p;",
        "}",
        "- (TGNativeBytes)copyDataBytes:(id)val {",
        "\tNSData *d = [val isKindOfClass:NSData.class] ? val : ([val isKindOfClass:NSString.class] ? TGBase64Decode((NSString *)val) : nil);",
        "\tTGNativeBytes b = {NULL, 0};",
        "\tif (d.length > 0) {",
        "\t\tvoid *p = [self allocBytes:d.length];",
        "\t\tmemcpy(p, d.bytes, d.length);",
        "\t\tb.data = (const uint8_t *)p;",
        "\t\tb.len = d.length;",
        "\t}",
        "\treturn b;",
        "}",
        "@end",
        "",
    ]
    fn_blocks.append(arena_impl)

    unpack_set = set(unpack_cons) | set(unpack_abs)
    for kind, name in ordered:
        if name not in unpack_set:
            continue
        lines = []
        if kind == "cons":
            fields, _ = constructors[name]
            lines.append(f"void TGNativePackFromDict_{name}(NSDictionary *d, TGNative_{name} *dst, TGNativePackArena *arena) {{")
            if not fields:
                lines.append("\t(void)d; (void)dst; (void)arena;")
            else:
                lines.append("\tif (!d || !dst) return;")
                for fname, ftype in fields:
                    lines.extend(pack_field_lines(name, fname, ftype))
            lines.append("}")
            lines.append("")
        else:
            subs = by_abstract[name]
            lines.append(f"void TGNativePackAbsFromDict_{name}(NSDictionary *d, TGNative_{name} *dst, TGNativePackArena *arena) {{")
            lines.append("\tif (!d || !dst) return;")
            lines.append("\tNSString *t = d[@\"@type\"];")
            lines.append("\tif (![t isKindOfClass:NSString.class]) return;")
            for idx, sub in enumerate(subs):
                kw = "if" if idx == 0 else "else if"
                lines.append(f"\t{kw} ([t isEqualToString:@\"{sub}\"]) {{")
                lines.append(f"\t\tdst->type_id = TG_TYPE_{sub};")
                if (name, sub) in ptr_edges:
                    lines.append(f"\t\tTGNative_{sub} *sub = (TGNative_{sub} *)[arena allocBytes:sizeof(TGNative_{sub})];")
                    lines.append(f"\t\tTGNativePackFromDict_{sub}(d, sub, arena);")
                    lines.append(f"\t\tdst->as.{sub} = sub;")
                else:
                    lines.append(f"\t\tTGNativePackFromDict_{sub}(d, &dst->as.{sub}, arena);")
                lines.append("\t}")
            lines.append("}")
            lines.append("")
        blocks_by_dom[domain_for_name(name)].append(lines)

    for fn in target_funcs:
        fields, _ = functions[fn]
        if not fields:
            continue
        lines = [
            f"void TGNativePackFnFromDict_{fn}(NSDictionary *d, TGNative_fn_{fn} *dst, TGNativePackArena *arena) {{",
            "\tif (!d || !dst) return;",
        ]
        for fname, ftype in fields:
            lines.extend(pack_field_lines(fn, fname, ftype))
        lines.append("}")
        lines.append("")
        blocks_by_dom[domain_for_name(fn)].append(lines)

    batch_size = 200
    batch_names = []
    for bidx in range(0, len(target_funcs), batch_size):
        bname = f"TGNativePackFnBatch_{bidx // batch_size}"
        batch_names.append(bname)
        b_lines = [
            f"BOOL {bname}(int32_t fnId, NSDictionary *dict, const void **outArgs, TGNativePackArena *arena) {{",
            "\tswitch (fnId) {",
        ]
        for fn in target_funcs[bidx:bidx + batch_size]:
            fields, _ = functions[fn]
            if not fields:
                b_lines.append(f"\t\tcase TG_FN_{fn}: *outArgs = NULL; return YES;")
            else:
                b_lines.append(f"\t\tcase TG_FN_{fn}: {{")
                b_lines.append(f"\t\t\tTGNative_fn_{fn} *a = (TGNative_fn_{fn} *)[arena allocBytes:sizeof(*a)];")
                b_lines.append(f"\t\t\tTGNativePackFnFromDict_{fn}(dict, a, arena);")
                b_lines.append("\t\t\t*outArgs = a;")
                b_lines.append("\t\t\treturn YES;")
                b_lines.append("\t\t}")
        b_lines.extend([
            "\t\tdefault: return NO;",
            "\t}",
            "}",
            "",
        ])
        blocks_by_dom["Dispatch"].append(b_lines)

    map_lines = []
    for bname in batch_names:
        map_lines.append(f"extern BOOL {bname}(int32_t fnId, NSDictionary *dict, const void **outArgs, TGNativePackArena *arena);")
    map_lines.extend([
        "BOOL TGNativePackFunctionFromDict(NSDictionary *dict, int32_t *outFnId, const void **outArgs, TGNativePackArena *arena) {",
        "\tif (![dict isKindOfClass:NSDictionary.class] || !outFnId || !outArgs || !arena) return NO;",
        "\tNSString *t = dict[@\"@type\"];",
        "\tif (![t isKindOfClass:NSString.class]) return NO;",
        "\tstatic NSDictionary<NSString *, NSNumber *> *fnMap = nil;",
        "\tstatic dispatch_once_t once;",
        "\tdispatch_once(&once, ^{",
        "\t\tfnMap = @{",
    ])
    for fn in target_funcs:
        map_lines.append(f"\t\t\t@\"{fn}\" : @(TG_FN_{fn}),")
    map_lines.extend([
        "\t\t};",
        "\t});",
        "\tNSNumber *num = fnMap[t];",
        "\tif (!num) return NO;",
        "\tint32_t fnId = [num intValue];",
        "\t*outFnId = fnId;",
    ])
    for bname in batch_names:
        map_lines.append(f"\tif ({bname}(fnId, dict, outArgs, arena)) return YES;")
    map_lines.extend([
        "\treturn NO;",
        "}",
        "",
    ])
    blocks_by_dom["Dispatch"].append(map_lines)

    written_m = write_domain_chunks(
        pack_dir, "TGNativeFuncPack", "m", blocks_by_dom,
        "// AUTO-GENERATED by scripts/gen_td_bridge.py\n#import \"TGNativeFuncPack.h\"\n#import \"TGBase64.h\"\n\n",
        max_lines=1300,
    )
    print(f"[+] Generated {OUT_PACK_H} and {len(written_m)} Bridge/Pack/TGNativeFuncPack_*.m files ({len(unpack_cons)} structs, {len(unpack_abs)} unions, {len(target_funcs)} funcs)")


if __name__ == "__main__":
    generate()
