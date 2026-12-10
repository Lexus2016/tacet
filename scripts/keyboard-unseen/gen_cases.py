import os
import glob, json, random, sys, collections
SP = os.environ.get('KB_WORK', '.build/keyboard-unseen') + '/'
ROWS = {'uk': ["йцукенгшщзхї", "фівапролджє", "ячсмитьбюґ"], 'en': ["qwertyuiop", "asdfghjkl", "zxcvbnm"]}
SOURCES = {'uk': ('corp/ukr_news_2019_100K', 'uk1m'), 'en': ('corp/eng_news_2024_100K', 'en1m'),
           'uk-wiki': ('corp/ukr_wikipedia_2021_100K', 'uk1m')}
N_TARGETS = int(sys.argv[1]) if len(sys.argv) > 1 else 2000

def read(path):
    out = []
    for line in open(path, encoding='utf-8'):
        if '\t' in line:
            i, s = line.rstrip('\n').split('\t', 1)
            out.append((int(i), s.strip()))
    return out

def neighbors(lang):
    rows = ROWS[lang]; width = max(map(len, rows)); pts = {}
    for r, letters in enumerate(rows):
        for c, ch in enumerate(letters):
            pts[ch] = (c + (width - len(letters)) / 2, r)
    return {ch: sorted(o for o, q in pts.items() if o != ch and (p[0]-q[0])**2 + (p[1]-q[1])**2 <= 1.7) for ch, p in pts.items()}

def osa(a, b):
    D = [[0]*(len(b)+1) for _ in range(len(a)+1)]
    for i in range(len(a)+1): D[i][0] = i
    for j in range(len(b)+1): D[0][j] = j
    for i in range(1, len(a)+1):
        for j in range(1, len(b)+1):
            D[i][j] = min(D[i-1][j]+1, D[i][j-1]+1, D[i-1][j-1]+(a[i-1] != b[j-1]))
            if i > 1 and j > 1 and a[i-1] == b[j-2] and a[i-2] == b[j-1]: D[i][j] = min(D[i][j], D[i-2][j-2]+1)
    return D[-1][-1]

def slip(word, near, rnd):
    t = list(word)
    at = 1 + rnd.randrange(len(t) - 1)
    kind = rnd.randrange(10); nb = near.get(t[at], [])
    if kind <= 3 and nb: t[at] = rnd.choice(nb)
    elif kind in (4, 5): del t[at]
    elif kind in (6, 7) and at < len(t) - 1: t[at], t[at+1] = t[at+1], t[at]
    elif kind == 8 and nb: t.insert(at, rnd.choice(nb))
    else: t.insert(at, t[at])
    return ''.join(t)

cases, meta = [], {}
for key, (corpus, trainkey) in SOURCES.items():
    lang = key.split('-')[0]
    rnd = random.Random(20261210 + len(key)); near = neighbors(lang)
    train = set(s for _, s in read(glob.glob(SP + trainkey + '/*/*sentences.txt')[0])) if key != 'uk-wiki' or True else set()
    sents = [(i, s) for i, s in read(glob.glob(SP + corpus + '/*/*sentences.txt')[0]) if s not in train]
    rnd.shuffle(sents); picked = 0
    letters = set('абвгґдеєжзиіїйклмнопрстуфхцчшщьюя' if lang == 'uk' else 'abcdefghijklmnopqrstuvwxyz')
    for sid, sent in sents:
        if picked >= N_TARGETS: break
        toks = sent.split(' ')
        ok = [k for k in range(1, len(toks)) if len(toks[k]) >= 4 and all(c in letters for c in toks[k].lower())
              and toks[k-1][-1:].isalpha() and 1 <= k]
        if not ok: continue
        k = rnd.choice(ok); target = toks[k].lower(); context = ' '.join(toks[:k])
        split = 'dev' if sid % 2 == 0 else 'test'
        # skip the rare target that is not typed in lower case in the sentence (names, sentence starts)
        t2 = t1 = None
        for _ in range(40):
            c = slip(target, near, rnd)
            if osa(c, target) == 1 and t1 is None: t1 = c
            if t1 is not None and t2 is None:
                c2 = slip(c if osa(c, target) == 1 else t1, near, rnd)
                if osa(c2, target) == 2: t2 = c2
            if t1 and t2: break
        if not (t1 and t2): continue
        base = f'{key}-{split}-{sid}'
        variants = {'typo2': (t2, 'correction'), 'typo1': (t1, 'correction'), 'comp1': (target[:1], 'completion'),
                    'comp2': (target[:2], 'completion'), 'next': ('', 'prediction')}
        for name, (typed, kind) in variants.items():
            cid = f'{base}-{name}'
            cases.append({'id': cid, 'language': lang, 'kind': kind, 'before': context + ' ' + typed,
                          'after': ' next.', 'accepted': [target]})
            meta[cid] = {'key': key, 'split': split, 'sid': sid, 'variant': name, 'context': context, 'typed': typed, 'target': target}
        picked += 1
    print(key, 'targets', picked, 'sentences available', len(sents))
with open(SP + 'unseen-cases.json', 'w') as f: json.dump({'cases': cases}, f, ensure_ascii=False)
with open(SP + 'unseen-meta.json', 'w') as f: json.dump(meta, f, ensure_ascii=False)
for lang in ('uk', 'en'):
    with open(SP + f'unseen-{lang}.json', 'w') as f: json.dump({'cases': [c for c in cases if c['id'].startswith(lang + '-')]}, f, ensure_ascii=False)
with open(SP + 'unseen-ukwiki.json', 'w') as f: json.dump({'cases': [c for c in cases if c['id'].startswith('uk-wiki-')]}, f, ensure_ascii=False)
print('total cases', len(cases), collections.Counter(m['variant'] for m in meta.values()))
print([ (m['context'][-25:], m['typed'], m['target']) for m in list(meta.values())[:3]])
