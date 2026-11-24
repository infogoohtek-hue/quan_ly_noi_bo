
import Foundation
import TradeCore
import XCTest

final class LedgerTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_775_001_600)

    func testCNYDefaultDecimalsAndUSDSettlementKeepFundUnitsSeparate() throws {
        XCTAssertEqual(Ledger().baseCurrency, "CNY")
        var data = try fixture(baseCurrency: "CNY")
        let dollars = Fund(name: "USD", opening: 100, currency: "USD")
        try data.ledger.saveFund(dollars, at: date)
        try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "CNY", rate: 1,
                                  lines: [data.base(quantity: 3, price: Decimal(string: "1.25")!)], memo: "", at: date)
        XCTAssertEqual(data.ledger.debt(for: data.supplier.id), Decimal(string: "3.75"))
        try data.ledger.postCash(kind: .supplierPayment, fundID: dollars.id, partnerID: data.supplier.id,
                                amount: Decimal(string: "0.50")!, date: date, memo: "", rate: Decimal(string: "7.5")!, at: date)
        XCTAssertEqual(data.ledger.fundBalance(dollars.id), Decimal(string: "99.50"))
        XCTAssertEqual(data.ledger.debt(for: data.supplier.id), 0)
        XCTAssertEqual(data.ledger.cash.last?.currency, "USD")
        XCTAssertEqual(data.ledger.cash.last?.convertedAmount, Decimal(string: "3.75"))
        XCTAssertEqual(data.ledger.report(from: date, until: date.addingTimeInterval(1)).cashOut, Decimal(string: "3.75"))
        var changedFund = dollars
        changedFund.currency = "CNY"
        XCTAssertThrowsError(try data.ledger.saveFund(changedFund, at: date))
        XCTAssertThrowsError(try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "CNY", rate: 7,
                                                     lines: [data.base(quantity: 1, price: 1)], memo: "", at: date))
        XCTAssertThrowsError(try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "VND", rate: 1,
                                                     lines: [data.base(quantity: 1, price: 1)], memo: "", at: date))
        try data.ledger.cancelCash(data.ledger.cash[0].id, reason: "Sai phiếu", at: date)
        XCTAssertEqual(data.ledger.fundBalance(dollars.id), 100)
        XCTAssertEqual(data.ledger.debt(for: data.supplier.id), Decimal(string: "3.75"))
        let reopened = try LedgerSnapshot.read(JSONEncoder().encode(LedgerSnapshot(ledger: data.ledger)))
        XCTAssertEqual(reopened.ledger, data.ledger)
    }

    func testCNYFIFOAndPartialFulfillmentConserveCents() throws {
        var data = try fixture(baseCurrency: "CNY")
        try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "CNY", rate: 1,
                                  lines: [data.pack(quantity: 1, price: Decimal(string: "1.01")!)], memo: "", at: date)
        try data.ledger.saveOrder(side: .sale, partnerID: data.customer.id, currency: "USD", rate: Decimal(string: "7.25")!,
                                  lines: [data.base(quantity: 3, price: Decimal(string: "0.01")!)], memo: "", at: date)
        let order = data.ledger.orders[0]
        for _ in 0..<3 {
            try data.ledger.fulfill(order.id, quantities: [LineQuantity(lineID: order.lines[0].id, quantity: 1)], memo: "", at: date)
        }
        XCTAssertEqual(data.ledger.stock.filter { $0.orderID == order.id }.reduce(Decimal(0)) { $0 + $1.total }, Decimal(string: "0.22"))
        let levels = data.ledger.stockLevels()[data.product.id]!
        let soldCost = data.ledger.stock.filter { $0.kind == .ship }.reduce(Decimal(0)) { $0 + $1.cost }
        XCTAssertEqual(levels.cost + soldCost, Decimal(string: "1.01"))
        try data.ledger.validateStorage()
    }

    func testMigrationRevaluesPartialOrdersFIFOAndReturnsWithoutChangingOriginal() throws {
        var data = try fixture()
        try data.ledger.saveOrder(side: .purchase, partnerID: data.supplier.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 5, price: 3900)], memo: "", at: date)
        let order = data.ledger.orders[0]
        for qty in [2, 3] {
            try data.ledger.fulfill(order.id, quantities: [LineQuantity(lineID: order.lines[0].id, quantity: qty)], memo: "", at: date)
        }
        try data.ledger.postStock(side: .sale, partnerID: data.customer.id, currency: "USD", rate: 27_300,
                                  lines: [data.base(quantity: 3, price: 1)], memo: "", at: date)
        let sale = data.ledger.stock.last!
        try data.ledger.returnStock(from: sale.id, quantities: [LineQuantity(lineID: sale.lines[0].id, quantity: 1)], memo: "", at: date)
        let purchase = data.ledger.stock[0]
        try data.ledger.returnStock(from: purchase.id, quantities: [LineQuantity(lineID: purchase.lines[0].id, quantity: 1)], memo: "", at: date)
        try data.ledger.postCash(kind: .customerPayment, fundID: data.fund.id, partnerID: data.customer.id,
                                amount: 3900, date: date, memo: "", at: date)
        let old = data.ledger
        let converted = try old.convertedToCNY(vndPerCNY: 3900, at: date)
        XCTAssertEqual(data.ledger, old)
        XCTAssertEqual(converted.baseCurrency, "CNY")
        XCTAssertEqual(converted.orders[0].id, order.id)
        XCTAssertEqual(converted.orders[0].total, 5)
        XCTAssertEqual(converted.stockLevels()[data.product.id]?.quantity, old.stockLevels()[data.product.id]?.quantity)
        XCTAssertEqual(converted.stockLevels()[data.product.id]?.cost, 2)
        XCTAssertEqual(converted.debt(for: data.customer.id), 13)
        XCTAssertEqual(converted.fundBalance(data.fund.id), Decimal(string: "1.26"))
        XCTAssertEqual(converted.stock[2].rate, 7)
        let decoded = try LedgerSnapshot.read(JSONEncoder().encode(LedgerSnapshot(ledger: converted)))
        XCTAssertEqual(decoded.ledger, converted)
        XCTAssertThrowsError(try old.convertedToCNY(vndPerCNY: 0))
        XCTAssertThrowsError(try converted.convertedToCNY(vndPerCNY: 3900))
    }

    func testOldSnapshotWithoutCurrencyMetadataRemainsVNDThenMigratesInvoices() throws {
        var original = Ledger(baseCurrency: "VND")
        try original.loadDemoData(at: date)
        let data = try JSONEncoder().encode(LedgerSnapshot(ledger: original))
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var ledger = try XCTUnwrap(payload["ledger"] as? [String: Any])
        ledger.removeValue(forKey: "baseCurrency")
        var funds = try XCTUnwrap(ledger["funds"] as? [[String: Any]])
        for index in funds.indices { funds[index].removeValue(forKey: "currencyCode") }
        ledger["funds"] = funds
        payload["ledger"] = ledger
        payload["version"] = 2
        let old = try LedgerSnapshot.read(JSONSerialization.data(withJSONObject: payload)).ledger
        XCTAssertEqual(old.baseCurrency, "VND")
        XCTAssertEqual(old.funds[0].currency, "VND")
        let migrated = try old.convertedToCNY(vndPerCNY: 3500, at: date)
        XCTAssertEqual(migrated.invoices.count, old.invoices.count)
        XCTAssertEqual(migrated.invoices[3].currency, "CNY")
        XCTAssertEqual(migrated.invoices[3].rate, 1)
        XCTAssertEqual(migrated.invoices[3].total, 450)
        try migrated.validateStorage()
        var fresh = Ledger()
        try fresh.loadDemoData(at: date)
        XCTAssertEqual(fresh.report(from: date, until: date.addingTimeInterval(1)).grossProfit, 510)
        try fresh.validateStorage()
    }

    func testOrderOriginalCurrencyTotalUsesFullOrderAndSurvivesEncoding() throws {
        var data = try fixture()
        try data.ledger.saveOrder(side: .purchase, partnerID: data.supplier.id, currency: "CNY", rate: 3_527,
                                  lines: [data.base(quantity: 3, price: Decimal(string: "12.3456")!),
                                          data.pack(quantity: 2, price: Decimal(string: "99.99")!)],
                                  memo: "Đơn Nhân dân tệ", at: date)
        let order = try XCTUnwrap(data.ledger.orders.first)
        XCTAssertEqual(order.totalInCurrency, Decimal(string: "237.0168"))
        XCTAssertEqual(order.total, order.lines.reduce(0) { $0 + $1.amount })
        XCTAssertNotEqual(order.totalInCurrency, order.total)
        try data.ledger.fulfill(order.id, quantities: [LineQuantity(lineID: order.lines[0].id, quantity: 1)], memo: "", at: date)
        XCTAssertEqual(data.ledger.orders[0].totalInCurrency, order.totalInCurrency)
        let decoded = try JSONDecoder().decode(TradeOrder.self, from: JSONEncoder().encode(order))
        XCTAssertEqual(decoded.totalInCurrency, order.totalInCurrency)
        XCTAssertEqual(decoded.currency, "CNY")
    }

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
        XCTAssertThrowsError(try LedgerSnapshot.read(Data(#"{"version":3}"#.utf8)))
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

    func testReceiptFromPurchaseInvoiceCopiesBilingualTermsAndPostsOnce() throws {
        var data = try fixture()
        var product = data.product
        product.translatedName = "  Diàn dēng  "
        try data.ledger.saveProduct(product, at: date)
        XCTAssertEqual(data.ledger.matchingProducts("dian deng").first?.displayName, "Đèn điện / Diàn dēng")
        XCTAssertEqual(data.ledger.matchingProducts("den dien").first?.id, product.id)
        XCTAssertEqual(data.ledger.matchingProducts("d01").first?.id, product.id)

        try data.ledger.postPurchaseInvoice(supplierID: data.supplier.id, currency: "usd", rate: 24_500,
                                            lines: [data.pack(quantity: 2, price: 12.5)], memo: "Nhận hàng", at: date)
        let purchase = try XCTUnwrap(data.ledger.invoices.first)
        let line = try XCTUnwrap(purchase.lines.first)
        XCTAssertEqual(purchase.totalInCurrency, 25)
        XCTAssertEqual(purchase.total, 612_500)
        XCTAssertEqual(data.ledger.stockLevels()[product.id]?.quantity, 0)
        XCTAssertEqual(data.ledger.debt(for: data.supplier.id), 0)

        product.translatedName = "Lamp"
        product.packages[0].factor = 6
        try data.ledger.saveProduct(product, at: date)
        try data.ledger.postReceipt(fromPurchaseInvoice: purchase.id, at: date)

        let receipt = try XCTUnwrap(data.ledger.stock.first)
        XCTAssertEqual(receipt.purchaseInvoiceID, purchase.id)
        XCTAssertEqual(receipt.lines.map(\.terms), purchase.lines)
        XCTAssertEqual(receipt.lines.first?.terms.translatedProductName, "Diàn dēng")
        XCTAssertEqual(receipt.rate, purchase.rate)
        XCTAssertEqual(receipt.total, purchase.total)
        XCTAssertEqual(data.ledger.stockLevels()[product.id]?.quantity, 24)
        XCTAssertEqual(data.ledger.stockLevels()[product.id]?.cost, 612_500)
        XCTAssertEqual(data.ledger.debt(for: data.supplier.id), 612_500)
        XCTAssertEqual(data.ledger.report(from: date, until: date.addingTimeInterval(1)).grossProfit, 0)
        XCTAssertThrowsError(try data.ledger.postReceipt(fromPurchaseInvoice: purchase.id, at: date))
        XCTAssertThrowsError(try data.ledger.postSaleInvoice(from: purchase.id, currency: "USD", rate: 25_000,
                                                            prices: [line.id: 20], memo: "", at: date))
        XCTAssertThrowsError(try data.ledger.cancelInvoice(purchase.id, reason: "Nhập sai", at: date))

        let backup = try JSONEncoder().encode(LedgerSnapshot(ledger: data.ledger))
        XCTAssertEqual(try LedgerSnapshot.read(backup).ledger, data.ledger)
        try data.ledger.cancelStock(receipt.id, reason: "Chưa nhận hàng", at: date)
        XCTAssertTrue(data.ledger.canConvert(purchase))
        XCTAssertEqual(data.ledger.stockLevels()[product.id]?.quantity, 0)
        XCTAssertEqual(data.ledger.debt(for: data.supplier.id), 0)
    }

    func testDirectSaleUsesSeparateExchangeRateAndOnlyAffectsProfit() throws {
        var data = try fixture()
        try data.ledger.postPurchaseInvoice(supplierID: data.supplier.id, currency: "CNY", rate: 3_500,
                                            lines: [data.pack(quantity: 2, price: 10), data.base(quantity: 3, price: 4.5)],
                                            memo: "", at: date)
        let purchase = try XCTUnwrap(data.ledger.invoices.first)
        let saleDate = date.addingTimeInterval(86_400)
        let end = saleDate.addingTimeInterval(1)
        let beforeSale = data.ledger.report(from: date, until: end)
        let prices: [UUID: Decimal] = [purchase.lines[0].id: 3.25, purchase.lines[1].id: 1.2]
        XCTAssertThrowsError(try data.ledger.postSaleInvoice(from: purchase.id, currency: "USD", rate: 0,
                                                            prices: prices, memo: "", at: saleDate))
        XCTAssertThrowsError(try data.ledger.postSaleInvoice(from: purchase.id, currency: "USD", rate: 25_000,
                                                            prices: [:], memo: "", at: saleDate))
        XCTAssertTrue(data.ledger.canConvert(purchase))
        try data.ledger.postSaleInvoice(from: purchase.id, currency: "USD", rate: 25_000,
                                        prices: prices, memo: "", at: saleDate)

        let sale = try XCTUnwrap(data.ledger.invoices.last)
        XCTAssertEqual(sale.purchaseInvoiceID, purchase.id)
        XCTAssertEqual(sale.lines.map(\.quantity), purchase.lines.map(\.quantity))
        XCTAssertEqual(sale.total, 252_500)
        XCTAssertEqual(data.ledger.report(from: date, until: saleDate), beforeSale)
        let report = data.ledger.report(from: saleDate, until: end)
        XCTAssertEqual(report.revenue, 252_500)
        XCTAssertEqual(report.cost, 117_250)
        XCTAssertEqual(report.grossProfit, 135_250)
        XCTAssertEqual(report.cashIn, 0)
        XCTAssertTrue(data.ledger.debts().isEmpty)
        XCTAssertTrue(data.ledger.stock.isEmpty)
        XCTAssertTrue(data.ledger.cash.isEmpty)
        XCTAssertThrowsError(try data.ledger.postReceipt(fromPurchaseInvoice: purchase.id, at: saleDate))
        XCTAssertThrowsError(try data.ledger.postSaleInvoice(from: purchase.id, currency: "USD", rate: 25_000,
                                                            prices: prices, memo: "", at: saleDate))
        XCTAssertThrowsError(try data.ledger.cancelInvoice(purchase.id, reason: "Nhập sai", at: saleDate))

        let backup = try JSONEncoder().encode(LedgerSnapshot(ledger: data.ledger))
        XCTAssertEqual(try LedgerSnapshot.read(backup).ledger, data.ledger)
        try data.ledger.cancelInvoice(sale.id, reason: "Khách thôi mua", at: saleDate)
        XCTAssertEqual(data.ledger.report(from: saleDate, until: end), beforeSale)
        try data.ledger.postReceipt(fromPurchaseInvoice: purchase.id, at: saleDate)
        try data.ledger.validateStorage()
    }

    func testSnapshotFromBeforeInvoicesStillLoads() throws {
        var data = try fixture()
        try data.ledger.postStock(side: .purchase, partnerID: data.supplier.id, currency: "VND", rate: 1,
                                  lines: [data.base(quantity: 1, price: 100)], memo: "", at: date)
        let encoded = try JSONEncoder().encode(LedgerSnapshot(ledger: data.ledger, exportedAt: date))
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var ledger = try XCTUnwrap(legacy["ledger"] as? [String: Any])
        ledger.removeValue(forKey: "invoices")
        legacy["ledger"] = ledger
        legacy["version"] = 1
        let reopened = try LedgerSnapshot.read(JSONSerialization.data(withJSONObject: legacy))
        XCTAssertEqual(reopened.ledger, data.ledger)
        XCTAssertTrue(reopened.ledger.invoices.isEmpty)
    }

    func testDemoDataIsAtomicRepeatableAndSurvivesBackup() throws {
        var ledger = Ledger(baseCurrency: "VND")
        try ledger.loadDemoData(at: date)
        XCTAssertTrue(ledger.hasDemoData)
        XCTAssertEqual(ledger.products.count, 3)
        XCTAssertEqual(ledger.invoices.count, 5)
        XCTAssertEqual(ledger.invoices.filter { ledger.canConvert($0) }.count, 2)
        XCTAssertEqual(ledger.report(from: date, until: date.addingTimeInterval(1)).grossProfit, 1_900_000)
        let original = ledger
        try ledger.loadDemoData(at: date)
        XCTAssertEqual(ledger, original)
        let encoded = try JSONEncoder().encode(LedgerSnapshot(ledger: ledger))
        XCTAssertEqual(try LedgerSnapshot.read(encoded).ledger, original)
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

    private func fixture(baseCurrency: String = "VND") throws -> Fixture {
        let unit = TradeCore.Unit(name: "Thùng", factor: 12)
        let product = Product(code: "D01", name: "Đèn điện", packages: [unit])
        let supplier = Partner(side: .purchase, name: "Nhà cung cấp A")
        let customer = Partner(side: .sale, name: "Khách A", tier: .wholesale)
        let fund = Fund(name: "Tiền mặt", opening: 1000, currency: baseCurrency)
        var ledger = Ledger(baseCurrency: baseCurrency)
        try ledger.saveProduct(product, at: date)
        try ledger.savePartner(supplier, at: date)
        try ledger.savePartner(customer, at: date)
        try ledger.saveFund(fund, at: date)
        return Fixture(ledger: ledger, product: product, unit: unit, supplier: supplier, customer: customer, fund: fund)
    }
}
