#!/usr/bin/env python3
"""Wrap the plain string literals that people see in L( ... ).

One-off tool used to introduce localisation; kept so the audit can be re-run
when new text is added. A sentence written as several literals joined by `+`
is wrapped as one.

usage: wrap.py <objects dir with *.stringsdata> [--lines extra-wrap-lines.txt] [--apply]
"""
import collections, pathlib, re, sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import swift_strings as ss
import classify
import rules

SRC = classify.SRC


def main() -> None:
    objects = pathlib.Path(sys.argv[1])
    apply = "--apply" in sys.argv
    extra: dict[str, set[int]] = collections.defaultdict(set)
    if "--lines" in sys.argv:
        for row in pathlib.Path(sys.argv[sys.argv.index("--lines") + 1]).read_text().split():
            name, numbers = row.split(":")
            extra[name].update(int(n) for n in numbers.split(","))
    by_file: dict[pathlib.Path, list] = collections.defaultdict(list)
    for decision, why, lit in classify.classify_all(objects):
        by_file[lit.path].append((decision, lit))
    total = 0
    for path, rows in sorted(by_file.items()):
        source = path.read_text()
        wanted = extra.get(path.stem, set())
        # Group literals joined by `+` into chains.
        chains: list[list] = []
        for decision, lit in rows:
            if chains and re.fullmatch(r"\s*\+\s*", source[chains[-1][-1][1].end:lit.start] or "x"):
                chains[-1].append((decision, lit))
            else:
                chains.append([(decision, lit)])
        edits: list[tuple[int, int]] = []
        for chain in chains:
            decisions = {d for d, _ in chain}
            if "wrapped" in decisions or "auto" in decisions:
                continue
            wrap = "wrap" in decisions or any(
                lit.line in wanted and rules.looks_like_text(lit) and lit.label not in ("name", "id")
                for _, lit in chain)
            if not wrap:
                continue
            edits.append((chain[0][1].start, chain[-1][1].end))
        total += len(edits)
        if apply and edits:
            for start, end in sorted(edits, reverse=True):
                source = source[:start] + "L(" + source[start:end] + ")" + source[end:]
            path.write_text(source)
    print(f"{total} strings {'wrapped' if apply else 'to wrap'}")


if __name__ == "__main__":
    main()
