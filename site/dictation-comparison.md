# Recorded examples / Записані приклади

On 3 December 2026 each published MP3 was transcribed once for the displayed comparison using Whisper Large V3 on Groq, temperature 0 and the recording language. The Chinese request also specified simplified characters. Eleven scripted recordings were synthesized locally with eSpeak NG 1.52.0. The Hindi recording joins words 21–22, 21–27 and 51–53 of the existing Tacet Hindi promotional narration (zero-based indices in hi-timed-words.json).

That exact transcript was then passed to GPT-OSS 120B with the Tacet language hint, production cleanup rules and client temperature and output budget. Requests used Groq directly or through OpenRouter. The deployed cleanup module matched SHA-256 fcb52f830dcae128165aebf4b2ce0ed9d61c6f95ac0796c4e93e65ba7eef00e6. Each final pair passed the native Swift CleanupGuard. The display trims surrounding whitespace. The JSON includes SHA-256 digests of the input MP3s.

These selected examples demonstrate the effect of enabling correction on the same transcript. They cover prepared recordings and are not an accuracy benchmark or a comparison with another app. The models may return different wording on another run.

3 грудня 2026 року кожен опублікований запис обробили Whisper Large V3 із зазначенням мови. Для китайської додатково вказали спрощене письмо. Одинадцять записів синтезовано в eSpeak NG. Для гінді використано змонтовані фрагменти наявної озвучки Tacet.

Той самий розпізнаний текст передали GPT-OSS 120B з чинними правилами Tacet і налаштуваннями клієнта. Усі результати пройшли перевірку застосунку. Для показу прибрано лише пробіли по краях. Приклади відібрано, щоб показати роботу виправлення. Вони не вимірюють загальну точність застосунку або його перевагу над іншим продуктом.
