#!/usr/bin/env python3
"""One log name per session for Steam games.

Madeira's ntdll links Documents/logs/<exe>-<time>.txt to madeira-log.txt for every program
a game starts from steamapps\\common: an Unreal game got two (Spyro.exe, the launcher stub,
and Spyro-Win64-Shipping.exe). The earlier name is now renamed to the later program's, unless
it already names a -Shipping program, so a session keeps one name.
"""
import sys
from pathlib import Path

MARKER = "ideck_session_log_single_name"

OLD = """    if (link( src, dst ) == 0)
        dprintf( 2, "[session-log] Steam game %s: logs/%s-%s.txt\\n", name, name, stamp );
    else
"""

NEW = """    {
        /* ideck_session_log_single_name */
        static char last[1200];
        struct stat now_log, last_log;
        int have = last[0] && !stat( src, &now_log ) && !stat( last, &last_log )
                   && now_log.st_ino == last_log.st_ino;
        if (have && strstr( last, "Shipping" )) return;
        if (have ? rename( last, dst ) == 0 : link( src, dst ) == 0)
        {
            snprintf( last, sizeof(last), "%s", dst );
            dprintf( 2, "[session-log] Steam game %s: logs/%s-%s.txt\\n", name, name, stamp );
            return;
        }
    }
"""


def main(root: str) -> int:
    source = Path(root) / "build/ntdll-unix/process_ios.c"
    if not source.is_file():
        print(f"ERROR: no {source}", file=sys.stderr)
        return 2
    text = source.read_text()
    if MARKER in text:
        print("process_ios.c: one session log name already applied")
        return 0
    if text.count(OLD) != 1:
        print("ERROR: process_ios.c: the session log link changed", file=sys.stderr)
        return 2
    source.write_text(text.replace(OLD, NEW))
    print("process_ios.c: one session log name per Steam game")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "vendor/Madeira"))
