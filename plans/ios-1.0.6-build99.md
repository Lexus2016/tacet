# iPhone 1.0.6 (99): keyboard tuning and sign-in without email / Налаштування клавіатури й вхід без пошти

# Status 2026-12-10, 14:25 Europe/Madrid: SUBMITTED / Подано

iPhone 1.0.6 (99) is **Waiting for Review** (App Store Connect: submission `c4ed8c1e-6837-4cf7-abf7-7dff88ed1b6d`, 1 item, automatic release after approval, to all users at once). Source commit `0cae67b5`, archive `.build/meta99/Tacet-1.0.6-99.xcarchive`. Done in this order: policy pushed and live, gateway deployed (container `tacet-plan-anon-20261210`, nginx switched, rollback = restore `backups/pre-anonymous-20261210/tacetapi.murable.ai`), build uploaded, What's New in 12 languages (`marketing/app-store84/whats-new-1.0.6.json`) and review notes (`review-notes-1.0.6-99.txt`) saved and re-read after a reload, build 99 attached, submitted. Still open: physical iPhone checks (haptics, first run, reinstall, backup restore onto a second iPhone), App Attest decision, trigram reranker for 1.0.7.


Build 99 keeps the 1.0.6 (98) revert of the agreement-model change and adds the five changes the owner asked for on 2026-12-10.
Збірка 99 зберігає відкат зміни «agreement-model» із 1.0.6 (98) і додає п'ять змін, яких власник просив 10 грудня 2026.

## What changed / Що змінилося

1. **A word with two mistakes must be fixed.** The first reading of the request was backwards: eccc0353 *removed* two-mistake fixes. Corrected on 2026-12-11 by restoring the old limit (two edits from five typed letters) and improving what was measurably weak, on two generated probes (`scripts/keyboard-quality/two-mistakes.json`, 500 cases, and `two-mistakes-context.json`, 500 cases with a preceding word; each two-mistake case has a one-mistake control for the same word; typos are neighbour-key substitutions, strays, deletions and swaps, so they are synthetic):
   - **Limit of two edits from four typed letters** (was five). Short words typed with two slips (`kndn` → `known`, `mrhc` → `march`) were not corrected at all; the limit applies in `KeyboardWord` and `KeyboardLexiconIndex.corrections`. Three typed letters stay at one edit: two edits there reach almost any word.
   - **A word the preceding words predict competes one edit closer** (`KeyboardSuggestionEngine`, `orderingDistance`): «wellness cneer» → *center* (two edits, expected after «wellness») before *cheer* (one edit, not expected). Only the order changes; every other rule still sees the true distance. A word shorter than the typed one is never lifted, because the, to, car follow almost any word.
   - **Correction (2026-12-10):** the figures in the next paragraph came from probes made of the engine's own bigram pairs and were inflated. Re-measured on unseen text (`plans/keyboard-small-models.md`), the context lift without a penalty gained +4.5 (uk) / +7.5 (en) points on two-mistake words but lost 1.3 on one-mistake words. The lift now pays `predictedCorrectionPenalty = 3_500` rank points: two-mistake first places +3.6 (uk) / +6.6 (en), one-mistake −0.3 / −0.1.
   - Tried and dropped: a bigger trie node budget (identical results) and a layout-weighted typo bonus inside one distance (+1 point, noise).
   - Earlier synthetic probe, kept for history only: with a preceding word, first slot for two-mistake words en 50.8% → 76.4%, uk 81.2% → 92.0% (inflated, see the correction above).
2. **Haptics stronger, not longer.** Typing 0.417 → 0.480, held delete 0.316 → 0.363 (+15%, the same step as on 2026-12-06). The pulse stays 8 ms with the same sharpness. Physical feel is **not** verified.
   Вібрація сильніша, не довша. Фізично на пристрої не перевірено.
3. **Long word → two wider suggestions.** `KeyboardStripFit` keeps all three slots when every title fits one of them at full font size (21 pt); otherwise the literal and the best suggestion stay and the lowest-ranked one is dropped. Measured with the strip font, the first slot with its quotes. Interpretation of "дати підказку два слова": two suggestions instead of three, so that a long word is not shrunk.
4. **Gender and number over a longer sentence.** The clause window grows from 6 to 10 words. When no subject pronoun is found, a noun subject sets the verb's gender and number (`Constraint.nounSubject`), with these guards: a word a preposition governs is never the subject; a conjunction between the noun and the caret, or before it, means "not certain"; a finite verb in between ends the search; a noun whose nominative looks like its accusative counts only as the first noun of a fully visible clause; seven adverbs the lexicon reads as nouns (`зараз`, `часто`, `раніше`, `пізніше`, `ось`, `може`, `особливо`) are excluded. A noun subject only ranks forms (±weight); unlike a pronoun it never applies the −4500 penalty. A pronoun still wins.
5. **Skip email.** See below.

