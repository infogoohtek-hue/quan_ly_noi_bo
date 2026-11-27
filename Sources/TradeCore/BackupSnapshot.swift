
import Foundation

public struct LedgerSnapshot: Codable, Sendable {
    public static let currentVersion = 4
    public let version: Int
    public let exportedAt: Date
    public let ledger: Ledger

    public init(ledger: Ledger, exportedAt: Date = .now) {
        self.version = Self.currentVersion
        self.exportedAt = exportedAt
        self.ledger = ledger
    }

    public static func read(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        let version = try decoder.decode(Version.self, from: data).version
        try require((1...currentVersion).contains(version), "Phiên bản dữ liệu này cần một phiên bản ứng dụng tương thích.")
        let snapshot = try decoder.decode(Self.self, from: data)
        try snapshot.ledger.validateStorage()
        return snapshot
    }

    private struct Version: Decodable {
        let version: Int
    }
}

extension Ledger {
    public func validateStorage() throws {
        try require(["CNY", "VND"].contains(baseCurrency), "Tiền hạch toán không hợp lệ.")
        for fund in funds {
            try require(supportedCurrencies.contains(fund.currency) && !fund.opening.isNaN &&
                        abs(fund.opening) <= BusinessFormat.maxLineAmount && fund.opening == roundMoney(fund.opening), "Dữ liệu quỹ không hợp lệ.")
        }
        try require(
            Set(products.map(\.id)).count == products.count &&
            Set(partners.map(\.id)).count == partners.count &&
            Set(funds.map(\.id)).count == funds.count &&
            Set(orders.map(\.id)).count == orders.count &&
            Set(invoices.map(\.id)).count == invoices.count &&
            Set(stock.map(\.id)).count == stock.count &&
            Set(cash.map(\.id)).count == cash.count &&
            Set(notes.map(\.id)).count == notes.count &&
            Set(audit.map(\.id)).count == audit.count,
            "Dữ liệu chứa hồ sơ trùng mã nhận dạng."
        )

        let productsByID = Set(products.map(\.id))
        let partnerSides = Dictionary(uniqueKeysWithValues: partners.map { ($0.id, $0.side) })
        let partnersByID = Set(partnerSides.keys)
        let fundsByID = Set(funds.map(\.id))
        let ordersByID = Set(orders.map(\.id))
        let orderMap = Dictionary(uniqueKeysWithValues: orders.map { ($0.id, $0) })
        var fulfilled: [UUID: [UUID: Int]] = [:]
        var knownStock = Set<UUID>()
        var stockLines = Set<UUID>()
        var convertedPurchases = Set<UUID>()

        for product in products {
            try require(product.defaultUnitID.map { id in product.units.contains { $0.id == id } } ?? true,
                        "Đơn vị mua/bán mặc định không có trong quy cách.")
            try require(baseCurrency == "VND" || product.prices.allSatisfy { supportedCurrencies.contains($0.currency) },
                        "Tiền tệ bảng giá không hợp lệ.")
            try require(product.baseUnit.factor == 1 && product.packages.allSatisfy { (2...1_000_000).contains($0.factor) },
                        "Dữ liệu có quy cách đóng gói không hợp lệ.")
        }
        for order in orders {
            try require(partnersByID.contains(order.partnerID) && !order.lines.isEmpty &&
                        Set(order.lines.map(\.id)).count == order.lines.count,
                        "Dữ liệu có đơn hàng thiếu đối tác hoặc dòng hàng.")
            _ = try currencyAndRate(order.currency, order.rate)
            for line in order.lines {
                try validate(line, quantity: line.quantity, amount: line.amount, products: productsByID)
            }
        }
        let purchases = try validateInvoices(products: productsByID, partnerSides: partnerSides, converted: &convertedPurchases)
        for (index, document) in stock.enumerated() {
            try require(document.sequence == index + 1 && partnersByID.contains(document.partnerID) && !document.lines.isEmpty,
                        "Thứ tự hoặc đối tác của phiếu kho không hợp lệ.")
            try require(document.orderID.map { ordersByID.contains($0) } ?? true, "Thiếu đơn hàng tham chiếu.")
            try require(document.originalID.map { knownStock.contains($0) } ?? true, "Thiếu phiếu kho tham chiếu.")
            _ = try currencyAndRate(document.currency, document.rate)
            if let orderID = document.orderID {
                guard let order = orderMap[orderID], document.originalID == nil, document.purchaseInvoiceID == nil,
                      document.kind == (order.side == .purchase ? .receive : .ship),
                      document.partnerID == order.partnerID, document.partnerName == order.partnerName,
                      document.currency == order.currency, document.rate == order.rate,
                      Set(document.lines.compactMap(\.orderLineID)).count == document.lines.count else {
                    throw BusinessError("Phiếu kho không khớp đơn hàng tham chiếu.")
                }
                for line in document.lines {
                    guard let lineID = line.orderLineID, let original = order.lines.first(where: { $0.id == lineID }),
                          line.terms == original else { throw BusinessError("Dòng phiếu kho không khớp hàng hoặc đơn giá của đơn.") }
                    if document.cancellation == nil {
                        let prior = fulfilled[orderID, default: [:]][lineID, default: 0]
                        try require(line.quantity > 0 && line.quantity <= original.quantity - prior,
                                    "Tổng nhập/xuất vượt số lượng trên đơn \(order.number).")
                        fulfilled[orderID, default: [:]][lineID] = prior + line.quantity
                    }
                }
            } else {
                try require(document.lines.allSatisfy { $0.orderLineID == nil }, "Phiếu kho thiếu đơn hàng nguồn.")
            }
            if let purchaseID = document.purchaseInvoiceID {
                guard let purchase = purchases[purchaseID], document.kind == .receive,
                      document.orderID == nil, document.originalID == nil,
                      document.partnerID == purchase.partnerID, document.partnerName == purchase.partnerName,
                      document.currency == purchase.currency, document.rate == purchase.rate,
                      document.lines.map(\.terms) == purchase.lines,
                      document.lines.allSatisfy({
                          $0.quantity == $0.terms.quantity && $0.amount == $0.terms.amount &&
                          $0.orderLineID == nil && $0.originalLineID == nil
                      }) else {
                    throw BusinessError("Phiếu nhập kho không khớp hóa đơn mua tham chiếu.")
                }
                if document.cancellation == nil { try validateConversion(purchase, in: &convertedPurchases) }
            }
            for line in document.lines {
                try require(stockLines.insert(line.id).inserted, "Trùng mã dòng phiếu kho.")
                try validate(line.terms, quantity: line.quantity, amount: line.amount, products: productsByID)
                if document.kind == .receive {
                    try require(line.slices.isEmpty, "Giá vốn phiếu nhập không hợp lệ.")
                } else {
                    var allocated = 0
                    for slice in line.slices {
                        try require(slice.quantity > 0 && slice.quantity <= BusinessFormat.maxQuantity - allocated &&
                                    !slice.cost.isNaN && slice.cost >= 0 && slice.cost <= BusinessFormat.maxLineAmount,
                                    "Giá vốn phân bổ không hợp lệ.")
                        allocated += slice.quantity
                    }
                    try require(allocated == line.quantity * line.terms.factor, "Số lượng giá vốn không khớp phiếu kho.")
                }
            }
            knownStock.insert(document.id)
        }
        for document in cash {
            try require(fundsByID.contains(document.fundID) &&
                        (document.partnerID.map { partnersByID.contains($0) } ?? (document.kind.partnerSide == nil)) &&
                        !document.amount.isNaN && document.amount > 0 && document.amount <= BusinessFormat.maxLineAmount &&
                        document.amount == roundMoney(document.amount),
                        "Dữ liệu có phiếu thu chi không hợp lệ.")
            guard let fund = funds.first(where: { $0.id == document.fundID }) else { throw BusinessError("Thiếu quỹ.") }
            _ = try currencyAndRate(document.currency, document.rate)
            try require(document.currency == fund.currency && document.convertedAmount > 0 &&
                        document.convertedAmount <= BusinessFormat.maxLineAmount, "Tiền tệ hoặc tỷ giá thu chi không hợp lệ.")
        }
        _ = try inventory()
    }

