"""What the edition scripts share: where an edition lives and how its configuration is read.

An edition is one Bible as one app (docs/SIBLINGS.md). Its configuration is
Editions/<id>/edition.json; its generated data goes to Editions/<id>/Bundle/.
"""
import json
import os
import sys

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)
sys.dont_write_bytecode = True


class EditionError(Exception):
    pass


def check(cond, msg):
    if not cond:
        raise EditionError(msg)


def edition_dir(ident):
    return os.path.join(ROOT, "Editions", ident)


def bundle_dir(ident):
    return os.path.join(edition_dir(ident), "Bundle")


def load(ident):
    path = os.path.join(edition_dir(ident), "edition.json")
    check(os.path.exists(path), f"no such edition: {path}")
    with open(path, encoding="utf-8") as fh:
        cfg = json.load(fh)
    check(cfg.get("id") == ident, f"{path}: \"id\" is {cfg.get('id')!r}, the folder is {ident!r}")
    return cfg


def dump(path, obj):
    """Minified UTF-8 JSON, as docs/DATA_FORMAT.md asks."""
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")))


def reports_dir(ident):
    path = os.path.join(TOOLS, "reports", ident)
    os.makedirs(path, exist_ok=True)
    return path
