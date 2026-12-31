import Foundation
import Security
import XCTest
@testable import Tacet

final class MobileRecognitionTests: XCTestCase {
    #if TACET_IOS_TINYASR
    func testTinyASRCoversEveryKeyboardLanguage() throws {
        for layout in KeyboardLayout.allCases {
            XCTAssertEqual(try TinyASRRecognizer.acceptLanguage(layout.rawValue, probability: 0.9), layout.rawValue)
        }
        XCTAssertEqual(TinyASRRecognizer.nativeLanguage(KeyboardLayout.chinesePinyin.rawValue), "zh-Hans")
    }

    func testTinyASRFallbackKeepsTheRecognizedLanguage() {
        XCTAssertEqual(TinyASRLanguageError.missingPack("sv").fallbackLanguage, "sv")
        XCTAssertEqual(TinyASRLanguageError.unsupported("ja").fallbackLanguage, "ja")
        XCTAssertNil(TinyASRLanguageError.uncertain.fallbackLanguage)
    }

    func testInstalledTinyASRAutomaticallyRecognizesSpeechOffline() async throws {
        let fixtures = URL.cachesDirectory.appendingPathComponent("tacet-tinyasr-test", isDirectory: true)
        let files = FileManager.default
        try XCTSkipUnless(files.fileExists(atPath: fixtures.path), "Install the local TinyASR test audio first.")
        let recognizer = TinyASRRecognizer.shared
        let automatic = TinyASRRecognizer.automaticLanguage
        try await recognizer.download(for: automatic)
        XCTAssertEqual(recognizer.downloadBytes(for: automatic), 0)
        for language in ["uk", "de", "zh"] {
            let clip = try AudioClip.load(url: fixtures.appendingPathComponent(language + ".wav"))
            let transcript = try await recognizer.transcribe(clip, language: automatic)
            XCTAssertEqual(transcript.language, language)
            XCTAssertEqual(transcript.engine, EngineID.tinyASR)
            XCTAssertFalse(transcript.text.isEmpty)
        }
        await recognizer.unload()
    }
    #endif

