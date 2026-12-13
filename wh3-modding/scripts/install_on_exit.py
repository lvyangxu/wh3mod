"""install_on_exit.py  --  install a built WH3 mod pack once the game is closed.

Run it right after building (normally as a background job):

    python wh3-modding/scripts/install_on_exit.py -m auto-equip-rare-ancillaries

If Total War: WARHAMMER III is running, the script blocks until the game
process is gone.  Then, for every mod given (every directory with a
``dist/*.pack`` when ``-m`` is omitted):

  1. the pack in ``dist/`` is located;
  2. the single workshop folder that holds a pack of that name is located;
  3. nothing happens when both files are identical;
  4. the installed pack is backed up to ``<mod>/tools/_ws_backup_v<version>.pack``;
  5. the new pack is copied and the copy is verified with SHA-256.

Uploading through the launcher ("Update") is not part of this.

Exit codes: 0 = everything installed (or already up to date), 1 = at least one
mod could not be installed, 2 = the game was still running when the timeout
expired.
"""

import argparse
import ctypes
import hashlib
import os
import re
import shutil
import sys
import time
from ctypes import wintypes

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WORKSHOP_ROOT = r"F:\SteamLibrary\steamapps\workshop\content\1142710"

TH32CS_SNAPPROCESS = 0x00000002
INVALID_HANDLE_VALUE = ctypes.c_void_p(-1).value


class PROCESSENTRY32W(ctypes.Structure):
    _fields_ = [
        ("dwSize", wintypes.DWORD),
        ("cntUsage", wintypes.DWORD),
        ("th32ProcessID", wintypes.DWORD),
        ("th32DefaultHeapID", ctypes.c_size_t),
        ("th32ModuleID", wintypes.DWORD),
        ("cntThreads", wintypes.DWORD),
        ("th32ParentProcessID", wintypes.DWORD),
        ("pcPriClassBase", ctypes.c_long),
        ("dwFlags", wintypes.DWORD),
        ("szExeFile", wintypes.WCHAR * 260),
    ]


def log(message):
    print("[%s] %s" % (time.strftime("%H:%M:%S"), message), flush=True)


def find_pids(exe_name):
    """PIDs of the running processes called ``exe_name`` (no psutil needed)."""
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    snapshot = k32.CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0)
    if snapshot == INVALID_HANDLE_VALUE:
        raise ctypes.WinError(ctypes.get_last_error())

    pids = []
    try:
        entry = PROCESSENTRY32W()
        entry.dwSize = ctypes.sizeof(entry)
        wanted = exe_name.lower()
        ok = k32.Process32FirstW(snapshot, ctypes.byref(entry))
        while ok:
            if entry.szExeFile.lower() == wanted:
                pids.append(int(entry.th32ProcessID))
            ok = k32.Process32NextW(snapshot, ctypes.byref(entry))
    finally:
        k32.CloseHandle(snapshot)
    return pids


def wait_for_exit(exe_name, timeout_seconds):
    """Block until no process called ``exe_name`` is running.  True when the
    game was running and has exited, False when it was not running at all,
    raises SystemExit(2) on timeout."""
    pids = find_pids(exe_name)
    if not pids:
        return False

    log("%s is running (PID %s), waiting for it to exit"
        % (exe_name, ", ".join(str(p) for p in pids)))

    deadline = time.time() + timeout_seconds if timeout_seconds > 0 else None
    while find_pids(exe_name):
        if deadline is not None and time.time() > deadline:
            log("still running after %d s, nothing was installed" % timeout_seconds)
            raise SystemExit(2)
        time.sleep(2)

    # give the launcher and Steam a moment to let go of the files
    time.sleep(2)
    return True


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest().upper()


def pack_version(path):
    """Version string inside the pack.  Packs written by build_pack.py store
    their files uncompressed, so the lua source is plain text in the file."""
    try:
        with open(path, "rb") as handle:
            text = handle.read().decode("utf-8", "replace")
        match = re.search(r'VERSION\s*=\s*"([^"]+)"', text)
        if match:
            return re.sub(r"[^0-9A-Za-z]", "", match.group(1))
    except OSError:
        pass
    return time.strftime("%Y%m%d-%H%M%S")


def mods_with_a_pack():
    found = []
    for name in sorted(os.listdir(REPO_ROOT)):
        dist = os.path.join(REPO_ROOT, name, "dist")
        if os.path.isdir(dist) and any(
                f.lower().endswith(".pack") for f in os.listdir(dist)):
            found.append(name)
    return found


def install(mod_name):
    """Install one mod.  Returns True on success (or when already up to date)."""
    mod_dir = os.path.join(REPO_ROOT, mod_name)
    dist_dir = os.path.join(mod_dir, "dist")
    if not os.path.isdir(dist_dir):
        log("SKIP %s: no dist folder" % mod_name)
        return False

    packs = [f for f in os.listdir(dist_dir) if f.lower().endswith(".pack")]
    if len(packs) != 1:
        log("SKIP %s: expected exactly one pack in dist, found %d" % (mod_name, len(packs)))
        return False

    file_name = packs[0]
    src = os.path.join(dist_dir, file_name)

    targets = []
    for folder in sorted(os.listdir(WORKSHOP_ROOT)):
        candidate = os.path.join(WORKSHOP_ROOT, folder, file_name)
        if os.path.isfile(candidate):
            targets.append(candidate)
    if len(targets) != 1:
        log("SKIP %s: expected exactly one workshop folder with %s, found %d"
            % (mod_name, file_name, len(targets)))
        return False

    dst = targets[0]
    src_hash = sha256(src)
    if src_hash == sha256(dst):
        log("%s: %s is already installed (SHA-256 %s)" % (mod_name, file_name, src_hash))
        return True

    tools = os.path.join(mod_dir, "tools")
    os.makedirs(tools, exist_ok=True)
    backup = os.path.join(tools, "_ws_backup_v%s.pack" % pack_version(dst))
    if os.path.exists(backup):
        log("%s: backup %s already exists, keeping it" % (mod_name, backup))
    else:
        shutil.copyfile(dst, backup)
        log("%s: backed up the installed pack to %s" % (mod_name, backup))

    shutil.copyfile(src, dst)

    if sha256(dst) != src_hash:
        log("ERROR %s: the copy does not match the build" % mod_name)
        return False

    log("%s: installed %s -> %s (%d bytes, SHA-256 %s)"
        % (mod_name, file_name, dst, os.path.getsize(dst), src_hash))
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("-m", "--mod", action="append", default=[],
                        help="mod directory name, e.g. auto-equip-rare-ancillaries "
                             "(repeatable; default: every directory with a dist/*.pack)")
    parser.add_argument("--timeout", type=int, default=14400,
                        help="seconds to wait for the game to exit, 0 = forever (default 4 hours)")
    parser.add_argument("--process", default="Warhammer3.exe",
                        help="process name to wait for (default Warhammer3.exe)")
    args = parser.parse_args()

    wait_for_exit(args.process, args.timeout)
    log("the game is closed")

    mods = args.mod or mods_with_a_pack()
    if not mods:
        log("no mod with a dist/*.pack was found")
        return 1

    ok = True
    for name in mods:
        if not install(name):
            ok = False

    if not ok:
        return 1

    log("done")
    return 0


if __name__ == "__main__":
    sys.exit(main())
