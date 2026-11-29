# Final visual review / Остаточний візуальний огляд

## Direction / Рішення

Result-led actual-UI film: one typo becomes a correct word, then the user switches keyboard language with the system globe. Native practice UI occupies the entire App Store frame. Five short explanatory overlays occupy a fixed heading matte; no result or keyboard is replaced. Rejected: synthetic dictation/translation, title-only Apple scenes, invented chat screens. Silent intentionally for muted App Store autoplay; no generated music or narration.

Сюжет зі справжнім результатом: виправлення слова та зміна мови системним глобусом. Справжній тренувальний екран заповнює кадр. П’ять пояснень лише над заголовком; клавіші й результат не підмінено. Відкинуто підставлене диктування, окремі рекламні заставки й вигаданий чат. Без звуку для автоматичного відтворення App Store; музики й диктора немає.

## Findings and fixes / Зауваження й виправлення

- P0, all headings, initial matte left native text fragments visible → full-width opaque matte y130–445; animate only inner copy. Actual field, suggestions, keys and result unchanged. Fixed and re-snapshotted.
- P1,3.7–6 s, idle after correction → remove original4–6 s.18 s final replaces20s. No action reordered.
- P1, correction label timing → start the result explanation at3.7 s, after visible correction. Real action preserved.
- Independent fresh visual reviewer saw final English storyboard, beats, phone sheet and four seams: no P0/P1 issues.

- Початкове накладання залишало фрагменти заголовка: виправлено суцільним тлом лише в зоні пояснення.
- Скорочено очікування після виправлення; фінал18с, послідовність дій справжня.
- Напис про виправлення з’являється після видимого результату.
- Незалежний огляд фінальних англійських аркушів не виявив P0/P1.

## Measured and inspected / Виміряно й переглянуто

English and Ukrainian full checks passed: zero lint/runtime/layout/contrast errors. One intentional film_silent warning retained.18 seconds,30 fps; all five beats and four seams sampled; phone sheets viewed at360px width. Both locale sets were visually opened, including the language menu and final alternate layout. Source action manifests are source-en.json/source-uk.json; originals remain in assets. Final MP4 dimensions, duration, frame rate, codec and hashes are in ../evidence/videos.json. Final decoded frames are checked separately from browser snapshots. No audio exists and none was listened to. Physical-device playback, Apple media processing and App Review acceptance were not verified in this task.

Обидва мовні варіанти пройшли перевірки без помилок коду композиції, виконання, розміщення й контрасту. Збережено лише навмисне попередження про відсутність звуку. Переглянуто сцени, переходи й телефонні аркуші. Параметри кінцевих файлів перевіряються окремо від знімків браузера. Звуку немає. Відтворення кінцевого ролика на фізичному iPhone, оброблення медіа Apple та схвалення не перевірені.

## Limits / Межі

Weakest beat is the corrected-word hold before the language menu: it establishes the real result but has little action. The film demonstrates local typing/correction/language switching; it does not demonstrate live voice recognition. A later voice-led film should use an authorized real dictation recording, with permission indicators and a genuine result. Do not splice a scripted voice response into this proof. The social edition preserves the same source and adds side padding, retaining82% native UI width without distortion.

Найспокійніша сцена — виправлене слово перед меню мов. Вона показує результат, але має мало руху. Ролик демонструє набір, виправлення й мови; живого диктування тут немає. Для окремого голосового ролика потрібен справжній запис і справжній результат. Версія для поширення додає поля збоку, не розтягує інтерфейс.
