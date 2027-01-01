"""Writes tables.blood: the character properties Swift's String and Character ask for, which std.text does not have.

Run it as `python3 -I gen_tables.py > tables.blood`. Python's unicodedata gives everything but Alphabetic, which perl gives.
"""

import subprocess
import sys
import unicodedata as ud

LETTER, ALPHABETIC, NUMERIC, DIGIT, UPPER, LOWER, TITLE, NUMBER = (1 << i for i in range(8))
TOP = 0x110000


def alphabetic():
    code = 'for (0..0x10FFFF) { next if $_ >= 0xD800 && $_ < 0xE000; print "$_\\n" if chr($_) =~ /\\p{Alphabetic}/ }'
    out = subprocess.run(["perl", "-e", code], capture_output=True, check=True, text=True).stdout
    return {int(line) for line in out.split()}


def class_of(point, alpha):
    char = chr(point)
    category = ud.category(char)
    bits = 0
    if category[0] == "L":
        bits |= LETTER
    if point in alpha or category[0] == "L":
        bits |= ALPHABETIC
    if ud.numeric(char, None) is not None:
        bits |= NUMERIC
    if ud.digit(char, None) is not None or ud.decimal(char, None) is not None:
        bits |= DIGIT
    if char.isupper():
        bits |= UPPER
    if char.islower():
        bits |= LOWER
    if category == "Lt":
        bits |= TITLE
    if category[0] == "N":
        bits |= NUMBER
    return bits


def table(name, kind, rows, about):
    print(f"/// {about}")
    print(f"const {name}: [{kind}; {len(rows)}] = [")
    line = "   "
    for row in rows:
        text = f" {row:#x},"
        if len(line) + len(text) > 100:
            print(line)
            line = "   "
        line += text
    print(line)
    print("]\n")


def runs(value):
    rows, last = [], None
    for point in range(TOP):
        got = value(point)
        if got != last:
            rows.append(point << 8 | got)
            last = got
    return rows


def main():
    alpha = alphabetic()
    print("/// Written by gen_tables.py from Unicode " + ud.unidata_version + "; do not edit.")
    print("namespace awaaz.unicode\n")
    table("CLASS_RUNS", "u32", runs(lambda p: class_of(p, alpha)),
          "Where each run of characters with one set of class bits starts: the character times 256, plus the bits.")
    table("CCC_RUNS", "u32", runs(lambda p: ud.combining(chr(p))),
          "Where each run of characters with one canonical combining class starts: the character times 256, plus the class.")
    splits, joins = [], []
    for point in range(TOP):
        parts = ud.decomposition(chr(point))
        if not parts or parts[0] == "<" or 0xAC00 <= point <= 0xD7A3:
            continue
        codes = [int(part, 16) for part in parts.split()]
        first, second = codes[0], codes[1] if len(codes) > 1 else 0
        splits.append(point << 42 | first << 21 | second)
        if second and ud.normalize("NFC", chr(first) + chr(second)) == chr(point):
            joins.append(first << 42 | second << 21 | point)
    table("SPLITS", "u64", splits,
          "Canonical decompositions by character, 21 bits each: the character, its first part, its second part or 0.")
    table("JOINS", "u64", sorted(joins),
          "Canonical compositions by parts, 21 bits each: the first part, the second part, the character.")
    wide = [p for p in range(TOP) if not 0xD800 <= p < 0xE000 and len(chr(p).upper()) > 1]
    rows = []
    for point in wide:
        codes = [ord(char) for char in chr(point).upper()] + [0]
        rows.append(point << 48 | codes[0] << 32 | codes[1] << 16 | codes[2])
    table("WIDE_UPPER", "u64", rows,
          "Characters whose uppercase is two or three characters, 16 bits each: the character, then its uppercase, 0 for none.")


sys.exit(main())
