#!/usr/bin/env python3
"""Inline src/dsp.js + src/worklet.js and src/stabs.js into src/app.html -> index.html (single self-contained page)."""
from pathlib import Path
root = Path(__file__).parent
dsp = (root / 'src/dsp.js').read_text() + '\n' + (root / 'src/worklet.js').read_text()
assert '</script' not in dsp
stabs = (root / 'src/stabs.js').read_text()   # vocoded voice stabs for the built-in loop (tools/voice/make_stabs.py)
assert '</script' not in stabs
(root / 'index.html').write_text((root / 'src/app.html').read_text().replace('/*__DSP__*/', dsp).replace('/*__STABS__*/', stabs))
print('built index.html')
