# Якість підказок, ширина та вібровідгук / Suggestion quality, width and haptics

Дата / Date: 2026-11-29. Остаточна збірка / Final build: **1.0 (77)**. База порівняння / Baseline: `5def622cd04842d102c11143e6c4d6021b687c2f` (75).

Мета: поліпшити доречність підказок без помітного сповільнення, додати запитані 20% до вібровідгуку й використовувати порожню ширину перед зменшенням шрифту. Умови завершення: однакові приклади до/після, збережений захист правильних і власних слів, перевірка справжнього розширення, стала висота, вимір швидкості, підписане встановлення.

Goal: improve relevance while retaining speed, increase haptic intensity by the requested 20%, and use empty width before shrinking text. Completion criteria: same before/after cases, known/custom word protection, actual extension checks, fixed height, timing and a verified signed installation.

| Було / Before | Стало / After |
|---|---|
| Контекстне слово могло не потрапити до перших 16 загальночастотних варіантів. Context words could miss the global top-16 prefix shortlist. | До ранжування додаються до 8 наявних контекстних слів прямим пошуком. Up to 8 context words enter ranking through direct lookup. |
| Слабка вага контексту; порядок ручних фраз губився. Weak context boost and lost authored ordering. | Обмежена вага корпусного контексту та окрема перевага перевірених ручних фраз; рівні оцінки впорядковані однозначно. Bounded corpus weighting, authored phrase priority and deterministic ties. |
| За однакової кількості помилок враховувалася лише частота. Equal-distance typos used frequency alone. | Невелика поправка для сусідніх клавіш активної розкладки; дальші виправлення не випереджають ближчі. A small active-layout proximity bonus only within equal edit distance. |
| Додаткові системні слова безумовно випереджали контекст, а велика літера могла вважатися скороченням. Supplementary words always preceded context; capitalization could become a shortcut. | Звичайні слова ранжуються разом із контекстом, справжні скорочення зберігають пріоритет, регістр особистих слів збережено. Ordinary words compete with context; genuine shortcuts retain priority and personal casing survives. |
| Повтори, зокрема різні апострофи, могли витіснити інші варіанти. Duplicate candidates and apostrophe variants could hide alternatives. | Пошук триває до трьох різних нормалізованих варіантів. Lazy selection continues until three distinct normalized choices. |
| Одне довге слово мало третину смуги, навіть із порожніми сусідами. A long word kept one-third width with empty neighbors. | Порожні кнопки не займають ширини: 1/2/3 слова ділять доступне місце на 1/2/3 частини. Висота та шрифт 21 незмінні; зменшення шрифту — лише коли ширини все одно бракує. Empty buttons yield width; 1/2/3 words share the available area, fixed height and 21-point font retained. |
| Інтенсивність легкого вібровідгуку 0,55. Light haptic intensity 0.55. | 0,66 = 0,55 × 1,20; повторне видалення лишається тихішим. 0.66 = 0.55 × 1.20; deletion repeats stay quieter. |

## Вимір якості / Quality measurement

Приклади й очікування зафіксовані до відповідних змін. Оцінювач викликає справжній `Match.choices`, без особистого словника чи захищеного сховища. Контрольні суми остаточних вихідних файлів звірені. Деталі й відтворення: [README](../scripts/keyboard-quality/README.md).

Cases/expectations were frozen before the corresponding changes. The runner uses production `Match.choices` with isolated empty storage, and final source hashes were checked. Supplementary/manual/learning integration is covered separately by signed iOS tests and actual UI.

| Перевірка / Check | Було / Before | Стало / After |
|---|---:|---:|
| Потрібне доповнення перше, 11 мов / Expected completion first, 11 languages | 6/29 | 29/29 |
| Потрібне виправлення перше / Expected correction first | 47/49 | 48/49 |
| Потрібне виправлення видиме / Expected correction visible | 48/49 | 49/49 |
| Наступне слово перше / Expected next word first | 19/19 | 19/19 |
| Правильні слова захищені / Known-word protection | 10/10 | 10/10 |
| Додаткові фрази поза ручними контекстами: перший варіант / Additional non-seed phrases, first choice | 10/27 | 18/27 |
| Ті самі фрази: видимий варіант / Same phrases, visible choice | 16/27 | 20/27 |
| Окремі детерміновані друкарські помилки / Separate deterministic typo mutations | 90/90 | 90/90 |

У цих порівняннях погіршень немає. Це 224 діагностичні сценарії різних типів, а не репрезентативна точність для всіх користувачів. У ручному наборі лишається неоднозначність `hellp`: першим іде `help`, другим `hello`. Не додавали очікувані відповіді невдалих додаткових фраз у ручні правила заради оцінки.

No regressions in these comparisons. These 224 mixed diagnostic scenarios are not representative user accuracy. `hellp` remains ambiguous: `help` first, `hello` second. Failed additional phrase answers were not added to authored rules merely to improve the score.