    private func validateInvoices(
        products: Set<UUID>, partnerSides: [UUID: TradeSide], converted: inout Set<UUID>
    ) throws -> [UUID: TradeInvoice] {
        var purchases: [UUID: TradeInvoice] = [:]
        for invoice in invoices {
            if let partnerID = invoice.partnerID {
                try require(partnerSides[partnerID] == invoice.side && invoice.partnerName?.isEmpty == false,
                            "Dữ liệu hóa đơn có đối tác không hợp lệ.")
            } else {
                try require(invoice.side == .sale && invoice.partnerName == nil, "Hóa đơn mua thiếu nhà cung cấp.")
            }
            let currency = try currencyAndRate(invoice.currency, invoice.rate)
            try require(currency == invoice.currency && (1...200).contains(invoice.lines.count) &&
                        Set(invoice.lines.map(\.id)).count == invoice.lines.count,
                        "Dữ liệu hóa đơn có tiền tệ hoặc dòng hàng không hợp lệ.")
            for line in invoice.lines {
                try validate(line, quantity: line.quantity, amount: line.amount, products: products)
            }

            if let purchaseID = invoice.purchaseInvoiceID {
                guard let purchase = purchases[purchaseID], purchase.lines.count == invoice.lines.count else {
                    throw BusinessError("Hóa đơn bán thiếu hoặc không khớp hóa đơn mua tham chiếu.")
                }
                for (original, sold) in zip(purchase.lines, invoice.lines) {
                    let expected = try original.repriced(at: sold.unitPrice, rate: invoice.rate, scale: moneyScale)
                    try require(sold == expected, "Dòng hàng bán không khớp hóa đơn mua hoặc tỷ giá bán.")
                }
                if invoice.cancellation == nil { try validateConversion(purchase, in: &converted) }
            } else {
                for line in invoice.lines {
                    let expected = try line.repriced(at: line.unitPrice, rate: invoice.rate, scale: moneyScale)
                    try require(line.amount == expected.amount, "Thành tiền không khớp đơn giá hoặc tỷ giá mua.")
                }
                purchases[invoice.id] = invoice
            }
        }
        return purchases
    }

    private func validateConversion(_ purchase: TradeInvoice, in converted: inout Set<UUID>) throws {
        try require(purchase.cancellation == nil && converted.insert(purchase.id).inserted,
                    "Hóa đơn mua đã hủy hoặc có nhiều chứng từ liên quan còn hiệu lực.")
    }

    private func validate(_ terms: TradeLine, quantity: Int, amount: Decimal, products: Set<UUID>) throws {
        try require(products.contains(terms.productID) && (1...1_000_000).contains(terms.factor) &&
                    quantity > 0 && quantity <= terms.quantity && terms.quantity <= BusinessFormat.maxQuantity / terms.factor &&
                    !amount.isNaN && amount >= 0 && amount <= BusinessFormat.maxLineAmount,
                    "Dữ liệu có dòng hàng không hợp lệ.")
    }
}