### Measurements / Виміри (same frozen cases, `scripts/keyboard-quality.py --compare`)

| Set | First slot before → after | Visible before → after |
|---|---|---|
| `cases` (107) | 105 → 105 | 107 → 107 |
| `validation` (90) | 89 → 89 | 90 → 90 |
| `context-validation` (27) | 17 → 17 | 22 → 22 |
| `owner-chat` (12) | 4 → 4 | 6 → 6 |
| `phrase-forms` (24), `phrase-editing` (72) | unchanged | unchanged |
| `noun-subject` (12, new, frozen before the change) | 2 → 7 | 7 → 11, no regression |
| `noun-subject-controls` (10, new, object-first, names, compound subjects; baseline = untouched commit) | 2 → 7 | 7 → 10, no regression |

Warm latency on noun-subject sentences (Mac, ukrainian): p50 0.26 → 0.69 ms, p95 1.66 → 1.25 ms, p99 1.91 → 1.32 ms. On the two-mistake context probe: uk p95 1.79 → 1.90 ms, en p95 0.80 → 0.98 ms.
Plural nouns depend on the lexicon: `друзі` is only `loc|sg` there, `діти` is nominative plural. That is a lexicon gap, not a rule gap.

## Sign-in without email / Вхід без пошти

Decision (peer review by `agy`; `codex` was out of quota): a **technical account** with `email NULL`, bound to the device identifier that the app already keeps in the Keychain (`DeviceIdentity`, survives reinstall; the free allowance was already counted per account **and** per device, the larger figure applies).

Server (`gateway/`):
- `POST /v1/auth/anonymous {deviceID, deviceName, platform: "ios"}` → the usual `tacet_device_` token. A known device gets a fresh token only within 10 minutes of its creation (a lost first reply); later it gets `409 device_exists` and signs in by email. Limits per source: 20/hour, 60/day; 500/hour for the service.
- `login_accounts.email` becomes nullable with a partial unique index; databases made before are rebuilt once at start (no foreign keys, rows kept, covered by a test that opens an old-schema file twice).
- `GET /v1/auth/status` → `{enabled, anonymous}`; `anonymous` is false while an allow-list (`TACET_AUTH_ALLOWED_EMAILS`) is set, and the route then answers `403 anonymous_unavailable`.
- Verifying an email with the technical token of the same device: a new email takes over the technical account (usage and used free minutes stay, other devices lose the key, a registration is recorded); an email that already has an account signs the device in to it and retires the technical account (no merge).
- Technical accounts get `403 email_required` on Apple catalog, Apple purchase and Stripe checkout/portal. The catalog is refused too, so nobody pays Apple for something the account cannot keep.
- `DELETE /v1/account` confirms with the word `delete`; the technical account row and its link are erased with the account.
- Tests: `gateway/account-login.test.mjs`, 80/80 (75 before).

App:
- First run: below "Send code", **Continue without email** (iPhone only, only while no credential is stored and the gateway advertises it). Copy now says the email is only the account identifier, nothing to register, the code arrives at once.
- A technical account shows "You are using Tacet without email", the same email form (it takes over the account) and **Delete account…** without typing an email.
- Once per install, when a technical account has used its free minutes, a closable sheet suggests adding an email. Dictation is not blocked: Tacet Solo carries on. UserDefaults goes with a reinstall, so the question returns then.
- The plan screen hides the purchase link for a technical account and offers **Add email**.

## Before this build reaches users / Перед виходом

1. **Deploy the gateway** (additive, with the established backup and rollback): back up `usage.sqlite`; copy the release; the migration runs at start. The reverse proxy config is **not in this repo**, so check on the server that `/v1/auth/anonymous` is forwarded like the other `/v1/auth/*` routes (the old clients never call it, so it may need a new rewrite). Check that `TACET_AUTH_ALLOWED_EMAILS` is not set in the container, and that `TACET_AUTH_TRUSTED_PROXIES` names the proxy's address: the creation limit (20 per hour per source) and the email-code limit (25) read `X-Real-IP` only from a trusted proxy, otherwise every visitor shares the proxy's address and the first 20 new iPhone users in an hour would exhaust it (the email flow already works this way; test added for both cases). Then verify `GET /v1/auth/status` shows `"anonymous":true`. The app asks the gateway first, so build 99 is safe to ship before the deploy: the button simply does not appear.
2. **Privacy policy, terms and support (done in the repo 2026-12-10, not published).** `site/content/*.json`, 12 locales, six paragraphs each (`privacy5`, `privacy6`, `privacy9`, `privacy40`, `terms7`, `support7`) and the three "Updated" dates; `docs/` rebuilt, only `privacy`, `terms` and `support` pages changed (39 files), site tests 33/33. The UI labels quoted in the text are taken from the shipped tables, not retyped. Claims checked against the code first:
   - deleting a technical account does **not** give the device a new free allowance (the device-scoped row stays; new gateway test in `account-login.test.mjs`);
   - both limiters (email codes: `login_sends`; accounts without an email: `login_anonymous_creations`) store a SHA-256 of the source address. It used to be removed only inside the next request of the same kind, so on a quiet service it could stay for days. It is now purged at gateway start and every hour (tests: a restart after 25 hours leaves both tables empty), so the text says "about a day" and "one-way hashes" for both cases;
   - the device identifier is stored `ThisDeviceOnly` in the Keychain, but `DeviceIdentity.stored` also falls back to a `UserDefaults` copy that a backup restore can bring to a new phone, so the text says the identifier "ties the account to this iPhone", never "only reachable from this iPhone".
   **Order: publish the policy pages first (a push of `docs/` publishes them), then deploy the gateway, then submit the build.** The pages describe a feature the old gateway does not advertise yet, which is harmless; the reverse order would run the feature before its policy exists.
