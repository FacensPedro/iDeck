#!/usr/bin/env python3
"""Read Wine's Windows files from the downloaded runtime, not only the app bundle.

iDeck's IPA no longer carries the PE farms (aarch64-windows, arm64ec-windows,
i386-windows, nls, compat, vulkan): the initial setup downloads them into
Library/Application Support/MadeiraRuntime (MadeiraRuntime.swift).  Every
`[[NSBundle mainBundle] bundlePath]` in WineProcessBridge.m and WineServerBridge.m
that names the Windows files becomes `madeira_runtime_root()`, which answers
that folder once it holds arm64ec-windows/ntdll.dll and the bundle otherwise
(development builds that still stage the farms).  The iOS dylibs (gl/) and the
prefix template stay in the signed bundle.  Idempotent.
"""
import re
import sys
from pathlib import Path

MARKER = "madeira_runtime_root("
HELPER = r'''
/* iDeck: Wine's Windows files, downloaded by the initial setup into
 * Library/Application Support/MadeiraRuntime, else the app bundle
 * (scripts/apply_madeira_runtime_root.py). */
static NSString *madeira_runtime_root(void)
{
    NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    if (support) {
        NSString *root = [support stringByAppendingPathComponent:@"MadeiraRuntime"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:[root stringByAppendingPathComponent:@"arm64ec-windows/ntdll.dll"]])
            return root;
    }
    return [[NSBundle mainBundle] bundlePath];
}
'''
GL = '[[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:@"gl"]'
GL_HOLD = "@@IDECK_GL_BUNDLE@@"
PATTERNS = ("[[NSBundle mainBundle] bundlePath]", "NSBundle.mainBundle.bundlePath")


def convert(path: Path, minimum: int) -> int:
    text = path.read_text()
    if MARKER in text:
        print(f"{path.name}: runtime root already applied")
        return 0
    text = text.replace(GL, GL_HOLD)
    count = 0
    for pattern in PATTERNS:
        count += text.count(pattern)
        text = text.replace(pattern, "madeira_runtime_root()")
    text = text.replace(GL_HOLD, GL)
    if count < minimum:
        print(f"ERROR: {path.name}: only {count} bundle paths matched; source changed", file=sys.stderr)
        return 2
    first_use = text.index("madeira_runtime_root()")
    imports = [m for m in re.finditer(r"^#(?:import|include)[^\n]*\n", text, re.M) if m.end() <= first_use]
    if not imports:
        print(f"ERROR: {path.name}: no #import anchor", file=sys.stderr)
        return 2
    at = imports[-1].end()
    path.write_text(text[:at] + HELPER + text[at:])
    print(f"{path.name}: {count} Windows-file paths read the downloaded runtime")
    return 0


DATA_MARKER = "MADEIRA_DATA_DIR"
DATA_ENV = '''            setenv("WINEDLLPATH", bundlePath.UTF8String, 1);
            /* iDeck: Wine's data files (nls/) are in the downloaded runtime too. */
            setenv("MADEIRA_DATA_DIR", bundlePath.UTF8String, 1);
'''
LEGACY_DATA_IOS = '''    /* iDeck: Wine's data files (nls/) come from the runtime the initial setup
     * downloads, not from the app bundle (scripts/apply_madeira_runtime_root.py). */
    {
        const char *runtime_data = getenv( "MADEIRA_DATA_DIR" );
        if (runtime_data && runtime_data[0] == '/') data_dir = strdup( runtime_data );
    }
'''
DATA_IOS = LEGACY_DATA_IOS.replace(
    "if (runtime_data && runtime_data[0] == '/') data_dir = strdup( runtime_data );",
    """if (runtime_data && runtime_data[0] == '/')
        {
            /* load_ntdll opens dll_dir directly, before WINEDLLPATH lookup. */
            free( (void *)dll_dir );
            free( (void *)data_dir );
            dll_dir = strdup( runtime_data );
            data_dir = strdup( runtime_data );
        }""",
)
FATAL_ANCHOR = '    os_log_error( OS_LOG_DEFAULT, "[Wine ntdll] FATAL: %{public}s", buf );\n'
FATAL_EXIT = '    exit( 1 ); /* iDeck: iOS exit shim returns to Wine session cleanup. */\n'
FATAL_STDERR = '    dprintf( 2, "[Wine ntdll] FATAL: %s", buf );\n'


