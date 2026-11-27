import Foundation
import TradeCore
import XCTest

final class OrderWorkflowTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_775_001_600)

    private func fixture(count: Int = 1) throws -> (ledger: Ledger, supplier: Partner, products: [Product]) {
        var ledger = Ledger()
        let supplier = Partner(side: .purchase, name: "Nhà cung cấp A")
        try ledger.savePartner(supplier, at: date)
        let products = try (0..<count).map { index in
            let smallest = TradeCore.Unit(name: "Tút", factor: 1)
            let carton = TradeCore.Unit(name: "Kiện", factor: 50)
            let product = Product(code: "ES-\(index)", name: "Hàng \(index)", baseUnit: smallest,
                                  packages: [carton], defaultUnitID: carton.id)
            try ledger.saveProduct(product, at: date)
            return product
        }
        return (ledger, supplier, products)
    }

    func testPackagingDirectionDefaultUnitAndLooseStockRemainExact() throws {
        var data = try fixture()
        let product = data.products[0]
        XCTAssertEqual(product.tradeUnit.name, "Kiện")
        XCTAssertEqual(product.packagingDescription(product.tradeUnit), "1 Kiện = 50 Tút")
        XCTAssertEqual(product.quantityDescription(100), "2 Kiện")
        XCTAssertEqual(product.quantityDescription(125), "2 Kiện 25 Tút")
        XCTAssertEqual(product.quantityDescription(25), "25 Tút")
        try data.ledger.saveOrder(side: .purchase, partnerID: data.supplier.id, currency: "CNY", rate: 1,
            lines: [LineInput(productID: product.id, unitID: product.tradeUnit.id, quantity: 2, unitPrice: 1000)], memo: "", at: date)
        let order = data.ledger.orders[0]
        try data.ledger.fulfill(order.id, quantities: [LineQuantity(lineID: order.lines[0].id, quantity: 1)], memo: "", at: date)
        XCTAssertEqual(data.ledger.stockLevels()[product.id]?.quantity, 50)
        XCTAssertEqual(data.ledger.stock[0].lines[0].terms.unitName, "Kiện")
        XCTAssertEqual(data.ledger.stock[0].lines[0].terms.unitPrice, 1000)
        XCTAssertEqual(data.ledger.stock[0].total, 1000)
        let reopened = try LedgerSnapshot.read(JSONEncoder().encode(LedgerSnapshot(ledger: data.ledger)))
        XCTAssertEqual(reopened.ledger.products[0].tradeUnit.id, product.tradeUnit.id)
        XCTAssertEqual(reopened.ledger, data.ledger)
    }

    func testReverseUnusedPackagingPreservesUnitPriceIDsAndRejectsHistoricalChanges() throws {
        var ledger = Ledger()
        let oldBase = TradeCore.Unit(name: "Kiện", factor: 1)
        let oldPackage = TradeCore.Unit(name: "Tút", factor: 50)
        let price = PriceRule(unitID: oldBase.id, tier: .retail, currency: "CNY", price: 1000)
        let wrong = Product(code: "ES", name: "Esse", baseUnit: oldBase, packages: [oldPackage], prices: [price])
        try ledger.saveProduct(wrong, at: date)
        let fixed = try ledger.reversingPackaging(of: wrong, smallerUnitID: oldPackage.id)
        try ledger.saveProduct(fixed, at: date)
        XCTAssertEqual(fixed.baseUnit.name, "Tút")
        XCTAssertEqual(fixed.baseUnit.factor, 1)
        XCTAssertEqual(fixed.tradeUnit.id, oldBase.id)
        XCTAssertEqual(fixed.tradeUnit.factor, 50)
        XCTAssertEqual(fixed.prices, wrong.prices)
        let supplier = Partner(side: .purchase, name: "A")
        try ledger.savePartner(supplier, at: date)
        try ledger.saveOrder(side: .purchase, partnerID: supplier.id, currency: "CNY", rate: 1,
            lines: [LineInput(productID: fixed.id, unitID: fixed.tradeUnit.id, quantity: 1, unitPrice: 1000)], memo: "", at: date)
        XCTAssertThrowsError(try ledger.reversingPackaging(of: fixed, smallerUnitID: fixed.packages[0].id))
        XCTAssertThrowsError(try ledger.saveProduct(wrong, at: date))
    }

    func testTenLineOrderOnlyPostsSelectedLinesAndRejectsExcessAtomically() throws {
        var data = try fixture(count: 10)
        let inputs = data.products.enumerated().map { index, product in
            LineInput(productID: product.id, unitID: product.tradeUnit.id, quantity: 10, unitPrice: Decimal(index + 1))
        }
        try data.ledger.saveOrder(side: .purchase, partnerID: data.supplier.id, currency: "USD", rate: Decimal(string: "7.25")!,
                                  lines: inputs, memo: "Đơn 10 mặt hàng", at: date)
        let order = data.ledger.orders[0]
        let selected = [LineQuantity(lineID: order.lines[0].id, quantity: 4),
                        LineQuantity(lineID: order.lines[5].id, quantity: 10),
                        LineQuantity(lineID: order.lines[9].id, quantity: 1)]
        try data.ledger.fulfill(order.id, quantities: selected, memo: "Đợt 1", at: date)
        let receipt = data.ledger.stock[0]
        XCTAssertEqual(receipt.orderID, order.id)
        XCTAssertEqual(receipt.partnerID, data.supplier.id)
        XCTAssertEqual(receipt.currency, "USD")
        XCTAssertEqual(receipt.rate, order.rate)
        XCTAssertEqual(receipt.lines.count, 3)
        XCTAssertEqual(receipt.lines.map(\.orderLineID), selected.map { Optional($0.lineID) })
        XCTAssertEqual(receipt.lines[1].terms, order.lines[5])
        XCTAssertEqual(receipt.total, Decimal(string: "536.50"))
        XCTAssertEqual(data.ledger.remaining(on: order, line: order.lines[0]), 6)
        XCTAssertEqual(data.ledger.remaining(on: order, line: order.lines[1]), 10)
        XCTAssertEqual(data.ledger.remaining(on: order, line: order.lines[5]), 0)
        let before = data.ledger
        XCTAssertThrowsError(try data.ledger.fulfill(order.id,
            quantities: [LineQuantity(lineID: order.lines[1].id, quantity: 1), LineQuantity(lineID: order.lines[0].id, quantity: 7)], memo: "", at: date))
        XCTAssertEqual(before, data.ledger)
        XCTAssertThrowsError(try data.ledger.fulfill(order.id, quantities: [LineQuantity(lineID: UUID(), quantity: 1)], memo: "", at: date))
        XCTAssertThrowsError(try data.ledger.fulfill(order.id, quantities: [selected[0], selected[0]], memo: "", at: date))
        XCTAssertThrowsError(try data.ledger.fulfill(order.id, quantities: [], memo: "", at: date))
        try data.ledger.cancelStock(receipt.id, reason: "Nhập nhầm đợt", at: date)
        XCTAssertEqual(data.ledger.remaining(on: order, line: order.lines[0]), 10)
        let all = order.lines.map { LineQuantity(lineID: $0.id, quantity: 10) }
        try data.ledger.fulfill(order.id, quantities: all, memo: "Nhập đủ", at: date)
        XCTAssertEqual(data.ledger.orderStatus(order), "Đã hoàn tất")
        try data.ledger.validateStorage()
    }

    func testBackupRejectsCumulativeReceiptsOverAnOrder() throws {
        var data = try fixture()
        let product = data.products[0]
        try data.ledger.saveOrder(side: .purchase, partnerID: data.supplier.id, currency: "CNY", rate: 1,
            lines: [LineInput(productID: product.id, unitID: product.tradeUnit.id, quantity: 10, unitPrice: 100)], memo: "", at: date)
        let order = data.ledger.orders[0]
        for quantity in [4, 6] {
            try data.ledger.fulfill(order.id, quantities: [LineQuantity(lineID: order.lines[0].id, quantity: quantity)], memo: "", at: date)
        }
        let encoded = try JSONEncoder().encode(LedgerSnapshot(ledger: data.ledger))
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var ledger = try XCTUnwrap(payload["ledger"] as? [String: Any])
        var stock = try XCTUnwrap(ledger["stock"] as? [[String: Any]])
        var lines = try XCTUnwrap(stock[1]["lines"] as? [[String: Any]])
        lines[0]["quantity"] = 7
        stock[1]["lines"] = lines
        ledger["stock"] = stock
        payload["ledger"] = ledger
        XCTAssertThrowsError(try LedgerSnapshot.read(JSONSerialization.data(withJSONObject: payload)))
    }

    func testOldProductWithoutDefaultUnitStillUsesOriginalBaseUnit() throws {
        let data = try fixture()
        var encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(data.products[0])) as? [String: Any])
        encoded.removeValue(forKey: "defaultUnitID")
        let old = try JSONDecoder().decode(Product.self, from: JSONSerialization.data(withJSONObject: encoded))
        XCTAssertEqual(old.tradeUnit.id, old.baseUnit.id)
        XCTAssertEqual(old.baseUnit.factor, 1)
    }
}
