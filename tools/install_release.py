"""Install the exact published addon ZIP in the local WoW Forever client."""
import argparse
from contextlib import contextmanager
import hashlib
from io import BytesIO
import json
import ntpath
import os
from pathlib import Path, PureWindowsPath
import re
import shutil
import stat
import subprocess
import sys
import tempfile
from zipfile import BadZipFile, ZipFile

from release import BUILDERS, version


REPO = "Shxmus0000/forever-addons"
GAME_ADDONS = Path(r"C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns")


def published_zip(addon, number):
    tag = f"{addon}-v{number}"
    name = f"{addon}-{number}.zip"
    release = json.loads(subprocess.check_output([
        "gh", "release", "view", tag, "--repo", REPO, "--json", "tagName,isDraft,body,assets",
    ]))
    if release["tagName"] != tag or release["isDraft"]:
        raise ValueError(f"{tag} is not published")
    if not re.search(r"^CurseForge file ID [1-9]\d*\.\s*$", release["body"], re.M):
        raise ValueError(f"No CurseForge file ID recorded for {tag}")
    assets = [asset for asset in release["assets"] if asset["name"] == name]
    if len(assets) != 1:
        raise ValueError(f"Expected one published asset named {name}")
    data = subprocess.check_output([
        "gh", "release", "download", tag, "--repo", REPO, "--pattern", name, "--output", "-",
    ])
    if "sha256:" + hashlib.sha256(data).hexdigest() != assets[0]["digest"]:
        raise ValueError(f"GitHub SHA-256 mismatch for {name}")
    return data


def release_files(data, addon, number):
    files = {}
    seen = set()
    with ZipFile(BytesIO(data)) as archive:
        for entry in archive.infolist():
            root, _, name = entry.filename.partition("/")
            parts = name.rstrip("/").split("/") if name else []
            if root != addon or (not parts and not entry.is_dir()):
                raise ValueError(f"Unexpected ZIP member {entry.filename}")
            for part in parts:
                reserved = ntpath.isreserved(part) if hasattr(ntpath, "isreserved") else PureWindowsPath(part).is_reserved()
                if (reserved or not part or part.endswith((".", " "))
                        or re.search(r'[<>:"\\|?*\x00-\x1f]', part)):
                    raise ValueError(f"Invalid ZIP path {entry.filename}")
            if entry.is_dir():
                continue
            if name.casefold() in seen:
                raise ValueError(f"Duplicate ZIP path {entry.filename}")
            seen.add(name.casefold())
            files[name] = archive.read(entry)
    toc = files.get(f"{addon}.toc", b"").decode("utf-8-sig")
    if version(toc) != number:
        raise ValueError(f"Packaged TOC does not match {addon} {number}")
    return files


def check_link(path):
    try:
        info = path.lstat()
    except FileNotFoundError:
        return
    if stat.S_ISLNK(info.st_mode) or getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT:
        raise ValueError(f"Unexpected linked path in addon installation: {path}")


def matches(folder, files):
    check_link(folder)
    if not folder.is_dir():
        return False
    found = set()
    for path in folder.rglob("*"):
        check_link(path)
        if path.is_file():
            name = path.relative_to(folder).as_posix()
            if name not in files or path.read_bytes() != files[name]:
                return False
            found.add(name)
    return found == files.keys()


@contextmanager
def install_lock(path):
    # The OS releases this per-addon lock even if the chat or installer exits.
    with path.open("a+b") as lock:
        if os.name == "nt":
            import msvcrt
            lock.seek(0)
            msvcrt.locking(lock.fileno(), msvcrt.LK_LOCK, 1)
        else:
            import fcntl
            fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def install(addons, addon, number, files, check_only=False):
    if addon not in BUILDERS or not addons.is_dir():
        raise ValueError(f"Cannot find {addon} install destination under {addons}")
    target = addons / addon
    if check_only:
        if not matches(target, files):
            raise ValueError(f"Installed files differ from {addon} {number} at {target}")
        return "Verified"

    state = addons.parent / ".forever-addon-installs" / addon
    check_link(state.parent)
    check_link(state)
    state.mkdir(parents=True, exist_ok=True)
    backup = state / "previous"
    check_link(state / "install.lock")
    with install_lock(state / "install.lock"):
        for folder in (target, backup):
            check_link(folder)
            if folder.exists() and not folder.is_dir():
                raise ValueError(f"Expected an addon directory at {folder}")
        if backup.exists() and not target.exists():
            backup.rename(target)
        if matches(target, files):
            return "Verified"
        toc = target / f"{addon}.toc"
        check_link(toc)
        if toc.is_file():
            try:
                current = version(toc.read_text(encoding="utf-8-sig"))
            except ValueError:
                current = None  # A damaged manifest can be repaired from the published ZIP.
            if current and tuple(map(int, current.split("."))) > tuple(map(int, number.split("."))):
                raise ValueError(f"{addon} {current} is already installed and is newer than {number}")
        with tempfile.TemporaryDirectory(dir=state) as temp:
            staged = Path(temp) / addon
            for name, content in files.items():
                path = staged / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(content)
            if not matches(staged, files):
                raise OSError(f"Staged files differ from {addon} {number}")
            if target.exists():
                if backup.exists():
                    shutil.rmtree(backup)
                target.rename(backup)
            try:
                staged.rename(target)
                if not matches(target, files):
                    raise OSError(f"Installed files differ from {addon} {number}")
            except BaseException:
                if target.exists() and not staged.exists():
                    target.rename(staged)
                if backup.exists() and not target.exists():
                    backup.rename(target)
                raise
    return "Installed and verified"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("addon", choices=BUILDERS)
    parser.add_argument("version", help="Exact released major.minor.patch version")
    parser.add_argument("--check", action="store_true", help="Verify the live installation without writing")
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.version):
        parser.error("expected a version such as 1.2.0")
    try:
        files = release_files(published_zip(args.addon, args.version), args.addon, args.version)
        result = install(GAME_ADDONS, args.addon, args.version, files, args.check)
    except (OSError, ValueError, BadZipFile, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
    print(f"{result} {args.addon} {args.version} ({len(files)} files) at {GAME_ADDONS / args.addon}")


if __name__ == "__main__":
    main()
