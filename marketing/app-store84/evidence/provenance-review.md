PRESSURE-TEST OF PROVENANCE & RECOMMENDED CAPTURE SCOPE

1. Direct Verdict on the Two Options

- Option A (using the shared bridge fixture to stage Voice/Edit/Translate model output in Apple App Store assets): NOT submission-safe for App Store Connect. Even though keyboard insertion itself is real extension UI, staging synthetic speech/model output in place of live speech recognition and real model execution is simulated functionality. Documenting provenance internally does not satisfy Apple's user-facing metadata accuracy rules (2.3.1, 2.3.3, 2.3.4).
- Option B (no synthetic bridge output in Apple App Store assets; only genuine typing, suggestions, replacement, and language switching in capture, with voice/edit/translate described only in truthful explanatory overlays — and bridge-staged demos isolated to clearly labeled social/illustrative video): SUBMISSION-SAFE IN PRINCIPLE and the right baseline scope. No guarantee of Apple approval can be given, because App Review still evaluates the final submitted binary, Full Access/privacy disclosures, and visual fit, but Option B eliminates self-inflicted misrepresentation risk.


2. Provenance Pressure-Test (Where the Plan Can Break)

A. The Unshipped Minimal UITextView Capture Host
- Screenshots (2.3.3): Low-to-moderate risk. App Store screenshots explicitly allow graphic layouts and framing around the app in use. Showing the real Tacet keyboard extension over a clean, unbranded text canvas with fictional messages accurately depicts how a keyboard operates in any iOS text field, provided the host adds zero fake UI, fake status/chrome, or nonexistent app controls.
- App Preview Video (2.3.4): Higher risk. Apple 2.3.4 requires screen captures of the app itself (not mockups or unshipped apps). Also, App Previews must be full-bleed screen captures (no floating iPhone hardware bezel), which means an unshipped UITextView wrapper occupies the top half of the entire video. A strict reviewer comparing the video against the shipped Tacet 1.0 (84) binary can reject it if the top half of the screen is an unfamiliar, unshipped app.
- Safer host hierarchy (without inventing UI):
  1. First choice for 2.3.4 video: If Tacet 1.0 (84) already ships a built-in "try the keyboard" / scratchpad text field inside the EN/UK main app, capture inside that shipped screen.
  2. Second choice for 2.3.4 video (or 2.3.3 if a recognizable iOS context is preferred): Use a stock iOS system app preinstalled in the clean simulator that requires no personal account — specifically Apple Notes using a local "On My iPhone" note with fictional text. Every iPhone ships with Notes, it requires no sign-in, and hosting a custom keyboard inside Notes is genuinely "the extension in use" as a user will experience it.
  3. Reserve the unshipped minimal UITextView host only for clean-canvas 2.3.3 screenshot cards if you need neutral background control — and ensure it contains zero branding, zero custom buttons, and zero simulated host interactions.

B. Shared Bridge Fixture for Voice / Edit / Translate
- Why "real keyboard insertion" is not enough:
  - A bridge fixture bypasses the hardest real-world parts of voice/edit/translate on iOS: microphone permissions, audio capture, keyboard-extension-to-container-app handoff or Full Access requirements (if applicable in 1.0 (84)), network/model latency, recognition errors, and failure states.
  - Showing instantaneous, flawless voice-to-edit/translate output produced by a staged fixture misrepresents product latency, reliability, and workflow to prospective users.
  - Under 2.3.4, a video showing staged output where real speech recognition/inference would happen fails the "screen captures of the app itself" standard if the behavior was triggered by a test fixture rather than actual app execution.
- Only two honest ways to show Voice / Edit / Translate in App Store assets:
  1. Capture it live on a real physical iPhone running the exact 1.0 (84) build (real voice/audio input, real unedited processing/transition, real output), OR
  2. Keep Simulator captures strictly to deterministic local keyboard features (typing, autocorrect/suggestions, text replacement, switching among the 12 extensions) and explain Voice / Edit / Translate solely via truthful overlay text — without faking an interactive demo of it.

C. 12 Keyboard Languages vs. EN/UK-Only Main App UI
- Hard boundary: Never translate, localize, or Photoshop the main container app's UI into the other 10 languages if build 1.0 (84) only ships EN and UK localizations for the main app. Presenting non-existent translated container-app screens violates accurate-metadata rules.
- What IS accurate across all 12 languages:
  - Captures of the 12 actual compiled keyboard extensions (keycaps, layouts, predictive strips, suggestions, and real extension output in each of the 12 languages).
  - Marketing headline/caption overlays on the 6 screenshot cards localized per storefront language, as long as the in-device screen capture strictly shows genuine extension UI (in that language) and/or genuine EN/UK container-app UI (only where container UI is actually needed).
