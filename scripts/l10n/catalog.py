#!/usr/bin/env python3
"""Keep openshape3d/Localizable.xcstrings in step with the source.

  catalog.py sync [objects-dir]   add the keys the source uses, drop the ones it no longer does.
                                  L()/LMark()/LCount() keys are read from the source; with the
                                  build's objects dir (the folder of *.stringsdata) the keys the
                                  compiler collects from SwiftUI are synced too.
  catalog.py missing <lang>       print, as JSON, the keys that language has no translation for
  catalog.py merge <lang> <json>  take translations from a {"key": "translation"} file
  catalog.py check                exit 1 unless every key has every language with matching placeholders
  catalog.py export <lang>        print that language's {"key": "translation"} table (the web app's)
"""
from __future__ import annotations

import json, pathlib, re, sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import swift_strings as ss

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "openshape3d"
CATALOG = SRC / "Localizable.xcstrings"
LANGUAGES = ["de", "es", "fr", "it", "ja", "ko", "zh-Hans"]
SPECIFIER = re.compile(r"%(?:(\d+)\$)?([-+ 0#]*\d*(?:\.\d+)?(?:@|lld|llu|ld|d|u|lf|f|s)|%)")


def load() -> dict:
    if CATALOG.exists():
        return json.loads(CATALOG.read_text())
    return {"sourceLanguage": "en", "strings": {}, "version": "1.0"}


def save(catalog: dict) -> None:
    catalog["strings"] = dict(sorted(catalog["strings"].items(), key=lambda kv: (kv[0].lower(), kv[0])))
    CATALOG.write_text(json.dumps(catalog, indent=2, ensure_ascii=False, separators=(",", " : ")) + "\n")


def source_keys(root: pathlib.Path = SRC) -> dict[str, str]:
    """key -> first place it is used, for every L / LMark / LCount literal."""
    keys: dict[str, str] = {}
    for path in ss.swift_files(root):
        source = path.read_text()
        chain: list = []

        def flush() -> None:
            if chain:
                key = "".join(l.key() for l in chain)
                keys.setdefault(key, f"{path.relative_to(root)}:{chain[0].line}")
                chain.clear()

        for lit in ss.scan(path, source):
            if not lit.wrapped:
                # L("Back", context: "navigation") is the key "Back [navigation]".
                if chain and lit.label == "context" and lit.callee in ("L", "LMark"):
                    key = "".join(l.key() for l in chain) + f" [{lit.static_text}]"
                    keys.setdefault(key, f"{path.relative_to(root)}:{chain[0].line}")
                    chain.clear()
                flush()
                continue
            if chain and not re.fullmatch(r"\s*\+\s*", source[chain[-1].end:lit.start]):
                flush()
            chain.append(lit)
        flush()
    keys.pop("", None)
    return keys


def compiler_keys(objects: pathlib.Path) -> set[str]:
    keys: set[str] = set()
    for f in objects.glob("*.stringsdata"):
        for entries in json.loads(f.read_text())["tables"].values():
            keys.update(e["key"] for e in entries)
    keys.discard("")
    return keys


def specifiers(text: str) -> list[str]:
    """The placeholders in a string, order-independent: '%@' x2 and '%1$@ %2$@' compare equal."""
    return sorted(kind for _, kind in SPECIFIER.findall(text) if kind != "%")


def translated(entry: dict, language: str) -> str | None:
    unit = entry.get("localizations", {}).get(language, {}).get("stringUnit")
    return unit["value"] if unit and unit.get("state") == "translated" else None


def sync(objects: pathlib.Path | None) -> None:
    catalog = load()
    strings = catalog["strings"]
    manual = source_keys()
    for key in manual:
        strings.setdefault(key, {})["extractionState"] = "manual"
    for key, entry in list(strings.items()):
        if entry.get("extractionState") == "manual" and key not in manual:
            if objects is None:
                del strings[key]
            else:
                entry.pop("extractionState")
    if objects is not None:
        compiled = compiler_keys(objects)
        for key in compiled:
            strings.setdefault(key, {})
        for key, entry in list(strings.items()):
            if key not in compiled and key not in manual:
                del strings[key]
    save(catalog)
    print(f"{len(strings)} keys ({len(manual)} from L(), {len(strings) - len(manual)} from SwiftUI)")


def missing(language: str) -> dict[str, str]:
    return {k: "" for k, e in load()["strings"].items() if translated(e, language) is None and not untranslatable(k)}


def untranslatable(key: str) -> bool:
    """Nothing but placeholders, digits and punctuation: the same in every language."""
    return not re.search(r"[A-Za-z]", SPECIFIER.sub("", key))


def merge(language: str, path: pathlib.Path) -> None:
    catalog = load()
    strings = catalog["strings"]
    taken = skipped = 0
    for key, value in json.loads(path.read_text()).items():
        if key not in strings or not isinstance(value, str) or not value.strip():
            skipped += 1
            continue
        if specifiers(key) != specifiers(value):
            print(f"placeholders differ, not taken: {key!r} -> {value!r}", file=sys.stderr)
            skipped += 1
            continue
        strings[key].setdefault("localizations", {})[language] = {
            "stringUnit": {"state": "translated", "value": value}}
        taken += 1
    save(catalog)
    print(f"{language}: {taken} taken, {skipped} skipped")


def check() -> int:
    catalog = load()
    problems = 0
    for key in source_keys():
        if key not in catalog["strings"]:
            print(f"not in the catalog (run catalog.py sync): {key!r}")
            problems += 1
    for key, entry in catalog["strings"].items():
        if untranslatable(key):
            continue
        for language in LANGUAGES:
            value = translated(entry, language)
            if value is None:
                print(f"{language}: no translation for {key!r}")
                problems += 1
            elif specifiers(key) != specifiers(value):
                print(f"{language}: placeholders differ in {key!r}: {value!r}")
                problems += 1
    print(f"{len(catalog['strings'])} keys, {len(LANGUAGES)} languages, {problems} problem(s)")
    return 1 if problems else 0


def export(language: str) -> dict[str, str]:
    out = {}
    for key, entry in load()["strings"].items():
        value = translated(entry, language)
        if value is not None and value != key:
            out[key] = value
    return out


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    if command == "sync":
        sync(pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else None)
    elif command == "missing":
        print(json.dumps(missing(sys.argv[2]), indent=1, ensure_ascii=False))
    elif command == "merge":
        merge(sys.argv[2], pathlib.Path(sys.argv[3]))
    elif command == "check":
        sys.exit(check())
    elif command == "export":
        print(json.dumps(export(sys.argv[2]), indent=1, ensure_ascii=False, sort_keys=True))
    else:
        sys.exit(__doc__)
