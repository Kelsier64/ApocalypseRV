"""Find out whether Godot's import cache under .godot/ still matches the checkout.

A game run never refreshes the cache. After a pull, scripts that use a new class_name fail to compile and new
assets are missing until something runs an import.
"""

import hashlib
import re
from pathlib import PurePosixPath

from tooling import git_paths

CLASS_CACHE = ".godot/global_script_class_cache.cfg"
CLASS_NAME = re.compile(r"^(?:@\w+(?:\([^)\n]*\))?\s+)*class_name\s+(\w+)", re.MULTILINE)
CACHED_CLASS = re.compile(r'"class": &"(\w+)".*?"path": "res://([^"]+)"', re.DOTALL)
SOURCE = re.compile(r'^source_file="res://(.+)"$', re.MULTILINE)
IMPORTED = re.compile(r'"res://(\.godot/imported/[^"]+)"')


def project_files(root):
    """Paths Godot scans: no dot folders and nothing under a .gdignore."""
    paths = git_paths(root, "ls-files", "--cached", "--others", "--exclude-standard")
    ignored = {PurePosixPath(path).parent for path in paths if path.endswith(".gdignore")}
    return [path for path in sorted(paths) if path.endswith((".gd", ".import"))
            and not path.startswith(".") and "/." not in path
            and ignored.isdisjoint(PurePosixPath(path).parents) and (root / path).is_file()]


def read(path):
    return path.read_text(encoding="utf-8-sig", errors="replace")


def asset_is_stale(root, settings):
    source = SOURCE.search(settings)
    imported = IMPORTED.findall(settings)
    if not source or not imported or not (root / source[1]).is_file():
        return False
    if not all((root / path).is_file() for path in imported):
        return True
    # Godot keeps the checksum of the imported source in <name>-<hash>.md5.
    checksum = root / re.sub(r"(-[0-9a-f]{32}).*$", r"\1.md5", imported[0])
    if not checksum.is_file():
        return True
    # A checkout can touch a file without changing it, and Godot then keeps the import. Only the content decides.
    if (root / source[1]).stat().st_mtime <= checksum.stat().st_mtime:
        return False
    return hashlib.md5((root / source[1]).read_bytes()).hexdigest() not in read(checksum)


def stale_entries(root):
    """Class names and asset paths that the next import has to pick up."""
    cache = root / CLASS_CACHE
    cached = dict(CACHED_CLASS.findall(read(cache))) if cache.is_file() else {}
    stale = []
    for path in project_files(root):
        text = read(root / path)
        if path.endswith(".gd"):
            declared = CLASS_NAME.search(text)
            if declared and cached.get(declared[1]) != path:
                stale.append(declared[1])
        elif asset_is_stale(root, text):
            stale.append(path.removesuffix(".import"))
    return stale
