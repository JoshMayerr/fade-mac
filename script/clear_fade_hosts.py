#!/usr/bin/env python3
from pathlib import Path

path = Path("/etc/hosts")
begin = "# BEGIN FADE BLOCKS"
end = "# END FADE BLOCKS"

text = path.read_text() if path.exists() else ""
start = text.find(begin)

if start != -1:
    finish = text.find(end, start)
    if finish != -1:
        finish += len(end)
        while finish < len(text) and text[finish] in "\r\n":
            finish += 1
        text = text[:start].rstrip() + "\n" + text[finish:].lstrip()
        path.write_text(text)
