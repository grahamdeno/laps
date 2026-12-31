"""Makes the word files Jonas's own voice reads on the device, from misaki 0.7.4's British lists (Apache 2.0) and the small tagger trained by train_tagger.py.
    python3 make_words.py tagger.json out_folder
Each file is lines sorted by their bytes, so the app looks a word up in place and never loads the whole list."""
import json, pathlib, sys
from importlib import resources
import spacy
from misaki import data
tagger, out = json.load(open(sys.argv[1])), pathlib.Path(sys.argv[2])
def put(name, lines): (out / name).write_bytes(b'\n'.join(sorted(l.encode() for l in lines)) + b'\n')
def entry(k, v): return f'{k}\t' + (v if isinstance(v, str) else ';'.join(f'{t}={p or ""}' for t, p in v.items()))
for f in ('gb_gold', 'gb_silver'):
    d = json.loads((resources.files(data) / f'{f}.json').read_text(encoding='utf-8'))
    assert not any('\t' in k or '\n' in k for k in d)
    put(f'{f}.txt', [entry(k, v) for k, v in d.items()])
# How spaCy takes contractions and short forms apart.
rules = spacy.load('en_core_web_sm').tokenizer.rules
ok = lambda s: s.isascii() and any(c.isalpha() for c in s) and all(c.isalpha() or c in ".'" for c in s)
put('splits.txt', [f'{k}\t' + ' '.join(p[65] for p in v) for k, v in rules.items() if ok(k)])
# Which part of speech: S and a word is always that; the rest are votes.
least = 250
votes = {f: {t: v for t, v in d.items() if abs(v) >= least} for f, d in tagger['weights'].items()}
put('tags.txt', [f'S{w}\t{t}' for w, t in tagger['sure'].items()] + [f'{f}\t' + ' '.join(f'{t}={v}' for t, v in d.items()) for f, d in votes.items() if d])
