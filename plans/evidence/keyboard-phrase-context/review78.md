# Phrase context78 review / Перевірка фразового контексту78

VERDICT: PASS after builder membership fix. No remaining confirmed blocker in current reviewed diff against9ac38621.

- `ios/Shared/KeyboardTyping.swift:75,85-99,138-151`: ephemeral context extracts at most2words from a160-character suffix; skips only spaces/tabs and stops at punctuation/newlines.49-character token guard prevents partial oversizedword use. Selected/current-caret paths exclude the active word consistently. Existing previous remains singleword; new context is not Codable and learning/bridge calls unchanged.
- `KeyboardSuggestionEngine.swift:26-34,115-134,159-162`: optionalphrases defaults empty for older overrides; only nonempty prefix activates hints; longest2→1 context wins; at most8hints, boundedorderedweightmax4000 and at most16built-incontextualcandidates. Distance-first fuzzy ranking and known/manual/learning guards remain; no automatic replacement or persistent phrase learning introduced.
- All15current phrase contexts directly checked against actual binary termtables: every successor exists (EN3,UK6,RU6). Nonphrase seed fields equalHEAD9ac38621. Only overrides+manifest changed inLexicons; no binary/context files changed.
- Found/resolvedP2: initial overrides-only mode accepted valid nonexistent phrase words then runtime silently dropped them. Current `scripts/keyboard-build.py:82-108` checks membership in structurally validated existing packs before writes; `:513-514` repeats validation in --check. Added temporary-pack test acceptshello/rejectszzztacetphrasefixture. Independently ran only3focusedPython tests with-B:3pass0.002seconds, no heavytest run.
- `scripts/keyboard-build.py:501-509`: override-only path returns before dependency-version checks, source downloads or binary build; writes only overrides/manifest. Check validates seed/override equality/checksums and original pack/context integrity.
- Existing output artifacts read, not recomputed:24contrastprobes24first/24visible; previous107cases106/107; corpus27cases18/20; mutations90/90; stored comparisons0regressions.
- Tests reviewed: punctuation/newline/comma,2-word suffix, oversizedtokens, selection/caret extraction; verb/noun contrasts inclПойдупрогуляюсь/Пойдунапрогулку/Вернулсяспрогулки; known-word literal remains protected.

Limits:15authoredphrasecontexts and24probes demonstrate specific phrase coverage, not generalgrammar understanding. This reviewer did not run signediOStests, performancebenchmarks, UI ordeviceactions. No repository edits/commits/installs; artifact only.
