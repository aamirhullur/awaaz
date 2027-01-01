"""Builds `snap`, which draws the app's screens into PNGs, or another program that opens windows, on Linux.

usage: BLOOD_CC=<wgpu-clang> python3 -I snap_build.py <work folder> <Blood checkout> [deskshot]

Blood lets a package from its own library include nothing outside itself, so `ui` cannot see wgpu's headers in a home folder. A member of the
workspace may, which is how Blood builds its own ui examples. This copies this workspace and the library's packages it uses into one workspace
in the work folder, and builds there. The program is <work folder>/snap, or of the name given; nothing outside that folder changes.
"""

import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
SOURCE = re.compile(r", source: \.Blood|, allow_callbacks: \[[^\]]*\]")
# A package names its files that are not loaded from the root of its workspace.
UNLOADED = re.compile(r'(unloaded: \[")pkg/(?:[^/"]+/)*?(?=refusals/)')


def folders_by_name(root: Path) -> dict[str, Path]:
    found = {}
    for manifest in sorted(root.glob("**/package.blood")):
        name = re.search(r'^    name: "([^"]+)"', manifest.read_text(), re.M)
        if name:
            found[name[1]] = manifest.parent
    return found


def needed(roots: list[str], folders: dict[str, Path]) -> set[str]:
    """What these packages depend on, with their dependencies' own: the rest of the workspace has nothing to do with drawing."""
    found, waiting = set(), list(roots)
    while waiting:
        name = waiting.pop()
        if name in folders and name not in found:
            found.add(name)
            waiting += re.findall(r'Dep \{ name: "([^"]+)"', (folders[name] / "package.blood").read_text())
    return found


def refresh(source: Path, target: Path, skip: set[Path]) -> None:
    """Copies what changed, and removes what is gone; a file left alone keeps the compiler's cache good."""
    kept = set()
    for folder, names, files in os.walk(source):
        names[:] = [n for n in names if Path(folder, n) not in skip]
        for name in files:
            here = Path(folder, name)
            there = target / here.relative_to(source)
            kept.add(there)
            data = here.read_bytes()
            if name == "package.blood":
                data = UNLOADED.sub(rf"\1library/{target.name}/", SOURCE.sub("", data.decode())).encode()
            if not there.exists() or there.read_bytes() != data:
                there.parent.mkdir(parents=True, exist_ok=True)
                there.write_bytes(data)
    for there in [p for p in target.rglob("*") if p.is_file() and p not in kept]:
        there.unlink()


def main() -> int:
    if len(sys.argv) not in (3, 4):
        print(__doc__, file=sys.stderr)
        return 64
    work, checkout = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
    program = sys.argv[3] if len(sys.argv) == 4 else "snap"
    workspace = work / "workspace"
    members = []
    library = folders_by_name(checkout / "pkg")
    ours = folders_by_name(HERE)
    wanted = needed([f"awaaz.{program}"], library | ours)
    for name in sorted(wanted & library.keys()):
        folder = library[name]
        inner = {p for p in library.values() if p != folder and folder in p.parents}
        refresh(folder, workspace / "library" / name, inner)
        members.append(f"library/{name}")
    for name, folder in ours.items():
        if name not in wanted:
            continue
        refresh(folder, workspace / folder.name, set())
        members.append(folder.name)
    listed = ", ".join(f'"{member}"' for member in members)
    text = f'Workspace {{\n    toolchain: "0.0.26"\n    members: [{listed}]\n}}\n'
    if not (workspace / "workspace.blood").exists() or (workspace / "workspace.blood").read_text() != text:
        (workspace / "workspace.blood").write_text(text)
    return subprocess.run([shutil.which("blood") or "blood", "build", f"{program}/", "-o", str(work / program)], cwd=workspace).returncode


if __name__ == "__main__":
    sys.exit(main())
