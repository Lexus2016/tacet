# Finished media review / Огляд кінцевих матеріалів

Current delivery: 12 localized 30-second promotional films with headlines, explicit action commands and licensed music. Eleven include native-language narration and complete timed SRT sidecars: en, uk, de, es, fr, it, pl, pt, ru, cs, hi. Chinese has localized text and music only; UGC Studio rejects Chinese project language. No workaround or Chinese paid call was made. No Apple upload.

Поточний комплект: 12 мовних рекламних роликів по 30 секунд із написами, командами й ліцензованою музикою. В 11 є начитка відповідною мовою та повні окремі субтитри. Китайський містить написи й музику: сервіс не підтримує китайської мови проєкту. Завантаження до Apple не виконувалося.

## Measured and inspected / Виміряно й переглянуто

- All 12 final H.264/AAC files: 1080×1920, 30 fps, 30 seconds, hashes and unchanged video-stream payload after mastering. All 592 timed words match source transcripts and SRT text. Source MP3 hashes match timing provenance. Each narration fits within the film without word overlap.
- Ten new compositions pass runtime/layout/contrast checks. Independent visual reviewer opened all 60 new beat, phone and four-seam sheets; no P0/P1 findings. Root opened all 12 actual final decoded five-frame strips and generated source stills. Earlier EN and screenshot reviews remain documented separately.
- New narration tempo is natural 1.0; EN remains the approved 0.95 edition. Local timing plans preserve four complete thought blocks. The intro intentionally spans raw and clean shots. Results appear after the spoken instruction. Fully settled result holds are at least 1.90 seconds. On-screen benefit/action text stays readable; full narration subtitles are separate to keep the keyboard visible.
- Final loudness and true peaks pass the saved range (−16.5 to −13 LUFS, peak ≤−1.4 dBTP). French needed only +0.22 dB using measured peak headroom: final −16.38 LUFS / −1.63 dBTP, no additional compressor. Sound was measured, not heard by the agent.
- Metadata: 12 locales / 60 exact exported fields; 144 screenshots fit both required dimensions. Gallery at 390 pixels has no horizontal overflow, 72 decoded displayed images and 14 videos with loaded metadata (12 new films plus two separate actual-interaction previews).

Усі кінцеві файли перевірені за форматом, тривалістю, сумами та незмінністю відеопотоку. Збережено всі 592 слова, підтверджено відповідність початковому тексту й субтитрам. Нові кадри мають природний темп голосу; результати з'являються після пояснення. Звук виміряний; агент його не прослуховував. Незалежний огляд 60 аркушів і перегляд кадрів з усіх 12 кінцевих роликів не виявили суттєвих візуальних проблем. Галерея, 144 зображення та 60 полів перевірені.

## Spend and reproducibility / Витрати й відтворення

Approved ten-language batch: 253 credits settled, balance 1140 → 887. Prior English: 25, total narration spend 278. Every successful project generated once. French first attempt was refused by the three-job concurrency limit; idle/no-job state was checked before valid start. Source scenes are frozen. Receipts: evidence/narration-spend.json, voice-plan.json and voice-job-*.json.

Погоджені десять начиток коштували 253 кредити, баланс 1140 → 887. Разом із попередньою англійською: 278 кредитів. Подвійної генерації й оплати немає. Джерела збережені й захищені від випадкової зміни.

Rebuild one locale from repository root: `python3 scripts/store-promo-finish.py uk`; then `python3 scripts/store-promo-batch.py check uk --finished`, `snapshot uk --finished`, inspect sheets, `render uk --finished`, and `python3 scripts/store-promo-master.py uk`. Renders are serialized by the batch script. Run `python3 scripts/store-finished-validate.py`, `python3 scripts/store-validate.py`, `node scripts/store-gallery.mjs`, then `node scripts/store-gallery-validate.mjs`.

Відтворення: наведені команди створюють композицію, перевіряють її, готують аркуші перегляду, складають відео й додають звук. Складання виконується по черзі. Остаточні перевірки й оновлення галереї наведено вище.

## Remaining review / Подальший перегляд

Owner listening on iPhone, pronunciation/naturalness checks by speakers of the languages, and audience comprehension remain unverified. Chinese narration is missing. Weakest editorial point is the short result-reading hold; use joint playback to judge comprehension before approving public use. No conversion uplift or universal 10/10 claim is made.

These illustrative marketing films use genuine keyboard captures and staged message examples. The separate 18-second actual-interaction EN/UK App Previews remain silent. The new films are not certified Apple App Previews; an Apple-format/editorial compliance pass is required before any store upload. Joint owner review is the explicit next gate. No shipping app code changed, so keyboard performance is unaffected by these assets.

Попереду спільне прослуховування й перегляд на iPhone та перевірка природності мов. Китайського диктора немає. Найслабше місце — коротка пауза для читання готового результату; її варто оцінити при звичайному відтворенні. Рекламні приклади позначені як постановочні. Окремі 18-секундні записи для Apple лишаються німими. Нові рекламні ролики потребують окремої перевірки вимог Apple перед завантаженням. Код клавіатури не змінювався.
