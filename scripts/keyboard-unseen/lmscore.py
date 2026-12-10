# Score the engine's candidate pools with a small LM: lmscore.py <hf-model> <out.json> <keys,comma> <splits> <limit-per-variant>
import os
import json, sys, time, collections, numpy as np
import mlx.core as mx
from mlx_lm import load
SP = os.environ.get('KB_WORK', '.build/keyboard-unseen') + '/'
model_name, out_path, keys, splits, limit = sys.argv[1], sys.argv[2], set(sys.argv[3].split(',')), set(sys.argv[4].split(',')), int(sys.argv[5])
POOL = 12
meta = json.load(open(SP + 'unseen-meta.json'))
wide = {o['test']['id']: o for o in json.load(open(SP + 'out-wide.json'))}
model, tok = load(model_name)
hf = tok._tokenizer if hasattr(tok, '_tokenizer') else tok
V = model.args.vocab_size if hasattr(model, 'args') and hasattr(model.args, 'vocab_size') else len(hf)
def hidden(x): return model.model(x)
def head(h):
    if hasattr(model, 'lm_head'): return model.lm_head(h)
    return model.model.embed_tokens.as_linear(h)
# word-boundary token set: space-prefixed word starts, newlines and closing punctuation
PUNCT = set(',.!?;:)]}"”»…—–-')
btok = hf.convert_ids_to_tokens(list(range(V)))
neg = np.full(V, -1e9, dtype=np.float32)
for i, t in enumerate(btok):
    if t is None: continue
    if t[:1] in ('▁', 'Ġ', 'Ċ') or t[:1] == '\n' or (t and t[0] in PUNCT and len(t) <= 2): neg[i] = 0.0
print('boundary tokens', int((neg == 0).sum()), 'of', V, flush=True)
neg = mx.array(neg)
jobs = []   # (cid, cand_idx, ids, start)
counts = collections.Counter()
for cid, m in meta.items():
    if m['key'] not in keys or m['split'] not in splits or m['variant'] not in ('typo2', 'typo1', 'comp1', 'comp2'): continue
    if counts[(m['key'], m['split'], m['variant'])] >= limit: continue
    counts[(m['key'], m['split'], m['variant'])] += 1
    o = wide[cid]; pool = (o['corrections'] if m['variant'].startswith('typo') else o['completions'])[:POOL]
    ctx = ' '.join(m['context'].split(' ')[-20:])
    c_ids = tok.encode(ctx)
    for j, cand in enumerate(pool):
        f = tok.encode(ctx + ' ' + cand)
        i = 0
        while i < min(len(c_ids), len(f)) and c_ids[i] == f[i]: i += 1
        if i == 0 or i >= len(f): continue
        jobs.append((cid, j, f, i))
print('cases', sum(counts.values()), 'sequences', len(jobs), flush=True)
jobs_sorted = sorted(range(len(jobs)), key=lambda k: len(jobs[k][2]))
res = {}
t0 = time.time(); B = 48
for b in range(0, len(jobs_sorted), B):
    idxs = jobs_sorted[b:b+B]; T = max(len(jobs[k][2]) for k in idxs)
    x = np.zeros((len(idxs), T), dtype=np.int32)
    for r, k in enumerate(idxs): x[r, :len(jobs[k][2])] = jobs[k][2]
    h = hidden(mx.array(x))
    sel_b, sel_t, tgt, owner, kind = [], [], [], [], []
    for r, k in enumerate(idxs):
        _, _, f, s = jobs[k]
        for p in range(s - 1, len(f)):        # position p predicts token p+1; the last one predicts the boundary
            sel_b.append(r); sel_t.append(p); tgt.append(f[p+1] if p + 1 < len(f) else -1); owner.append(k)
    hs = h[mx.array(sel_b), mx.array(sel_t)]
    logits = head(hs).astype(mx.float32)
    lse = mx.logsumexp(logits, axis=-1)
    bnd = mx.logsumexp(logits + neg, axis=-1) - lse
    tg = mx.array([t if t >= 0 else 0 for t in tgt])
    lp = mx.take_along_axis(logits, tg[:, None], axis=-1)[:, 0] - lse
    mx.eval(lp, bnd)
    lp, bnd = np.array(lp), np.array(bnd)
    for n, k in enumerate(owner):
        d = res.setdefault(k, [0.0, 0.0, 0])
        if tgt[n] >= 0: d[0] += float(lp[n]); d[2] += 1
        else: d[1] = float(bnd[n])
    if (b // B) % 200 == 0: print(f'{b}/{len(jobs_sorted)} {time.time()-t0:.0f}s', flush=True)
out = collections.defaultdict(dict)
for k, (cid, j, f, s) in enumerate(jobs):
    out[cid][j] = res[k]
with open(out_path, 'w') as fh: json.dump(out, fh)
print('done', round(time.time() - t0), 's;', round((time.time() - t0) / max(1, sum(counts.values())) * 1000, 1), 'ms per case (batched, not a device figure)')
