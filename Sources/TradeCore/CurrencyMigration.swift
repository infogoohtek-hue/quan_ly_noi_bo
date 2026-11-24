import Foundation

extension Ledger {
    /// Returns a fully validated copy. The caller persists the original snapshot before replacing it.
    public func convertedToCNY(vndPerCNY fx: Decimal, at: Date = .now) throws -> Ledger {
        try require(baseCurrency == "VND", "Sổ này đã dùng CNY.")
        try require(!fx.isNaN && fx > 0 && fx <= BusinessFormat.maxRate, "Nhập tỷ giá VND cho 1 CNY hợp lệ.")
        try validateStorage()
        var next = self
        next.baseCurrency = "CNY"

        func currency(_ old: String) throws -> String {
            try require(["VND", "CNY", "USD"].contains(old), "Chứng từ có tiền tệ \(old) chưa được hỗ trợ chuyển đổi.")
            return old == "VND" ? "CNY" : old
        }
        func rate(_ oldCurrency: String, _ oldRate: Decimal) -> Decimal {
            oldCurrency == "USD" ? BusinessFormat.round(oldRate / fx, scale: 10) : 1
        }
        func line(_ old: TradeLine, currency oldCurrency: String, rate oldRate: Decimal) throws -> TradeLine {
            _ = try next.currencyAndRate(try currency(oldCurrency), rate(oldCurrency, oldRate))
            let price = oldCurrency == "VND" ? BusinessFormat.round(old.unitPrice / fx, scale: 10) : old.unitPrice
            return try old.repriced(at: price, rate: rate(oldCurrency, oldRate), scale: 2)
        }

        next.products = try products.map { old in
            var product = old
            let nativeKeys = Set(old.prices.filter { $0.currency == "CNY" }.map { $0.tier.rawValue + $0.unitID.uuidString })
            product.prices = try old.prices.compactMap { original in
                var rule = original
                if rule.currency == "VND" {
                    // A deliberately entered CNY price takes precedence over the converted VND rule.
                    if nativeKeys.contains(rule.tier.rawValue + rule.unitID.uuidString) { return nil }
                    rule.price = BusinessFormat.round(rule.price / fx, scale: 10)
                }
                rule.currency = try currency(rule.currency)
                return rule
            }
            return product
        }
        next.funds = try funds.map { old in
            var fund = old
            if old.currency == "VND" { fund.opening = BusinessFormat.round(old.opening / fx) }
            fund.currency = try currency(old.currency)
            return fund
        }
        next.cash = try cash.map { old in
            try require(old.currency == "VND", "Sổ VND có phiếu ngoại tệ cần được đối chiếu trước khi chuyển.")
            let amount = BusinessFormat.round(old.amount / fx)
            try require(amount > 0, "Phiếu \(old.number) quá nhỏ sau quy đổi; hãy đối chiếu trước khi chuyển.")
            var document = CashDocument(id: old.id, number: old.number, kind: old.kind,
                partnerID: old.partnerID, partnerName: old.partnerName, fundID: old.fundID, fundName: old.fundName,
                amount: amount, memo: old.memo, date: old.date, cancellation: old.cancellation)
            document.currencyCode = "CNY"
            document.exchangeRate = 1
            return document
        }
        next.orders = try orders.map { old in
            TradeOrder(id: old.id, number: old.number, side: old.side, partnerID: old.partnerID, partnerName: old.partnerName,
                currency: try currency(old.currency), rate: rate(old.currency, old.rate), memo: old.memo,
                lines: try old.lines.map { try line($0, currency: old.currency, rate: old.rate) },
                createdAt: old.createdAt, updatedAt: old.updatedAt, cancellation: old.cancellation)
        }
        next.invoices = try invoices.map { old in
            TradeInvoice(id: old.id, number: old.number, partnerID: old.partnerID, partnerName: old.partnerName,
                currency: try currency(old.currency), rate: rate(old.currency, old.rate), memo: old.memo,
                lines: try old.lines.map { try line($0, currency: old.currency, rate: old.rate) },
                purchaseInvoiceID: old.purchaseInvoiceID, postedAt: old.postedAt, cancellation: old.cancellation)
        }
        next.stock = []
        var inventory = Inventory(moneyScale: 2)
        for old in stock {
            var converted: [StockLine] = []
            for item in old.lines {
                let terms = try line(item.terms, currency: old.currency, rate: old.rate)
                let slices: [CostSlice]
                if old.cancellation != nil {
                    slices = item.slices.map { CostSlice(lot: $0.lot, receiptLineID: $0.receiptLineID,
                        quantity: $0.quantity, cost: BusinessFormat.round($0.cost / fx)) }
                } else if !old.kind.isInbound {
                    slices = try item.slices.map { try inventory.revalueAndConsume($0, productID: terms.productID) }
                } else if old.kind == .customerReturn {
                    guard let source = next.stock.first(where: { $0.id == old.originalID }),
                          let sourceLine = source.lines.first(where: { $0.id == item.originalLineID }) else {
                        throw BusinessError("Không tìm thấy giá vốn gốc của phiếu trả hàng \(old.number).")
                    }
                    let previous = next.stock.filter { $0.originalID == source.id && $0.cancellation == nil }
                        .flatMap(\.lines).filter { $0.originalLineID == sourceLine.id }.flatMap(\.slices)
                    slices = try item.slices.map { original in
                        guard let bought = sourceLine.slices.first(where: { $0.lot == original.lot }) else {
                            throw BusinessError("Không đối chiếu được giá vốn hàng trả.")
                        }
                        let returned = previous.filter { $0.lot == original.lot }
                        let remaining = bought.quantity - returned.reduce(0) { $0 + $1.quantity }
                        try require(remaining >= original.quantity, "Số lượng hàng trả không khớp khi chuyển tiền tệ.")
                        let cost = BusinessFormat.share(bought.cost - returned.reduce(0) { $0 + $1.cost },
                            quantity: original.quantity, of: remaining, scale: 2)
                        return CostSlice(lot: original.lot, receiptLineID: original.receiptLineID, quantity: original.quantity, cost: cost)
                    }
                } else { slices = [] }
                let amount: Decimal
                if old.kind == .supplierReturn && old.cancellation == nil {
                    amount = slices.reduce(0) { $0 + $1.cost }
                } else if old.kind == .customerReturn && old.cancellation == nil,
                          let source = next.stock.first(where: { $0.id == old.originalID }),
                          let sourceLine = source.lines.first(where: { $0.id == item.originalLineID }) {
                    let prior = next.stock.filter { $0.originalID == source.id && $0.cancellation == nil }
                        .flatMap(\.lines).filter { $0.originalLineID == sourceLine.id }
                    amount = BusinessFormat.share(sourceLine.amount - prior.reduce(0) { $0 + $1.amount },
                        quantity: item.quantity, of: sourceLine.quantity - prior.reduce(0) { $0 + $1.quantity }, scale: 2)
                } else if let orderID = old.orderID, let lineID = item.orderLineID,
                          let order = next.orders.first(where: { $0.id == orderID }), let ordered = order.lines.first(where: { $0.id == lineID }) {
                    let used = next.fulfillment(on: orderID, lineID: lineID)
                    let remaining = ordered.quantity - used.quantity
                    amount = remaining >= item.quantity ? BusinessFormat.share(ordered.amount - used.amount,
                        quantity: item.quantity, of: remaining, scale: 2) : BusinessFormat.round(item.amount / fx)
                } else {
                    amount = BusinessFormat.share(terms.amount, quantity: item.quantity, of: terms.quantity, scale: 2)
                }
                let posted = StockLine(id: item.id, terms: terms, quantity: item.quantity, amount: amount,
                    orderLineID: item.orderLineID, originalLineID: item.originalLineID, slices: slices)
                converted.append(posted)
                if old.cancellation == nil && old.kind.isInbound { try inventory.add(posted, kind: old.kind) }
            }
            next.stock.append(StockDocument(id: old.id, sequence: old.sequence, number: old.number, kind: old.kind,
                partnerID: old.partnerID, partnerName: old.partnerName, currency: try currency(old.currency),
                rate: rate(old.currency, old.rate), memo: old.memo, lines: converted, orderID: old.orderID,
                originalID: old.originalID, purchaseInvoiceID: old.purchaseInvoiceID, postedAt: old.postedAt, cancellation: old.cancellation))
        }
        next.log("Chuyển sổ sang CNY", "1 CNY = \(BusinessFormat.decimalInput(fx)) VND", at: at,
                 reason: "Giữ giá gốc CNY/USD; đổi giá VND và tỷ giá USD, tính lại giá vốn FIFO. Làm tròn tiền CNY đến 2 số lẻ.")
        try next.validateStorage()
        return next
    }
}
