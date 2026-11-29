**Verdict:** Switching `UIImpactFeedbackGenerator` from `.light` to `.rigid` while keeping the rest of the setup intact is a reasonable, low-cost **A/B hypothesis** to test on physical hardware, because it isolates a single API change with minimal code churn. However, it should be treated strictly as an empirical test—not a reliable fix for vibration duration—because UIKit gives you no control over pulse duration or decay envelope.

---

### Key Risks & Gaps

1. **No duration or envelope guarantee (API opacity):**
   - `UIImpactFeedbackGenerator.FeedbackStyle` (`.light`, `.rigid`, etc.) maps to opaque, device-tuned system waveforms. UIKit does not expose pulse duration, attack, or decay/tail, and `.rigid` is not guaranteed to be shorter in milliseconds than `.light` across iPhone models/Taptic Engine revisions.
   - `.rigid` targets a firmer, crisper mechanical sensation (higher perceived sharpness/impact) rather than explicitly a shorter pulse; a user may perceive a sharper transient as "tighter/less tail," or simply as harder.

2. **Confounded intensity vs. character at `0.66`:**
   - `impactOccurred(intensity: 0.66)` scales each style's baseline waveform differently. Keeping `0.66` unchanged while switching `.light` → `.rigid` changes both **feel** and **perceived strength** at once.
   - If the user's "heavy" complaint involves total physical energy during fast typing, `.rigid` at `0.66` can easily feel *more* fatiguing/punchy rather than lighter.

3. **Burst-typing overlap vs. single-pulse tail:**
   - On a keyboard, perceived "heaviness/tail" during real typing often comes from **rapid consecutive triggers** (5–10+ keys/sec) hitting the Taptic Engine faster than it settles, blurring impulses together. Changing `.light` to `.rigid` will not fix mechanical/temporal overlap if the bottleneck is keystroke cadence or accidental multi-firing.

4. **`prepare()` and trigger-path pitfalls:**
   - Calling `prepare()` immediately after each keystroke keeps the Taptic Engine spun up briefly (Apple notes the prepared state only lasts a short window, on the order of seconds, and wastes battery if held active unnecessarily—though in an active typing session, re-preparing after a tap is a standard pattern).
   - More importantly, verify there are no unintended extra calls (e.g., sliding touches re-triggering `touchDown`, multi-touch chord taps, or system keyboard haptics firing alongside custom haptics), which would make any style feel heavy.
   - Ensure `UIImpactFeedbackGenerator` is retained on the main thread rather than re-instantiated per key, and note that in newer SDKs `UIImpactFeedbackGenerator(style:view:)` exists alongside `init(style:)`.

5. **Repeat-delete at `0.25` intensity:**
   - Low intensities (`0.25`) behave differently across styles near the actuator's lower threshold. On `.rigid`, `0.25` may feel noticeably sharper/tickier—or conversely feel uneven across devices—during rapid repeat-delete ticks compared to `.light`.

6. **UIKit ceiling if tail still persists:**
   - If `.rigid` still has too much tail, UIKit's only other built-in lightweight candidate is `UISelectionFeedbackGenerator` (a subtle tick, though intended by HIG for selection changes rather than key presses) or tuning `intensity` down. True envelope control (`.hapticTransient` with high `hapticSharpness` and no sustained decay) requires `CoreHaptics` (`CHHapticEngine`), which introduces hardware-capability checks (`supportsHaptics`) and keyboard-extension lifecycle/reset handling.

---

### Recommended Next Check (Before Committing or Expanding Scope)

1. **Test on the target physical iPhone in 3 scenarios** (a simulator will not validate haptic envelope):
   - **Single isolated key taps** (checks true per-pulse tail without burst overlap).
   - **Fast burst typing** (checks whether rapid keystrokes blur together).
   - **Hold-to-delete repeat** (checks `0.25` behavior at repeat cadence).
2. **Compare 3 variants side by side (don't test `.rigid @ 0.66` alone):**
   - Baseline: `.light` at `0.66`
   - Candidate A: `.rigid` at `0.66`
   - Candidate B: `.rigid` at a stepped-down intensity (e.g., `~0.40–0.50`) to separate "sharper character" from "higher perceived amplitude."
3. **Audit the trigger path without changing architecture yet:**
   - Confirm each physical key press invokes `impactOccurred` exactly once, on the main thread, on a single retained generator instance, and confirm whether iOS's built-in Settings → Sounds & Haptics → Keyboard Feedback is also active during testing.
4. **Clear decision gate:**
   - **Pass:** User confirms `.rigid` (at `0.66` or a lower tuned intensity) removes the lingering tail in both single taps and fast bursts → keep the minimal UIKit change.
   - **Fail:** Single taps still feel too long/buzzy → UIKit presets are exhausted; move to a minimal `CoreHaptics` `.hapticTransient` prototype with high sharpness rather than further tweaking UIKit styles.

[consilium] transcript: /Users/admin/.consilium/log/20261129-173642-agy-66880.md
