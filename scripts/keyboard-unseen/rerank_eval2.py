import os
import sys, math, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rerank_eval as R
def osa(a, b):
    D = [[0]*(len(b)+1) for _ in range(len(a)+1)]
    for i in range(len(a)+1): D[i][0] = i
    for j in range(len(b)+1): D[0][j] = j
    for i in range(1, len(a)+1):
        for j in range(1, len(b)+1):
            D[i][j] = min(D[i-1][j]+1, D[i][j-1]+1, D[i-1][j-1]+(a[i-1] != b[j-1]))
            if i > 1 and j > 1 and a[i-1] == b[j-2] and a[i-2] == b[j-1]: D[i][j] = min(D[i][j], D[i-2][j-2]+1)
    return D[-1][-1]
dist_cache = {}
def dists(cid):
    if cid not in dist_cache:
        m = R.meta[cid]; typed = m['typed'].lower()
        dist_cache[cid] = [osa(typed, c.lower().replace(' ', '')) if m['variant'].startswith('typo') else 1 for c in R.pool_of(cid)]
    return dist_cache[cid]
def rank2(cid, scorer, lam, mu):
    pool = R.pool_of(cid)
    s = R.scores(cid, scorer)
    if s is None: return None
    d = dists(cid)
    return [pool[j] for j in sorted(range(len(pool)), key=lambda j: s[j] - lam * math.log2(1 + j) - mu * max(0, d[j] - 1), reverse=True)]
def evaluate2(scorer, lam, mu, ids):
    tot = collections.defaultdict(lambda: [0, 0, 0])
    for cid in ids:
        m = R.meta[cid]; r = rank2(cid, scorer, lam, mu)
        if r is None: continue
        low = [x.lower() for x in r]; g = tot[(m['key'], m['variant'])]; g[0] += 1; g[1] += (low[:1] == [m['target']]); g[2] += (m['target'] in low[:3])
    return tot
if __name__ == '__main__':
    scorers = sys.argv[1].split(',')
    ids = {sp: [c for c, m in R.meta.items() if m['split'] == sp and m['variant'] in ('typo2', 'typo1', 'comp1', 'comp2')] for sp in ('dev', 'test')}
    for lang in ('uk', 'en'):
        base = R.evaluate('engine', 0, [c for c in ids['test'] if R.meta[c]['key'] == lang])
        print(f'\n=== {lang} test (first/top3 %); engine order: ' + '  '.join(f"{v} {base[(lang,v)][1]/base[(lang,v)][0]*100:.1f}/{base[(lang,v)][2]/base[(lang,v)][0]*100:.1f}" for v in ('typo2', 'typo1', 'comp1', 'comp2')))
        for sc in scorers:
            best = None
            dev = [c for c in ids['dev'] if R.meta[c]['key'] == lang]
            for lam in (0, 1, 2, 3, 4, 6, 8, 12):
                for mu in (0, 1, 2, 3, 4, 6, 8):
                    d = evaluate2(sc, lam, mu, dev)
                    if not d: continue
                    val = d[(lang, 'typo2')][1] / d[(lang, 'typo2')][0] + d[(lang, 'typo1')][1] / d[(lang, 'typo1')][0]
                    if best is None or val > best[0]: best = (val, lam, mu)
            if best is None: print(sc, 'no scores'); continue
            t = evaluate2(sc, best[1], best[2], [c for c in ids['test'] if R.meta[c]['key'] == lang])
            print(f"{sc:7} λ={best[1]:<3} μ={best[2]:<3}" + '  '.join(f"{v} {t[(lang,v)][1]/t[(lang,v)][0]*100:5.1f}/{t[(lang,v)][2]/t[(lang,v)][0]*100:5.1f}" for v in ('typo2', 'typo1', 'comp1', 'comp2')))
