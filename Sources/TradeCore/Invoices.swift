import Foundation

extension Ledger {
    public mutating func postPurchaseInvoice(
        supplierID: UUID, currency: String, rate: Decimal, lines: [LineInput], memo: String, at: Date = .now
    ) throws {
        let supplier = try activePartner(supplierID, side: .purchase)
        let currency = try currencyAndRate(currency, rate)
        let lines = try terms(for: lines, rate: rate)
        let invoice = TradeInvoice(
            id: UUID(), number: number("HDM", invoices.count + 1), partnerID: supplier.id, partnerName: supplier.name,
            currency: currency, rate: rate, memo: BusinessFormat.cleaned(memo), lines: lines,
            purchaseInvoiceID: nil, postedAt: at
        )
        invoices.append(invoice)
        log("Lập hóa đơn mua", invoice.number, at: at)
    }

    public mutating func postSaleInvoice(
        from purchaseID: UUID, customerID: UUID? = nil, currency: String, rate: Decimal,
        prices: [UUID: Decimal], memo: String, at: Date = .now
    ) throws {
        let purchase = try purchaseInvoiceForConversion(purchaseID)
        let customer = try customerID.map { try activePartner($0, side: .sale) }
        let currency = try currencyAndRate(currency, rate)
        try require(prices.count == purchase.lines.count, "Nhập đơn giá bán cho từng dòng của hóa đơn mua.")
        let lines = try purchase.lines.map { line in
            guard let price = prices[line.id] else { throw BusinessError("Nhập đơn giá bán của \(line.productName).") }
            return try line.repriced(at: price, rate: rate, scale: moneyScale)
        }
        let invoice = TradeInvoice(
            id: UUID(), number: number("HDB", invoices.count + 1), partnerID: customer?.id, partnerName: customer?.name,
            currency: currency, rate: rate, memo: BusinessFormat.cleaned(memo), lines: lines,
            purchaseInvoiceID: purchase.id, postedAt: at
        )
        invoices.append(invoice)
        log("Lập hóa đơn bán", invoice.number, at: at)
    }

    public func invoiceStatus(_ invoice: TradeInvoice) -> String {
        if invoice.cancellation != nil { return "Đã hủy" }
        if invoice.side == .sale { return "Đã ghi lợi nhuận" }
        if hasReceipt(for: invoice.id) { return "Đã nhập kho" }
        if hasSale(for: invoice.id) { return "Đã lập hóa đơn bán" }
        return "Chờ xử lý"
    }

    public func canConvert(_ invoice: TradeInvoice) -> Bool {
        invoice.side == .purchase && invoice.cancellation == nil && !hasReceipt(for: invoice.id) && !hasSale(for: invoice.id)
    }

    func purchaseInvoiceForConversion(_ id: UUID) throws -> TradeInvoice {
        guard let invoice = invoices.first(where: { $0.id == id && $0.side == .purchase && $0.cancellation == nil }) else {
            throw BusinessError("Chọn hóa đơn mua còn hiệu lực.")
        }
        try require(canConvert(invoice), "Hóa đơn mua đã có phiếu nhập kho hoặc hóa đơn bán còn hiệu lực.")
        return invoice
    }

    public mutating func cancelInvoice(_ id: UUID, reason: String, at: Date = .now) throws {
        guard let index = invoices.firstIndex(where: { $0.id == id && $0.cancellation == nil }) else {
            throw BusinessError("Không tìm thấy hóa đơn còn hiệu lực.")
        }
        let invoice = invoices[index]
        try require(invoice.side == .sale || canConvert(invoice), "Hủy phiếu nhập kho hoặc hóa đơn bán liên quan trước.")
        let info = try cancellation(reason, at: at)
        invoices[index].cancellation = info
        log("Hủy hóa đơn", invoice.number, at: at, reason: info.reason)
    }

    private func hasReceipt(for purchaseID: UUID) -> Bool {
        stock.contains { $0.purchaseInvoiceID == purchaseID && $0.cancellation == nil }
    }

    private func hasSale(for purchaseID: UUID) -> Bool {
        invoices.contains { $0.purchaseInvoiceID == purchaseID && $0.cancellation == nil }
    }
}
