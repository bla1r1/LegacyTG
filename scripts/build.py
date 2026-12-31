#!/usr/bin/env python3
"""build.py - Cross-platform (macOS & Linux) Ninja build orchestrator for LegacyTG.

Generates build/build.ninja from the source lists in Makefile, runs ninja for
fast incremental builds, and packages .app / .ipa / .deb bundles without
macOS-only tools (PlistBuddy, codesign) when running on Linux.

Usage:
    python3 build.py [ipa|ipa-armv7|ipa-arm64|deb|clean] [--dev] [-j N]
    python3 build.py --gen-only [--compdb]
"""
import argparse
import glob
import json
import os
import platform
import plistlib
import re
import shutil
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILD_DIR = os.path.join(ROOT, "build")
DEPS_DIR = os.path.join(BUILD_DIR, "deps")
OBJ_DIR = os.path.join(BUILD_DIR, "obj")
OUT_DIR = os.path.join(BUILD_DIR, "out")
SOURCES_JSON = os.path.join(ROOT, "scripts", "sources.json")
APP_NAME = "LegacyTG"
HOST_OS = platform.system()


def ensure_td_bridge():
    types_h = os.path.join(ROOT, "src/Core/Client/Bridge/TGNativeTypes.h")
    gen_py = os.path.join(ROOT, "scripts/gen_td_bridge.py")
    tl_path = os.path.join(ROOT, "tdlib/td/td/generate/scheme/td_api.tl")
    need = not os.path.exists(types_h)
    if not need:
        out_mtime = os.path.getmtime(types_h)
        for dep in (gen_py, tl_path):
            if os.path.exists(dep) and os.path.getmtime(dep) > out_mtime:
                need = True
                break
    if need:
        subprocess.run([sys.executable, gen_py], check=True)


def load_sources():
    ensure_td_bridge()
    with open(SOURCES_JSON, encoding="utf-8") as f:
        text = f.read()
    data = json.loads(text)
    # A category left out of the list still links and crashes at its first call.
    unlisted = sorted(
        rel
        for ext in ("m", "mm")
        for p in glob.glob(os.path.join(ROOT, "src/**/*." + ext), recursive=True)
        for rel in [os.path.relpath(p, ROOT)]
        if f'"{rel}"' not in text and not rel.startswith("src/Core/Client/Bridge/")
    )
    if unlisted:
        sys.exit("[-] Not in scripts/sources.json: " + ", ".join(unlisted))
    bridge_m = sorted(
        os.path.relpath(p, ROOT)
        for pat in ("src/Core/Client/Bridge/Dict/*.m", "src/Core/Client/Bridge/Pack/*.m")
        for p in glob.glob(os.path.join(ROOT, pat))
    )
    data["app"]["APP_SRC_M"] = list(data["app"]["APP_SRC_M"]) + bridge_m
    data["tests"]["CLIENT_OBJC_SRCS"] = list(data["tests"]["CLIENT_OBJC_SRCS"]) + bridge_m
    return data