3. **App Review notes** (text for the owner to paste into App Store Connect):
   > New in this build: on first launch the iPhone app offers "Continue without email" below the email form. It creates a free account bound to a random identifier kept in the device Keychain (the same identifier email accounts already send), with the same 100 free minutes of cloud dictation. Without an email the account cannot buy a plan: the plan screen hides the purchase link and shows "Add email"; the server also refuses purchases (`email_required`). Adding an email later turns the same account into an email account and keeps its usage. Account deletion for such an account is on the same screen, under "You are using Tacet without email" → "Delete account…" (no email to type). The review account with an email keeps working as before. Typing, suggestions and corrections work without any account. The sign-in screens are localized into eleven languages. The privacy policy was updated on 10 December 2026.
   App Privacy answers in App Store Connect are the owner's step: Device ID (linked to the user) and Email Address are already collected; nothing new is collected, only an account without an email. The store description's sentence "The main iPhone app interface is available in English and Ukrainian" stays true (only the sign-in flow is translated), so it was not changed.
4. Physical check on an iPhone: haptics, first run with the button, reinstall with spent minutes, adding an email to a technical account, and restoring a backup onto another iPhone (does the account follow through the `UserDefaults` copy?).

## Known gaps / Відомі прогалини

- **Translations (done 2026-12-11):** the whole sign-in flow (64 strings: the 11 new ones, the rest of `EmailAccount`, the delete dialog, progress labels) is translated into all eleven non-English languages of the website: `uk`, `de`, `es`, `fr`, `it`, `pl`, `pt`, `ru`, `cs`, `hi`, `zh-Hans`. Mac tables (`Sources/Tacet/Resources`: `de es fr hi pt zh-Hans`) gained the 54 missing strings each; the iPhone app got ten new tables `ios/App/<lang>.lproj` with all 64. Register follows the existing tables and the site (`de` Sie, `es` tú, `fr` vous, `it` tu, `pl` Ty, `ru`/`cs` formal). `SignInLocalizationTests` checks keys, format specifiers and that no text is left in English. Seen on the simulator in `de`, `hi`, `zh-Hans`, `ru`, `pl`. Native-speaker review has not been done.
- **App Store languages (check before submitting):** the iPhone UI was deliberately EN/UK only and the store copy says so (`marketing/app-store84`). Ten new `.lproj` folders make the binary declare those languages, though only the sign-in flow is translated and the rest of the app stays English. Apple may list them as supported languages. If that is unwanted, delete `ios/App/{cs,de,es,fr,hi,it,pl,pt,ru,zh-Hans}.lproj` and regenerate the project; the Mac tables are unaffected.
- **`nl`, `sv`:** keyboards exist for Dutch and Swedish, but the product publishes no translated UI, site or store text in them, so they were not added.
- **Retry window:** the peer (`agy`) advised no token re-issue for a known device at all; the 10-minute window for a lost first reply is a deliberate exception. Leaking the Keychain UUID inside that window is the residual risk. The other peer, `codex`, hit its usage limit and gave no opinion.
- **Not added:** DeviceCheck / App Attest (needs a key from the owner). A client that invents a fresh device identifier each time is stopped only by the per-source and service limits.
- **Test baseline:** `KeyboardLexiconTests.testSharedDictionaryPersistsExpandsAndClearsOnlyLearning` fails before and after these changes; `MobilePurchaseStateTests.testPurchaseUpgradeDowngradeAndCancellation` failed in the baseline run (StoreKit) and passed in the final one.

## Not verified / Не перевірено

Haptic feel on a device; the first run and the reinstall paths on a device or the simulator UI; the production gateway deployment and migration on the real database; the Apple review.
