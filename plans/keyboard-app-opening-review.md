# Keyboard activation review / Перевірка активації клавіатури

Date / Дата: 2026-11-29. Question / Питання: does guideline4.4.1 prohibit opening the keyboard’s own containing app?

## Findings / Висновки

The earlier categorical statement that opening Tacet necessarily violates4.4.1 was too strong. Apple says “Launch other apps besides Settings”; this text does not explicitly define an exception for a containing app. We have not obtained an Apple App Review clarification of that distinction. A third-party app being available is evidence of product behavior, not proof that every implementation is accepted.

Попередній категоричний висновок про обов’язкове порушення при відкритті Tacet був надмірним. Apple пише «інші застосунки, крім Settings»; явного пояснення про власний застосунок у цьому пункті немає. Офіційного роз’яснення App Review саме цієї відмінності ще не отримано. Наявність конкурентів підтверджує їхню поведінку, але не будь-який спосіб реалізації.

| Evidence / Доказ | What it establishes / Що підтверджує |
| --- | --- |
| [Apple4.4.1](https://developer.apple.com/app-store/review/guidelines/#keyboard-extensions) | Exact wording prohibits other apps besides Settings; no explicit containing-app definition / Точний текст без визначення власного застосунку |
| [Wispr Flow first-party guide](https://docs.wisprflow.ai/articles/7453988911-set-up-the-flow-keyboard-on-iphone) | “A Start button replaces the mic”: Start opens Flow for recording when keyboard recording is unavailable; user swipes back / Кнопка Start відкриває Flow, повернення жестом |
| [Aqua Voice first-party page](https://aquavoice.com/ios) | Its FAQ describes the “Launch Aqua to dictate” setting, while default recording stays in the keyboard / Окрема опція запуску Aqua для диктування |
| [KeyboardKit docs](https://github.com/KeyboardKit/KeyboardKit/blob/main/_autodocs/api-reference/keyboardapp.md) | Public SDK demo exposes an own-app deep link through `.url`; implementation/compliance not inferred from the demo / Приклад переходу до власного застосунку, без доказу схвалення реалізації Apple |
| [Apple DTS response](https://developer.apple.com/forums/thread/826851) | No public API to identify the original host or provide the requested automated return. This response does not itself decide whether forward activation of the containing app is allowed / Немає відкритого способу визначити початковий застосунок; це не рішення про дозвіл запуску власного |

## Implementation boundary / Межі реалізації

Build82 changes purchase UI and legal pages only; it does not silently restore the former responder-chain UIApplication launch. A user-initiated own-app activation flow remains a legitimate candidate for a separate checked implementation. Use published APIs and a fixed own-app URL; test cold/warm activation and manual return on real iPhone. Do not infer App Review approval from the availability of an API. Do not promise automatic return by discovering another app’s identity through implementation details.

Версія82змінює екран покупок і правові сторінки. Старий запуск UIApplication через ланцюжок відповідачів не повертається непомітно. Явний запуск власного Tacet за натисканням користувача є кандидатом для окремо перевіреної реалізації: відкритий спосіб, фіксована адреса власного застосунку, перевірка холодного й повторного запуску та ручного повернення на iPhone. Не видавати технічну доступність за гарантію схвалення й не визначати чужий застосунок через внутрішні деталі системи.

## User-authorized83 implementation / Реалізація83за дорученням

The owner explicitly requested restoring own-app activation.83uses public UIScene.open and the existing nonce-protected own URL; actual simulator cold/warm launch succeeded. See keyboard-activation83-validation.md for scope and limits. Власник прямо доручив повернути активацію;83використовує відкритий UIScene.open. Холодний і повторний запуск симулятора перевірені, межі описано у звіті.
