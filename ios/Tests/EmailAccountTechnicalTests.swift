import XCTest
@testable import Tacet

/// The client side of continuing without an email: what is asked of the gateway, how its answers are read,
/// and that nothing reaches the network unless the person chose it.
/// Клієнтська частина «продовжити без пошти»: що просимо в шлюзу, як читаємо відповіді й що без вибору
/// людини в мережу нічого не йде.
final class EmailAccountTechnicalTests: XCTestCase {
    private actor Exchange {
        private(set) var requests: [URLRequest] = []
        private var replies: [(Int, String)]

        init(_ replies: [(Int, String)]) { self.replies = replies }

        func respond(to request: URLRequest) -> (Data, URLResponse) {
            requests.append(request)
            let (status, body) = replies.isEmpty ? (500, "") : replies.removeFirst()
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }
    }

    // Built from parts: a synthetic value, and the credential scanner must not mistake it for a real one.
    private static let deviceKey = "tacet_device_" + String(repeating: "x", count: 43)

    private func client(_ exchange: Exchange) -> EmailAccountClient {
        EmailAccountClient(transport: { request in await exchange.respond(to: request) })
    }

    private func installation() -> EmailAccountClient.Installation {
        .init(deviceID: UUID(uuidString: "9570dfee-4e23-435b-a83a-0a67edc594d7")!, deviceName: "Test iPhone", platform: "ios")
    }

    func testSkippingEmailIsOfferedOnlyWhenTheGatewayAdvertisesIt() async throws {
        let exchange = Exchange([
            (200, #"{"enabled":true,"anonymous":true}"#),
            (200, #"{"enabled":true}"#),
            (200, #"{"enabled":false,"anonymous":true}"#),
            (404, ""),
        ])
        let client = client(exchange)
        var offered: [EmailAccountClient.Availability] = []
        for _ in 0..<4 { offered.append(try await client.availability()) }
        XCTAssertEqual(offered, [.init(enabled: true, canSkipEmail: true), .init(enabled: true, canSkipEmail: false),
                                 .init(enabled: false, canSkipEmail: false), .init(enabled: false, canSkipEmail: false)])
    }

    func testContinuingWithoutEmailSendsOnlyTheDeviceAndReturnsTheToken() async throws {
        let exchange = Exchange([(200, #"{"token":"\#(Self.deviceKey)","anonymous":true}"#)])
        let token = try await client(exchange).continueWithoutEmail(installation: installation())
        XCTAssertEqual(token, Self.deviceKey)
        let sent = await exchange.requests
        let request = try XCTUnwrap(sent.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertTrue(request.url?.path.hasSuffix("/auth/anonymous") == true)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: String])
        XCTAssertEqual(body, ["deviceID": "9570DFEE-4E23-435B-A83A-0A67EDC594D7", "deviceName": "Test iPhone", "platform": "ios"])
    }

    func testAnswersOfTheGatewayBecomeClearFailures() async throws {
        let cases: [(Int, String, EmailAccountClient.Failure)] = [
            (409, #"{"error":{"code":"device_exists","message":"x"}}"#, .deviceHasAccount),
            (429, #"{"error":{"code":"anonymous_rate_limit","message":"x"}}"#, .rateLimited),
            (403, #"{"error":{"code":"anonymous_unavailable","message":"x"}}"#, .unavailable),
            (403, #"{"error":{"code":"email_required","message":"x"}}"#, .emailRequired),
        ]
        for (status, body, expected) in cases {
            let exchange = Exchange([(status, body)])
            do {
                _ = try await client(exchange).continueWithoutEmail(installation: installation())
                XCTFail("\(body) must not succeed")
            } catch let failure as EmailAccountClient.Failure {
                XCTAssertEqual(failure, expected, body)
            }
        }
    }

    func testVerifyingAnEmailCarriesTheTechnicalToken() async throws {
        let exchange = Exchange([(200, #"{"token":"\#(Self.deviceKey)"}"#), (200, #"{"token":"\#(Self.deviceKey)"}"#)])
        let client = client(exchange)
        let challenge = String(repeating: "a", count: 43)
        _ = try await client.verify(challengeID: challenge, code: "123456", installation: installation())
        _ = try await client.verify(challengeID: challenge, code: "123456", installation: installation(), bearer: Self.deviceKey)
        let requests = await exchange.requests
        XCTAssertNil(requests[0].value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "Authorization"), "Bearer \(Self.deviceKey)")
    }

    func testTheAccountStateTellsATechnicalAccountFromAnEmailOne() async throws {
        let devices = #"[{"id":"9570dfee-4e23-435b-a83a-0a67edc594d7","name":"Test iPhone","platform":"ios","current":true}]"#
        let exchange = Exchange([(200, #"{"devices":\#(devices),"anonymous":true}"#), (200, #"{"devices":\#(devices)}"#)])
        let client = client(exchange)
        let technical = try await client.accountState(token: Self.deviceKey)
        let email = try await client.accountState(token: Self.deviceKey)
        XCTAssertTrue(technical.technical)
        XCTAssertFalse(email.technical)
        XCTAssertEqual(technical.devices.map(\.name), ["Test iPhone"])
    }

    func testDeletingATechnicalAccountConfirmsWithAFixedWord() async throws {
        let exchange = Exchange([(200, #"{"ok":true}"#)])
        try await client(exchange).deleteTechnicalAccount(token: Self.deviceKey)
        let sent = await exchange.requests
        let request = try XCTUnwrap(sent.first)
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(Self.deviceKey)")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: String])
        XCTAssertEqual(body, ["confirm": "delete"])
    }

    func testAPlanOfATechnicalAccountIsRecognised() throws {
        func plan(_ extra: String) throws -> AccountPlan {
            let json = #"{"plan":"free","resetsAt":"2026-12-31T00:00:00.000Z","audioPeriod":"once","limits":{"priceCents":0,"audioSeconds":6000,"textTokens":1000000,"devices":2},"used":{"audioSeconds":6000,"textTokens":0},"deviceAllowed":true,"canSwitch":false,"available":[]\#(extra)}"#
            return try JSONDecoder().decode(AccountPlan.self, from: Data(json.utf8))
        }
        let technical = try plan(#","anonymous":true"#)
        XCTAssertEqual(technical.anonymous, true)
        XCTAssertTrue(technical.hasExhaustedAllowance)
        XCTAssertNil(try plan("").anonymous)
    }
}
