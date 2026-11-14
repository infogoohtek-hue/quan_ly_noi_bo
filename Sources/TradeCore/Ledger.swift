
import Foundation

public struct Ledger: Codable, Equatable, Sendable {
    public internal(set) var products: [Product] = []
    public internal(set) var partners: [Partner] = []
    public internal(set) var funds: [Fund] = []
    public internal(set) var orders: [TradeOrder] = []
    public internal(set) var stock: [StockDocument] = []
    public internal(set) var cash: [CashDocument] = []
    public internal(set) var notes: [WorkNote] = []
    public internal(set) var audit: [AuditEntry] = []
    public internal(set) var actor = "Chủ cửa hàng"

    public init() {}

    mutating func log(_ action: String, _ subject: String, at: Date, reason: String = "") {
        audit.append(AuditEntry(at: at, actor: actor, action: action, subject: subject, reason: reason))
    }

    func cancellation(_ reason: String, at: Date) throws -> Cancellation {
        let reason = BusinessFormat.cleaned(reason)
        try require(!reason.isEmpty, "Nhập lý do hủy hoặc ngừng sử dụng.")
        return Cancellation(at: at, actor: actor, reason: reason)
    }

    public mutating func setActor(_ name: String, at: Date = .now) throws {
        let name = BusinessFormat.cleaned(name)
        try require(!name.isEmpty && name.count <= 100, "Nhập tên người thao tác (tối đa 100 ký tự).")
        guard name != actor else { return }
        let previous = actor
        actor = name
        log("Đổi tên người thao tác", name, at: at, reason: "Tên trước đó: \(previous)")
    }

    public mutating func recordRestore(at: Date = .now) {
        log("Khôi phục dữ liệu", "Sổ Xuất Nhập", at: at)
    }

    func number(_ prefix: String, _ index: Int) -> String {
        let suffix = String(index)
        return prefix + "-" + String(repeating: "0", count: max(0, 5 - suffix.count)) + suffix
    }

    func activePartner(_ id: UUID, side: TradeSide) throws -> Partner {
        guard let partner = partners.first(where: { $0.id == id && $0.archivedAt == nil && $0.side == side }) else {
            throw BusinessError("Chọn \(side.partnerLabel.lowercased()) đang hoạt động.")
        }
        return partner
    }

    func currencyAndRate(_ currency: String, _ rate: Decimal) throws -> String {
        let code = try BusinessFormat.currency(currency)
        try require(!rate.isNaN && rate > 0 && rate <= BusinessFormat.maxRate, "Tỷ giá phải lớn hơn 0 và không vượt quá 10 triệu.")
        try require(code != "VND" || rate == 1, "Tỷ giá của VND phải bằng 1.")
        return code
    }

    func terms(for inputs: [LineInput], rate: Decimal) throws -> [TradeLine] {
        try require(!inputs.isEmpty && inputs.count <= 200, "Mỗi phiếu cần từ 1 đến 200 dòng hàng.")
        try require(Set(inputs.map(\.id)).count == inputs.count, "Phiếu có dòng hàng trùng.")
        let catalog = Dictionary(uniqueKeysWithValues: products.map { ($0.id, $0) })
        return try inputs.map { input in
            guard let product = catalog[input.productID], product.archivedAt == nil,
                  let unit = product.units.first(where: { $0.id == input.unitID }) else {
                throw BusinessError("Chọn mặt hàng đang hoạt động và đúng quy cách.")
            }
            try require(input.quantity > 0 && input.quantity <= BusinessFormat.maxQuantity / unit.factor, "Số lượng quy đổi của \(product.name) phải từ 1 đến 100 triệu.")
            try require(!input.unitPrice.isNaN && input.unitPrice >= 0 && input.unitPrice <= BusinessFormat.maxPrice, "Đơn giá của \(product.name) vượt giới hạn hoặc nhỏ hơn 0.")
            let amount = BusinessFormat.roundVND(input.unitPrice * Decimal(input.quantity) * rate)
            try require(!amount.isNaN && amount <= BusinessFormat.maxLineAmount, "Thành tiền VND của \(product.name) vượt giới hạn.")
            return TradeLine(
                id: input.id, productID: product.id, productName: product.name, productCode: product.code,
                baseUnitName: product.baseUnit.name, unitID: unit.id, unitName: unit.name, factor: unit.factor,
                quantity: input.quantity, unitPrice: input.unitPrice, amount: amount
            )
        }
    }

    public func matchingProducts(_ query: String) -> [Product] {
        let search = BusinessFormat.searchKey(query)
        return products.filter {
            $0.archivedAt == nil && (search.isEmpty || BusinessFormat.searchKey($0.name).contains(search) || BusinessFormat.searchKey($0.code).contains(search))
        }
    }

    public func priceSuggestions(productID: UUID, unitID: UUID, side: TradeSide, partnerID: UUID?, currency: String) -> [PriceSuggestion] {
        let currency = BusinessFormat.cleaned(currency).uppercased()
        guard let product = products.first(where: { $0.id == productID }),
              let unit = product.units.first(where: { $0.id == unitID }) else { return [] }

        var candidates: [PriceSuggestion] = []
        if side == .sale, let tier = partners.first(where: { $0.id == partnerID })?.tier,
           let rule = product.prices.first(where: { $0.tier == tier && $0.unitID == unitID && $0.currency == currency }) {
            candidates.append(PriceSuggestion(amount: rule.price, source: "Bảng giá \(tier.label.lowercased())"))
        }
        let kind: StockKind = side == .sale ? .ship : .receive
        let documents = stock.reversed().filter { $0.kind == kind && $0.currency == currency && $0.cancellation == nil }
        let recent = documents.filter { $0.partnerID == partnerID } + documents.filter { $0.partnerID != partnerID }
        for document in recent {
            for line in document.lines where line.terms.productID == productID && line.terms.unitID == unitID && line.terms.factor == unit.factor {
                let price = line.terms.unitPrice
                if !candidates.contains(where: { $0.amount == price }) {
                    candidates.append(PriceSuggestion(amount: price, source: document.partnerName + " · " + document.number))
                }
                if candidates.count == 4 { return candidates }
            }
        }
        let history = orders.reversed().filter { $0.side == side && $0.currency == currency && $0.cancellation == nil }
        let recentOrders = history.filter { $0.partnerID == partnerID } + history.filter { $0.partnerID != partnerID }
        for order in recentOrders {
            for line in order.lines where line.productID == productID && line.unitID == unitID && line.factor == unit.factor {
                if !candidates.contains(where: { $0.amount == line.unitPrice }) {
                    candidates.append(PriceSuggestion(amount: line.unitPrice, source: order.partnerName + " · " + order.number))
                }
                if candidates.count == 4 { return candidates }
            }
        }
        return candidates
    }
}
