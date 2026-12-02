#!/usr/bin/env python3
"""Build and consume a verified, relocatable iOS Madeira native runtime kit."""
import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parents[1]
REVISION = os.environ.get("IDECK_MADEIRA_REV", "c2c1b03a9e36ef986c980b9eae3c14d05a372db1")
WINE_VERSION = "11.4"
D3D12_FRONTEND = "arm64ec-windows/madeira_d3d12.dll"
D3D12_LOADER = "arm64ec-windows/d3d12.dll"
D3D12_CORE = "arm64ec-windows/d3d12core.dll"
# Prebuilt kits must contain the compiled ARM64EC Mach slow-context fix.
# Hash the EXACT native overlay. A previous binary with the same upstream
# Madeira commit cannot be mistaken for a patched native runtime.
ARM64EC_CONTEXT_PATCH_SHA256 = hashlib.sha256(
    (Path(__file__).resolve().parents[1] /
     "patches/madeira-arm64ec-mach-context-return.patch").read_bytes()
).hexdigest()
# Cached ARM64-native FEX bridges must contain the host feature probe too.
ARM_HOST_FEATURE_PATCH_SHA256 = hashlib.sha256(
    (Path(__file__).resolve().parents[1] /
     "patches/madeira-arm-host-feature-probe.patch").read_bytes()
).hexdigest()
EARLY_JIT_PATCH_SHA256 = hashlib.sha256(
    (ROOT / "patches/madeira-jit-early-hole.patch").read_bytes() +
    (ROOT / "patches/madeira-fault-diagnostics.patch").read_bytes() +
    # A kit without the ARM64 CPU area fix is not interchangeable either.
    (ROOT / "patches/madeira-arm64-cpu-area.patch").read_bytes() +
    # Nor is one that still clobbers live JIT slots on unaligned rewrites.
    (ROOT / "patches/madeira-unaligned-live-neighbour.patch").read_bytes() +
    (ROOT / "patches/madeira-arm64-importer-native-bind.patch").read_bytes() +
    (ROOT / "patches/madeira-arm64-importer-syscall-bind.patch").read_bytes() +
    (ROOT / "patches/wine-opengl-winios.patch").read_bytes() +
    (ROOT / "patches/madeira-arm64-getprocaddress-native.patch").read_bytes() +
    (ROOT / "patches/madeira-jit-alias-lifecycle.patch").read_bytes() +
    (ROOT / "scripts/apply_madeira_relink_cache.py").read_bytes() +
    (ROOT / "scripts/apply_madeira_runtime_root.py").read_bytes() +
    (ROOT / "scripts/apply_madeira_steam_identity.py").read_bytes() +
    (ROOT / "patches/madeira-mscoree-fusion-negative-cache.patch").read_bytes() +
    (ROOT / "patches/dxmt-ios-cache-sync-reuse.patch").read_bytes() +
    (ROOT / "patches/madeira-arm64-importer-ret-bind.patch").read_bytes() +
    (ROOT / "patches/madeira-iat-life-pe32-skip.patch").read_bytes()
).hexdigest()
REPEAT_WINE_SESSION_PATCH_SHA256 = hashlib.sha256(
    (Path(__file__).resolve().parents[1] / "patches/madeira-repeat-wine-sessions.patch").read_bytes()
).hexdigest()
# A native kit compiled before the new PE DirectComposition backport is not
# interchangeable with one containing the corrected composition swapchains.
DCOMP_BACKPORT_SHA256 = hashlib.sha256(
    (ROOT / "build/dcomp/dcomp.c").read_bytes() +
    (ROOT / "build/dcomp/dcomp.def").read_bytes()
).hexdigest()
LUAJIT_BACKPORT_SHA256 = hashlib.sha256(
    (ROOT / "build/wineserver/luajit_compat.c").read_bytes() +
    (ROOT / "scripts/apply_madeira_luajit_backport.py").read_bytes()
).hexdigest()
ARM_HOST_PROFILE_MARKER = b"ARMv8.4-A user-mode feature set"


def has_arm_host_feature_probe(path: Path) -> bool:
    if not path.is_file():
        return False
    tail = b""
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            if ARM_HOST_PROFILE_MARKER in tail + block:
                return True
            tail = block[-(len(ARM_HOST_PROFILE_MARKER) - 1):]
    return False


