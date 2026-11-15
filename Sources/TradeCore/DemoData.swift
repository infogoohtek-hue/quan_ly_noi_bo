import Foundation

extension Ledger {
    public var hasDemoData: Bool {
        audit.contains { $0.action == "Nạp dữ liệu mẫu" }
    }

    public mutating func loadDemoData(at date: Date = .now) throws {
        guard !hasDemoData else { return }
        var next = self
        try next.createDemoData(at: date)
        try next.validateStorage()
        self = next
    }

    private mutating func createDemoData(at date: Date) throws {
        let suffix = String(UUID().uuidString.prefix(8))
        let lamp = Product(code: "MAU-LED-" + suffix, name: "Đèn LED 12W",
                           translatedName: "LED bulb 12W")
        let cable = Product(code: "MAU-CAP-" + suffix, name: "Cáp sạc USB-C",
                            translatedName: "USB-C charging cable")
        let charger = Product(code: "MAU-SAC-" + suffix, name: "Củ sạc nhanh 20W",
                              translatedName: "Fast charger 20W")
        for product in [lamp, cable, charger] { try saveProduct(product, at: date) }
        let supplier = Partner(side: .purchase, name: "Nhà cung cấp Minh An · Mẫu " + suffix)
        let customer = Partner(side: .sale, name: "Cửa hàng Hoàng Gia · Mẫu " + suffix)
        try savePartner(supplier, at: date)
        try savePartner(customer, at: date)
        let fund = Fund(name: "Quỹ tiền mặt · Mẫu " + suffix, opening: 5_000_000)
        try saveFund(fund, at: date)

        try postPurchaseInvoice(supplierID: supplier.id, currency: "USD", rate: 25_000,
                                lines: [LineInput(productID: lamp.id, unitID: lamp.baseUnit.id, quantity: 100, unitPrice: 2)],
                                memo: "Dữ liệu mẫu · Lô đèn đã nhập kho", at: date)
        guard let receiptSource = invoices.last else { throw BusinessError("Không tạo được hóa đơn mẫu.") }
        try postReceipt(fromPurchaseInvoice: receiptSource.id, at: date)
        try postStock(side: .sale, partnerID: customer.id, currency: "VND", rate: 1,
                      lines: [LineInput(productID: lamp.id, unitID: lamp.baseUnit.id, quantity: 20, unitPrice: 80_000)],
                      memo: "Dữ liệu mẫu · Giao 20 đèn LED", at: date)

        try postPurchaseInvoice(supplierID: supplier.id, currency: "USD", rate: 25_000,
                                lines: [LineInput(productID: cable.id, unitID: cable.baseUnit.id, quantity: 50, unitPrice: 1)],
                                memo: "Dữ liệu mẫu · Lô cáp bán trực tiếp", at: date)
        guard let saleSource = invoices.last, let saleLine = saleSource.lines.first else {
            throw BusinessError("Không tạo được hóa đơn mẫu.")
        }
        try postSaleInvoice(from: saleSource.id, customerID: customer.id, currency: "USD", rate: 25_500,
                            prices: [saleLine.id: 2], memo: "Dữ liệu mẫu · Lợi nhuận 1.300.000 VND", at: date)

        try postPurchaseInvoice(supplierID: supplier.id, currency: "CNY", rate: 3_500,
                                lines: [LineInput(productID: charger.id, unitID: charger.baseUnit.id, quantity: 30, unitPrice: 15)],
                                memo: "Dữ liệu mẫu · Dùng để quay thao tác lập phiếu nhập kho", at: date)
        try postPurchaseInvoice(supplierID: supplier.id, currency: "USD", rate: 25_000,
                                lines: [
                                    LineInput(productID: lamp.id, unitID: lamp.baseUnit.id, quantity: 10, unitPrice: 2),
                                    LineInput(productID: cable.id, unitID: cable.baseUnit.id, quantity: 20, unitPrice: 1)
                                ], memo: "Dữ liệu mẫu · Dùng để quay thao tác lập hóa đơn bán", at: date)
        log("Nạp dữ liệu mẫu", "Hàng song ngữ, hóa đơn và kho mẫu", at: date)
    }
}
