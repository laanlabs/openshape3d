#!/usr/bin/env python3
"""List every human-readable string literal and say what happens to it.

  auto    the compiler already treats it as localisable (SwiftUI Text, Button, ...)
  wrap    plain String shown to people: gets L("...")
  skip    identifiers, file formats, logs, the assistant protocol
  review  no rule decided

usage: classify.py <DerivedData objects dir with *.stringsdata> [--only review|wrap|skip|auto] [--dir UI]
"""
import collections, json, pathlib, re, sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import swift_strings as ss
import rules

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "openshape3d"


def extracted(objects: pathlib.Path) -> dict[str, set[tuple[int, int]]]:
    out: dict[str, set[tuple[int, int]]] = {}
    for f in objects.glob("*.stringsdata"):
        d = json.loads(f.read_text())
        spots = out.setdefault(pathlib.Path(d["source"]).name, set())
        for entries in d["tables"].values():
            for e in entries:
                spots.add((e["location"]["startingLine"], e["location"]["startingColumn"]))
    return out


def classify_all(objects: pathlib.Path):
    auto = extracted(objects)
    rows = []
    for path in ss.swift_files(SRC):
        source = path.read_text()
        spots = auto.get(path.name, set())
        for lit in ss.scan(path, source):
            column = lit.start - (source.rfind("\n", 0, lit.start) + 1)
            if (lit.line, column) in spots or (lit.line, column + 1) in spots:
                decision, why = "auto", "compiler"
            elif lit.wrapped:
                decision, why = "wrapped", "L()"
            else:
                decision, why = rules.decide(lit, path.relative_to(SRC))
            rows.append((decision, why, lit))
    return rows


if __name__ == "__main__":
    objects = pathlib.Path(sys.argv[1])
    only = sys.argv[sys.argv.index("--only") + 1] if "--only" in sys.argv else None
    folder = sys.argv[sys.argv.index("--dir") + 1] if "--dir" in sys.argv else None
    rows = classify_all(objects)
    print(collections.Counter(d for d, _, _ in rows), file=sys.stderr)
    for decision, why, lit in rows:
        rel = lit.path.relative_to(SRC)
        if only and decision != only:
            continue
        if folder and rel.parts[0] != folder:
            continue
        if decision == "skip" and why == "not text" and not only:
            continue
        where = f"{lit.callee}({lit.label})" if lit.callee else f"={lit.before.strip()[-28:]}"
        print(f"{decision}\t{rel}:{lit.line}\t{lit.type_scope}.{lit.scope}\t{where}\t{lit.text[:110]!r}")