def data_dir(root: Path) -> int:
    """ntdll reads nls/ from data_dir, derived from the app executable's folder."""
    bridge = root / "app/Madeira/WineProcessBridge.m"
    text = bridge.read_text()
    if DATA_MARKER not in text:
        anchor = '            setenv("WINEDLLPATH", bundlePath.UTF8String, 1);\n'
        # Line-anchored: deeper-indented setenv lines hold the same text.
        if text.count("\n" + anchor) != 1:
            print("ERROR: WineProcessBridge.m: no WINEDLLPATH anchor", file=sys.stderr)
            return 2
        bridge.write_text(text.replace("\n" + anchor, "\n" + DATA_ENV))
        print("WineProcessBridge.m: MADEIRA_DATA_DIR names the runtime for ntdll")
    # iOS builds compile Madeira's build/ntdll-unix/loader_ios.c in place of Wine's
    # dlls/ntdll/unix/loader.c; its init_paths sets data_dir to the bundle.
    loader = root / "build/ntdll-unix/loader_ios.c"
    text = loader.read_text()
    if DATA_IOS not in text:
        if LEGACY_DATA_IOS in text:
            text = text.replace(LEGACY_DATA_IOS, DATA_IOS)
        elif DATA_MARKER not in text:
            anchor = "    data_dir = strdup( exe_path );  /* NLS files at <bundle>/nls/ */\n"
            if text.count(anchor) != 1:
                print("ERROR: loader_ios.c: no data_dir anchor", file=sys.stderr)
                return 2
            text = text.replace(anchor, anchor + DATA_IOS)
        else:
            print("ERROR: loader_ios.c: unrecognized runtime path overlay", file=sys.stderr)
            return 2
    # Since Madeira 0.3.6 fatal_error logs to stderr and ends the Wine process
    # itself (ios_unix_fatal_exit): nothing to add there.
    if "ios_unix_fatal_exit( 1, " in text:
        loader.write_text(text)
        print("ntdll loader_ios.c: PE DLLs and NLS follow MADEIRA_DATA_DIR")
        return 0
    if FATAL_STDERR not in text:
        if text.count(FATAL_ANCHOR) != 1:
            print("ERROR: loader_ios.c: no fatal error logging anchor", file=sys.stderr)
            return 2
        text = text.replace(FATAL_ANCHOR, FATAL_ANCHOR + FATAL_STDERR)
    # ntdll is compiled with shims/wine_ios_exit.h: exit longjmps to the
    # owning Wine worker, which publishes the exit code and stops wineserver.
    # pthread_exit bypassed all of that and left the session permanently busy.
    if FATAL_EXIT not in text:
        anchor = FATAL_STDERR + "    pthread_exit( NULL );\n"
        if text.count(anchor) != 1:
            print("ERROR: loader_ios.c: no fatal thread-exit anchor", file=sys.stderr)
            return 2
        text = text.replace(anchor, FATAL_STDERR + FATAL_EXIT)
    loader.write_text(text)
    print("ntdll loader_ios.c: PE DLLs and NLS follow MADEIRA_DATA_DIR; fatal errors reach stderr")
    return 0


GL_OLD = '[bundle stringByAppendingPathComponent:@"gl/'
GL_NEW = '[[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:@"gl/'


def host_libraries(root: Path) -> int:
    """iOS dylibs (gl/libMoltenVK.dylib, KosmicKrisp) stay in the signed app bundle.
    madeira_vulkan_library builds their paths from its `bundle` argument, which is
    the downloaded runtime after the conversion above, where no dylib exists, so
    winevulkan failed with "Failed to load MADEIRA_VULKAN_LIBRARY"."""
    bridge = root / "app/Madeira/WineProcessBridge.m"
    text = bridge.read_text()
    if GL_OLD not in text:
        if GL_NEW in text:
            print("WineProcessBridge.m: Vulkan host libraries already read from the app bundle")
            return 0
        print("ERROR: WineProcessBridge.m: no gl/ library path to convert", file=sys.stderr)
        return 2
    count = text.count(GL_OLD)
    bridge.write_text(text.replace(GL_OLD, GL_NEW))
    print(f"WineProcessBridge.m: {count} Vulkan host library paths read the app bundle")
    return 0


def main(root: str) -> int:
    base = Path(root) / "app/Madeira"
    for name, minimum in (("WineProcessBridge.m", 3), ("WineServerBridge.m", 1)):
        status = convert(base / name, minimum)
        if status:
            return status
    status = data_dir(Path(root))
    return status or host_libraries(Path(root))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "vendor/Madeira"))