ARCHIVES = (
    "libideck_madeira_upstream_bridges.a",
    "libFEXCore.a",
    "libFEXCore_Base.a",
    "libJemallocLibs.a",
    "libfmt.a",
    "libcephes_128bit.a",
    "libxxhash.a",
    "libsoftfloat_3e.a",
    "libwineserver.a",
    "libntdll_unix.a",
    "libwin32u_unix.a",
    "libdxmt_combined.a",
    "libgnutls.a",
    "libhogweed.a",
    "libnettle.a",
    "libgmp.a",
    "libavformat.a",
    "libavcodec.a",
    "libswresample.a",
    "libavutil.a",
)
FRAMEWORKS = (
    "Metal", "MetalFX", "QuartzCore", "AVFoundation", "AudioToolbox",
    "VideoToolbox", "CoreMedia", "CoreVideo", "CoreFoundation", "IOKit",
    "ImageIO", "GameController", "CoreHaptics", "OpenGLES", "IOSurface",
)
# Code pages beyond en-US (scripts/apply_madeira_full_nls.py). A kit built before
# they were added is rejected: a device in another language needs them.
FULL_NLS_FILES = ("nls/c_850.nls", "nls/c_932.nls", "nls/c_1251.nls", "nls/c_10000.nls")
BASIC_FOLDERS = ("aarch64-windows", "arm64ec-windows", "nls", "legal", "licenses", "compat", "vulkan", "gl")
# OpenGL (winios WGL driver on Mesa OSMesa + Zink, GLES fallback) and Vulkan
# (winevulkan on MoltenVK). Kits built before these existed are rejected.
GL_VULKAN_RUNTIME = 1
GL_VULKAN_FILES = (
    "vulkan/arm64ec-windows/winevulkan.dll", "vulkan/arm64ec-windows/vulkan-1.dll",
    "gl/libMoltenVK.dylib", "gl/libOSMesa.dylib",
    "licenses/MoltenVK-Apache-2.0.txt", "licenses/Mesa-license.rst",
)
D3D12_FOLDERS = ("d3d12",)
D3D12_FILES = ("d3d12/libmetalirconverter.dylib", "d3d12/canary_vs.dxil", "d3d12/canary_ps.dxil")
BASIC_FILES = ("prefix-template.tar.gz", "cacert.pem")
REQUIRED_PE = (
    "arm64ec-windows/xtajit64.dll", "arm64ec-windows/ntdll.dll",
    "arm64ec-windows/winemetal.dll", "arm64ec-windows/d3d11.dll",
    "arm64ec-windows/dxgi.dll", "aarch64-windows/winemetal.dll",
    "arm64ec-windows/dcomp.dll",
    "arm64ec-windows/cmd.exe",
    "arm64ec-windows/ktmw32.dll",
    "arm64ec-windows/faultrep.dll",
    "arm64ec-windows/xaudio2_7.dll",
    "arm64ec-windows/d3dx11_43.dll",
    "arm64ec-windows/d3dcompiler_47.dll",
    "arm64ec-windows/dinput8.dll",
)
D3D12_PE = (D3D12_FRONTEND, D3D12_LOADER, D3D12_CORE)
WOW64_FILES = (
    "i386-windows/ntdll.dll", "i386-windows/kernel32.dll",
    "i386-windows/user32.dll", "i386-windows/d3d11.dll",
    "i386-windows/dxgi.dll", "aarch64-windows/xtajit.dll",
    "aarch64-windows/wow64.dll", "aarch64-windows/wow64win.dll",
)
MAX_FILE = 2 * 1024**3
MAX_TOTAL = 12 * 1024**3


class KitError(Exception):
    pass


def flavor(wow64: bool, mono: bool) -> str:
    return "-".join(v for v, enabled in (("wow64", wow64), ("mono", mono)) if enabled) or "base"


def default_path(wow64: bool, mono: bool, cache: bool, graphics: str = "d3d12") -> Path:
    if graphics not in ("d3d11", "d3d12"):
        raise KitError("Unsupported native runtime graphics profile")
    folder = ROOT / ("build/native-cache" if cache else "runtime/prebuilt/ios-arm64")
    suffix = "-d3d11" if graphics == "d3d11" else ""
    return folder / ("madeira-" + flavor(wow64, mono) + suffix + ".zip")


