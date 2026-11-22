import PDFKit
import SwiftUI
import TradeCore
import UIKit
import UniformTypeIdentifiers

struct OrderPDFFile: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw BusinessError("Không đọc được PDF.")
        }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct OrderPDFPreview: View {
    let order: TradeOrder
    @Environment(\.dismiss) private var dismiss
    @State private var data: Data
    @State private var exporting = false
    @State private var error: String?

    init(order: TradeOrder, status: String) {
        self.order = order
        _data = State(initialValue: OrderPDF.make(order: order, status: status))
    }

    var body: some View {
        NavigationStack {
            PDFPages(data: data)
                .navigationTitle("PDF giá đơn hàng")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Đóng") { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Lưu PDF", systemImage: "square.and.arrow.down") { exporting = true }
                    }
                }
                .fileExporter(isPresented: $exporting, document: OrderPDFFile(data: data),
                              contentType: .pdf, defaultFilename: "Gia-don-hang-\(order.number)") { result in
                    if case .failure(let failure) = result { error = failure.localizedDescription }
                }
                .errorNotice($error)
        }
    }
}

private struct PDFPages: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = PDFDocument(data: data)
        return view
    }
    func updateUIView(_ uiView: PDFView, context: Context) {}
}

/// A4 with fixed print colors, measured cells and repeating column headings.
/// All prices use the saved order currency; only the secondary total is in VND.
enum OrderPDF {
    static func make(order: TradeOrder, status: String) -> Data {
        let layout = Layout(order: order, status: status)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: "Giá đơn hàng \(order.number)",
                               kCGPDFContextCreator as String: "Sổ Xuất Nhập"]
        return UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842), format: format)
            .pdfData { context in layout.render(in: context) }
    }

    private final class Layout {
        let order: TradeOrder
        let status: String
        let ink = UIColor(red: 0.10, green: 0.17, blue: 0.22, alpha: 1)
        let green = UIColor(red: 0.03, green: 0.34, blue: 0.29, alpha: 1)
        let muted = UIColor(red: 0.40, green: 0.46, blue: 0.49, alpha: 1)
        let pale = UIColor(red: 0.94, green: 0.97, blue: 0.96, alpha: 1)
        let widths: [CGFloat] = [30, 185, 43, 35, 105, 125]
        let headerHeight: CGFloat = 30
        var y: CGFloat = 0
        var page = 0
        var context: UIGraphicsPDFRendererContext!
        let bottom: CGFloat = 780

        init(order: TradeOrder, status: String) {
            self.order = order
            self.status = status
        }

        func attributes(size: CGFloat, bold: Bool = false, color: UIColor? = nil,
                        alignment: NSTextAlignment = .left) -> [NSAttributedString.Key: Any] {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = alignment
            paragraph.lineBreakMode = .byWordWrapping
            paragraph.lineSpacing = 2
            let font = bold ? UIFont.systemFont(ofSize: size, weight: .semibold)
                            : UIFont.systemFont(ofSize: size)
            return [.font: font, .foregroundColor: color ?? ink, .paragraphStyle: paragraph]
        }

        func height(_ text: String, width: CGFloat, style: [NSAttributedString.Key: Any]) -> CGFloat {
            guard !text.isEmpty else { return 0 }
            return ceil((text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: style, context: nil).height)
        }

        func text(_ value: String, x: CGFloat, y: CGFloat, width: CGFloat,
                  style: [NSAttributedString.Key: Any]) {
            (value as NSString).draw(with: CGRect(x: x, y: y, width: width,
                height: height(value, width: width, style: style) + 2),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: style, context: nil)
        }

        func fill(_ rect: CGRect, color: UIColor) {
            color.setFill()
            UIBezierPath(rect: rect).fill()
        }

        func tableGrid(top: CGFloat, height: CGFloat, header: Bool = false) {
            let color = header
                ? UIColor(red: 0.48, green: 0.67, blue: 0.61, alpha: 1)
                : UIColor(red: 0.65, green: 0.74, blue: 0.71, alpha: 1)
            color.setStroke()
            let path = UIBezierPath(rect: CGRect(x: 36, y: top, width: 523, height: height))
            var x: CGFloat = 36
            for width in widths.dropLast() {
                x += width
                path.move(to: CGPoint(x: x, y: top))
                path.addLine(to: CGPoint(x: x, y: top + height))
            }
            path.lineWidth = 0.65
            path.stroke()
        }

        func headerText(_ value: String, x: CGFloat, width: CGFloat, alignment: NSTextAlignment) {
            var size: CGFloat = 8
            while size > 5 && (value as NSString).size(withAttributes: attributes(size: size, bold: true)).width > width {
                size -= 0.25
            }
            text(value, x: x, y: y + 9, width: width,
                 style: attributes(size: size, bold: true, color: .white, alignment: alignment))
        }

        func beginPage(table: Bool = false) {
            context.beginPage()
            page += 1
            text(order.number, x: 350, y: 27, width: 209,
                 style: attributes(size: 10, color: muted, alignment: .right))
            fill(CGRect(x: 36, y: 802, width: 523, height: 0.5), color: .lightGray)
            text("\(order.number) · Giá đơn hàng · \(order.currency)", x: 36, y: 811, width: 440,
                 style: attributes(size: 8, color: muted))
            text("Trang \(page)", x: 490, y: 811, width: 69,
                 style: attributes(size: 8, color: muted, alignment: .right))
            y = 60
            if table { tableHeader() }
        }

        func tableHeader() {
            fill(CGRect(x: 36, y: y, width: 523, height: headerHeight), color: green)
            let labels = ["STT", "HÀNG HÓA / MÃ HÀNG", "ĐVT", "SL", "ĐƠN GIÁ (\(order.currency))", "THÀNH TIỀN (\(order.currency))"]
            var x: CGFloat = 36
            for index in labels.indices {
                let padding: CGFloat = index == 0 ? 3 : 7
                headerText(labels[index], x: x + padding, width: widths[index] - padding * 2,
                           alignment: index >= 3 ? .right : .left)
                x += widths[index]
            }
            tableGrid(top: y, height: headerHeight, header: true)
            y += headerHeight
        }

        // Split exceptionally long names/notes without dropping text or cutting a glyph.
        func prefixFitting(_ value: String, width: CGFloat, available: CGFloat,
                           style: [NSAttributedString.Key: Any]) -> String {
            if height(value, width: width, style: style) <= available { return value }
            let characters = Array(value)
            var low = 0
            var high = characters.count
            while low < high {
                let middle = (low + high + 1) / 2
                if height(String(characters.prefix(middle)), width: width, style: style) <= available {
                    low = middle
                } else { high = middle - 1 }
            }
            return String(characters.prefix(low))
        }

        func block(_ value: String, style: [NSAttributedString.Key: Any]) {
            var remaining = value
            while !remaining.isEmpty {
                if bottom - y < 28 { beginPage() }
                let part = prefixFitting(remaining, width: 523, available: bottom - y - 4, style: style)
                guard !part.isEmpty else { beginPage(); continue }
                text(part, x: 36, y: y, width: 523, style: style)
                y += height(part, width: 523, style: style) + 8
                remaining.removeFirst(part.count)
                if !remaining.isEmpty { beginPage() }
            }
        }

        func row(_ cells: [String], index: Int) {
            let styles = cells.indices.map {
                attributes(size: $0 >= 3 ? 9 : 10, bold: $0 == 5, alignment: $0 >= 3 ? .right : .left)
            }
            let fullHeight = max(38, cells.indices.map {
                height(cells[$0], width: widths[$0] - 14, style: styles[$0]) + 18
            }.max() ?? 38)
            let freshRowSpace = bottom - 60 - headerHeight
            if (fullHeight <= freshRowSpace && y + fullHeight > bottom) || bottom - y < 38 {
                beginPage(table: true)
            }
            var remaining = cells
            repeat {
                let available = bottom - y - 18
                let parts = remaining.indices.map {
                    prefixFitting(remaining[$0], width: widths[$0] - 14, available: available, style: styles[$0])
                }
                let rowHeight = max(38, parts.indices.map {
                    height(parts[$0], width: widths[$0] - 14, style: styles[$0]) + 18
                }.max() ?? 38)
                fill(CGRect(x: 36, y: y, width: 523, height: rowHeight), color: index.isMultiple(of: 2) ? pale : .white)
                var x: CGFloat = 36
                for column in parts.indices {
                    text(parts[column], x: x + 7, y: y + 9, width: widths[column] - 14, style: styles[column])
                    remaining[column].removeFirst(parts[column].count)
                    x += widths[column]
                }
                tableGrid(top: y, height: rowHeight)
                y += rowHeight
                if remaining.contains(where: { !$0.isEmpty }) { beginPage(table: true) }
            } while remaining.contains(where: { !$0.isEmpty })
        }

        func render(in context: UIGraphicsPDFRendererContext) {
            self.context = context
            beginPage()
            block(order.side == .purchase ? "ĐƠN ĐẶT MUA" : "ĐƠN ĐẶT BÁN",
                  style: attributes(size: 25, bold: true, color: green))
            y += 6
            block("\(order.side.partnerLabel): \(order.partnerName)", style: attributes(size: 12, bold: true))
            block("Ngày lập: \(Theme.dateTime(order.createdAt)) · Trạng thái: \(status)", style: attributes(size: 10, color: muted))
            block("Tiền tệ: \(order.currency) · Tỷ giá: 1 \(order.currency) = \(BusinessFormat.decimalInput(order.rate)) VND",
                  style: attributes(size: 10, color: muted))
            y += 10
            if bottom - y < 90 { beginPage() }
            tableHeader()
            for (index, line) in order.lines.enumerated() {
                row([String(index + 1), "\(line.displayName)\n\(line.productCode)", line.unitName,
                     String(line.quantity), number(line.unitPrice), number(line.amountInCurrency)], index: index)
            }
            if bottom - y < 110 { beginPage() }
            y += 16
            fill(CGRect(x: 36, y: y, width: 523, height: 44), color: green)
            text("TỔNG GIÁ TRỊ", x: 49, y: y + 15, width: 150,
                 style: attributes(size: 10, bold: true, color: .white))
            let total = Theme.money(order.totalInCurrency, currency: order.currency)
            var totalSize: CGFloat = 15
            while totalSize > 9 && height(total, width: 341,
                style: attributes(size: totalSize, bold: true)) > 22 { totalSize -= 0.5 }
            text(total, x: 205, y: y + 12, width: 341,
                 style: attributes(size: totalSize, bold: true, color: .white, alignment: .right))
            y += 55
            if order.currency != "VND" {
                block("Tổng quy đổi: \(Theme.money(order.total))", style: attributes(size: 10, color: muted, alignment: .right))
            }
            if !order.memo.isEmpty {
                if bottom - y < 65 { beginPage() }
                y += 10
                block("GHI CHÚ", style: attributes(size: 9, bold: true, color: green))
                block(order.memo, style: attributes(size: 10))
            }
            if order.cancellation != nil {
                block("Đơn đã hủy phần chưa thực hiện. Giá trị trên là giá trị đơn ban đầu.",
                      style: attributes(size: 10, bold: true, color: green))
            }
        }

        func number(_ value: Decimal) -> String {
            value.formatted(.number.locale(Locale(identifier: "vi_VN")).precision(.fractionLength(0...10)))
        }
    }
}
