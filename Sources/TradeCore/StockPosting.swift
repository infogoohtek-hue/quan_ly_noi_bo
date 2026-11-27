
import Foundation

extension Ledger {
    public mutating func postStock(
        side: TradeSide, partnerID: UUID, currency: String, rate: Decimal,
        lines: [LineInput], memo: String, at: Date = .now
    ) throws {
        let partner = try activePartner(partnerID, side: side)
        let currency = try currencyAndRate(currency, rate)
        let terms = try terms(for: lines, rate: rate)
        let kind: StockKind = side == .purchase ? .receive : .ship
        var inventory = try inventory()
        if kind == .ship {
            let heldForOrders = expectedQuantities(for: .sale)
            let requested = Dictionary(grouping: terms, by: \.productID)
            for lines in requested.values {
                guard let first = lines.first else { continue }
                let onHand = inventory[first.productID]?.quantity ?? 0
                let free = max(0, onHand - heldForOrders[first.productID, default: 0])
                let needed = lines.reduce(0) { $0 + $1.baseQuantity }
                try require(needed <= free, "\(first.productName) còn \(free) \(first.baseUnitName) có thể xuất trực tiếp. Hàng giữ cho đơn bán được xuất từ đơn tương ứng.")
            }
        }
        let posted = try terms.map {
            try movementLine($0, quantity: $0.quantity, amount: $0.amount, kind: kind, orderLineID: nil, inventory: &inventory)
        }
        appendStock(kind: kind, partnerID: partner.id, partnerName: partner.name, currency: currency, rate: rate,
                    memo: memo, lines: posted, orderID: nil, originalID: nil, at: at)
    }

    public mutating func postReceipt(fromPurchaseInvoice id: UUID, at: Date = .now) throws {
        let invoice = try purchaseInvoiceForConversion(id)
        guard let supplierID = invoice.partnerID, let supplierName = invoice.partnerName else {
            throw BusinessError("Hóa đơn mua thiếu thông tin nhà cung cấp.")
        }
        _ = try activePartner(supplierID, side: .purchase)
        let activeProducts = Set(products.lazy.filter { $0.archivedAt == nil }.map(\.id))
        let posted = try invoice.lines.map { line in
            try require(activeProducts.contains(line.productID), "Mặt hàng \(line.productName) đã ngừng sử dụng.")
            return StockLine(
                id: UUID(), terms: line, quantity: line.quantity, amount: line.amount,
                orderLineID: nil, originalLineID: nil, slices: []
            )
        }
        appendStock(kind: .receive, partnerID: supplierID, partnerName: supplierName, currency: invoice.currency,
                    rate: invoice.rate, memo: invoice.memo, lines: posted, orderID: nil, originalID: nil,
                    purchaseInvoiceID: id, at: at)
    }

    public mutating func fulfill(_ orderID: UUID, quantities: [LineQuantity], memo: String, at: Date = .now) throws {
        guard let order = orders.first(where: { $0.id == orderID && $0.cancellation == nil }) else {
            throw BusinessError("Không tìm thấy đơn hàng đang hoạt động.")
        }
        _ = try activePartner(order.partnerID, side: order.side)
        try validateSelection(quantities)
        let kind: StockKind = order.side == .purchase ? .receive : .ship
        var inventory = try inventory()
        let posted = try quantities.map { input in
            guard let terms = order.lines.first(where: { $0.id == input.lineID }) else {
                throw BusinessError("Dòng hàng không thuộc đơn được chọn.")
            }
            try require(products.contains { $0.id == terms.productID && $0.archivedAt == nil }, "Mặt hàng \(terms.productName) đã ngừng sử dụng.")
            let filled = fulfillment(on: orderID, lineID: terms.id)
            let remaining = terms.quantity - filled.quantity
            try require(input.quantity <= remaining, "\(terms.productName) chỉ còn \(remaining) \(terms.unitName) chưa \(order.side == .purchase ? "nhập" : "giao"). Không được vượt số lượng còn lại của đơn \(order.number).")
            let amount = BusinessFormat.share(terms.amount - filled.amount, quantity: input.quantity, of: remaining, scale: moneyScale)
            return try movementLine(terms, quantity: input.quantity, amount: amount, kind: kind, orderLineID: terms.id, inventory: &inventory)
        }
        appendStock(kind: kind, partnerID: order.partnerID, partnerName: order.partnerName,
                    currency: order.currency, rate: order.rate, memo: memo, lines: posted,
                    orderID: order.id, originalID: nil, at: at)
    }

    private func movementLine(
        _ terms: TradeLine, quantity: Int, amount: Decimal, kind: StockKind,
        orderLineID: UUID?, inventory: inout Inventory
    ) throws -> StockLine {
        let slices = kind == .ship
            ? try inventory.allocate(productID: terms.productID, quantity: quantity * terms.factor)
            : []
        return StockLine(
            id: UUID(), terms: terms, quantity: quantity, amount: amount,
            orderLineID: orderLineID, originalLineID: nil, slices: slices
        )
    }

    public func remainingReturn(on document: StockDocument, line: StockLine) -> Int {
        line.quantity - returns(on: document, line: line).reduce(0) { $0 + $1.quantity }
    }

    private func returns(on document: StockDocument, line: StockLine) -> [StockLine] {
        stock.filter { $0.originalID == document.id && $0.cancellation == nil }
            .flatMap(\.lines).filter { $0.originalLineID == line.id }
    }