def find_sdk():
    for name in ("iPhoneOS15.6.sdk", "iPhoneOS12.4.sdk", "iPhoneOS9.3.sdk"):
        p = os.path.join(DEPS_DIR, "sdks", name)
        if os.path.isdir(p):
            return p
    xcode_sdk = "/Applications/Xcode-beta.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk"
    if os.path.isdir(xcode_sdk):
        return xcode_sdk
    if HOST_OS == "Darwin":
        try:
            return subprocess.check_output(
                ["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], text=True
            ).strip()
        except Exception:
            pass
    sys.exit("[-] No iOS SDK found in build/deps/sdks/. Run: bash scripts/setup_sdk.sh")


def find_toolchain():
    """Return dict with cc, cxx, ld_flags, strip, lipo, ldid, host_cc."""
    tc_bin = os.path.join(DEPS_DIR, "toolchain", "bin")
    has_linux_tc = HOST_OS == "Linux" and os.path.isdir(tc_bin)

    if HOST_OS == "Darwin":
        xcode_bin = "/Applications/Xcode-beta.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin"
        clang = os.path.join(xcode_bin, "clang")
        clangxx = os.path.join(xcode_bin, "clang++")
        if not os.path.exists(clang):
            try:
                clang = subprocess.check_output(["xcrun", "-f", "clang"], text=True).strip()
                clangxx = subprocess.check_output(["xcrun", "-f", "clang++"], text=True).strip()
            except Exception:
                clang = shutil.which("clang") or "clang"
                clangxx = shutil.which("clang++") or "clang++"
        ld_flags = []
        strip_bin = shutil.which("strip") or "strip"
        lipo_bin = shutil.which("lipo") or "lipo"
        ldid_bin = shutil.which("ldid") or "ldid"
    else:
        clang = shutil.which("clang") or "clang"
        clangxx = shutil.which("clang++") or "clang++"
        if not has_linux_tc and not shutil.which("ld64"):
            sys.exit(
                "[-] Linux Mach-O toolchain missing in build/deps/toolchain/bin.\n"
                "    Run: bash scripts/linux_toolchain.sh"
            )
        ld_path = os.path.join(tc_bin, "ld64") if has_linux_tc else shutil.which("ld64")
        ld_flags = [f"-B{tc_bin}", f"-fuse-ld={ld_path}"] if has_linux_tc else [f"-fuse-ld={ld_path}"]
        strip_bin = os.path.join(tc_bin, "strip") if os.path.exists(os.path.join(tc_bin, "strip")) else "strip"
        lipo_bin = os.path.join(tc_bin, "lipo") if os.path.exists(os.path.join(tc_bin, "lipo")) else "lipo"
        ldid_bin = os.path.join(tc_bin, "ldid") if os.path.exists(os.path.join(tc_bin, "ldid")) else "ldid"

    ccache = shutil.which("ccache")
    cc = f"{ccache} {clang}" if ccache else clang
    cxx = f"{ccache} {clangxx}" if ccache else clangxx

    return {
        "cc": cc,
        "cxx": cxx,
        "clang": clang,
        "clangxx": clangxx,
        "ld_flags": ld_flags,
        "strip": strip_bin,
        "lipo": lipo_bin,
        "ldid": ldid_bin,
        "host_cc": shutil.which("cc") or clang,
    }


def ninja_escape(s):
    return s.replace("$", "$$").replace(" ", "$ ").replace(":", "$:")


def generate_ninja(dev=False):
    os.makedirs(BUILD_DIR, exist_ok=True)
    sdk_path = find_sdk()
    tc = find_toolchain()
    sources = load_sources()
    app_src = sources["app"]

    voip_cxx = app_src["VOIP_SRC_CXX"]
    voip_mm = app_src["VOIP_SRC_MM"]
    libtg_c = app_src["LIBTG_SRC_C"]
    libtg_cxx = app_src["LIBTG_SRC_CXX"]
    vendor_m = app_src["VENDOR_SRC_M"]
    vendor_c = app_src["VENDOR_SRC_C"]
    app_m = app_src["APP_SRC_M"]
    app_mm = app_src["APP_SRC_MM"]
    app_c = app_src["APP_SRC_C"]
    dev_m = set(app_src["DEV_SRC_M"])

    if not dev:
        app_m = [f for f in app_m if f not in dev_m]

    # Include paths
    src_dirs = []
    for dirpath, _, _ in os.walk(os.path.join(ROOT, "src")):
        src_dirs.append(f"-I{os.path.relpath(dirpath, ROOT)}")
    src_dirs.sort()

    includes = [
        "-Ivendor/include",
        "-Isrc/Compat",
        *src_dirs,
        "-Ithird_party",
        "-Ithird_party/nanosvg",
        "-Ithird_party/tlottie/include",
        "-Ithird_party/libvpx/include",
        "-Ithird_party/nestegg/include",
        "-Ithird_party/ogg",
        "-Ithird_party/ogg/ogg",
        "-Ithird_party/opus/include",
        "-Ithird_party/opus/include/opus",
        "-Ithird_party/opusenc",
        "-Ithird_party/opusfile",
        "-Ithird_party/qrcodegen",
        "-Ithird_party/brotli/c/include",
        "-Ithird_party/woff2/include",
        "-Ithird_party/woff2/src",
        "-Itdlib/td",
        "-Itdlib/include",
        "-Ibuild/deps/armv7/tdlib/include",
        "-Ibuild/arm64/tdlib/include",
        "-Ivendor/libs",
        "-Fvendor/libs",
    ]

    cxx_stdlib = "-stdlib=libc++"
    if not os.path.isdir(os.path.join(sdk_path, "usr/include/c++/v1")):
        xcode_cxx_inc = "/Applications/Xcode-beta.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk/usr/include/c++/v1"
        if os.path.isdir(xcode_cxx_inc):
            cxx_stdlib = f"-isystem {xcode_cxx_inc}"

    defines = ["-DTG_DEV=1"] if dev else []
    min_ios = "-miphoneos-version-min=6.0"
    common_warn = "-Wunguarded-availability -Wno-macro-redefined -Wno-incompatible-pointer-types -Wno-deprecated-declarations"
    voip_flags = "-DTGVOIP_NO_DSP -DWEBRTC_POSIX -DTGVOIP_USE_CUSTOM_CRYPTO -Ithird_party/libtgvoip -Wno-everything"

    def arch_target_flags(arch):
        if HOST_OS == "Darwin":
            return ["-arch", arch] + (["-mthumb"] if arch == "armv7" else [])
        if arch == "armv7":
            return ["-target", "armv7-apple-ios6.0", "-mthumb"]
        return ["-target", "arm64-apple-ios7.0"]

    dev_suffix = "-dev" if dev else ""
    log_hook = "-include src/Core/Platform/TGPerf.h"   # NSLog is TGLog there

    lines = [
        "# Auto-generated by scripts/build.py — do not edit manually.",
        "ninja_required_version = 1.5",
        "builddir = build/obj",
        "",
        f"cc = {tc['cc']}",
        f"cxx = {tc['cxx']}",
        f"host_cc = {tc['host_cc']}",
        f"sdk = {ninja_escape(sdk_path)}",
        f"py = {ninja_escape(sys.executable)}",
        f"dev_flag = {'--dev' if dev else ''}",
        "",
    ]

    for arch in ("armv7", "arm64"):
        tflags = " ".join(arch_target_flags(arch))
        extra_inc = "-Ibuild/deps/armv7/ffmpeg/include" if arch == "armv7" else ""
        cflags = (
            f"{tflags} -O2 -fstack-protector-strong -isysroot $sdk {min_ios} "
            f"{' '.join(includes)} {extra_inc} {' '.join(defines)} -fPIC "
            f"-MMD -MP {common_warn}"
        )
        cxxflags = f"{cflags} {cxx_stdlib} -std=c++17 -fno-use-cxa-atexit -fno-threadsafe-statics -Wno-error"
        voip_cxxflags = f"{cflags} {cxx_stdlib} -std=c++14 -fno-use-cxa-atexit -fno-threadsafe-statics -Wno-error {voip_flags}"

        lines += [
            f"cflags_{arch} = {cflags}",
            f"objcflags_{arch} = {cflags} -fobjc-arc",
            f"cxxflags_{arch} = {cxxflags}",
            f"voip_cxxflags_{arch} = {voip_cxxflags}",
            f"voip_mmflags_{arch} = {voip_cxxflags} -fobjc-arc",
            "",
            f"rule cc_{arch}",
            f"  command = $cc $cflags_{arch} -MF $out.d -c $in -o $out",
            f"  depfile = $out.d",
            f"  deps = gcc",
            f"  description = CC ({arch}) $in",
            "",
            f"rule objc_{arch}",
            f"  command = $cc $objcflags_{arch} {log_hook} -MF $out.d -c $in -o $out",
            f"  depfile = $out.d",
            f"  deps = gcc",
            f"  description = OBJC ({arch}) $in",
            "",
            f"rule cxx_{arch}",
            f"  command = $cxx $cxxflags_{arch} -MF $out.d -c $in -o $out",
            f"  depfile = $out.d",
            f"  deps = gcc",
            f"  description = CXX ({arch}) $in",
            "",
            f"rule objcxx_{arch}",
            f"  command = $cxx $cxxflags_{arch} -fobjc-arc {log_hook} -MF $out.d -c $in -o $out",
            f"  depfile = $out.d",
            f"  deps = gcc",
            f"  description = OBJCXX ({arch}) $in",
            "",
            f"rule voip_cxx_{arch}",
            f"  command = $cxx $voip_cxxflags_{arch} -MF $out.d -c $in -o $out",
            f"  depfile = $out.d",
            f"  deps = gcc",
            f"  description = VOIP CXX ({arch}) $in",
            "",
            f"rule voip_mm_{arch}",
            f"  command = $cxx $voip_mmflags_{arch} -MF $out.d -c $in -o $out",
            f"  depfile = $out.d",
            f"  deps = gcc",
            f"  description = VOIP MM ({arch}) $in",
            "",
        ]

    lines += [
        "rule host_cc",
        "  command = $host_cc -O2 -Wall -o $out $in",
        "  description = HOST CC $out",
        "",
        "rule gen_api_key",
        "  command = $py scripts/gen_api_key.py $in $out",
        "  description = GEN $out",
        "",
        "rule build_tlottie",
        "  command = bash scripts/build_tlottie.sh && touch $out",
        "  description = CARGO tlottie",
        "",
        "rule package_arch",
        "  command = $py -B scripts/build.py _package --arch $arch $dev_flag",
        "  description = PACKAGE $arch IPA",
        "",
        "rule package_fat",
        "  command = $py -B scripts/build.py _package --arch fat $dev_flag",
        "  description = PACKAGE universal IPA",
        "",
    ]

    # Tools & generated headers
    machofix_bin = "build/obj/tools/machofix"
    lines.append(f"build {machofix_bin}: host_cc tools/machofix.c")

    api_key_h = "vendor/include/tg_api_key.h"
    tg_config_h = os.path.join(ROOT, "vendor/include/tg_config.h")
    has_tg_config = os.path.exists(tg_config_h)
    if has_tg_config:
        lines.append(f"build {api_key_h}: gen_api_key vendor/include/tg_config.h | scripts/gen_api_key.py")

    tlottie_stamp = "build/obj/tlottie/.stamp"
    tlottie_deps = ["scripts/build_tlottie.sh", "third_party/tlottie/Cargo.toml", "third_party/tlottie/Cargo.lock", "third_party/tlottie/armv7-apple-ios6.json"]
    for dp, _, fns in os.walk(os.path.join(ROOT, "third_party/tlottie/src")):
        for fn in sorted(fns):
            if fn.endswith(".rs"):
                tlottie_deps.append(os.path.relpath(os.path.join(dp, fn), ROOT))
    lines.append(f"build {tlottie_stamp}: build_tlottie | {' '.join(tlottie_deps)}")
    lines.append("")

    # Object rules for both architectures
    arch_objs = {}
    for arch in ("armv7", "arm64"):
        obj_dir = f"build/obj/{arch}/obj{dev_suffix}"
        objs = []

        def emit_obj(src, rule):
            out = f"{obj_dir}/{os.path.splitext(src)[0]}.o"
            order_only = f" | {api_key_h}" if (has_tg_config and src == "src/Core/Client/TGClient.m") else ""
            lines.append(f"build {out}: {rule}_{arch} {src}{order_only}")
            objs.append(out)

        for s in libtg_c + app_c + vendor_c:
            emit_obj(s, "cc")
        for s in app_m + vendor_m:
            emit_obj(s, "objc")
        for s in libtg_cxx:
            emit_obj(s, "cxx")
        for s in voip_cxx:
            emit_obj(s, "voip_cxx")
        for s in voip_mm:
            emit_obj(s, "voip_mm")
        for s in app_mm:
            if s.startswith("third_party/libtgvoip/"):
                emit_obj(s, "voip_mm")
            else:
                emit_obj(s, "objcxx")

        arch_objs[arch] = objs
        lines.append("")

    # Package targets
    ipa_armv7 = f"build/out/{APP_NAME}-armv7{dev_suffix}.ipa"
    ipa_arm64 = f"build/out/{APP_NAME}-arm64{dev_suffix}.ipa"
    ipa_fat = f"build/out/{APP_NAME}.ipa"

    # The dylib is copied into the bundle at packaging: a rebuilt one with no
    # app change left the old one in, and the bridge structs no longer matched.
    tdjson = "build/deps/armv7/tdlib/lib/libtdjson.dylib"
    tdjson_dep = f" {tdjson}" if os.path.exists(os.path.join(ROOT, tdjson)) else ""
    # _package links with flags kept here, and on arm64 compiles the bridge from
    # TGNativeTypes.h: both have to repackage, or a flag change ships unlinked.
    pkg_dep = " scripts/build.py src/Core/Client/Bridge/TGNativeTypes.h"
    # copy_bundle_resources copies resources/ (Info.plist's version among them).
    for d, _, files in os.walk(os.path.join(ROOT, "resources")):
        for f in files:
            if not f.startswith("."):
                rel = os.path.relpath(os.path.join(d, f), ROOT)
                pkg_dep += " " + rel.replace("$", "$$").replace(" ", "$ ").replace(":", "$:")
    lines.append(f"build {ipa_armv7}: package_arch {' '.join(arch_objs['armv7'])} | {machofix_bin} {tlottie_stamp}{tdjson_dep}{pkg_dep}")
    lines.append("  arch = armv7")
    lines.append(f"build {ipa_arm64}: package_arch {' '.join(arch_objs['arm64'])} | {tlottie_stamp}{pkg_dep}")
    lines.append("  arch = arm64")
    lines.append(f"build {ipa_fat}: package_fat {ipa_armv7} {ipa_arm64}")
    lines.append("")
    lines.append(f"build ipa-armv7: phony {ipa_armv7}")
    lines.append(f"build ipa-arm64: phony {ipa_arm64}")
    lines.append(f"build ipa: phony {ipa_fat}")

    # Host test suite (macOS)
    if HOST_OS == "Darwin":
        t_src = sources["tests"]
        host_arch = platform.machine()
        try:
            mac_sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
        except Exception:
            mac_sdk = ""
        openssl = "/opt/homebrew/opt/openssl@3"
        try:
            vpx_prefix = subprocess.check_output(["brew", "--prefix", "libvpx"], text=True).strip()
        except Exception:
            vpx_prefix = "/opt/homebrew/opt/libvpx"
        try:
            opus_prefix = subprocess.check_output(["pkg-config", "--variable=prefix", "opus"], text=True).strip()
        except Exception:
            opus_prefix = "/opt/homebrew/opt/opus"

        test_cflags = " ".join([
            f"-arch {host_arch}",
            f"-isysroot {mac_sdk}" if mac_sdk else "",
            f"-I{openssl}/include",
            "-Itests/shim", "-Ivendor/include", "-Isrc/Compat",
            *src_dirs,
            "-Ithird_party", "-Ithird_party/qrcodegen", "-Ithird_party/nanosvg",
            "-Ithird_party/brotli/c/include", "-Ithird_party/woff2/include", "-Ithird_party/woff2/src",
            "-Ithird_party/tlottie/include", "-Ivendor/libs", "-Ithird_party/libtgvoip",
            "-Itests", "-Ithird_party/libvpx/include",
            f"-I{opus_prefix}/include", f"-I{opus_prefix}/include/opus",
            "-fobjc-arc", "-fmodules",
            "-Wno-objc-protocol-method-implementation", "-Wno-incomplete-implementation",
            "-Wno-objc-property-implementation", "-Wno-deprecated-declarations",
            "-O0 -g -DDEBUG=1 -DTG_DEV=1",
        ])
        test_ldflags = " ".join([
            f"-isysroot {mac_sdk}" if mac_sdk else "",
            f"-L{openssl}/lib", f"-L{opus_prefix}/lib", "-L/opt/homebrew/opt/webp/lib",
            "-lcrypto -lssl -lopus -lwebp", f"{vpx_prefix}/lib/libvpx.a",
            "-lz -lsqlite3 -lc++",
            "-framework Foundation -framework AppKit -framework VideoToolbox",
        ])

        lines += [
            "",
            f"test_clang = {tc['clang']}",
            f"test_cflags = {test_cflags}",
            f"test_ldflags = {test_ldflags}",
            "rule test_cc",
            "  command = $test_clang $test_cflags -MMD -MP -MF $out.d -c $in -o $out",
            "  depfile = $out.d",
            "  deps = gcc",
            "  description = TEST CC $in",
            "rule test_cxx",
            f"  command = {tc['cxx']} -std=c++17 -fno-exceptions -fno-rtti -arch {host_arch} "
            + (f"-isysroot {mac_sdk} " if mac_sdk else "")
            + " ".join(src_dirs)
            + " -Ithird_party -Ithird_party/brotli/c/include -Ithird_party/woff2/include -Ithird_party/woff2/src"
            + " -O0 -g -DDEBUG=1 -DTG_DEV=1 -MMD -MP -MF $out.d -c $in -o $out",
            "  depfile = $out.d",
            "  deps = gcc",
            "  description = TEST CXX $in",
            "rule test_link",
            "  command = $test_clang $test_cflags $in $test_ldflags -o $out",
            "  description = TEST LINK $out",
            "rule test_link_bench",
            f"  command = $test_clang $test_cflags -I{opus_prefix}/include/opus $in $test_ldflags -L{opus_prefix}/lib -lopus -o $out",
            "  description = TEST LINK $out",
            "rule test_link_official_sim",
            f"  command = $test_clang -std=c++14 -arch {host_arch} "
            + (f"-isysroot {mac_sdk} " if mac_sdk else "")
            + f"-DTGVOIP_USE_CALLBACK_AUDIO_IO -DTGVOIP_NO_DSP -DTGVOIP_NO_AEC -DWEBRTC_POSIX "
            + f"-Ithird_party/libtgvoip -I{openssl}/include -I{opus_prefix}/include -I{opus_prefix}/include/opus "
            + f"-L{openssl}/lib -L{opus_prefix}/lib -lcrypto -lssl -lopus -lc++ "
            + "-framework Foundation -framework CoreAudio -framework AudioToolbox $in -o $out",
            "  description = TEST LINK $out",
            "",
        ]

        test_obj_dir = "build/obj/tests/obj"
        emitted_test_objs = {}

        def emit_test_obj(src):
            out = f"{test_obj_dir}/{os.path.splitext(src)[0]}.o"
            if out not in emitted_test_objs:
                order_only = f" | {api_key_h}" if (has_tg_config and src == "src/Core/Client/TGClient.m") else ""
                rule = "test_cxx" if src.endswith((".cc", ".cpp")) else "test_cc"
                lines.append(f"build {out}: {rule} {src}{order_only}")
                emitted_test_objs[out] = True
            return out

        main_test_srcs = t_src["C_SRCS"] + t_src["OBJC_SRCS"] + t_src["TEST_HELPER_SRCS"] + ["tests/main.m"]
        main_test_objs = [emit_test_obj(s) for s in main_test_srcs]
        client_test_srcs = t_src["CLIENT_OBJC_SRCS"] + t_src["CLIENT_HELPER_SRCS"] + ["tests/main_client.mm"]
        client_test_objs = [emit_test_obj(s) for s in client_test_srcs]
        corekit_objs = [emit_test_obj(s) for s in (t_src["CLIENT_OBJC_SRCS"] + t_src["CLIENT_HELPER_SRCS"] + ["tools/corekit/main.m"])]
        bench_objs = [emit_test_obj(s) for s in list(dict.fromkeys(t_src["C_SRCS"] + ["src/CallEngine/Media/TGCallPlayout.c"] + t_src["OBJC_SRCS"] + t_src["TEST_HELPER_SRCS"] + ["tests/call_bench.mm"]))]
        sim_objs = [emit_test_obj(s) for s in (t_src["C_SRCS"] + t_src["OBJC_SRCS"] + t_src["TEST_HELPER_SRCS"] + ["tests/call_sim.mm"])]

        tlottie_host = "build/deps/host/libtlottie.a"
        lines.append(f"build {tlottie_host}: phony {tlottie_stamp}")
        lines.append(f"build build/obj/tests/tests: test_link {' '.join(main_test_objs)} | {' '.join(t_src['TEST_SRCS'])} tests/TGTestRunner.h tests/TGCallTestHelpers.h")
        lines.append(f"build build/obj/tests/client_tests: test_link {' '.join(client_test_objs)} {tlottie_host} | {' '.join(t_src['CLIENT_TEST_SRCS'])} tests/TGTestRunner.h")
        lines.append(f"build build/obj/tests/corekit: test_link {' '.join(corekit_objs)} {tlottie_host}")
        lines.append(f"build build/obj/tests/call_bench: test_link_bench {' '.join(bench_objs)}")
        lines.append(f"build build/obj/tests/call_sim: test_link {' '.join(sim_objs)}")
        lines.append(f"build build/obj/tests/official_tgvoip_sim: test_link_official_sim {' '.join(t_src['LIBTGVOIP_SRCS'])} tests/official_tgvoip_sim.mm")
        lines.append("build test-build: phony build/obj/tests/tests build/obj/tests/client_tests")
        lines.append("build bench: phony build/obj/tests/call_bench")
        lines.append("build sim: phony build/obj/tests/call_sim")
        lines.append("build corekit: phony build/obj/tests/corekit")

    lines.append("default ipa")

    ninja_path = os.path.join(OBJ_DIR, "build.ninja")
    os.makedirs(OBJ_DIR, exist_ok=True)
    with open(ninja_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    return ninja_path


def copy_bundle_resources(app_dir, dev=False):
    """Copy Info.plist, fonts, sounds, strings, themes, images into .app."""
    res_dir = os.path.join(ROOT, "resources")
    info_dst = os.path.join(app_dir, "Info.plist")
    shutil.copy2(os.path.join(res_dir, "Info.plist"), info_dst)

    if dev:
        with open(info_dst, "rb") as f:
            pl = plistlib.load(f)
        pl["CFBundleURLTypes"].append(
            {
                "CFBundleURLName": "org.legacy.itg.devrun",
                "CFBundleURLSchemes": ["legacytg", "itglegacy"],
            }
        )
        with open(info_dst, "wb") as f:
            plistlib.dump(pl, f)

    def copy_glob(subdir, suffix):
        d = os.path.join(res_dir, subdir)
        if not os.path.isdir(d):
            return
        for fn in os.listdir(d):
            if fn.endswith(suffix):
                shutil.copy2(os.path.join(d, fn), os.path.join(app_dir, fn))

    copy_glob("fonts", ".ttf")
    copy_glob("fonts", ".map")
    copy_glob("sounds", ".mp3")
    copy_glob("sounds", ".wav")
    copy_glob("strings", ".plist")
    copy_glob("certs", ".pem")
    copy_glob("", ".tgios-theme")

    img_dir = os.path.join(res_dir, "images")
    if os.path.isdir(img_dir):
        for fn in os.listdir(img_dir):
            src = os.path.join(img_dir, fn)
            dst = os.path.join(app_dir, fn)
            if os.path.isdir(src):
                shutil.copytree(src, dst, dirs_exist_ok=True)
            else:
                shutil.copy2(src, dst)

    if not dev:
        for dev_asset in ("avatar-durov.jpg", "avatar-bot.jpg"):
            p = os.path.join(app_dir, dev_asset)
            if os.path.exists(p):
                os.remove(p)


def check_dylib_layout(dylib):
    """A dylib built from another bridge layout segfaults on the first update;
    TGTransport refuses it at start, this stops it reaching the phone at all."""
    types_h = os.path.join(ROOT, "src/Core/Client/Bridge/TGNativeTypes.h")
    m = re.search(r"#define TG_NATIVE_LAYOUT_HASH (0x[0-9a-f]+u)", open(types_h).read())
    if not m:
        sys.exit("[-] no TG_NATIVE_LAYOUT_HASH in TGNativeTypes.h: run scripts/gen_td_bridge.py")
    if f"tg-bridge-layout:{m.group(1)}".encode() not in open(dylib, "rb").read():
        sys.exit(f"[-] {dylib} was built from another bridge layout than {m.group(1)}: "
                 "run scripts/build_tdlib_dylib.sh --install")


def zip_ipa(app_dir, out_ipa):
    os.makedirs(os.path.dirname(out_ipa), exist_ok=True)
    if os.path.exists(out_ipa):
        os.remove(out_ipa)
    app_name = os.path.basename(app_dir)
    with zipfile.ZipFile(out_ipa, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for dp, dirs, files in os.walk(app_dir):
            dirs.sort()
            files.sort()
            for fn in files:
                full = os.path.join(dp, fn)
                rel = os.path.relpath(full, app_dir)
                arc = os.path.join("Payload", app_name, rel)
                info = zipfile.ZipInfo.from_file(full, arc)
                st = os.stat(full)
                info.external_attr = (st.st_mode & 0xFFFF) << 16
                with open(full, "rb") as src_f:
                    zf.writestr(info, src_f.read(), compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)


def sign_binary(tc, app_dir, bin_path):
    xcent = os.path.join(ROOT, "resources", "LegacyTG-jailbreak.xcent")
    subprocess.run([tc["ldid"], f"-S{xcent}", bin_path], check=True)


def package_arch(arch, dev=False):
    tc = find_toolchain()
    sdk_path = find_sdk()
    dev_suffix = "-dev" if dev else ""
    app_src = load_sources()["app"]

    # Collect object paths in the exact same order
    voip_cxx = app_src["VOIP_SRC_CXX"]
    voip_mm = app_src["VOIP_SRC_MM"]
    libtg_c = app_src["LIBTG_SRC_C"]
    libtg_cxx = app_src["LIBTG_SRC_CXX"]
    vendor_m = app_src["VENDOR_SRC_M"]
    vendor_c = app_src["VENDOR_SRC_C"]
    app_m = app_src["APP_SRC_M"]
    app_mm = app_src["APP_SRC_MM"]
    app_c = app_src["APP_SRC_C"]
    dev_m = set(app_src["DEV_SRC_M"])
    if not dev:
        app_m = [f for f in app_m if f not in dev_m]

    obj_dir = os.path.join(OBJ_DIR, arch, f"obj{dev_suffix}")
    all_srcs = libtg_c + libtg_cxx + app_m + app_mm + app_c + vendor_m + vendor_c + voip_cxx + voip_mm
    objs = [os.path.join(obj_dir, f"{os.path.splitext(s)[0]}.o") for s in all_srcs]

    app_dir = os.path.join(OBJ_DIR, arch, f"app{dev_suffix}", f"{APP_NAME}.app")
    if os.path.exists(app_dir):
        shutil.rmtree(app_dir)
    os.makedirs(app_dir, exist_ok=True)
    bin_path = os.path.join(app_dir, APP_NAME)

    frameworks = [
        "UIKit", "Accelerate", "Foundation", "QuickLook", "SystemConfiguration",
        "CoreGraphics", "QuartzCore", "MediaPlayer", "AVFoundation", "AudioToolbox",
        "CoreMedia", "CoreVideo", "AddressBook", "AddressBookUI", "MobileCoreServices",
        "CoreLocation", "MapKit", "CoreTelephony", "CoreImage", "CoreText",
        "AssetsLibrary", "ImageIO", "Security", "OpenGLES", "VideoToolbox", "CoreMotion",
    ]
    fw_flags = []
    for fw in frameworks:
        fw_flags += ["-framework", fw]

    deps_libs = ["-lopus", "-lvpx", "-lstdc++", "-lz", "-lcrypto", "-ltlottie", "-lsqlite3"]
    target_flags = (
        ["-arch", arch]
        if HOST_OS == "Darwin"
        else (["-target", "armv7-apple-ios6.0"] if arch == "armv7" else ["-target", "arm64-apple-ios7.0"])
    )

    if arch == "armv7":
        link_cmd = [
            tc["clang"],
            *target_flags,
            *tc["ld_flags"],
            "-isysroot", sdk_path,
            "-miphoneos-version-min=6.0",
            "-Wl,-dead_strip", "-ObjC", "-Wl,-pagezero_size,0x1000", "-Wl,-pie",
            f"-L{DEPS_DIR}/armv7/libs",
            f"-L{DEPS_DIR}/armv7/tdlib/lib",
            f"-L{ROOT}/third_party/opus/lib",
            *objs,
            *fw_flags,
            f"-F{ROOT}/vendor/libs", "-framework", "WebP",
            f"{DEPS_DIR}/armv7/ffmpeg/lib/libavformat.a",
            f"{DEPS_DIR}/armv7/ffmpeg/lib/libavcodec.a",
            f"{DEPS_DIR}/armv7/ffmpeg/lib/libavutil.a",
            *deps_libs,
            f"-L{DEPS_DIR}/armv7/openssl", "-lssl",
            "-o", bin_path,
        ]
    else:
        bridge_o = os.path.join(obj_dir, "src/Core/Client/Bridge/TGNativeBridge.o")
        os.makedirs(os.path.dirname(bridge_o), exist_ok=True)
        bridge_src = os.path.join(ROOT, "src/Core/Client/Bridge/TGNativeBridge.cpp")
        bridge_inc = os.path.join(ROOT, "src/Core/Client/Bridge/TGNativePack.inc")
        # TGNativeTypes.h carries TG_NATIVE_LAYOUT_HASH; a stale object would refuse its own app.
        bridge_types = os.path.join(ROOT, "src/Core/Client/Bridge/TGNativeTypes.h")
        if (
            not os.path.exists(bridge_o)
            or os.path.getmtime(bridge_types) > os.path.getmtime(bridge_o)
            or os.path.getmtime(bridge_src) > os.path.getmtime(bridge_o)
            or (os.path.exists(bridge_inc) and os.path.getmtime(bridge_inc) > os.path.getmtime(bridge_o))
        ):
            cxx_cmd = [
                tc["clangxx"],
                *target_flags,
                *tc["ld_flags"],
                "-std=c++17", "-Os", "-DNDEBUG", "-Wno-error",
                "-isysroot", sdk_path,
                "-miphoneos-version-min=6.0",
                f"-I{ROOT}/tdlib/td",
                f"-I{ROOT}/tdlib/td/td/generate/auto",
                f"-I{ROOT}/tdlib/td/tdutils",
                f"-I{ROOT}/tdlib/td/tdtl",
                f"-I{ROOT}/src/Core/Client/Bridge",
                f"-I{DEPS_DIR}/tdlib/include/td/telegram",
                f"-I{ROOT}/src/Core/Client",
                "-c", bridge_src, "-o", bridge_o,
            ]
            subprocess.run(cxx_cmd, check=True)
        tdlib_keep = [
            "-Wl,-u,_td_json_client_create",
            "-Wl,-u,_td_json_client_send",
            "-Wl,-u,_td_json_client_receive",
            "-Wl,-u,_td_json_client_execute",
            "-Wl,-u,_td_json_client_destroy",
            "-Wl,-u,_tg_td_create_client_id",
            "-Wl,-u,_tg_td_send",
            "-Wl,-u,_tg_td_receive",
            "-Wl,-u,_tg_td_execute",
            "-Wl,-u,_tg_td_event_free",
            "-Wl,-u,_tg_td_set_log_verbosity",
            "-Wl,-u,_tg_td_layout_hash",
        ]
        tdlib_libs = [
            "-ltdjson_static", "-ltdjson_private", "-ltdclient", "-ltdcore",
            "-ltdapi", "-ltddb", "-ltdactor", "-ltdnet", "-ltdmtproto", "-ltdsqlite",
            "-ltde2e", "-ltdutils", "-ltdtl", "-lssl",
        ]
        link_cmd = [
            tc["clang"],
            *target_flags,
            *tc["ld_flags"],
            "-isysroot", sdk_path,
            "-miphoneos-version-min=6.0",
            "-Wl,-dead_strip",
            f"-L{DEPS_DIR}/arm64/libs",
            f"-L{DEPS_DIR}/arm64/tdlib64",
            f"-L{ROOT}/third_party/opus/lib",
            *objs,
            bridge_o,
            *fw_flags,
            f"-L{DEPS_DIR}/arm64/libs", "-lwebp",
            *tdlib_keep, *tdlib_libs,
            *deps_libs,
            "-o", bin_path,
        ]

    subprocess.run(link_cmd, check=True)
    # bench_report.py names our methods from this copy; strip -x drops them all.
    # Not for a phone: machofix comes later, and without it armv7 dies in +load.
    if dev:
        shutil.copy2(bin_path, os.path.join(os.path.dirname(app_dir), f"{APP_NAME}.unstripped"))
    subprocess.run([tc["strip"], "-x", bin_path], check=True)
    copy_bundle_resources(app_dir, dev=dev)

    if arch == "armv7":
        dylib = os.path.join(DEPS_DIR, "armv7/tdlib/lib/libtdjson.dylib")
        if os.path.exists(dylib):
            check_dylib_layout(dylib)
            shutil.copy2(dylib, os.path.join(app_dir, "libtdjson.dylib"))
        else:
            print("[!] no libtdjson.dylib - run scripts/build_tdlib_dylib.sh")
        subprocess.run([os.path.join(OBJ_DIR, "tools/machofix"), bin_path], check=True)

    sign_binary(tc, app_dir, bin_path)
    out_ipa = os.path.join(OUT_DIR, f"{APP_NAME}-{arch}{dev_suffix}.ipa")
    zip_ipa(app_dir, out_ipa)
    print(f"[+] Built {out_ipa}")


def package_fat(dev=False):
    tc = find_toolchain()
    dev_suffix = "-dev" if dev else ""
    fat_root = os.path.join(OBJ_DIR, "fat_app")
    fat_app = os.path.join(fat_root, f"{APP_NAME}.app")
    if os.path.exists(fat_root):
        shutil.rmtree(fat_root)

    arm64_app = os.path.join(OBJ_DIR, "arm64", f"app{dev_suffix}", f"{APP_NAME}.app")
    armv7_app = os.path.join(OBJ_DIR, "armv7", f"app{dev_suffix}", f"{APP_NAME}.app")
    shutil.copytree(arm64_app, fat_app)

    fat_bin = os.path.join(fat_app, APP_NAME)
    subprocess.run(
        [
            tc["lipo"], "-create",
            os.path.join(armv7_app, APP_NAME),
            os.path.join(arm64_app, APP_NAME),
            "-output", fat_bin,
        ],
        check=True,
    )
    dylib = os.path.join(armv7_app, "libtdjson.dylib")
    if os.path.exists(dylib):
        shutil.copy2(dylib, os.path.join(fat_app, "libtdjson.dylib"))

    sign_binary(tc, fat_app, fat_bin)
    out_ipa = os.path.join(OUT_DIR, f"{APP_NAME}.ipa")
    zip_ipa(fat_app, out_ipa)
    shutil.rmtree(fat_root)
    print(f"[+] Built universal {out_ipa}")


def ensure_arm64_openssl(sdk_path):
    """Build arm64 OpenSSL 1.1.1w into build/deps/arm64/libs and fat build/deps/libs."""
    out_dir = os.path.join(DEPS_DIR, "arm64", "libs")
    fat_dir = os.path.join(DEPS_DIR, "libs")
    if os.path.exists(os.path.join(out_dir, "libcrypto.a")) and os.path.exists(os.path.join(fat_dir, "libcrypto.a")):
        return
    if HOST_OS != "Darwin":
        sys.exit(
            "[-] Missing build/deps/arm64/libs/libcrypto.a. "
            "Prebuilt OpenSSL archives are required on Linux for arm64."
        )
    tarball = os.path.join(DEPS_DIR, "src", "openssl-src", "openssl-1.1.1w.tar.gz")
    if not os.path.exists(tarball):
        subprocess.run(["bash", os.path.join(ROOT, "scripts/build_openssl.sh")], check=True)
    work = os.path.join(DEPS_DIR, "src", "openssl-arm64-src")
    os.makedirs(work, exist_ok=True)
    os.makedirs(out_dir, exist_ok=True)
    os.makedirs(fat_dir, exist_ok=True)
    src = os.path.join(work, "openssl-1.1.1w")
    if os.path.exists(src):
        shutil.rmtree(src)
    subprocess.run(["tar", "-xzf", tarball, "-C", work], check=True)
    jobs = str(os.cpu_count() or 4)
    env = dict(os.environ, CC=f"xcrun clang -isysroot {sdk_path}")
    subprocess.run(
        ["./Configure", "ios64-xcrun", "no-shared", "no-tests", "no-dso",
         "no-engine", "no-comp", "no-async", "no-hw", f"--prefix={out_dir}"],
        cwd=src, env=env, check=True,
    )
    subprocess.run(["make", f"-j{jobs}", "build_libs"], cwd=src, check=True)
    for lib in ("libcrypto.a", "libssl.a"):
        shutil.copy2(os.path.join(src, lib), os.path.join(out_dir, lib))
        subprocess.run(
            ["lipo", "-create",
             os.path.join(DEPS_DIR, "armv7/openssl", lib),
             os.path.join(out_dir, lib),
             "-output", os.path.join(fat_dir, lib)],
            check=True,
        )
    shutil.rmtree(work, ignore_errors=True)


def ensure_deps(target):
    """Build any missing third-party libraries required by the requested target."""
    if target not in ("ipa", "ipa-armv7", "ipa-arm64", "deb"):
        return
    archs = ("armv7", "arm64") if target in ("ipa", "deb") else (target.replace("ipa-", ""),)

    # Ensure SDKs exist
    sdk_path = find_sdk()

    if "armv7" in archs:
        if not os.path.exists(os.path.join(DEPS_DIR, "armv7/libs/libvpx.a")):
            print("[+] Missing armv7 libvpx -> running scripts/build_libvpx.sh")
            subprocess.run(["bash", os.path.join(ROOT, "scripts/build_libvpx.sh")], check=True)
        if not os.path.exists(os.path.join(DEPS_DIR, "armv7/ffmpeg/lib/libavcodec.a")):
            print("[+] Missing armv7 ffmpeg -> running scripts/build_ffmpeg.sh")
            subprocess.run(["bash", os.path.join(ROOT, "scripts/build_ffmpeg.sh")], check=True)
        if not os.path.exists(os.path.join(DEPS_DIR, "armv7/openssl/libcrypto.a")):
            print("[+] Missing armv7 openssl -> running scripts/build_openssl.sh")
            subprocess.run(["bash", os.path.join(ROOT, "scripts/build_openssl.sh")], check=True)
        if not os.path.exists(os.path.join(DEPS_DIR, "armv7/tdlib/lib/libtdjson.dylib")):
            print("[+] Missing armv7 libtdjson.dylib -> running scripts/build_tdlib_dylib.sh")
            machofix_bin = os.path.join(OBJ_DIR, "tools/machofix")
            if not os.path.exists(machofix_bin):
                os.makedirs(os.path.dirname(machofix_bin), exist_ok=True)
                subprocess.run(["cc", "-O2", "-Wall", "-o", machofix_bin, os.path.join(ROOT, "tools/machofix.c")], check=True)
            subprocess.run(["bash", os.path.join(ROOT, "scripts/build_tdlib_dylib.sh"), "--install"], check=True)

    if "arm64" in archs:
        if not os.path.exists(os.path.join(DEPS_DIR, "arm64/libs/libvpx.a")):
            print("[+] Missing arm64 libvpx -> running scripts/build_libvpx.sh")
            subprocess.run(["bash", os.path.join(ROOT, "scripts/build_libvpx.sh")], check=True)
        if not os.path.exists(os.path.join(DEPS_DIR, "arm64/libs/libcrypto.a")):
            print("[+] Missing arm64 openssl -> building OpenSSL 1.1.1w for arm64")
            ensure_arm64_openssl(sdk_path)
        if not os.path.exists(os.path.join(DEPS_DIR, "arm64/tdlib64/libtdcore.a")) or not os.path.exists(os.path.join(DEPS_DIR, "arm64/libs/libwebp.a")):
            if not os.path.exists(os.path.join(DEPS_DIR, "tdlib/lib/libtdcore.a")):
                print("[+] Missing TDLib static libs -> running scripts/build_tdlib.sh")
                subprocess.run(["bash", os.path.join(ROOT, "scripts/build_tdlib.sh")], check=True)
            print("[+] Repacking arm64 TDLib & WebP -> running scripts/repack_arm64_libs.sh")
            subprocess.run(["bash", os.path.join(ROOT, "scripts/repack_arm64_libs.sh")], check=True)


def clean():
    if os.path.exists(OBJ_DIR):
        shutil.rmtree(OBJ_DIR)
    print("[+] Cleaned build/obj (kept build/deps, build/out, build/logs)")


def run_tests(ninja_path, jobs=0):
    if HOST_OS != "Darwin":
        subprocess.run([sys.executable, os.path.join(ROOT, "scripts/linux_test.py")], check=True)
        return

    lints = [
        ("Design token lint", "scripts/lint_tokens.sh"),
        ("File size lint", "scripts/lint_size.sh"),
        ("Screen ownership lint", "scripts/lint_screens.sh"),
        ("UI controls lint", "scripts/lint_controls.sh"),
        ("UI presentation lint", "scripts/lint_presentation.sh"),
        ("Layer direction lint", "scripts/lint_layers.sh"),
        ("Declared-not-implemented lint", "scripts/lint_methods.sh"),
        ("iOS 6 hazard lint", "scripts/lint_ios6.sh"),
        ("Unread TDLib field lint", "scripts/lint_fields.sh"),
        ("TDLib union kind lint", "scripts/lint_kinds.sh"),
        ("Pre-authentication request lint", "scripts/lint_preauth.sh"),
        ("TDLib type lint", "scripts/lint_tdtypes.sh"),
        ("TDLib status coverage lint", "scripts/lint_tdstatus.sh"),
    ]
    for title, script in lints:
        print(f"\n════════ {title} ════════")
        subprocess.run(["sh", os.path.join(ROOT, script)], check=True)

    cmd = ["ninja", "-f", ninja_path]
    if jobs > 0:
        cmd += ["-j", str(jobs)]
    cmd.append("test-build")
    subprocess.run(cmd, check=True)

    print("\n════════ Running call stack tests ════════")
    subprocess.run([os.path.join(OBJ_DIR, "tests/tests")], check=True)
    print("\n════════ Running TGClient regression tests ════════")
    subprocess.run([os.path.join(OBJ_DIR, "tests/client_tests")], check=True)


def main():
    parser = argparse.ArgumentParser(description="LegacyTG Ninja build orchestrator")
    parser.add_argument(
        "target", nargs="?", default="ipa",
        choices=["ipa", "ipa-armv7", "ipa-arm64", "deb", "test", "test-build", "bench", "sim", "corekit", "clean", "_package"],
    )
    parser.add_argument("--dev", action="store_true", help="Enable TG_DEV=1 and dev URL schemes")
    parser.add_argument("--gen-only", action="store_true", help="Only generate build/build.ninja")
    parser.add_argument("--compdb", action="store_true", help="Also emit compile_commands.json")
    parser.add_argument("-j", "--jobs", type=int, default=0, help="Parallel ninja jobs")
    parser.add_argument("--arch", choices=["armv7", "arm64", "fat"], help=argparse.SUPPRESS)
    args = parser.parse_args()

    dev = args.dev or os.environ.get("DEV") == "1"

    if args.target == "_package":
        if args.arch == "fat":
            package_fat(dev=dev)
        else:
            package_arch(args.arch, dev=dev)
        return

    if args.target == "clean":
        clean()
        return

    os.chdir(ROOT)
    if not args.gen_only:
        ensure_deps(args.target)
    ninja_path = generate_ninja(dev=dev)
    if args.compdb:
        cc_json = subprocess.check_output(["ninja", "-f", ninja_path, "-t", "compdb"], text=True)
        with open(os.path.join(ROOT, "compile_commands.json"), "w", encoding="utf-8") as f:
            f.write(cc_json)
        print("[+] Wrote compile_commands.json")

    if args.gen_only:
        print(f"[+] Generated {ninja_path}")
        return

    if args.target == "test":
        run_tests(ninja_path, jobs=args.jobs)
        return

    ninja_target = "ipa" if args.target == "deb" else args.target
    cmd = ["ninja", "-f", ninja_path]
    if args.jobs > 0:
        cmd += ["-j", str(args.jobs)]
    cmd.append(ninja_target)
    subprocess.run(cmd, check=True)

    if args.target == "deb":
        subprocess.run(["bash", os.path.join(ROOT, "scripts/build_deb.sh")], check=True)
    elif args.target == "sim":
        subprocess.run([os.path.join(OBJ_DIR, "tests/call_sim")], check=True)
    elif args.target == "corekit":
        subprocess.run([os.path.join(OBJ_DIR, "tests/corekit")], check=True)


if __name__ == "__main__":
    main()
