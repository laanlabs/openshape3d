#!/usr/bin/env python3
"""Find every string literal in Swift source, with the call it sits in.

Shared by the localisation scripts (inventory, wrap, extract, check). A small
scanner, not a parser: it understands comments, plain / multi-line / raw string
literals and `\\( ... )` interpolations, which is all these scripts need.
"""
from __future__ import annotations

import dataclasses
import pathlib
import re

IDENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")


@dataclasses.dataclass
class Literal:
    path: pathlib.Path
    start: int            # offset of the opening delimiter (including any #)
    end: int              # offset just past the closing delimiter
    line: int
    multiline: bool
    hashes: int
    # Alternating static text / interpolation source, in order.
    parts: list[tuple[str, str]]   # ("text", raw) or ("expr", source)
    callee: str = ""      # name of the call or subscript the literal is an argument of
    label: str = ""       # argument label, "" when unlabelled
    index: int = -1       # position among the call's arguments
    before: str = ""      # the source just before the literal, on its line
    wrapped: bool = False  # already the direct argument of L( ... )
    scope: str = ""       # nearest enclosing `var x` / `func x` / `init`
    type_scope: str = ""  # nearest enclosing type or extension

    @property
    def text(self) -> str:
        """The literal as written, interpolations shown as \\(...)."""
        return "".join(raw if kind == "text" else "\\(" + raw + ")" for kind, raw in self.parts)

    @property
    def static_text(self) -> str:
        return "".join(raw for kind, raw in self.parts if kind == "text")

    @property
    def has_interpolation(self) -> bool:
        return any(kind == "expr" for kind, _ in self.parts)

    def key(self) -> str:
        """The lookup key L() builds: static text unescaped, each interpolation %@.
        An LFormat literal is a printf format already and is its own key."""
        if self.callee == "LFormat":
            return unescape(self.static_text, self.multiline)
        if self.multiline:
            # Indentation is stripped from the literal as a whole, not piece by piece.
            mark = "\x00"
            whole = strip_multiline_indent("".join(raw if kind == "text" else mark for kind, raw in self.parts))
            return "%@".join(unescape(piece).replace("%", "%%") for piece in whole.split(mark))
        out = []
        for kind, raw in self.parts:
            out.append(unescape(raw).replace("%", "%%") if kind == "text" else "%@")
        return "".join(out)


def unescape(raw: str, multiline: bool = False) -> str:
    if multiline:
        raw = strip_multiline_indent(raw)
    out = []
    i = 0
    while i < len(raw):
        c = raw[i]
        if c == "\\" and i + 1 < len(raw):
            n = raw[i + 1]
            if n == "n":
                out.append("\n"); i += 2; continue
            if n == "t":
                out.append("\t"); i += 2; continue
            if n == "r":
                out.append("\r"); i += 2; continue
            if n == "0":
                out.append("\0"); i += 2; continue
            if n in "\"'\\":
                out.append(n); i += 2; continue
            if n == "u" and i + 2 < len(raw) and raw[i + 2] == "{":
                close = raw.index("}", i)
                out.append(chr(int(raw[i + 3:close], 16))); i = close + 1; continue
            if n == "\n":   # line continuation in a multi-line literal
                i += 2
                while i < len(raw) and raw[i] in " \t":
                    i += 1
                continue
        out.append(c)
        i += 1
    return "".join(out)


def strip_multiline_indent(raw: str) -> str:
    """Multi-line literals: drop the first newline, the closing line and its indentation."""
    if not raw.startswith("\n"):
        return raw
    lines = raw[1:].split("\n")
    indent = lines[-1] if lines[-1].strip() == "" else ""
    body = lines[:-1] if lines[-1].strip() == "" else lines
    return "\n".join(line[len(indent):] if line.startswith(indent) else line for line in body)