Збережені результати до/після: [сценарії 75](evidence/keyboard-quality/scenarios-before75.json), [сценарії 77](evidence/keyboard-quality/scenarios-after77.json), [додаткові фрази 75](evidence/keyboard-quality/phrases-before75.json), [додаткові фрази 77](evidence/keyboard-quality/phrases-after77.json), [мутації 75](evidence/keyboard-quality/mutations-before75.json), [мутації 77](evidence/keyboard-quality/mutations-after77.json).

## Перевірки та швидкість / Validation and speed

Повний підписаний набір iOS: **71 перевірка, 68 успішних, 3 пропущені, 0 помилок**. Окремий огляд актуального коду — без підтверджених проблем: [огляд 77](evidence/keyboard-quality/code-review77.md). Консультація іншого постачальника через Grok завершилася без відповіді через обмеження часу; зовнішнього підтвердження не заявлено.

Full signed iOS suite: **71 tests, 68 passed, 3 skipped, zero failures**. Separate current-source review found no confirmed defects. Different-provider Grok consultation timed out without a review; no external pass is claimed.

Швидкість справжнього рушія на однакових 2080 запитах із 2000 системних, 256 ручних і по 256 вивчених слів EN/UK: 95-й процентиль **1,258 → 1,131 мс**, максимум **1,497 → 1,321 мс**, наступний пошук **0,191 → 0,189 мс**. Повторні пошуки не зверталися до сховища. По одному прогону на Mac зі штучним сховищем; це не доказ прискорення та не затримка фізичного iPhone. [Результати](evidence/keyboard-quality/performance.json), [контрольні суми](evidence/keyboard-quality/measured-source-hashes.json).

Same actual-actor fixture, 2080 queries: p95 **1.258 → 1.131 ms**, maximum **1.497 → 1.321 ms**, next match **0.191 → 0.189 ms**, zero warm storage calls. Single Mac runs with synthetic storage do not prove a speed improvement or physical iPhone latency.

Справжнє розширення симулятора перевірене натисканням: ширина 345/172/115 точок для 1/2/3 підказок, збережені координати клавіш, контекстне доповнення та виправлення зі збереженням наступного тексту. [Стан і заміни](evidence/keyboard-quality/simulator-ui77.json), [вигляд довгого слова](evidence/keyboard-quality/long-word-full-width.png). Підписаний комплект і встановлену версію iPhone звірено окремо: [комплект](evidence/keyboard-quality/package77.json), [установлена версія](evidence/keyboard-quality/installed-version.json).

Actual simulator extension taps verify 345/172/115-point widths for 1/2/3 choices, unchanged key coordinates, contextual completion and replacement preserving trailing text. Signed package and installed iPhone version were independently checked. Physical haptic feel remains a user assessment; +20% refers to the numeric intensity parameter.

Налаштування та навчання симулятора відновлено й звірено, початкові 5 клавіатур повернено, тестовий застосунок видалено: [підтвердження очищення](evidence/keyboard-quality/cleanup77.json). Simulator settings/learning and original five-keyboard list restored and compared; temporary host removed.

Довідка щодо поєднання частоти, контексту та моделі помилок: Jurafsky & Martin, [Spelling Correction and the Noisy Channel](https://web.stanford.edu/~jurafsky/slp3/old_jan23/B.pdf). Власні ваги тут є обмеженими правилами, а не навченою статистичною моделлю дотику. Background for combined frequency/context/error scoring; this implementation uses bounded heuristics rather than a trained touch model.

## Наступні напрями / Further opportunities

Найбільша решта — покриття розмовних поєднань і контекст із кількох слів. Приклади прогалин: `сьогодні в…` → `ввечері`, `мені п…` → `потрібно`. Доцільно оцінювати окремий ліцензований розмовний корпус і дво-/трислівні частоти, з перевіркою витрат пам’яті. Виправлення помилки в незавершеному префіксі та граматичні заміни потребують окремої оцінки; правильні слова зараз захищені. Важкої мовної моделі й мережевих запитів до набору не додано.

Remaining opportunities are conversational phrase coverage and multiword context, evaluated on separate data with license and memory checks. Typo-prefix completion and grammar-aware real-word correction need separate evaluation; known words currently remain protected. No heavy model or network lookup was added to typing.

Оцінка перевіреної реалізації: функціональність 9/10, підтримуваність 9/10, зручність 9/10, локальна швидкість 9/10. Це оцінка реалізації в наведених сценаріях, а не загальна оцінка якості мови чи переваги над Apple.

Engineering assessment within tested scope: functionality 9/10, maintainability 9/10, UX 9/10, local speed 9/10; not universal language quality or Apple superiority.

Журнали / Logs: `/tmp/tacet-quality-final77-tests.log`, `/tmp/tacet-quality-device77.log`, `/tmp/tacet-quality-perf-final77-manifest.json`.