    public mutating func returnStock(from originalID: UUID, quantities: [LineQuantity], memo: String, at: Date = .now) throws {
        guard let original = stock.first(where: { $0.id == originalID && $0.cancellation == nil && !$0.kind.isReturn }) else {
            throw BusinessError("Chọn phiếu nhập hoặc xuất kho còn hiệu lực để trả hàng.")
        }
        try require(partners.contains { $0.id == original.partnerID && $0.archivedAt == nil },
                    "Đối tác \(original.partnerName) đã ngừng sử dụng, nên phiếu gốc không thể phát sinh hàng trả.")
        try validateSelection(quantities)
        let kind: StockKind = original.kind == .ship ? .customerReturn : .supplierReturn
        var inventory = try inventory()
        let posted = try quantities.map { input in
            guard let line = original.lines.first(where: { $0.id == input.lineID }) else {
                throw BusinessError("Dòng hàng không thuộc phiếu gốc.")
            }
            try require(products.contains { $0.id == line.terms.productID && $0.archivedAt == nil },
                        "Mặt hàng \(line.terms.productName) đã ngừng sử dụng, nên không thể lập phiếu trả hàng.")
            let prior = returns(on: original, line: line)
            let remaining = line.quantity - prior.reduce(0) { $0 + $1.quantity }
            try require(input.quantity <= remaining, "Số lượng trả của \(line.terms.productName) vượt số lượng còn lại.")
            let baseQuantity = input.quantity * line.terms.factor
            let availableAmount = line.amount - prior.reduce(0) { $0 + $1.amount }
            let slices: [CostSlice]
            let amount: Decimal
            if kind == .customerReturn {
                slices = try customerReturnSlices(from: line, previous: prior, quantity: baseQuantity)
                amount = BusinessFormat.share(availableAmount, quantity: input.quantity, of: remaining, scale: moneyScale)
            } else {
                slices = try inventory.allocate(productID: line.terms.productID, quantity: baseQuantity, from: line.id)
                amount = slices.reduce(0) { $0 + $1.cost }
                try require(amount <= availableAmount, "Giá trị trả vượt giá trị còn lại của phiếu gốc.")
            }
            return StockLine(
                id: UUID(), terms: line.terms, quantity: input.quantity, amount: amount,
                orderLineID: nil, originalLineID: line.id, slices: slices
            )
        }
        appendStock(kind: kind, partnerID: original.partnerID, partnerName: original.partnerName,
                    currency: original.currency, rate: original.rate, memo: memo, lines: posted,
                    orderID: nil, originalID: original.id, at: at)
    }

    private func customerReturnSlices(from line: StockLine, previous: [StockLine], quantity: Int) throws -> [CostSlice] {
        var remaining = quantity
        var result: [CostSlice] = []
        let priorSlices = Dictionary(grouping: previous.flatMap(\.slices), by: \.lot)
        for slice in line.slices {
            let used = priorSlices[slice.lot] ?? []
            let available = slice.quantity - used.reduce(0) { $0 + $1.quantity }
            guard available > 0 else { continue }
            let count = min(remaining, available)
            let availableCost = slice.cost - used.reduce(0) { $0 + $1.cost }
            let cost = BusinessFormat.share(availableCost, quantity: count, of: available, scale: moneyScale)
            result.append(CostSlice(lot: slice.lot, receiptLineID: slice.receiptLineID, quantity: count, cost: cost))
            remaining -= count
            if remaining == 0 { return result }
        }
        throw BusinessError("Không còn đủ số lượng theo giá vốn gốc để nhập lại.")
    }

    private func validateSelection(_ quantities: [LineQuantity]) throws {
        try require(!quantities.isEmpty && Set(quantities.map(\.lineID)).count == quantities.count && quantities.allSatisfy { $0.quantity > 0 },
                    "Chọn ít nhất một dòng với số lượng lớn hơn 0.")
    }

    private mutating func appendStock(
        kind: StockKind, partnerID: UUID, partnerName: String, currency: String, rate: Decimal,
        memo: String, lines: [StockLine], orderID: UUID?, originalID: UUID?, purchaseInvoiceID: UUID? = nil, at: Date
    ) {
        let sequence = stock.count + 1
        let document = StockDocument(
            id: UUID(), sequence: sequence, number: number(kind.prefix, sequence), kind: kind,
            partnerID: partnerID, partnerName: partnerName, currency: currency, rate: rate,
            memo: BusinessFormat.cleaned(memo), lines: lines, orderID: orderID, originalID: originalID,
            purchaseInvoiceID: purchaseInvoiceID, postedAt: at
        )
        stock.append(document)
        log("Chốt phiếu \(kind.label.lowercased())", document.number, at: at)
    }

    public mutating func cancelStock(_ id: UUID, reason: String, at: Date = .now) throws {
        guard let index = stock.firstIndex(where: { $0.id == id && $0.cancellation == nil }) else {
            throw BusinessError("Không tìm thấy phiếu kho còn hiệu lực.")
        }
        let document = stock[index]
        try require(partners.contains { $0.id == document.partnerID && $0.archivedAt == nil },
                    "Đối tác \(document.partnerName) đã ngừng sử dụng, nên không thể hủy phiếu kho.")
        let activeProducts = Set(products.lazy.filter { $0.archivedAt == nil }.map(\.id))
        if let inactive = document.lines.first(where: { !activeProducts.contains($0.terms.productID) }) {
            throw BusinessError("Mặt hàng \(inactive.terms.productName) đã ngừng sử dụng, nên không thể hủy phiếu kho.")
        }
        let info = try cancellation(reason, at: at)
        try require(!stock.contains { $0.originalID == id && $0.cancellation == nil }, "Hủy các phiếu trả hàng liên quan trước.")
        _ = try inventory(excluding: id)
        stock[index].cancellation = info
        log("Hủy phiếu kho", stock[index].number, at: at, reason: info.reason)
    }
}
