"""Build the read-only keymap search index from the printable guide."""

import argparse
from html.parser import HTMLParser
import json
from pathlib import Path
import shutil
import tempfile

SHEETS = Path(__file__).resolve().parents[1] / "docs" / "cheatsheets"


class KeyCells(HTMLParser):
    """Read key/description pairs, never keycaps from prose or examples."""

    def __init__(self):
        super().__init__()
        self.entries = []
        self.has_key = self.divider = False
        self.section = self.group = ""
        self.text = None
        self.note = False
        self.row = []

    def handle_starttag(self, tag, attrs):
        classes = dict(attrs).get("class", "").split()
        if tag == "tr":
            self.row = []
            self.divider = "divider" in classes
        if tag in ("h2", "td"):
            self.text = []
            self.has_key = False
            self.note = "note" in classes
        # Suffixes such as {obj} in the key cell are part of a chord.
        key_cell = tag == "span" and self.has_key and len(self.row) % 2 == 0
        if tag == "span" and "note" in classes and not key_cell:
            self.note = True
        if tag == "kbd" and not self.note:
            self.has_key = True

    def handle_data(self, data):
        if self.text is not None and not self.note:
            self.text.append(data)

    def handle_endtag(self, tag):
        if tag in ("h2", "td"):
            value = " ".join("".join(self.text).split())
            self.text = None
            if tag == "h2":
                self.section, self.group = value, ""
            elif self.divider:
                self.group = value
            else:
                self.row.append((value, self.has_key))
        if tag != "tr" or self.divider:
            return
        # The first card uses three pairs per row. Its namespace prefixes
        # are categories, not bindings. Only the standalone group has actions.
        if self.section == "Leader Namespaces" and not self.group:
            return
        context = " / ".join(filter(None, (self.section, self.group)))
        for (keys, has_key), (desc, _) in zip(self.row[::2], self.row[1::2]):
            if has_key and desc:
                self.entries.append({"keys": keys, "desc": desc, "context": context})


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--check", action="store_true")
    args = cli.parse_args()
    sheet = KeyCells()
    sheet.feed((SHEETS / "keymaps.html").read_text(encoding="utf-8"))
    sheet.close()
    if not sheet.entries:
        raise SystemExit("No key cells found in keymaps.html")
    rows = (json.dumps(entry, ensure_ascii=False) for entry in sheet.entries)
    content = "[\n  " + ",\n  ".join(rows) + "\n]\n"
    path = SHEETS / "keymaps.json"
    if path.is_symlink():
        raise SystemExit("Refusing a symlink for the generated keymap index")
    if args.check:
        if not path.is_file() or path.read_text(encoding="utf-8") != content:
            raise SystemExit("Stale keymap index. Run python3 scripts/keymap-index.py")
    else:
        # A reader must see a complete index even if generation is interrupted.
        # Keep the temporary file on the destination filesystem for replace().
        with tempfile.TemporaryDirectory(dir=path.parent) as directory:
            staged = Path(directory) / path.name
            staged.write_text(content, encoding="utf-8")
            if path.exists():
                shutil.copymode(path, staged)
            staged.replace(path)


if __name__ == "__main__":
    main()
