
import Foundation

public protocol Labelled: RawRepresentable, Hashable where RawValue == String {
    var label: String { get }
}

public enum TradeSide: String, Codable, CaseIterable, Labelled, Sendable {
    case purchase, sale
    public var label: String { self == .purchase ? "Đặt mua" : "Đặt bán" }
    public var partnerLabel: String { self == .purchase ? "Nhà cung cấp" : "Khách hàng" }
}

public enum PriceTier: String, Codable, CaseIterable, Labelled, Sendable {
    case retail, wholesale, dealer1, dealer2

    public var label: String {
        switch self {
        case .retail: "Bán lẻ"
        case .wholesale: "Bán sỉ"
        case .dealer1: "Đại lý cấp 1"
        case .dealer2: "Đại lý cấp 2"
        }
    }
}

public enum StockKind: String, Codable, CaseIterable, Labelled, Sendable {
    case receive, ship, customerReturn, supplierReturn

    public var side: TradeSide {
        switch self {
        case .receive, .supplierReturn: .purchase
        case .ship, .customerReturn: .sale
        }
    }

    public var isReturn: Bool { self == .customerReturn || self == .supplierReturn }
    public var isInbound: Bool { self == .receive || self == .customerReturn }

    public var label: String {
        switch self {
        case .receive: "Nhập kho"
        case .ship: "Xuất kho"
        case .customerReturn: "Khách trả hàng"
        case .supplierReturn: "Trả nhà cung cấp"
        }
    }

    public var prefix: String {
        switch self {
        case .receive: "PN"
        case .ship: "PX"
        case .customerReturn: "KH"
        case .supplierReturn: "TN"
        }
    }
}

public enum CashKind: String, Codable, CaseIterable, Labelled, Sendable {
    case customerPayment, customerRefund, supplierPayment, supplierRefund
    case operatingIn, operatingOut, personalIn, personalOut

    public var label: String {
        switch self {
        case .customerPayment: "Khách thanh toán"
        case .customerRefund: "Hoàn tiền cho khách"
        case .supplierPayment: "Trả nhà cung cấp"
        case .supplierRefund: "Nhà cung cấp hoàn tiền"
        case .operatingIn: "Thu vận hành"
        case .operatingOut: "Chi vận hành"
        case .personalIn: "Thu cá nhân"
        case .personalOut: "Chi cá nhân"
        }
    }

    public var isInflow: Bool {
        switch self {
        case .customerPayment, .supplierRefund, .operatingIn, .personalIn: true
        default: false
        }
    }

    public var partnerSide: TradeSide? {
        switch self {
        case .customerPayment, .customerRefund: .sale
        case .supplierPayment, .supplierRefund: .purchase
        default: nil
        }
    }
}

public struct Unit: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var factor: Int

    public init(id: UUID = UUID(), name: String, factor: Int) {
        self.id = id
        self.name = name
        self.factor = factor
    }
}

public struct PriceRule: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var unitID: UUID
    public var tier: PriceTier
    public var currency: String
    public var price: Decimal

    public init(id: UUID = UUID(), unitID: UUID, tier: PriceTier, currency: String, price: Decimal) {
        self.id = id
        self.unitID = unitID
        self.tier = tier
        self.currency = currency
        self.price = price
    }
}

public struct Product: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var code: String
    public var name: String
    public var translatedName: String?
    public var baseUnit: Unit
    public var packages: [Unit]
    public var prices: [PriceRule]
    public var defaultUnitID: UUID?
    public var archivedAt: Date?
    public var units: [Unit] { [baseUnit] + packages }
    public var displayName: String { BusinessFormat.bilingualName(name, translatedName) }
    public var tradeUnit: Unit { units.first { $0.id == defaultUnitID } ?? baseUnit }

    public func packagingDescription(_ unit: Unit) -> String {
        "1 \(unit.name) = \(unit.factor) \(baseUnit.name)"
    }

    public func quantityDescription(_ baseQuantity: Int) -> String {
        let unit = tradeUnit
        guard unit.factor > 1, baseQuantity >= unit.factor else { return "\(baseQuantity) \(baseUnit.name)" }
        let remainder = baseQuantity % unit.factor
        return "\(baseQuantity / unit.factor) \(unit.name)" + (remainder == 0 ? "" : " \(remainder) \(baseUnit.name)")
    }

    public init(
        id: UUID = UUID(), code: String = "", name: String = "", translatedName: String? = nil,
        baseUnit: Unit = Unit(name: "Cái", factor: 1), packages: [Unit] = [], prices: [PriceRule] = [], defaultUnitID: UUID? = nil
    ) {
        self.id = id
        self.code = code
        self.name = name
        self.translatedName = translatedName
        self.baseUnit = baseUnit
        self.packages = packages
        self.prices = prices
        self.defaultUnitID = defaultUnitID
    }
}

