
import Foundation

struct Inventory {
    let moneyScale: Int
    struct Lot {
        let receiptLineID: UUID
        var quantity: Int
        var cost: Decimal
    }

    private var lots: [LotKey: Lot] = [:]
    private var keysByProduct: [UUID: [LotKey]] = [:]

    init(moneyScale: Int) {
        self.moneyScale = moneyScale
    }

    subscript(productID: UUID) -> (quantity: Int, cost: Decimal)? {
        guard let keys = keysByProduct[productID] else { return nil }
        return keys.reduce(into: (quantity: 0, cost: Decimal(0))) { total, key in
            if let lot = lots[key] {
                total.quantity += lot.quantity
                total.cost += lot.cost
            }
        }
    }

    private mutating func addLot(_ key: LotKey, productID: UUID, receiptLineID: UUID, quantity: Int, cost: Decimal) throws {
        try require(lots[key] == nil && quantity > 0 && !cost.isNaN && cost >= 0, "Lô nhập kho có số lượng hoặc giá vốn không hợp lệ.")
        lots[key] = Lot(receiptLineID: receiptLineID, quantity: quantity, cost: cost)
        keysByProduct[productID, default: []].append(key)
    }

    mutating func add(_ line: StockLine, kind: StockKind) throws {
        if kind == .receive {
            try addLot(LotKey(lineID: line.id, index: 0), productID: line.terms.productID, receiptLineID: line.id, quantity: line.quantity * line.terms.factor, cost: line.amount)
        } else {
            for (index, slice) in line.slices.enumerated() {
                try addLot(LotKey(lineID: line.id, index: index), productID: line.terms.productID, receiptLineID: slice.receiptLineID, quantity: slice.quantity, cost: slice.cost)
            }
        }
    }

    mutating func consume(_ slice: CostSlice, productID: UUID) throws {
        guard var lot = lots[slice.lot], keysByProduct[productID]?.contains(slice.lot) == true,
              lot.receiptLineID == slice.receiptLineID, slice.quantity > 0,
              lot.quantity >= slice.quantity, slice.cost >= 0, lot.cost >= slice.cost,
              slice.quantity < lot.quantity || slice.cost == lot.cost else {
            throw BusinessError("Phiếu liên quan vẫn đang sử dụng số lượng hoặc giá vốn của lô hàng này.")
        }
        lot.quantity -= slice.quantity
        lot.cost -= slice.cost
        lots[slice.lot] = lot
    }

    mutating func revalueAndConsume(_ original: CostSlice, productID: UUID) throws -> CostSlice {
        guard let lot = lots[original.lot], lot.quantity >= original.quantity else {
            throw BusinessError("Không đối chiếu được lô giá vốn khi chuyển tiền tệ.")
        }
        let cost = BusinessFormat.share(lot.cost, quantity: original.quantity, of: lot.quantity, scale: moneyScale)
        let slice = CostSlice(lot: original.lot, receiptLineID: original.receiptLineID, quantity: original.quantity, cost: cost)
        try consume(slice, productID: productID)
        return slice
    }

    mutating func allocate(productID: UUID, quantity: Int, from receiptLineID: UUID? = nil) throws -> [CostSlice] {
        var remaining = quantity
        var slices: [CostSlice] = []
        for key in keysByProduct[productID] ?? [] {
            guard let lot = lots[key], lot.quantity > 0,
                  receiptLineID == nil || lot.receiptLineID == receiptLineID else { continue }
            let count = min(remaining, lot.quantity)
            let cost = BusinessFormat.share(lot.cost, quantity: count, of: lot.quantity, scale: moneyScale)
            let slice = CostSlice(lot: key, receiptLineID: lot.receiptLineID, quantity: count, cost: cost)
            try consume(slice, productID: productID)
            slices.append(slice)
            remaining -= count
            if remaining == 0 { return slices }
        }
        let detail = receiptLineID == nil ? "Số lượng tồn kho không đủ." : "Số lượng còn lại từ dòng nhập gốc không đủ để trả nhà cung cấp."
        throw BusinessError(detail)
    }
}

extension Ledger {
    func inventory(excluding id: UUID? = nil) throws -> Inventory {
        var result = Inventory(moneyScale: moneyScale)
        for document in stock where document.cancellation == nil && document.id != id {
            for line in document.lines {
                if document.kind.isInbound {
                    try result.add(line, kind: document.kind)
                } else {
                    for slice in line.slices {
                        try result.consume(slice, productID: line.terms.productID)
                    }
                }
            }
        }
        return result
    }

    public func stockLevels() -> [UUID: (quantity: Int, cost: Decimal)] {
        // Loading and posting validate the ledger before exposing it to the UI.
        guard let inventory = try? inventory() else { return [:] }
        return Dictionary(uniqueKeysWithValues: products.map { ($0.id, inventory[$0.id] ?? (0, 0)) })
    }
}
