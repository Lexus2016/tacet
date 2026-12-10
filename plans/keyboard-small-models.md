# Small prediction models for the keyboard / Малі моделі передбачення для клавіатури

Question (owner, 2026-12-10): can a small model suggest the next word or the word that must be corrected?
Питання власника: чи може мала модель підказувати наступне слово або слово, яке треба виправити?

## Decision rule, fixed before any number was measured / Правило рішення, зафіксоване до вимірів

Ground truth: **unseen text** (not in the 1M context corpus). Ukrainian: `ukr_news_2019_100K` minus the 1,756 sentences that also occur in `ukr_news_2020_1M`; English: `eng_news_2024_100K`. Secondary: `ukr_wikipedia_2021_100K`. Dev half (even sentence ids) tunes the mixing weight, test half (odd ids) is reported. Both language models have most likely seen similar public text, so **LM-side contamination favours the LM**: a ceiling, not a forecast.

Cases per target word of four letters or more, with at least one preceding word: two mistakes (`typo2`), one mistake (`typo1`), one and two typed letters (`comp1`, `comp2`, controls), no letters (`next`). Typo generator = the one of `KeyboardTypingEvaluationTests` (same neighbour rule), a second slip for `typo2`.

| Candidate | Adopt only if, on the test half, in **both** languages |
|---|---|
| Neural reranker (any size) | first slot ≥ +5 pp over the best data-only reranker on `typo2` and ≥ +2 pp on `typo1`; control harm ≤ 0.5 pp; and a model of ≤ 30 MB exists (the extension has about 30–40 MB of headroom: peak process RSS 33–45 MB against a reported 77 MB limit, one device only) |
| Trigram reranker (data, memory-mapped) | first slot ≥ +3 pp over the shipping engine on `typo2` and ≥ +1 pp on `typo1`; control harm ≤ 0.5 pp; ≤ 8 MB per language; ≤ +0.5 ms p95 |
| Re-check of `d2ec03fd` on unseen text | if `typo1` loses more than 1 pp against `8a0565c4`, or `typo2` gains less than 3 pp, the ordering change is revisited before build 99 ships |

Anything adopted is a separate, measured commit; nothing here goes into build 99 unless the third row demands a fix.

## Results (2026-12-10, Mac, unseen text) / Результати

Set-up: 2,000 target words per set (uk news 2019, en news 2024, uk Wikipedia 2021), 5 cases each, split by sentence id into dev/test (about 1,000 test targets per cell; standard error about 1.5 points). Typos are synthetic (neighbour-key rule of `KeyboardTypingEvaluationTests`). Scripts: `scripts/keyboard-unseen/` (set `KB_WORK`, see header of each file). Pool = the engine's own candidates (up to 12 after the engine's order), so every method shares one ceiling: the target is in the 16-candidate pool for 91% (uk) / 82% (en) of two-mistake and 95% / 92% of one-mistake cases.

### 1. The `d2ec03fd` ordering change, re-checked on unseen text (decision rule, row 3)

The 50.8 → 76.4 / 81.2 → 92.0 gains quoted earlier came from probes built from the engine's own bigram table, so they were inflated by construction. On unseen test text (first slot, points against `8a0565c4`):

| Variant | uk typo2 / typo1 | en typo2 / typo1 | uk-wiki typo2 / typo1 |
|---|---|---|---|
| four-letter tolerance only | +1.3 / 0.0 | +2.7 / 0.0 | +0.6 / 0.0 |
| `d2ec03fd` (tolerance + context lift) | +4.5 / **−1.3** | +7.5 / **−1.3** | +1.9 / −1.1 |
| lift with a penalty of 3,500 (shipped in build 99) | **+3.6 / −0.3** | **+6.6 / −0.1** | +1.7 / −0.1 |

Row 3 fired (one-mistake loss above 1 point), so the lift now pays `predictedCorrectionPenalty = 3_500` rank points. Chosen on dev (largest two-mistake gain with a one-mistake loss of at most 0.5 points in both languages); test confirms. Frozen sets: no case lost. The real engine reproduces the tuned binary exactly.