def digest_file(path: Path) -> str:
    sha = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            sha.update(block)
    return sha.hexdigest()


WINE_FONTS = ("tahoma.ttf", "marlett.ttf", "vgasys.fon", "vgafix.fon", "vgaoem.fon")


def check_assets(app: Path, wow64: bool, mono: bool, graphics: str = "d3d12") -> None:
    if graphics not in ("d3d11", "d3d12"):
        raise KitError("Unsupported native runtime graphics profile")
    pe = REQUIRED_PE + (D3D12_PE if graphics == "d3d12" else ())
    for name in BASIC_FILES + pe + (
        "nls/locale.nls", "compat/love/lua51.dll", "licenses/LuaJIT-MIT.txt",
    ) + FULL_NLS_FILES + GL_VULKAN_FILES + (D3D12_FILES if graphics == "d3d12" else ()) + (WOW64_FILES if wow64 else ()) + (
        ("wine-mono/bin/libmono-2.0-x86.dll",) if mono else ()
    ):
        file = app / name
        if not file.is_file() or file.stat().st_size == 0:
            raise KitError("Missing native runtime resource: " + str(file))
    for name in pe + ("compat/love/lua51.dll",) + GL_VULKAN_FILES[:2] + (WOW64_FILES if wow64 else ()):
        with (app / name).open("rb") as stream:
            if stream.read(2) != b"MZ":
                raise KitError("Not a Windows PE image: " + name)
    for name in GL_VULKAN_FILES[2:4]:
        with (app / name).open("rb") as stream:
            if stream.read(4) != bytes.fromhex("cffaedfe"):
                raise KitError("Not an arm64 Mach-O dylib: " + name)
    # Madeira's build-pe.sh copies the exact native frontend to the standard
    # d3d12.dll name. The copied loader must not be silently replaced by
    # an unrelated Wine or older D3D12 binary in a cached runtime.
    if graphics == "d3d12":
        if digest_file(app / D3D12_FRONTEND) != digest_file(app / D3D12_LOADER):
            raise KitError("D3D12 frontend differs from madeira-d3d12.dll")
    else:
        for item in D3D12_PE + D3D12_FILES + ("aarch64-windows/d3d12.dll",):
            if (app / item).exists():
                raise KitError("D3D11 runtime kit must not include D3D12 assets: " + item)
    if b"-----BEGIN CERTIFICATE-----" not in (app / "cacert.pem").read_bytes():
        raise KitError("Invalid bundled TLS trust roots")
    with (app / "prefix-template.tar.gz").open("rb") as stream:
        if stream.read(2) != b"\x1f\x8b":
            raise KitError("Invalid Wine prefix-template header")
    for name in BASIC_FOLDERS + (D3D12_FOLDERS if graphics == "d3d12" else ()) + (("i386-windows",) if wow64 else ()) + (
        ("wine-mono",) if mono else ()
    ):
        if not (app / name).is_dir():
            raise KitError("Missing runtime resource directory: " + name)


def archive_paths(madeira: Path, bridge: Path) -> dict[str, Path]:
    app = madeira / "app/Madeira"
    archives = {
        ARCHIVES[0]: bridge / ARCHIVES[0],
        ARCHIVES[1]: madeira / "FEX/build-ios/FEXCore/Source/libFEXCore.a",
        ARCHIVES[2]: madeira / "FEX/build-ios/FEXCore/Source/libFEXCore_Base.a",
        ARCHIVES[3]: madeira / "FEX/build-ios/FEXCore/Source/libJemallocLibs.a",
        ARCHIVES[4]: madeira / "FEX/build-ios/External/fmt/libfmt.a",
        ARCHIVES[5]: madeira / "FEX/build-ios/External/cephes/libcephes_128bit.a",
        ARCHIVES[6]: madeira / "FEX/build-ios/External/xxhash/cmake_unofficial/libxxhash.a",
        ARCHIVES[7]: madeira / "FEX/build-ios/External/SoftFloat-3e/libsoftfloat_3e.a",
    }
    archives.update({name: app / name for name in ARCHIVES[8:]})
    return archives


