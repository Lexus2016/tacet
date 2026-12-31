import AVFAudio
import Foundation

/// Lets the keyboard dictate by itself. The permission exists only while the user is signed in, has agreed to
/// cloud processing, has finished the tour and allowed the microphone; anything else removes it.
/// Дозволяє клавіатурі диктувати самостійно. Дозвіл існує, лише доки користувач увійшов, погодився на хмарну
/// обробку, пройшов знайомство й дозволив мікрофон; усе інше його прибирає.
enum MobileVoiceGrant {
    static func make(token: String?, consent: Bool, tourComplete: Bool, microphone: Bool, translates: Bool,
                     now: Date = Date()) -> DictationBridge.VoiceGrant? {
        guard let token, consent, tourComplete, microphone else { return nil }
        return .init(token: token, expires: now.addingTimeInterval(DictationBridge.VoiceGrant.lifetime), translatesToLayout: translates)
    }

    @MainActor
    static func refresh(hasAccess: Bool) {
        let token = hasAccess ? ProviderCatalog.spec(EngineID.hostedGateway).flatMap(ProviderCatalog.key(for:)) : nil
        let grant = make(token: token, consent: MobileConsent.isGiven, tourComplete: MobileOnboarding.shared.isComplete,
                         microphone: AVAudioApplication.shared.recordPermission == .granted,
                         translates: UserDefaults.standard.bool(forKey: MobilePreferences.translateToLayout))
        if let grant { try? DictationBridge.setVoiceGrant(grant) } else { DictationBridge.clearVoiceGrant() }
    }
}
