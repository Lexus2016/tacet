import json, math, pickle, re, sys, os, collections
SP = os.environ.get('KB_WORK', '.build/keyboard-unseen') + '/'
WORD = re.compile(r"[^\W\d_]+")
POOL = 12
meta = json.load(open(SP + 'unseen-meta.json'))
wide = {o['test']['id']: o for o in json.load(open(SP + 'out-wide.json'))}
TRI = {k: pickle.load(open(SP + f'tri-{k}.pkl', 'rb')) for k in ('uk', 'en')}
def lm_file(n):
    p = SP + n
    return {cid: {int(j): v for j, v in d.items()} for cid, d in json.load(open(p)).items()} if os.path.exists(p) else None
LMS = {'gemma': lm_file('lm-gemma.json'), 'qwen': lm_file('lm-qwen.json')}

def tri_score(lang, ctx, cand, minc):
    uni, bi, tri, total = TRI[lang]
    w = ['<s>'] + [x.lower() for x in WORD.findall(ctx)][-2:]
    c = cand.lower().replace(' ', '')       # a word split is scored as its first word only
    c = (WORD.findall(cand.lower()) or [c])[0]
    w1, w2 = (w[-2], w[-1]) if len(w) >= 2 else ('<s>', w[-1])
    n3 = tri.get((w1, w2, c), 0); n2c = bi.get((w1, w2), 0)
    if n3 >= minc and n2c: return math.log(n3 / n2c)
    n2 = bi.get((w2, c), 0); n1c = uni.get(w2, 0)
    if n2 >= minc and n1c: return math.log(0.4 * n2 / n1c)
    return math.log(0.16 * max(uni.get(c, 0), 0.5) / total)

def pool_of(cid):
    o = wide[cid]; m = meta[cid]
    return (o['corrections'] if m['variant'].startswith('typo') else o['completions'])[:POOL]

def scores(cid, scorer):
    m = meta[cid]; pool = pool_of(cid); lang = m['key'].split('-')[0]
    if scorer.startswith('tri'):
        minc = int(scorer[3:] or 2)
        return [tri_score(lang, m['context'], c, minc) for c in pool]
    lm = LMS[scorer]
    if lm is None or cid not in lm: return None
    out = []
    for j in range(len(pool)):
        v = lm[cid].get(j)
        out.append(v[0] + v[1] if v else -1e9)
    return out

def rank(cid, scorer, lam):
    pool = pool_of(cid)
    if scorer == 'engine': return pool
    s = scores(cid, scorer)
    if s is None: return None
    key = lambda j: s[j] - lam * math.log2(1 + j)
    return [pool[j] for j in sorted(range(len(pool)), key=key, reverse=True)]

def evaluate(scorer, lam, ids):
    tot = collections.defaultdict(lambda: [0, 0, 0])
    for cid in ids:
        m = meta[cid]; r = rank(cid, scorer, lam)
        if r is None: continue
        t = m['target']; low = [x.lower() for x in r]
        g = tot[(m['key'], m['variant'])]; g[0] += 1; g[1] += (low[:1] == [t]); g[2] += (t in low[:3])
    return tot

if __name__ == '__main__':
    scorers = sys.argv[1].split(',')
    lams = [0, 0.5, 1, 1.5, 2, 3, 4, 6, 8, 12]
    ids = {sp: [c for c, m in meta.items() if m['split'] == sp and m['variant'] in ('typo2', 'typo1', 'comp1', 'comp2')] for sp in ('dev', 'test')}
    for lang in ('uk', 'en', 'uk-wiki'):
        base = evaluate('engine', 0, [c for c in ids['test'] if meta[c]['key'] == lang])
        print(f'\n=== {lang} (test, n={base[(lang, "typo2")][0]} per variant; pool of {POOL}) ===')
        print(f"{'engine order':22}" + '  '.join(f"{v}: {base[(lang,v)][1]/base[(lang,v)][0]*100:5.1f}/{base[(lang,v)][2]/base[(lang,v)][0]*100:5.1f}" for v in ('typo2', 'typo1', 'comp1', 'comp2')))
        for sc in scorers:
            if sc.startswith(('gemma', 'qwen')) and lang == 'uk-wiki': continue
            best = None
            for lam in lams:     # tune on dev: typo2 + typo1 first slot, equal weight
                d = evaluate(sc, lam, [c for c in ids['dev'] if meta[c]['key'] == lang])
                if not d: break
                val = sum(d[(lang, v)][1] / d[(lang, v)][0] for v in ('typo2', 'typo1'))
                if best is None or val > best[0]: best = (val, lam)
            if best is None: print(sc, ': no scores yet'); continue
            t = evaluate(sc, best[1], [c for c in ids['test'] if meta[c]['key'] == lang])
            print(f"{sc + ' λ=' + str(best[1]):22}" + '  '.join(f"{v}: {t[(lang,v)][1]/t[(lang,v)][0]*100:5.1f}/{t[(lang,v)][2]/t[(lang,v)][0]*100:5.1f}" for v in ('typo2', 'typo1', 'comp1', 'comp2')) + '   (first/top3 %)')