- Verification check before submission: Confirm that all 12 keyboard extensions shown in screenshots are actually bundled, selectable, and functional in the exact 1.0 (84) build being submitted.

D. 2.3.3 Screenshots vs. 2.3.4 App Preview Format Traps
- 2.3.3 (6 designed screenshot cards): Device frames, angled layouts, enlarged callouts, and explanatory text overlays are allowed.
- 2.3.4 (20s App Preview): Must be full-bleed device screen recording matching the exact target iPhone display size (do not wrap the video inside a device bezel/mockup frame), using real captured UI transitions and minimal truthful text overlays. Do not speed-ramp voice/model processing or splice out required permission/handoff steps in a way that implies a single-tap flow that does not exist in 1.0 (84).


3. Recommended Scope Split

TRACK 1: App Store Submission-Ready Scope (Apple 2.3.3 & 2.3.4)
- Environment: Fresh task-owned iOS simulator running actual Tacet 1.0 (84) and its 12 compiled extensions (no personal accounts, fictional message text only), OR physical iPhone running 1.0 (84) if live mic/model capture is needed.
- Host for captures:
  - For 2.3.4 App Preview: Shipped Tacet input screen (if one exists in 1.0 (84)) or stock local Apple Notes ("On My iPhone", zero accounts). Avoid using an unshipped custom host for full-bleed App Preview video.
  - For 2.3.3 Screenshots: Stock local Apple Notes or the unshipped minimal unbranded UITextView canvas (text-only, zero fake controls).
- Demonstrated interactions (100% genuine, zero bridge fixtures):
  - Keystrokes, layout rendering, predictive suggestions, text replacement, and switching across the 12 compiled keyboard languages.
  - Real EN/UK main-app screens (only in EN/UK, never translated beyond what ships).
  - If live physical-device capture is NOT performed for Voice / Edit / Translate: exclude staged voice/edit/translate sequences from both the 6 screenshot cards and the 20s App Preview. Describe those capabilities only in truthful overlay copy and App Store text metadata, strictly reflecting real 1.0 (84) requirements (e.g., do not claim offline/instant/one-tap behavior if the shipped build requires network, Full Access, or container-app handoff).
- Claims discipline:
  - Every visual state must correspond to real 1.0 (84) screens.
  - Every overlay claim must match shipped behavior and not overpromise speed, accuracy, or language coverage of the main app UI.

TRACK 2: Demo-Only / Social Promo Scope (Non-App-Store Channels Only)
- Allowed use of the shared bridge fixture:
  - Acceptable ONLY for social promo, product-page explainer clips, or internal/external preview demos where App Store 2.3.4 rules do not apply—and never uploaded to App Store Connect.
- Mandatory guardrails:
  - Visible on-screen disclosure in the social/demo video during any fixture-driven Voice / Edit / Translate sequence (e.g., "Simulated demo — staged output; actual speed and results vary" or "Illustrative UI demonstration").
  - Keep a provenance manifest mapping each clip/screenshot to its exact source (real 1.0 (84) extension capture vs. bridge-fixture demo) so demo-only assets can never accidentally be routed into an App Store Connect build submission.
  - Even in illustrative social footage, do not fabricate UI elements, nonexistent keyboard languages, or capabilities absent from 1.0 (84).


4. Pre-Submission Checklist for the Agent Executing This
- Verify whether 1.0 (84) has a shipped test-keyboard text field in the main app; if yes, prefer it over any unshipped host for the 2.3.4 App Preview.
- If using Simulator only, drop the bridge fixture completely from all App Store Connect screenshots and the 20s App Preview.
- Verify all 6 screenshot cards across the 12 languages never display fabricated non-EN/UK main-app UI.
- Verify the 20s App Preview is full-bleed (no device bezel), captured at exact App Store Connect target dimensions, and contains no staged output.
- Physically separate output folders/names (e.g., appstore-submission/ vs. social-demo-simulated/) and log provenance per asset before any upload decision.

[consilium] transcript: /Users/admin/.consilium/log/20261129-180839-agy-85658.md
