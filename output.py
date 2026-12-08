"""Presentation-only cleanup. No identifier rewriting or code transformations."""
import re
SAVE_HEADER = '-- Saved by UniversalSynSaveInstance (Join to Copy Games) https://discord.gg/wx4ThpAsmw'
_PATTERNS = [re.compile(r'^-- \[\[ lunaux-decompiler\.dev \|.* \]\]$'),re.compile(r'^-- \[\[ Luau version \d+ \| Types version \d+ \| took .* \]\]$')]
def clean_source_header(text, include_save_header=True):
    removed=False
    for _ in range(32):
        line,sep,rest=text.partition('\n')
        if not sep:break
        line=line.rstrip('\r')
        recognized=line==SAVE_HEADER or any(p.fullmatch(line) for p in _PATTERNS) or line.startswith(('-- Decompiled with ', '-- Decompiled using ', '-- Executor:'))
        if not recognized and not (removed and not line.strip()):break
        text=rest;removed=True
    if include_save_header and text!=SAVE_HEADER and not text.startswith(SAVE_HEADER+'\n'):
        return SAVE_HEADER+'\n\n'+text
    return text
