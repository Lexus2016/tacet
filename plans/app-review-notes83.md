# App Review notes83 / Примітки для перевірки Apple83

## English text for Review Notes / Англійський текст для поля Review Notes

Tacet includes a normal keyboard and optional voice dictation. Typing, local suggestions and spelling correction work without signing in, Full Access or internet access. Use the system globe key to switch between enabled keyboard languages.

The microphone is an explicit user action. If a dictation session is ready, it starts recording through the Tacet app’s existing audio session while the user stays in the text field. If there is no active session, tapping the microphone opens only the containing Tacet app at its fixed activation URL. The app requests microphone permission and enables dictation. The URL carries a one-time activation value stored in the shared Keychain, valid for 45 seconds. No arbitrary website or another app is selected by the keyboard.

When Tacet is ready, the user returns with the standard iOS back arrow or bottom-edge app-switch gesture. The keyboard resumes the requested dictation only while the original text field still matches and the short activation request remains valid. Editing or changing the field cancels the pending request. If needed, the user taps the keyboard microphone again. We do not identify the originating app or use an undocumented API to return to it automatically.

On the main screen, Session duration offers 15, 30 or 60 minutes, with 60 minutes selected by default. Changing it restarts the current countdown if a session is active; changing it while inactive does not start the microphone. End session stops it immediately. Locking the phone or an audio interruption also ends the session. Audio samples are retained only during an explicit dictation, not throughout the ready period.

Full Access is used for communication between the keyboard and the containing app; the main Tacet app owns microphone access. The keyboard does not include purchase controls. Subscription purchase, restore and management are in the main app under Plan and usage → Choose a plan. Terms and privacy pages are English-only.

Use the reviewer sign-in details already configured in App Store Connect. Do not paste private reviewer credentials into source control or these notes.

## Українське пояснення

Опис уточнює запуск тільки власного Tacetза явним натисканням мікрофона, одноразову адресу45секунд, звичайне ручне повернення засобами iOSі прив’язку продовження до того самого поля. Звичайний набір не потребує входу, мережі чи повного доступу. Оплата лишається тільки в основному застосунку. Це чесний опис реалізації, а не гарантія схвалення Apple.

Фактичне поле Review Notesу App Store Connectще потрібно оновити вручну, оскільки браузерний інструмент заборонив доступ до цієї сторінки. Подання80не замінювати до готовності83та перевірки тестової покупки.