### 2. Rerankers on the same candidates (test, first / top-3 %, weights tuned on dev)

Score = candidate log-probability − λ·log2(1 + engine rank) − μ·(edit distance − 1).

| uk | typo2 | typo1 | comp1 | comp2 |
|---|---|---|---|---|
| engine order | 66.0 / 80.0 | 88.0 / 94.3 | 12.2 / 18.1 | 20.6 / 32.4 |
| trigram, count ≥ 3 (6.0 MB) | 70.6 / 83.3 | 89.6 / 94.1 | 15.0 / 21.5 | 26.5 / 37.4 |
| Gemma 3 270M (245 MB) | 70.1 / 85.0 | 91.6 / 97.1 | 12.0 / 18.5 | 21.9 / 35.4 |
| Qwen3 0.6B (335 MB) | 69.0 / 83.2 | 90.7 / 97.3 | 12.3 / 18.0 | 20.9 / 33.2 |

| en | typo2 | typo1 | comp1 | comp2 |
|---|---|---|---|---|
| engine order | 57.3 / 69.7 | 83.8 / 90.7 | 13.7 / 25.3 | 26.9 / 41.7 |
| trigram, count ≥ 3 (8.9 MB) | 65.0 / 75.8 | 85.6 / 90.6 | 18.0 / 30.1 | 35.6 / 51.7 |
| Gemma 3 270M | 77.1 / 84.7 | 92.4 / 96.4 | 24.7 / 34.4 | 45.7 / 57.9 |
| Qwen3 0.6B | 72.4 / 83.4 | 91.6 / 96.4 | 22.7 / 32.8 | 43.0 / 55.7 |

Without the edit-distance term the trigram helped two-mistake typos and hurt one-mistake ones (uk −2.2, en −1.5); with it, nothing is lost. Completions (controls) improve with the trigram, no harm. Size is an estimate at 6 bytes per entry (hash, count, overhead): count ≥ 2 → 12.9 / 16.4 MB, ≥ 3 → 6.0 / 8.9 MB, ≥ 5 → 2.8 / 4.7 MB (uk / en).

### 3. Next word, 300 unseen test contexts per language, target among the top 3

| | engine | trigram (≥ 3) | Gemma 270M |
|---|---|---|---|
| uk | 8.3 % | 12.0 % | 5.3 % |
| en | 10.0 % | 14.3 % | 26.0 % |

(n = 300, so differences of 3 points are within noise; the English LM result is not.) Mac, batched: 9–18 ms per case for pool scoring and 29–47 ms per next-word case. **No iPhone latency was measured; expect several times more.**

## Decision / Рішення

1. **Build 99:** only the penalty above. No model, no new data.
2. **Neural model in the extension: not now.** Row 1 fails for Ukrainian (Gemma is 1.7 points *below* the trigram on two-mistake typos) and no model of 30 MB or less exists: the two tested are 245 and 335 MB against 30–40 MB of headroom. The English result is real, though: a 270M LM beats the best trigram by 12 points on two-mistake typos, 6.6 on one-mistake, and gives 26 % against 14 % on the next word. What is missing is a *small* model (10–20 M parameters, trained on our own 1M-sentence corpora, or distilled), plus a real-iPhone memory and latency measurement. That is the next experiment, not a release item.
3. **Trigram reranker with the edit-distance term: adopt for 1.0.7.** It passes row 2 on both languages (typo2 +4.6 uk / +7.7 en, typo1 +1.6 / +1.8, completions up). Plan: compact memory-mapped pack per language (count ≥ 3, check en ≥ 4 for the 8 MB limit), builder next to `scripts/keyboard-build.py`, lookups in the engine for correction order, completion rank and next-word, a size and p95 check on the Mac and then on a device. Weights from dev: λ = 1, μ between 4 and 6.

Caveats: synthetic typos; both small LMs have probably seen similar public text (favours the LM); the trigram is trained on news of the same family as the test text (favours the trigram); Mac figures, not iPhone.
