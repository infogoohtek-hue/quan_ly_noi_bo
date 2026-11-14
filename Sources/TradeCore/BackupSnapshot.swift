
import Foundation

public struct LedgerSnapshot: Codable, Sendable {
    public static let currentVersion = 1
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
        try require(version == currentVersion, "Phiên bản dữ liệu này cần một phiên bản ứng dụng tương thích.")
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
        try require(
            Set(products.map(\.id)).count == products.count &&
            Set(partners.map(\.id)).count == partners.count &&
            Set(funds.map(\.id)).count == funds.count &&
            Set(orders.map(\.id)).count == orders.count &&
            Set(stock.map(\.id)).count == stock.count &&
            Set(cash.map(\.id)).count == cash.count &&
            Set(notes.map(\.id)).count == notes.count &&
            Set(audit.map(\.id)).count == audit.count,
            "Dữ liệu chứa hồ sơ trùng mã nhận dạng."
        )

        let productsByID = Set(products.map(\.id))
        let partnersByID = Set(partners.map(\.id))
        let fundsByID = Set(funds.map(\.id))
        let ordersByID = Set(orders.map(\.id))
        var knownStock = Set<UUID>()
        var stockLines = Set<UUID>()

        for product in products {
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
        for (index, document) in stock.enumerated() {
            try require(document.sequence == index + 1 && partnersByID.contains(document.partnerID) && !document.lines.isEmpty,
                        "Thứ tự hoặc đối tác của phiếu kho không hợp lệ.")
            try require(document.orderID.map { ordersByID.contains($0) } ?? true, "Thiếu đơn hàng tham chiếu.")
            try require(document.originalID.map { knownStock.contains($0) } ?? true, "Thiếu phiếu kho tham chiếu.")
            _ = try currencyAndRate(document.currency, document.rate)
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
                        !document.amount.isNaN && document.amount > 0 && document.amount <= BusinessFormat.maxLineAmount,
                        "Dữ liệu có phiếu thu chi không hợp lệ.")
        }
        _ = try inventory()
    }

    private func validate(_ terms: TradeLine, quantity: Int, amount: Decimal, products: Set<UUID>) throws {
        try require(products.contains(terms.productID) && (1...1_000_000).contains(terms.factor) &&
                    quantity > 0 && quantity <= terms.quantity && terms.quantity <= BusinessFormat.maxQuantity / terms.factor &&
                    !amount.isNaN && amount >= 0 && amount <= BusinessFormat.maxLineAmount,
                    "Dữ liệu có dòng hàng không hợp lệ.")
    }
}
