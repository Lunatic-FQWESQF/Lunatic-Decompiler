"""Presentation cleanup only; attribution/licenses remain in project source."""
import re
_PATTERNS = [re.compile(r'^-- \[\[ lunaux-decompiler\.dev \|.* \]\]$'),re.compile(r'^-- \[\[ Luau version \d+ \| Types version \d+ \| took .* \]\]$')]
def clean_source_header(text):
    removed=False
    for _ in range(2):
        line,sep,rest=text.partition('\n')
        if not sep or not any(p.fullmatch(line.rstrip('\r')) for p in _PATTERNS): break
        text=rest;removed=True
    if removed:
        if text.startswith('\r\n'):text=text[2:]
        elif text.startswith('\n'):text=text[1:]
    return text
