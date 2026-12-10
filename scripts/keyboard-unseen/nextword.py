import os
import json, pickle, re, sys, time, collections, numpy as np
import mlx.core as mx
from mlx_lm import load
SP = os.environ.get('KB_WORK', '.build/keyboard-unseen') + '/'
N = int(sys.argv[1]); WORD = re.compile(r"[^\W\d_]+")
meta = json.load(open(SP + 'unseen-meta.json'))
head = {o['test']['id']: o for o in json.load(open(SP + 'out-head.json'))}
model, tok = load('mlx-community/gemma-3-270m-4bit'); hf = tok._tokenizer
V = model.args.vocab_size
def logits_last(batch_ids):
    T = max(map(len, batch_ids)); x = np.zeros((len(batch_ids), T), dtype=np.int32)
    for r, ids in enumerate(batch_ids): x[r, :len(ids)] = ids
    h = model.model(mx.array(x)); last = mx.array([len(i) - 1 for i in batch_ids])
    hs = h[mx.arange(len(batch_ids)), last]
    lg = model.lm_head(hs) if hasattr(model, 'lm_head') else model.model.embed_tokens.as_linear(hs)
    return lg.astype(mx.float32)
strs = hf.convert_ids_to_tokens(list(range(V)))
start = np.array([bool(s) and s[0] == '▁' and len(s) > 1 and s[1:].isalpha() for s in strs])
boundary = np.array([bool(s) and (s[0] in ('▁', '\n') or s[0] in ',.!?;:)"»”') for s in strs])
res = {}
for key in ('uk', 'en'):
    ids = [c for c, m in meta.items() if m['key'] == key and m['split'] == 'test' and m['variant'] == 'next'][:N]
    uni, bi, tri, total = pickle.load(open(SP + f'tri-{key}.pkl', 'rb'))
    # trigram next-word index (count>=3), built once
    by2, by1 = collections.defaultdict(list), collections.defaultdict(list)
    for (a, b, c), n in tri.items():
        if n >= 3: by2[(a, b)].append((n, c))
    for (a, c), n in bi.items():
        if n >= 3: by1[a].append((n, c))
    for d in (by2, by1):
        for k in d: d[k] = [c for _, c in sorted(d[k], reverse=True)[:5]]
    t0 = time.time(); hit = collections.Counter(); n_cases = 0
    for cid in ids:
        m = meta[cid]; target = m['target']; ctx = ' '.join(m['context'].split(' ')[-20:])
        c_ids = tok.encode(ctx); n_cases += 1
        lg = logits_last([c_ids])[0]; lse = mx.logsumexp(lg); lp = np.array(lg - lse)
        firsts = [int(i) for i in np.argsort(-np.where(start, lp, -1e9))[:40]]
        seqs = [c_ids + [f] for f in firsts]; score = [float(lp[f]) for f in firsts]; done = [False] * 40
        for _ in range(3):
            live = [i for i in range(40) if not done[i]]
            if not live: break
            lgs = logits_last([seqs[i] for i in live]); lse2 = mx.logsumexp(lgs, axis=-1); arg = np.array(mx.argmax(lgs, axis=-1)); lpm = np.array(mx.max(lgs, axis=-1) - lse2)
            for r, i in enumerate(live):
                t = int(arg[r])
                if boundary[t] or t == tok.eos_token_id: done[i] = True
                else: seqs[i].append(t); score[i] += float(lpm[r])
        words = {}
        for i in range(40):
            w = ''.join(strs[t] for t in seqs[i][len(c_ids):]).replace('▁', '').lower()
            if w.isalpha() and (w not in words or score[i] > words[w]): words[w] = score[i]
        top3 = [w for w, _ in sorted(words.items(), key=lambda kv: -kv[1])[:3]]
        toks = ['<s>'] + [x.lower() for x in WORD.findall(ctx)]
        w1, w2 = (toks[-2], toks[-1]) if len(toks) >= 2 else ('<s>', toks[-1])
        tg = (by2.get((w1, w2), []) + [c for c in by1.get(w2, []) if c not in by2.get((w1, w2), [])])
        tg3 = []
        for c in tg:
            if c not in tg3 and c != '<s>': tg3.append(c)
        tg3 = tg3[:3]
        e = head[cid]
        hit['gemma_top1'] += top3[:1] == [target]; hit['gemma_top3'] += target in top3
        hit['tri_top1'] += tg3[:1] == [target]; hit['tri_top3'] += target in tg3
        hit['engine_top1'] += bool(e['first']); hit['engine_top3'] += bool(e['visible'])
    print(key, 'n', n_cases, {k: round(v / n_cases * 100, 1) for k, v in sorted(hit.items())}, f'{(time.time()-t0)/n_cases*1000:.0f} ms/case (batched Mac)', flush=True)