def collect(madeira: Path, bridge: Path, wow64: bool, mono: bool,
            resource_root: Path | None = None, graphics: str = "d3d12") -> dict[str, Path]:
    app = resource_root or madeira / "app/Madeira"
    check_assets(app, wow64, mono, graphics)
    entries = {"archives/" + name: path for name, path in archive_paths(madeira, bridge).items()}
    for name in BASIC_FILES:
        entries["resources/" + name] = app / name
    folders = BASIC_FOLDERS + (D3D12_FOLDERS if graphics == "d3d12" else ()) + (("i386-windows",) if wow64 else ()) + (
        ("wine-mono",) if mono else ()
    )
    for name in folders:
        for file in (app / name).rglob("*"):
            if not file.is_file():
                continue
            # Madeira's resource folders contain empty Git directory
            # placeholders (notably i386-windows/.gitkeep). Required
            # runtime components are already validated by check_assets().
            if file.stat().st_size == 0 or file.name in (".gitkeep", ".DS_Store"):
                continue
            entries["resources/" + file.relative_to(app).as_posix()] = file
    # Wine's system fonts (win32u loads them from <bundle>/fonts). Kept in the kit so a
    # build from a cached kit, without the Wine sources, still stages them.
    fonts = app / "fonts" if (app / "fonts/tahoma.ttf").is_file() else madeira / "wine/fonts"
    for file in sorted((*fonts.glob("*.ttf"), *fonts.glob("*.fon"))):
        if file.stat().st_size:
            entries["resources/fonts/" + file.name] = file
    for name in WINE_FONTS:
        if "resources/fonts/" + name not in entries:
            raise KitError("Missing Wine font: " + str(fonts / name))
    for key, path in entries.items():
        if not path.is_file() or not path.stat().st_size:
            raise KitError("Missing compiled output: " + key + " → " + str(path))
        if path.stat().st_size > MAX_FILE:
            raise KitError("Oversized runtime output: " + key)
        if path.is_symlink():
            target = path.resolve(strict=True)
            roots = (madeira.resolve(), (resource_root or madeira / "app/Madeira").resolve(),
                     bridge.resolve())
            if not any(target.is_relative_to(root) for root in roots):
                raise KitError("External symlink in runtime output: " + str(path))
    return entries


# The iOS ARM64 little-endian encoding of BRK #0x5A5A. Its presence in
# libntdll_unix.a demonstrates that a kit's actual native binary contains
# the new Mach-return call site, not merely a new metadata label.
ARM64EC_MACH_RETURN_BYTES = bytes.fromhex("404b2bd4")


def has_arm64ec_mach_return(path: Path) -> bool:
    if not path.is_file():
        return False
    tail = b""
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            if ARM64EC_MACH_RETURN_BYTES in tail + block:
                return True
            tail = block[-3:]
    return False


