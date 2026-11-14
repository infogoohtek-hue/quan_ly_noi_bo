
import Foundation
import TradeCore
import XCTest

final class LedgerTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_775_001_600)

    func testOrdersDoNotChangeStockAndCanBeFulfilledInParts() throws {
        var data = try fixture()
        try data.ledger.saveOrder(side: .purchase, partnerID: data.supplier.id, currency: "USD", rate: 25_000,
                                  lines: [data.pack(quantity: 2, price: 12)], memo: "", at: date)
        let order = try XCTUnwrap(data.ledger.orders.first)
        let line = try XCTUnwrap(order.lines.first)
        XCTAssertEqual(data.ledger.stockLevels()[data.product.id]?.quantity, 0)
        XCTAssertEqual(data.ledger.debt(for: data.supplier.id), 0)
        XCTAssertEqual(data.ledger.expectedQuantities(for: .purchase)[data.product.id], 24)

        try data.ledger.fulfill(order.id, quantities: [LineQuantity(lineID: line.id, quantity: 1)], memo: "", at: date)
        XCTAssertEqual(data.ledger.stockLevels()[data.product.id]?.quantity, 12)
        XCTAssertEqual(data.ledger.debt(for: data.supplier.id), 300_000)
        XCTAssertEqual(data.ledger.remaining(on: order, line: line), 1)
        XCTAssertThrowsError(try data.ledger.fulfill(order.id, quantities: [LineQuantity(lineID: line.id, quantity: 2)], memo: "", at: date))
        XCTAssertEqual(data.ledger.stock.count, 1)

        try data.ledger.fulfill(order.id, quantities: [LineQuantity(lineID: line.id, quantity: 1)], memo: "", at: date)
        XCTAssertEqual(data.ledger.stockLevels()[data.product.id]?.quantity, 24)
        XCTAssertEqual(data.ledger.debt(for: data.supplier.id), 600_000)
        XCTAssertEqual(data.ledger.orderStatus(order), "Đã hoàn tất")
        try data.ledger.validateStorage()
    }

    func testReservedStockBlocksUnlinkedSaleAndCanShipFromOrder() throws {
        var data = try fixture()
        try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 6, price: 100)], memo: "", at: date)
        try data.ledger.saveOrder(side: .sale, partnerID: data.customer.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 4, price: 200)], memo: "", at: date)
        let order = try XCTUnwrap(data.ledger.orders.first)
        let line = try XCTUnwrap(order.lines.first)
        XCTAssertEqual(data.ledger.stockLevels()[data.product.id]?.quantity, 6)
        XCTAssertThrowsError(try data.ledger.postStock(side: .sale, partnerID: data.customer.id, currency: "VND", rate: 1,
                                                       lines: [data.base(quantity: 3, price: 200)], memo: "", at: date))
        try data.ledger.fulfill(order.id, quantities: [LineQuantity(lineID: line.id, quantity: 2)], memo: "", at: date)
        XCTAssertEqual(data.ledger.stockLevels()[data.product.id]?.quantity, 4)
        try data.ledger.cancelOrder(order.id, reason: "Khách chỉ nhận hai", at: date)
        try data.ledger.postStock(side: .sale, partnerID: data.customer.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 4, price: 200)], memo: "", at: date)
        XCTAssertEqual(data.ledger.stockLevels()[data.product.id]?.quantity, 0)
        try data.ledger.validateStorage()
    }

    func testFIFOAndCustomerReturnsKeepTheOriginalCost() throws {
        var data = try fixture()
        try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 3, price: 10)], memo: "", at: date)
        try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 5, price: 20)], memo: "", at: date)
        try data.ledger.postStock(side: .sale, partnerID: data.customer.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 5, price: 40)], memo: "", at: date)
        let sale = try XCTUnwrap(data.ledger.stock.last)
        let line = try XCTUnwrap(sale.lines.first)
        XCTAssertEqual(sale.cost, 70)
        XCTAssertEqual(data.ledger.stockLevels()[data.product.id]?.quantity, 3)

        try data.ledger.returnStock(from: sale.id, quantities: [LineQuantity(lineID: line.id, quantity: 4)], memo: "", at: date)
        let report = data.ledger.report(from: date, until: date.addingTimeInterval(1))
        XCTAssertEqual(report.revenue, 40)
        XCTAssertEqual(report.cost, 20)
        XCTAssertEqual(report.grossProfit, 20)
        XCTAssertEqual(data.ledger.stockLevels()[data.product.id]?.quantity, 7)
        XCTAssertEqual(data.ledger.debt(for: data.customer.id), 40)
        XCTAssertThrowsError(try data.ledger.returnStock(from: sale.id, quantities: [LineQuantity(lineID: line.id, quantity: 2)], memo: "", at: date))
        try data.ledger.validateStorage()
    }

    func testVoidRejectsDependentStockAndKeepsAnAuditRecord() throws {
        var data = try fixture()
        try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 2, price: 10)], memo: "", at: date)
        try data.ledger.postStock(side: .sale, partnerID: data.customer.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 1, price: 30)], memo: "", at: date)
        let receipt = try XCTUnwrap(data.ledger.stock.first)
        let shipment = try XCTUnwrap(data.ledger.stock.last)
        XCTAssertThrowsError(try data.ledger.cancelStock(receipt.id, reason: "Nhập sai", at: date))
        XCTAssertThrowsError(try data.ledger.cancelStock(shipment.id, reason: " ", at: date))
        try data.ledger.setActor("Lan", at: date)
        try data.ledger.cancelStock(shipment.id, reason: "Giao nhầm", at: date)
        try data.ledger.cancelStock(receipt.id, reason: "Nhập sai", at: date)
        XCTAssertEqual(data.ledger.stock.count, 2)
        XCTAssertEqual(data.ledger.stock.last?.cancellation?.actor, "Lan")
        XCTAssertEqual(data.ledger.audit.last?.reason, "Nhập sai")
        XCTAssertEqual(data.ledger.stockLevels()[data.product.id]?.quantity, 0)
        try data.ledger.validateStorage()
    }

    func testReactivationAllowsCorrectionsAfterArchiving() throws {
        var data = try fixture()
        try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 1, price: 10)], memo: "", at: date)
        try data.ledger.postStock(side: .sale, partnerID: data.customer.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 1, price: 30)], memo: "", at: date)
        let sale = try XCTUnwrap(data.ledger.stock.last)
        let line = try XCTUnwrap(sale.lines.first)
        let quantity = LineQuantity(lineID: line.id, quantity: 1)
        try data.ledger.archiveProduct(data.product.id, reason: "Ngừng bán", at: date)
        XCTAssertThrowsError(try data.ledger.cancelStock(sale.id, reason: "Nhập sai", at: date))
        XCTAssertThrowsError(try data.ledger.returnStock(from: sale.id, quantities: [quantity], memo: "", at: date))
        try data.ledger.reactivateProduct(data.product.id, at: date)
        try data.ledger.returnStock(from: sale.id, quantities: [quantity], memo: "", at: date)
        XCTAssertEqual(data.ledger.stockLevels()[data.product.id]?.quantity, 1)
        XCTAssertEqual(data.ledger.debt(for: data.customer.id), 0)

        try data.ledger.postCash(kind: .operatingOut, fundID: data.fund.id, partnerID: nil,
                                 amount: 1_000, date: date, memo: "Đóng quỹ", at: date)
        let cash = try XCTUnwrap(data.ledger.cash.last)
        try data.ledger.archiveFund(data.fund.id, reason: "Ngừng dùng", at: date)
        XCTAssertThrowsError(try data.ledger.cancelCash(cash.id, reason: "Nhập sai", at: date))
        try data.ledger.reactivateFund(data.fund.id, at: date)
        try data.ledger.cancelCash(cash.id, reason: "Nhập sai", at: date)
        XCTAssertEqual(data.ledger.fundBalance(data.fund.id), 1_000)
    }

    func testSupplierReturnsUseUnitsRemainingFromOriginalReceipt() throws {
        var data = try fixture()
        try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 3, price: 10)], memo: "", at: date)
        try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 3, price: 20)], memo: "", at: date)
        try data.ledger.postStock(side: .sale, partnerID: data.customer.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 2, price: 30)], memo: "", at: date)
        let receipt = try XCTUnwrap(data.ledger.stock.first)
        let line = try XCTUnwrap(receipt.lines.first)
        XCTAssertThrowsError(try data.ledger.returnStock(from: receipt.id, quantities: [LineQuantity(lineID: line.id, quantity: 2)], memo: "", at: date))
        try data.ledger.returnStock(from: receipt.id, quantities: [LineQuantity(lineID: line.id, quantity: 1)], memo: "", at: date)
        XCTAssertEqual(data.ledger.stockLevels()[data.product.id]?.quantity, 3)
        XCTAssertEqual(data.ledger.stockLevels()[data.product.id]?.cost, 60)
        XCTAssertEqual(data.ledger.debt(for: data.supplier.id), 80)
        try data.ledger.validateStorage()
    }

    func testCashAndDebtDoNotChangeGrossProfit() throws {
        var data = try fixture()
        try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 1, price: 300)], memo: "", at: date)
        try data.ledger.postStock(side: .sale, partnerID: data.customer.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 1, price: 500)], memo: "", at: date)
        try data.ledger.postCash(kind: .customerPayment, fundID: data.fund.id, partnerID: data.customer.id,
                                 amount: 500, date: date, memo: "", at: date)
        try data.ledger.postCash(kind: .operatingOut, fundID: data.fund.id, partnerID: nil, amount: 50, date: date, memo: "Điện", at: date)
        try data.ledger.postCash(kind: .personalOut, fundID: data.fund.id, partnerID: nil, amount: 100, date: date, memo: "Rút cá nhân", at: date)
        let shipment = try XCTUnwrap(data.ledger.stock.last)
        let line = try XCTUnwrap(shipment.lines.first)
        try data.ledger.returnStock(from: shipment.id, quantities: [LineQuantity(lineID: line.id, quantity: 1)], memo: "", at: date)
        XCTAssertEqual(data.ledger.debt(for: data.customer.id), -500)
        try data.ledger.postCash(kind: .customerRefund, fundID: data.fund.id, partnerID: data.customer.id,
                                 amount: 500, date: date, memo: "", at: date)
        let report = data.ledger.report(from: date, until: date.addingTimeInterval(1))
        XCTAssertEqual(data.ledger.debt(for: data.customer.id), 0)
        XCTAssertEqual(data.ledger.debt(for: data.supplier.id), 300)
        XCTAssertEqual(data.ledger.fundBalance(data.fund.id), 850)
        XCTAssertEqual(report.grossProfit, 0)
        XCTAssertEqual(report.operatingResult, -50)
        XCTAssertEqual(report.cashOut, 650)
        let refund = try XCTUnwrap(data.ledger.cash.last)
        try data.ledger.cancelCash(refund.id, reason: "Nhập nhầm tài khoản", at: date)
        XCTAssertEqual(data.ledger.debt(for: data.customer.id), -500)
        XCTAssertEqual(data.ledger.fundBalance(data.fund.id), 1_350)
    }

    func testSuggestionsAndSnapshotPreserveExactMoneyAndRelationships() throws {
        var data = try fixture()
        let original = try XCTUnwrap(BusinessFormat.parseDecimal("21,125"))
        try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "CNY", rate: 3_527,
                                  lines: [data.pack(quantity: 2, price: original)], memo: "", at: date)
        XCTAssertEqual(data.ledger.matchingProducts("den dien").first?.id, data.product.id)
        let prices = data.ledger.priceSuggestions(productID: data.product.id, unitID: data.unit.id, side: .purchase,
                                                 partnerID: data.supplier.id, currency: "cny")
        XCTAssertEqual(prices.first?.amount, original)
        XCTAssertTrue(data.ledger.priceSuggestions(productID: data.product.id, unitID: data.unit.id, side: .purchase,
                                                   partnerID: data.supplier.id, currency: "VND").isEmpty)
        let encoded = try JSONEncoder().encode(LedgerSnapshot(ledger: data.ledger, exportedAt: date))
        let roundTrip = try LedgerSnapshot.read(encoded)
        XCTAssertEqual(roundTrip.ledger, data.ledger)
        XCTAssertEqual(roundTrip.ledger.stock.first?.total, 149_016)
        XCTAssertNil(BusinessFormat.parseDecimal("1,2.3"))
        XCTAssertThrowsError(try LedgerSnapshot.read(Data(#"{"version":2}"#.utf8)))
    }

    func testRoundingAcrossPartialReceiptsPreservesTheOrderTotal() throws {
        var data = try fixture()
        let half = try XCTUnwrap(BusinessFormat.parseDecimal("0,50"))
        try data.ledger.saveOrder(side: .purchase, partnerID: data.supplier.id, currency: "USD", rate: 1,
                                  lines: [data.base(quantity: 3, price: half)], memo: "", at: date)
        let order = try XCTUnwrap(data.ledger.orders.first)
        let line = try XCTUnwrap(order.lines.first)
        for _ in 0..<3 {
            try data.ledger.fulfill(order.id, quantities: [LineQuantity(lineID: line.id, quantity: 1)], memo: "", at: date)
        }
        XCTAssertEqual(order.total, 2)
        XCTAssertEqual(data.ledger.stock.reduce(0) { $0 + $1.total }, order.total)
        XCTAssertEqual(data.ledger.stockLevels()[data.product.id]?.cost, order.total)
    }

    private struct Fixture {
        var ledger: Ledger
        let product: Product
        let unit: TradeCore.Unit
        let supplier: Partner
        let customer: Partner
        let fund: Fund

        func base(quantity: Int, price: Decimal) -> LineInput {
            LineInput(productID: product.id, unitID: product.baseUnit.id, quantity: quantity, unitPrice: price)
        }

        func pack(quantity: Int, price: Decimal) -> LineInput {
            LineInput(productID: product.id, unitID: unit.id, quantity: quantity, unitPrice: price)
        }
    }

    private func fixture() throws -> Fixture {
        let unit = TradeCore.Unit(name: "Thùng", factor: 12)
        let product = Product(code: "D01", name: "Đèn điện", packages: [unit])
        let supplier = Partner(side: .purchase, name: "Nhà cung cấp A")
        let customer = Partner(side: .sale, name: "Khách A", tier: .wholesale)
        let fund = Fund(name: "Tiền mặt", opening: 1000)
        var ledger = Ledger()
        try ledger.saveProduct(product, at: date)
        try ledger.savePartner(supplier, at: date)
        try ledger.savePartner(customer, at: date)
        try ledger.saveFund(fund, at: date)
        return Fixture(ledger: ledger, product: product, unit: unit, supplier: supplier, customer: customer, fund: fund)
    }
}
