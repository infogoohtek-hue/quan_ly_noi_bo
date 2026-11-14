
import Foundation

extension Ledger {
    public mutating func saveOrder(
        id: UUID = UUID(), side: TradeSide, partnerID: UUID, currency: String,
        rate: Decimal, lines: [LineInput], memo: String, at: Date = .now
    ) throws {
        let partner = try activePartner(partnerID, side: side)
        let currency = try currencyAndRate(currency, rate)
        let lines = try terms(for: lines, rate: rate)
        let existing = orders.firstIndex { $0.id == id }
        let old = existing.map { orders[$0] }

        if let old {
            try require(old.cancellation == nil && old.side == side && canEdit(old), "Chỉ có thể sửa đơn chưa từng lập phiếu kho.")
        }
        let order = TradeOrder(
            id: id, number: old?.number ?? number(side == .purchase ? "PO" : "SO", orders.count + 1),
            side: side, partnerID: partnerID, partnerName: partner.name,
            currency: currency, rate: rate, memo: BusinessFormat.cleaned(memo), lines: lines,
            createdAt: old?.createdAt ?? at, updatedAt: at
        )
        if let existing {
            orders[existing] = order
        } else {
            orders.append(order)
        }
        log(old == nil ? "Tạo đơn hàng" : "Sửa đơn hàng", order.number, at: at)
    }

    public func canEdit(_ order: TradeOrder) -> Bool {
        order.cancellation == nil && !stock.contains { $0.orderID == order.id }
    }

    func fulfillment(on orderID: UUID, lineID: UUID) -> (quantity: Int, amount: Decimal) {
        stock.lazy.filter { $0.orderID == orderID && $0.cancellation == nil }
            .flatMap(\.lines)
            .filter { $0.orderLineID == lineID }
            .reduce(into: (quantity: 0, amount: Decimal(0))) {
                $0.quantity += $1.quantity
                $0.amount += $1.amount
            }
    }

    public func remaining(on order: TradeOrder, line: TradeLine) -> Int {
        line.quantity - fulfillment(on: order.id, lineID: line.id).quantity
    }

    public func orderStatus(_ order: TradeOrder) -> String {
        let pending = order.lines.filter { remaining(on: order, line: $0) > 0 }
        let started = order.lines.contains { remaining(on: order, line: $0) < $0.quantity }
        if order.cancellation != nil { return started ? "Đã hủy phần còn lại" : "Đã hủy" }
        if pending.isEmpty { return "Đã hoàn tất" }
        if started { return order.side == .purchase ? "Đã nhận một phần" : "Đã giao một phần" }
        return order.side == .purchase ? "Chờ nhận hàng" : "Chờ giao hàng"
    }

    public mutating func cancelOrder(_ id: UUID, reason: String, at: Date = .now) throws {
        guard let index = orders.firstIndex(where: { $0.id == id && $0.cancellation == nil }) else {
            throw BusinessError("Không tìm thấy đơn hàng đang hoạt động.")
        }
        let order = orders[index]
        try require(order.lines.contains { remaining(on: order, line: $0) > 0 }, "Đơn đã hoàn tất. Xử lý từ phiếu kho liên quan.")
        let info = try cancellation(reason, at: at)
        orders[index].cancellation = info
        log("Hủy phần chưa thực hiện", order.number, at: at, reason: info.reason)
    }

    public func expectedQuantities(for side: TradeSide) -> [UUID: Int] {
        var fulfilled: [UUID: [UUID: Int]] = [:]
        for document in stock where document.cancellation == nil && document.kind.side == side {
            guard let orderID = document.orderID else { continue }
            for line in document.lines {
                if let lineID = line.orderLineID {
                    fulfilled[orderID, default: [:]][lineID, default: 0] += line.quantity
                }
            }
        }
        var result: [UUID: Int] = [:]
        for order in orders where order.cancellation == nil && order.side == side {
            let quantities = fulfilled[order.id, default: [:]]
            for line in order.lines {
                let pending = line.quantity - quantities[line.id, default: 0]
                result[line.productID, default: 0] += pending * line.factor
            }
        }
        return result
    }
}