def build_kit(output: Path, madeira: Path, bridge: Path, wow64: bool, mono: bool,
              resource_root: Path | None = None, graphics: str = "d3d12") -> None:
    rev = subprocess.check_output(["git", "-C", str(madeira), "rev-parse", "HEAD"], text=True).strip()
    if rev != REVISION:
        raise KitError(f"Madeira revision differs: expected {REVISION}, got {rev}")
    wine_version_file = madeira / "wine/VERSION"
    if not wine_version_file.is_file() or wine_version_file.read_text(encoding="utf-8").strip() != "Wine version " + WINE_VERSION:
        raise KitError("Madeira native kit requires the pinned Wine 11.4 ARM64EC/iOS source")
    native_ntdll = madeira / "app/Madeira/libntdll_unix.a"
    if not has_arm64ec_mach_return(native_ntdll):
        raise KitError("ARM64EC Mach return opcode missing from compiled Wine ntdll Unix archive")
    if not has_arm_host_feature_probe(bridge / ARCHIVES[0]):
        raise KitError("ARM host feature probe missing from compiled FEX bridge archive")
    entries = collect(madeira, bridge, wow64, mono, resource_root, graphics)
    total = sum(path.stat().st_size for path in entries.values())
    if total > MAX_TOTAL:
        raise KitError("Native runtime exceeds the allowed kit size")
    hashes = {name: {"sha256": digest_file(path), "size": path.stat().st_size}
              for name, path in sorted(entries.items())}
    metadata = {"schema": 1, "madeira_revision": REVISION, "platform": "iphoneos-arm64",
                "wow64": wow64, "wine_mono": mono, "graphics": graphics,
                "wine_version": WINE_VERSION, "d3d12_backend": "madeira-d3d12" if graphics == "d3d12" else "disabled",
                "arm64ec_context_patch_sha256": ARM64EC_CONTEXT_PATCH_SHA256,
                "arm_host_feature_patch_sha256": ARM_HOST_FEATURE_PATCH_SHA256,
                "repeat_wine_session_patch_sha256": REPEAT_WINE_SESSION_PATCH_SHA256,
                "early_jit_patch_sha256": EARLY_JIT_PATCH_SHA256,
                "dcomp_backport_sha256": DCOMP_BACKPORT_SHA256,
                "luajit_backport_sha256": LUAJIT_BACKPORT_SHA256,
                "gl_vulkan_runtime": GL_VULKAN_RUNTIME,
                "files": hashes}
    output.parent.mkdir(parents=True, exist_ok=True)
    temporary = output.with_suffix(".zip.part")
    try:
        with zipfile.ZipFile(temporary, "w", zipfile.ZIP_DEFLATED, compresslevel=5,
                             allowZip64=True) as bundle:
            bundle.writestr("metadata.json", json.dumps(metadata, sort_keys=True, indent=2) + "\n")
            for name, path in sorted(entries.items()):
                bundle.write(path, name)
        temporary.replace(output)
    finally:
        temporary.unlink(missing_ok=True)
    print("Created native Madeira runtime kit:", output, f"({total:,} bytes uncompressed)")
    print("Store it using Git LFS only where redistribution is permitted.")


def validate_name(name: str) -> None:
    path = PurePosixPath(name)
    if not name or path.is_absolute() or ".." in path.parts or "\\" in name or name.startswith("./"):
        raise KitError("Unsafe kit entry: " + name)
    if name != str(path):
        raise KitError("Noncanonical kit path: " + name)


