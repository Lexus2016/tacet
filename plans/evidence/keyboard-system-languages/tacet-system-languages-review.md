# System language keyboards review / Перевірка системних мовних клавіатур

VERDICT: PASS for reviewed current source, after ASCII metadata fix. No remaining confirmed functional defect in reviewed scope.

Scope: fixed per-extension layout; native globe; identity migration; per-language resources and shared learning; onboarding/setup guidance; lifecycle/privacy. Read-only, no repository source edits or physical device actions by reviewer.

Evidence:
- `ios/Shared/KeyboardLayout.swift:12-42`: all12 unique extension names/IDs map exactly to generated targets, old baseID intentionally English; PrimaryLanguage lookup and per-layout nested resource fallback coherent. System identifier matching strips @suffix and avoids prefix false positives.
- Device73 app at `/tmp/tacet-light-keyboard-device/Build/Products/Release-iphoneos/Tacet.app/PlugIns` inspected directly:12uniqueIDs; each PrimaryLanguage correct; each alphabetic extension contains only its own expected lexicon; ZH contains pinyin. Build73 predates the later ASCII metadata fix.
- `ios/Keyboard/KeyboardController.swift:314,336-344,370-401,537-543,683-705`: immutable per-extension layout; primaryLanguage set on appearance; native globe handler receives all touch events; keyboard process disappearance cancels pending requests and suggestion tasks; visibility/current-field/request-ID guards retained.
- `ios/Shared/KeyboardSuggestionEngine.swift:81-89` plus shared DictationBridge generation/language-specific learning accounts: language state reload/rebuild before matching; no new cross-layout learning or authentication-boundary change found.
- `ios/App/MobileOnboarding.swift:49-66,114-125`, `MobileOnboardingView.swift:213-252`, `KeyboardLanguagesView.swift:9-24`: system-owned setup guidance; typing exercise selected for installed language; all12 have individual exercise mapping. Existing baseID→EN behavior is intentional scope.

Resolved P2:
- Initial common `ios/Keyboard/Info.plist:31` declared IsASCIICapable=true also for fixed UK/RU/HI, which no longer have Latin-letter page. Official Apple definition requires support for UIKeyboardTypeASCIICapable; numbers/punctuation alone do not provide that text keyboard.
- Current `ios/Keyboard/Info-NonASCII.plist` has actual Booleanfalse, and current `ios/project.yml:120,172,199` selects it only for UK/RU/HI. Latin targets and Pinyin retain true. Verified input plists and target source; latest rebuilt artifact verification belongs to parent because build73 predates this fix.
- Cleanup confirmed in latest source: project.yml excludes both Info.plist and Info-NonASCII.plist from Keyboard source resources.

Official primary sources fetched live:
- https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html — Configuring Info.plist section: YES only when keyboard specifically supports UIKeyboardTypeASCIICapable.
- https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/AppExtensionKeys.html — IsASCIICapable Boolean definition.

Limits: no claim about real iPhone globe-menu behavior, installation, or all12 entitlements/provisioning on device from this reviewer. Parent runs functional UIKit QA and signed tests/builds separately.