    func testPrivateKeyboardBridgeCanStoreALongSelection() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("This check requires the signed device access group.")
        #else
        let accessGroup = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "TacetDictationAccessGroup") as? String)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccessGroup as String: accessGroup,
            kSecAttrService as String: "ua.rawira.tacet.ios.keyboard-bridge",
            kSecAttrAccount as String: "test-document-\(UUID())",
        ]
        let value = Data(repeating: 42, count: 200 * 1024)
        var write = query
        write[kSecValueData as String] = value
        write[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        XCTAssertEqual(SecItemAdd(write as CFDictionary, nil), errSecSuccess)
        defer { SecItemDelete(query as CFDictionary) }
        var read = query
        read[kSecReturnData as String] = true
        var response: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(read as CFDictionary, &response), errSecSuccess)
        XCTAssertEqual(response as? Data, value)
        #endif
    }

    func testPrivatePlanOnProvisionedHandset() async throws {
        try XCTSkipUnless(ProviderCatalog.usesPilotGateway, "The installed build must use the private pilot.")
        XCTAssertTrue(MobileGateway.isProvisioned)
        let plan = try await AccountPlansClient.request()
        XCTAssertFalse(plan.plan.isEmpty)
        XCTAssertTrue(plan.deviceAllowed)
    }

    func testFreePlanIsAOneTimeAllowanceAndPaidPlansRenew() throws {
        func plan(_ json: String) throws -> AccountPlan { try JSONDecoder().decode(AccountPlan.self, from: Data(json.utf8)) }
        let free = try plan(#"{"plan":"free","resetsAt":"2026-12-01T00:00:00.000Z","audioPeriod":"once","audioResetsAt":null,"limits":{"priceCents":0,"audioSeconds":6000,"textTokens":1000000,"devices":2},"used":{"audioSeconds":6000,"textTokens":5},"deviceAllowed":true,"canSwitch":false,"available":[]}"#)
        XCTAssertTrue(free.isOneTime)
        XCTAssertNil(free.renewalDate)
        XCTAssertTrue(free.hasExhaustedAllowance)
        let paid = try plan(#"{"plan":"basic","resetsAt":"2026-12-01T00:00:00.000Z","audioPeriod":"month","audioResetsAt":"2026-12-01T00:00:00.000Z","limits":{"priceCents":499,"audioSeconds":36000,"textTokens":6000000,"devices":3},"used":{"audioSeconds":60,"textTokens":6000000},"deviceAllowed":true,"canSwitch":false,"available":[]}"#)
        XCTAssertFalse(paid.isOneTime)
        XCTAssertNotNil(paid.renewalDate)
        // The text figure is an internal guard: it never marks the plan as used up for the user.
        XCTAssertFalse(paid.hasExhaustedAllowance)
    }

    func testVoiceEditsTakeAtMostAThousandWords() {
        XCTAssertFalse(SelectionEditLimits.isTooLong(String(repeating: "слово ", count: 1000)))
        XCTAssertTrue(SelectionEditLimits.isTooLong(String(repeating: "слово ", count: 1001)))
        // CJK text has no spaces: two characters count as a word.
        XCTAssertFalse(SelectionEditLimits.isTooLong(String(repeating: "字", count: 1998)))
        XCTAssertTrue(SelectionEditLimits.isTooLong(String(repeating: "字", count: 2002)))
        XCTAssertEqual(SelectionEditLimits.words(in: "  one two\nthree  "), 3)
    }

    func testOnlyQuotaAndAnUnreachableServiceHandDictationToTheDevice() {
        XCTAssertEqual(MobileRecognition.fallbackReason(for: RecognitionError.gatewayAudioQuota(daily: true)), .quota)
        XCTAssertEqual(MobileRecognition.fallbackReason(for: RecognitionError.gatewayAudioQuota(daily: false)), .quota)
        XCTAssertEqual(MobileRecognition.fallbackReason(for: URLError(.notConnectedToInternet)), .unreachable)
        XCTAssertEqual(MobileRecognition.fallbackReason(for: RecognitionError.timedOut("Tacet")), .unreachable)
        XCTAssertEqual(MobileRecognition.fallbackReason(for: RecognitionError.http(status: 503, message: "")), .unreachable)
        XCTAssertEqual(MobileRecognition.fallbackReason(for: MobileDictationError.unavailable), .unreachable)
        XCTAssertNil(MobileRecognition.fallbackReason(for: RecognitionError.http(status: 401, message: "")))
        XCTAssertNil(MobileRecognition.fallbackReason(for: RecognitionError.noSpeech))
        XCTAssertNil(MobileRecognition.fallbackReason(for: MobileDictationError.gatewayNotProvisioned))
        XCTAssertNil(MobileRecognition.fallbackReason(for: CancellationError()))
        XCTAssertNil(MobileRecognition.fallbackReason(for: URLError(.cancelled)))
    }

    func testGatewayIsSharedByRecognitionAndTextProcessing() throws {
        let provider = try XCTUnwrap(ProviderCatalog.spec(EngineID.hostedGateway))
        XCTAssertEqual(provider.endpoint("audio/transcriptions")?.absoluteString,
                       "https://tacetapi.murable.ai/v1/audio/transcriptions")
        XCTAssertEqual(MobileGateway.textConfiguration.target?.endpoint.absoluteString,
                       "https://tacetapi.murable.ai/v1/chat/completions")
        XCTAssertGreaterThan(DictationBridge.processingTimeout, 2 * ProviderCatalog.gatewayRequestTimeout)
    }

    func testAccessEnrollmentChecksOnlyTheGatewayCatalog() async throws {
        let key = "test-access-key-00000000000001"
        let accepted = try await MobileGateway.validateAccessKey("  \(key)\n") { request in
            XCTAssertEqual(request.url?.absoluteString, "https://tacetapi.murable.ai/v1/models")
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(key)")
            let response = HTTPURLResponse(url: try XCTUnwrap(request.url), statusCode: 200,
                                           httpVersion: nil, headerFields: nil)!
            return (Data(#"{"object":"list","data":[]}"#.utf8), response)
        }
        XCTAssertEqual(accepted, key)

        do {
            _ = try await MobileGateway.validateAccessKey(key) { request in
                let response = HTTPURLResponse(url: try XCTUnwrap(request.url), statusCode: 401,
                                               httpVersion: nil, headerFields: nil)!
                return (Data(), response)
            }
            XCTFail("Expected invalid access key.")
        } catch MobileGateway.AccessError.invalidKey {
        }
    }

    func testStartupRequiresSignInWhenTheCredentialIsMissingOrRejected() async {
        let missing = await MobileGateway.checkAccess(key: nil) { _ in
            XCTFail("A missing credential must not make a network request.")
            throw URLError(.badURL)
        }
        XCTAssertFalse(missing)
        let rejected = await MobileGateway.checkAccess(key: "old-pilot-key-000000000000001") { request in
            XCTAssertEqual(request.url?.path, "/v1/models")
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!)
        }
        XCTAssertFalse(rejected)
    }

    func testStartupAcceptsAValidatedCredential() async {
        let accepted = await MobileGateway.checkAccess(key: "account-key-00000000000000001") { request in
            return (Data(#"{"object":"list","data":[]}"#.utf8),
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        XCTAssertTrue(accepted)
    }

    func testTemporaryOutagesDoNotSignOutAnExistingUser() async {
        let offline = await MobileGateway.checkAccess(key: "account-key-00000000000000001") { _ in
            throw URLError(.notConnectedToInternet)
        }
        XCTAssertTrue(offline)
        let unavailable = await MobileGateway.checkAccess(key: "account-key-00000000000000001") { request in
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!)
        }
        XCTAssertTrue(unavailable)
    }

    func testOnlyAuthenticationFailuresReturnTheTourToSignIn() {
        XCTAssertTrue(MobileGateway.requiresSignIn(MobileDictationError.gatewayNotProvisioned))
        XCTAssertTrue(MobileGateway.requiresSignIn(MobileGateway.AccessError.invalidKey))
        XCTAssertTrue(MobileGateway.requiresSignIn(RecognitionError.http(status: 401, message: "")))
        XCTAssertFalse(MobileGateway.requiresSignIn(RecognitionError.http(status: 503, message: "")))
        XCTAssertFalse(MobileGateway.requiresSignIn(MobileDictationError.microphoneDenied))
        XCTAssertFalse(MobileGateway.requiresSignIn(URLError(.notConnectedToInternet)))
        XCTAssertFalse(MobileGateway.requiresSignIn(CancellationError()))
    }

    func testTranscriptIsTrimmedAndRetainsTheSpokenLanguage() async throws {
        let result = try await MobileRecognition.validatedTranscription {
            .init(text: "  Good morning. ", language: "en")
        }
        XCTAssertEqual(result, .init(text: "Good morning.", language: "en"))
    }

    func testNonSpeechMarkersAreRejected() async {
        for marker in ["♪", "...", "[music]"] {
            do {
                _ = try await MobileRecognition.validatedTranscription { .init(text: marker) }
                XCTFail("Non-speech markers must not be inserted.")
            } catch RecognitionError.noSpeech {
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testGatewayFailureDoesNotStartAnotherClientSideRoute() async {
        let calls = Calls()
        do {
            _ = try await MobileRecognition.validatedTranscription {
                await calls.record()
                throw MobileDictationError.unavailable
            }
            XCTFail("Expected the gateway error.")
        } catch MobileDictationError.unavailable {
            let count = await calls.count
            XCTAssertEqual(count, 1)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testTimeoutCancelsRecognition() async {
        do {
            _ = try await MobileRecognition.validatedTranscription(timeout: 0.1) {
                try await Task.sleep(for: .seconds(5))
                return .init(text: "Late transcript.")
            }
            XCTFail("Expected recognition timeout.")
        } catch RecognitionError.timedOut(_) {
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testHostedGatewayWithHandsetFixture() async throws {
        let url = URL.cachesDirectory.appendingPathComponent("tacet-hosted-test.wav")
        let marker = URL.cachesDirectory.appendingPathComponent("tacet-hosted-test-result.txt")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "This check requires an explicitly installed synthetic audio fixture.")
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertTrue(MobileGateway.isProvisioned)
        let transcript = try await MobileRecognition.transcribe(AudioClip.load(url: url), languageHint: nil)
        XCTAssertEqual(transcript.language, "uk")
        XCTAssertTrue(transcript.text.localizedCaseInsensitiveContains("перевірка диктування"))
        let output = MobileTextOutput()
        let clean = await output.prepare(transcript, target: nil)
        XCTAssertTrue(clean.text.localizedCaseInsensitiveContains("перевірка диктування"))
        let translation = await output.prepare(transcript, target: "en")
        XCTAssertFalse(translation.translationFailed)
        XCTAssertTrue(translation.text.localizedCaseInsensitiveContains("dictation"))
        let edit = try await output.editSelection("This is a devce test.", instruction: "Correct the spelling mistake.")
        XCTAssertTrue(edit.text.localizedCaseInsensitiveContains("device test"))
        try "audio, cleanup, translation, selection edit".write(to: marker, atomically: true, encoding: .utf8)
    }

    private actor Calls {
        private(set) var count = 0
        func record() { count += 1 }
    }
}