def inspect(archive: Path, wow64: bool, mono: bool, graphics: str = "d3d12"):
    if not archive.is_file():
        raise KitError("Native kit not found: " + str(archive))
    try:
        bundle = zipfile.ZipFile(archive)
        names = bundle.namelist()
        if len(names) != len(set(names)) or not names or names[0] != "metadata.json":
            raise KitError("Invalid kit structure or duplicate entries")
        for item in bundle.infolist():
            validate_name(item.filename)
            if item.is_dir() or item.file_size > MAX_FILE:
                raise KitError("Invalid or oversized kit entry: " + item.filename)
            mode = (item.external_attr >> 16) & 0o170000
            if mode not in (0, 0o100000):
                raise KitError("Kit cannot contain symbolic links or special files")
        metadata = json.loads(bundle.read("metadata.json"))
        if metadata.get("schema") != 1 or metadata.get("madeira_revision") != REVISION or \
           metadata.get("platform") != "iphoneos-arm64" or \
           metadata.get("wow64") is not wow64 or metadata.get("wine_mono") is not mono:
            raise KitError("Kit revision/platform/options mismatch; compile a matching native kit")
        if graphics not in ("d3d11", "d3d12") or metadata.get("graphics", "d3d12") != graphics:
            raise KitError("Native kit graphics backend mismatch")
        if metadata.get("wine_version") != WINE_VERSION:
            raise KitError("Wine 11.4 version mismatch; rebuild the Madeira native kit")
        expected_backend = "madeira-d3d12" if graphics == "d3d12" else "disabled"
        if metadata.get("d3d12_backend") != expected_backend:
            raise KitError("Native graphics backend metadata mismatch; rebuild the Madeira native kit")
        if metadata.get("arm64ec_context_patch_sha256") != ARM64EC_CONTEXT_PATCH_SHA256:
            raise KitError("ARM64EC Mach context patch mismatch; rebuild the Madeira native kit")
        if metadata.get("arm_host_feature_patch_sha256") != ARM_HOST_FEATURE_PATCH_SHA256:
            raise KitError("ARM host feature patch mismatch; rebuild the Madeira native kit")
        if metadata.get("early_jit_patch_sha256") != EARLY_JIT_PATCH_SHA256:
            raise KitError("Early JIT reservation patch mismatch; rebuild the Madeira native kit")
        if metadata.get("repeat_wine_session_patch_sha256") != REPEAT_WINE_SESSION_PATCH_SHA256:
            raise KitError("Repeat Wine session patch mismatch; rebuild the Madeira native kit")
        if metadata.get("dcomp_backport_sha256") != DCOMP_BACKPORT_SHA256:
            raise KitError("DirectComposition ARM64EC backport mismatch; rebuild the Madeira native kit")
        if metadata.get("gl_vulkan_runtime") != GL_VULKAN_RUNTIME:
            raise KitError("Kit predates the OpenGL/Vulkan runtime; rebuild the Madeira native kit")
        if metadata.get("luajit_backport_sha256") != LUAJIT_BACKPORT_SHA256:
            raise KitError("LuaJIT GC64 wineserver backport mismatch; rebuild the Madeira native kit")
        files = metadata.get("files")
        if not isinstance(files, dict) or set(names) != set(files) | {"metadata.json"}:
            raise KitError("Kit file list differs from signed inventory")
        for name in ARCHIVES:
            if "archives/" + name not in files:
                raise KitError("Missing native ARM64 link archive: " + name)
        for name in BASIC_FILES + REQUIRED_PE + (D3D12_PE + D3D12_FILES if graphics == "d3d12" else ()):
            if "resources/" + name not in files:
                raise KitError("Missing Windows payload: " + name)
        if graphics == "d3d12":
            if files["resources/" + D3D12_FRONTEND]["sha256"] != files["resources/" + D3D12_LOADER]["sha256"]:
                raise KitError("Native D3D12 frontend and d3d12.dll hashes differ")
        elif any(name.startswith("resources/d3d12/") or
                 name in ("resources/" + item for item in D3D12_PE + ("aarch64-windows/d3d12.dll",))
                 for name in files):
            raise KitError("D3D11 native kit includes forbidden D3D12 content")
        for name in WINE_FONTS:
            if "resources/fonts/" + name not in files:
                raise KitError("Kit predates the bundled Wine fonts: " + name)
        if wow64:
            for name in WOW64_FILES:
                if "resources/" + name not in files:
                    raise KitError("Kit contains incomplete WoW64 support: " + name)
        total = 0
        for name, info in files.items():
            validate_name(name)
            if not name.startswith(("archives/", "resources/")) or not isinstance(info, dict):
                raise KitError("Unexpected kit inventory path: " + name)
            size = info.get("size")
            sha = info.get("sha256")
            if type(size) is not int or size < 1 or size > MAX_FILE or \
               not isinstance(sha, str) or len(sha) != 64 or \
               not all(c in "0123456789abcdef" for c in sha):
                raise KitError("Invalid file checksum metadata: " + name)
            if bundle.getinfo(name).file_size != size:
                raise KitError("Inconsistent kit file size: " + name)
            total += size
            if total > MAX_TOTAL:
                raise KitError("Kit exceeds maximum extracted size")
        return bundle, metadata
    except Exception:
        if "bundle" in locals():
            bundle.close()
        raise


def link_flags(archive_root: Path) -> str:
    libs = [(archive_root / "archives" / name).resolve() for name in ARCHIVES]
    if any(not file.is_file() or not file.stat().st_size for file in libs):
        raise KitError("An expected native linker archive was not extracted")
    if any(" " in str(file) for file in libs):
        raise KitError("Native linker paths cannot contain spaces")
    # The source-kit manifest and SHA-256 remain unchanged. Link only against
    # an inspected, separate Wine server archive when exact private overlaps
    # with ntdll's Unix archive require namespacing.
    normalized = archive_root / "archives/libwineserver_ideck_link.a"
    if normalized.is_file() and normalized.stat().st_size:
        libs[8] = normalized.resolve()
    flags = ["-lz", "-lc++", "-lsqlite3", "-llzma"]
    for name in FRAMEWORKS:
        flags.extend(("-framework", name))
    for index, file in enumerate(libs):
        if index in (0, 11):
            flags.extend(("-force_load", str(file)))
        else:
            flags.append(str(file))
    flags.extend(("-lcurses", "-lxml2"))
    return " ".join(flags) + "\n"