def scan(path: pathlib.Path, source: str | None = None) -> list[Literal]:
    s = path.read_text() if source is None else source
    out: list[Literal] = []
    n = len(s)
    i = 0
    line = 1
    # Stack of open brackets: (char, offset, argument index so far)
    stack: list[list] = []

    def read_string(i: int) -> tuple[int, Literal]:
        """`i` is at the first `#` or `"`. Returns (offset past the literal, literal)."""
        start = i
        hashes = 0
        while s[i] == "#":
            hashes += 1
            i += 1
        multiline = s.startswith('"""', i)
        quote = '"""' if multiline else '"'
        i += len(quote)
        closing = quote + "#" * hashes
        escape = "\\" + "#" * hashes
        parts: list[tuple[str, str]] = []
        buf_start = i
        while i < n:
            if s.startswith(closing, i):
                parts.append(("text", s[buf_start:i]))
                i += len(closing)
                break
            if s.startswith(escape, i):
                j = i + len(escape)
                if j < n and s[j] == "(":
                    parts.append(("text", s[buf_start:i]))
                    depth = 0
                    k = j
                    while k < n:
                        ch = s[k]
                        if ch == '"' or (ch == "#" and re.match(r'#+"', s[k:])):
                            k, _ = read_string(k)
                            continue
                        if ch == "(":
                            depth += 1
                        elif ch == ")":
                            depth -= 1
                            if depth == 0:
                                break
                        k += 1
                    parts.append(("expr", s[j + 1:k]))
                    i = k + 1
                    buf_start = i
                    continue
                i = j + 1
                continue
            if not multiline and s[i] == "\n":
                # Unterminated on this line: not a string after all.
                parts.append(("text", s[buf_start:i]))
                break
            i += 1
        literal = Literal(path=path, start=start, end=i, line=0, multiline=multiline,
                          hashes=hashes, parts=[p for p in parts if not (p[0] == "text" and p[1] == "")] or [("text", "")])
        return i, literal

    while i < n:
        c = s[i]
        if c == "\n":
            line += 1
            i += 1
            continue
        if s.startswith("//", i):
            j = s.find("\n", i)
            i = n if j < 0 else j
            continue
        if s.startswith("/*", i):
            depth = 1
            i += 2
            while i < n and depth:
                if s.startswith("/*", i):
                    depth += 1; i += 2
                elif s.startswith("*/", i):
                    depth -= 1; i += 2
                else:
                    if s[i] == "\n":
                        line += 1
                    i += 1
            continue
        if c == '"' or (c == "#" and re.match(r'#+"', s[i:i + 8])):
            end, literal = read_string(i)
            literal.line = line
            line_start = s.rfind("\n", 0, i) + 1
            literal.before = s[line_start:i]
            if stack:
                opener, offset, index, label_start = stack[-1][:4]
                literal.callee = callee_before(s, offset) if opener in "([" else ""
                literal.index = index
                segment = s[label_start:i]
                m = re.match(r"\s*([A-Za-z_][A-Za-z0-9_]*)\s*:\s*$", segment)
                literal.label = m.group(1) if m else ("" if segment.strip() == "" else "…")
                literal.wrapped = opener == "(" and (
                    (literal.callee in ("L", "LMark", "LFormat") and index == 0)
                    or (literal.callee == "LCount" and index in (1, 2)))
            else:
                literal.label = ""
            for entry in reversed(stack):
                if entry[0] == "{" and len(entry) > 4:
                    if not literal.scope and entry[4]:
                        literal.scope = entry[4]
                    if not literal.type_scope and entry[5]:
                        literal.type_scope = entry[5]
            out.append(literal)
            line += s.count("\n", i, end)
            i = end
            continue
        if c == "{":
            member, owner = declaration_before(s, i)
            stack.append([c, i, 0, i + 1, member, owner])
        elif c in "([":
            stack.append([c, i, 0, i + 1])
        elif c in ")]}":
            if stack:
                stack.pop()
        elif c == "," and stack:
            stack[-1][2] += 1
            stack[-1][3] = i + 1
        i += 1
    return out


MEMBER = re.compile(r"\b(?:var|let|func)\s+(`?[A-Za-z_][A-Za-z0-9_]*`?)|\b(init|subscript)\b\s*[?(<]")
OWNER = re.compile(r"\b(?:class|struct|enum|extension|protocol|actor)\s+([A-Za-z_][A-Za-z0-9_.]*)")


def declaration_before(s: str, brace: int) -> tuple[str, str]:
    """What the `{` at `brace` opens: (member name, type name), either may be ""."""
    start = max(s.rfind("\n", 0, brace), 0)
    header = s[start:brace]
    # A signature can run over several lines; take up to four more while it looks unfinished.
    for _ in range(4):
        if re.search(r"\b(var|let|func|init|subscript|class|struct|enum|extension|protocol|actor)\b", header):
            break
        previous = s.rfind("\n", 0, start)
        if previous < 0:
            break
        header = s[previous:brace]
        start = previous
    owner = OWNER.search(header)
    if owner:
        return "", owner.group(1)
    member = None
    for member in MEMBER.finditer(header):
        pass
    if member:
        return (member.group(1) or member.group(2)).strip("`"), ""
    return "", ""


def callee_before(s: str, offset: int) -> str:
    """The dotted name right before the bracket at `offset` (e.g. `Text`, `.help`, `vm.fail`)."""
    j = offset
    while j > 0 and s[j - 1] in " \t":
        j -= 1
    end = j
    while j > 0 and (s[j - 1].isalnum() or s[j - 1] in "_.?!"):
        j -= 1
    name = s[j:end]
    return name.split(".")[-1].rstrip("?!") if name else ""


def swift_files(root: pathlib.Path) -> list[pathlib.Path]:
    return sorted(p for p in root.rglob("*.swift"))
