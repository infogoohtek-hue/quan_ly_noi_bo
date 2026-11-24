
import Foundation

public struct LineInput: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var productID: UUID
    public var unitID: UUID
    public var quantity: Int
    public var unitPrice: Decimal

    public init(id: UUID = UUID(), productID: UUID, unitID: UUID, quantity: Int, unitPrice: Decimal) {
        self.id = id
        self.productID = productID
        self.unitID = unitID
        self.quantity = quantity
        self.unitPrice = unitPrice
    }
}

public struct LineQuantity: Equatable, Sendable {
    public let lineID: UUID
    public let quantity: Int

    public init(lineID: UUID, quantity: Int) {
        self.lineID = lineID
        self.quantity = quantity
    }
}

public struct TradeLine: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let productID: UUID
    public let productName: String
    public let translatedProductName: String?
    public let productCode: String
    public let baseUnitName: String
    public let unitID: UUID
    public let unitName: String
    public let factor: Int
    public let quantity: Int
    public internal(set) var unitPrice: Decimal
    public internal(set) var amount: Decimal
    public var baseQuantity: Int { quantity * factor }
    public var displayName: String { BusinessFormat.bilingualName(productName, translatedProductName) }
    public var amountInCurrency: Decimal { unitPrice * Decimal(quantity) }

    func repriced(at unitPrice: Decimal, rate: Decimal, scale: Int = 2) throws -> Self {
        var line = self
        line.unitPrice = unitPrice
        line.amount = try BusinessFormat.lineAmount(price: unitPrice, quantity: quantity, rate: rate, productName: productName, scale: scale)
        return line
    }
}

public struct TradeOrder: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let number: String
    public let side: TradeSide
    public let partnerID: UUID
    public let partnerName: String
    public let currency: String
    public let rate: Decimal
    public let memo: String
    public let lines: [TradeLine]
    public let createdAt: Date
    public let updatedAt: Date
    public var cancellation: Cancellation?
    public var total: Decimal { lines.reduce(0) { $0 + $1.amount } }
    public var totalInCurrency: Decimal { lines.reduce(0) { $0 + $1.amountInCurrency } }
}

public struct TradeInvoice: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let number: String
    public let partnerID: UUID?
    public let partnerName: String?
    public let currency: String
    public let rate: Decimal
    public let memo: String
    public let lines: [TradeLine]
    public let purchaseInvoiceID: UUID?
    public let postedAt: Date
    public var cancellation: Cancellation?

    public var side: TradeSide { purchaseInvoiceID == nil ? .purchase : .sale }
    public var total: Decimal { lines.reduce(0) { $0 + $1.amount } }
    public var totalInCurrency: Decimal { lines.reduce(0) { $0 + $1.amountInCurrency } }
}

struct LotKey: Codable, Hashable, Sendable {
    let lineID: UUID
    let index: Int
}

struct CostSlice: Codable, Equatable, Sendable {
    let lot: LotKey
    let receiptLineID: UUID
    let quantity: Int
    let cost: Decimal
}

public struct StockLine: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let terms: TradeLine
    public let quantity: Int
    public let amount: Decimal
    public let orderLineID: UUID?
    public let originalLineID: UUID?
    let slices: [CostSlice]

    public var cost: Decimal {
        slices.isEmpty ? amount : slices.reduce(0) { $0 + $1.cost }
    }
}

public struct StockDocument: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sequence: Int
    public let number: String
    public let kind: StockKind
    public let partnerID: UUID
    public let partnerName: String
    public let currency: String
    public let rate: Decimal
    public let memo: String
    public let lines: [StockLine]
    public let orderID: UUID?
    public let originalID: UUID?
    public let purchaseInvoiceID: UUID?
    public let postedAt: Date
    public var cancellation: Cancellation?

    public var total: Decimal { lines.reduce(0) { $0 + $1.amount } }
    public var cost: Decimal { lines.reduce(0) { $0 + $1.cost } }
}

public struct CashDocument: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let number: String
    public let kind: CashKind
    public let partnerID: UUID?
    public let partnerName: String?
    public let fundID: UUID
    public let fundName: String
    public let amount: Decimal
    public var exchangeRate: Decimal? = nil
    public var rate: Decimal { exchangeRate ?? 1 }
    public var currencyCode: String? = nil
    public var currency: String { currencyCode ?? "VND" }
    public var convertedAmount: Decimal { BusinessFormat.round(amount * rate, scale: currencyCode == nil ? 0 : 2) }
    public let memo: String
    public let date: Date
    public var cancellation: Cancellation?
}

public struct PriceSuggestion: Equatable, Sendable {
    public let amount: Decimal
    public let source: String
}

public struct PeriodReport: Equatable, Sendable {
    public var revenue: Decimal = 0
    public var cost: Decimal = 0
    public var operatingIn: Decimal = 0
    public var operatingOut: Decimal = 0
    public var cashIn: Decimal = 0
    public var cashOut: Decimal = 0
    public var grossProfit: Decimal { revenue - cost }
    public var operatingResult: Decimal { grossProfit + operatingIn - operatingOut }
}