def prepare_wine_link(output: Path) -> None:
    """Inspect real Mach-O Wine archives and make a link-only copy if needed."""
    subprocess.run(
        [sys.executable, str(Path(__file__).resolve().parent / "prepare_madeira_wine_link.py"),
         "--archives", str(output / "archives")],
        check=True,
    )


def install(archive: Path, output: Path, wow64: bool, mono: bool, graphics: str = "d3d12") -> None:
    bundle, metadata = inspect(archive, wow64, mono, graphics)
    output.parent.mkdir(parents=True, exist_ok=True)
    temp = Path(tempfile.mkdtemp(prefix=".madeira-kit-", dir=output.parent))
    try:
        for name, info in metadata["files"].items():
            target = temp / name
            target.parent.mkdir(parents=True, exist_ok=True)
            digest = hashlib.sha256()
            with bundle.open(name) as src, target.open("wb") as dst:
                while data := src.read(1024 * 1024):
                    digest.update(data)
                    dst.write(data)
            if digest.hexdigest() != info["sha256"]:
                raise KitError("Runtime kit SHA-256 mismatch: " + name)
        check_assets(temp / "resources", wow64, mono, graphics)
        if not has_arm64ec_mach_return(temp / "archives/libntdll_unix.a"):
            raise KitError("ARM64EC Mach return opcode missing from extracted Wine archive")
        if not has_arm_host_feature_probe(temp / "archives" / ARCHIVES[0]):
            raise KitError("ARM host feature probe missing from extracted FEX bridge archive")
        if output.exists():
            shutil.rmtree(output)
        temp.replace(output)
        temp = None
        # Apply a *link-only* Mach-O namespacing copy after checking every
        # native kit digest, never modify the archived or verified originals.
        prepare_wine_link(output)
        out_flags = ROOT / "build/madeira-native/link-flags.txt"
        out_flags.parent.mkdir(parents=True, exist_ok=True)
        out_flags.write_text(link_flags(output), encoding="utf-8")
        print("Verified and staged prebuilt Madeira runtime:", archive)
    finally:
        bundle.close()
        if temp is not None:
            shutil.rmtree(temp, ignore_errors=True)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("create", "install", "inspect", "path"))
    parser.add_argument("--wow64", action="store_true", default=True,
                        help="WoW64 is mandatory in native iDeck runtime kits")
    parser.add_argument("--mono", action="store_true")
    parser.add_argument("--graphics", choices=("d3d11", "d3d12", "unified"), default="d3d12")
    parser.add_argument("--cache", action="store_true")
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--output", type=Path, default=ROOT / "build/madeira-prebuilt")
    parser.add_argument("--madeira", type=Path, default=ROOT / "vendor/Madeira")
    parser.add_argument("--bridge", type=Path, default=ROOT / "build/madeira-native")
    parser.add_argument("--resource-root", type=Path)
    args = parser.parse_args()
    if args.graphics == "unified":   # DXMT + Madeira D3D12: the d3d12 payload
        args.graphics = "d3d12"
    archive = args.archive or default_path(args.wow64, args.mono, args.cache, args.graphics)
    try:
        if args.action == "path":
            print(archive)
        elif args.action == "create":
            if args.graphics == "d3d12" and os.environ.get("IDECK_ACCEPT_METAL_CONVERTER_LICENSE") != "1":
                raise KitError("Explicit Metal Shader Converter redistribution permission required")
            build_kit(archive, args.madeira, args.bridge, args.wow64, args.mono, args.resource_root, args.graphics)
        elif args.action == "inspect":
            bundle, _ = inspect(archive, args.wow64, args.mono, args.graphics)
            bundle.close()
            print("Matching Madeira native kit:", archive)
        else:
            if args.graphics == "d3d12" and os.environ.get("IDECK_ACCEPT_METAL_CONVERTER_LICENSE") != "1":
                raise KitError("Explicit Metal Shader Converter redistribution permission required")
            install(archive, args.output, args.wow64, args.mono, args.graphics)
        return 0
    except (KitError, OSError, ValueError, KeyError, zipfile.BadZipFile,
            json.JSONDecodeError, subprocess.CalledProcessError) as exc:
        print("ERROR: Madeira native kit: " + str(exc), file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