public struct Partner: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var side: TradeSide
    public var name: String
    public var contact: String
    public var tier: PriceTier
    public var archivedAt: Date?

    public init(id: UUID = UUID(), side: TradeSide, name: String = "", contact: String = "", tier: PriceTier = .retail) {
        self.id = id
        self.side = side
        self.name = name
        self.contact = contact
        self.tier = tier
    }
}

public enum FundKind: String, Codable, CaseIterable, Labelled, Sendable {
    case cash, bank
    public var label: String { self == .cash ? "Tiền mặt" : "Ngân hàng" }
}

public struct Fund: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: FundKind
    public var opening: Decimal
    public var archivedAt: Date?
    private var currencyCode: String?
    public var currency: String {
        get { currencyCode ?? "VND" }
        set { currencyCode = newValue }
    }

    public init(id: UUID = UUID(), name: String = "", kind: FundKind = .cash, opening: Decimal = 0, currency: String = "CNY") {
        self.id = id
        self.name = name
        self.kind = kind
        self.opening = opening
        self.currencyCode = currency
    }
}

public struct WorkNote: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var detail: String
    public var due: Date?
    public var completedAt: Date?
    public var archivedAt: Date?

    public init(id: UUID = UUID(), title: String = "", detail: String = "", due: Date? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
        self.due = due
    }
}

public struct Cancellation: Codable, Equatable, Sendable {
    public let at: Date
    public let actor: String
    public let reason: String
}

public struct AuditEntry: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public let at: Date
    public let actor: String
    public let action: String
    public let subject: String
    public let reason: String
}

public struct BusinessError: LocalizedError {
    public let message: String
    public var errorDescription: String? { message }
    public init(_ message: String) { self.message = message }
}

func require(_ condition: Bool, _ message: String) throws {
    guard condition else { throw BusinessError(message) }
}

public enum BusinessFormat {
    public static func cleaned(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func searchKey(_ value: String) -> String {
        cleaned(value)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
    }

    static func bilingualName(_ name: String, _ translation: String?) -> String {
        guard let translation, !translation.isEmpty else { return name }
        return name + " / " + translation
    }

    public static func parseDecimal(_ value: String) -> Decimal? {
        let text = cleaned(value)
        guard text.range(of: #"^[0-9]{1,15}([.,][0-9]{1,10})?$"#, options: .regularExpression) != nil else { return nil }
        return Decimal(string: text.replacingOccurrences(of: ",", with: "."), locale: Locale(identifier: "en_US_POSIX"))
    }

    public static func decimalInput(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).stringValue.replacingOccurrences(of: ".", with: ",")
    }

    public static func roundVND(_ value: Decimal) -> Decimal {
        round(value, scale: 0)
    }

    public static func round(_ value: Decimal, scale: Int = 2) -> Decimal {
        var source = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, scale, .plain)
        return rounded
    }

    static func lineAmount(price: Decimal, quantity: Int, rate: Decimal, productName: String, scale: Int = 2) throws -> Decimal {
        try require(!price.isNaN && price >= 0 && price <= maxPrice, "Đơn giá của \(productName) vượt giới hạn hoặc nhỏ hơn 0.")
        let amount = round(price * Decimal(quantity) * rate, scale: scale)
        try require(!amount.isNaN && amount <= maxLineAmount, "Thành tiền của \(productName) vượt giới hạn.")
        return amount
    }

    static func share(_ amount: Decimal, quantity: Int, of total: Int, scale: Int = 2) -> Decimal {
        if quantity == total { return amount }
        return round(amount * Decimal(quantity) / Decimal(total), scale: scale)
    }

    static func currency(_ value: String) throws -> String {
        let code = cleaned(value).uppercased()
        try require(code.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil, "Nhập mã tiền tệ gồm 3 chữ cái, ví dụ VND, USD hoặc CNY.")
        return code
    }

    static let maxPrice = Decimal(999_999_999_999 as Int64)
    static let maxRate = Decimal(10_000_000)
    static let maxQuantity = 100_000_000
    static let maxLineAmount = Decimal(999_999_999_999_999 as Int64)
}
