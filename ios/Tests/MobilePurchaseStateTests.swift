import StoreKit
import StoreKitTest
import XCTest
@testable import Tacet

@MainActor
final class MobilePurchaseStateTests: XCTestCase {
    func testPurchaseUpgradeDowngradeAndCancellation() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Plans", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        defer { session.clearTransactions() }
        let account = UUID()
        let basicID = "ua.rawira.tacet.basic.monthly"
        let proID = "ua.rawira.tacet.pro.monthly"
        let products = try await Product.products(for: [basicID, proID])
        let basic = try XCTUnwrap(products.first { $0.id == basicID })
        let pro = try XCTUnwrap(products.first { $0.id == proID })
        let group = try XCTUnwrap(basic.subscription)
        let initial = try await MobilePurchases.membership(in: group, account: account)
        XCTAssertNil(initial)
        func purchase(_ product: Product) async throws {
            let tx = try await session.buyProduct(identifier: product.id, options: [.appAccountToken(account)])
            await tx.finish()
        }
        try await purchase(basic)
        let first = try await MobilePurchases.membershipAfterChange(in: group, account: account) { $0?.product == basicID }
        XCTAssertEqual(first?.product, basicID)
        try await purchase(pro)
        let upgraded = try await MobilePurchases.membershipAfterChange(in: group, account: account) { $0?.product == proID }
        XCTAssertEqual(upgraded?.product, proID)
        try await purchase(basic)
        let scheduled = try await MobilePurchases.membershipAfterChange(in: group, account: account) { $0?.scheduled == basicID }
        XCTAssertEqual(scheduled?.product, proID)
        XCTAssertEqual(scheduled?.scheduled, basicID)
        let tx = try XCTUnwrap(session.allTransactions().last { $0.productIdentifier == proID })
        try session.disableAutoRenewForTransaction(identifier: tx.identifier)
        var cancelled = try await MobilePurchases.membership(in: group, account: account)
        for _ in 0..<30 where cancelled?.renews == true {
            try await Task.sleep(for: .milliseconds(150))
            cancelled = try await MobilePurchases.membership(in: group, account: account)
        }
        XCTAssertEqual(cancelled?.product, proID)
        XCTAssertEqual(cancelled?.renews, false)
        XCTAssertNil(cancelled?.scheduled)
        XCTAssertNotNil(cancelled?.end)
    }
}
