# Word trigram from the 1M training corpus, stupid backoff; sizes of pruned variants are reported.
import os
import glob, re, sys, json, collections, math, pickle
SP = os.environ.get('KB_WORK', '.build/keyboard-unseen') + '/'
WORD = re.compile(r"[^\W\d_]+")
def sentences(key):
    path = glob.glob(SP + {'uk': 'uk1m', 'en': 'en1m'}[key] + '/*/*sentences.txt')[0]
    for line in open(path, encoding='utf-8'):
        if '\t' in line: yield line.split('\t', 1)[1]
for key in ('uk', 'en'):
    uni, bi, tri = collections.Counter(), collections.Counter(), collections.Counter()
    for s in sentences(key):
        w = ['<s>'] + [x.lower() for x in WORD.findall(s)]
        uni.update(w); bi.update(zip(w, w[1:])); tri.update(zip(w, w[1:], w[2:]))
    total = sum(uni.values())
    print(key, 'tokens', total, 'unigrams', len(uni), 'bigrams', len(bi), 'trigrams', len(tri), flush=True)
    for m in (2, 3, 5):
        nb = sum(1 for c in bi.values() if c >= m); nt = sum(1 for c in tri.values() if c >= m)
        print(f'  count>={m}: bigrams {nb:,}  trigrams {nt:,}  ~size at 6 B/entry (16-bit hash + 8-bit count + overhead): {(nb + nt) * 6 / 1e6:.1f} MB')
    with open(SP + f'tri-{key}.pkl', 'wb') as f: pickle.dump((dict(uni), {k: v for k, v in bi.items() if v >= 2}, {k: v for k, v in tri.items() if v >= 2}, total), f)
