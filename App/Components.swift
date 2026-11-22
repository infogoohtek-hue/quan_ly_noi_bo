
import SwiftUI
import TradeCore
import UIKit

enum Theme {
    static let brand = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.47, green: 0.84, blue: 0.73, alpha: 1)
            : UIColor(red: 0.03, green: 0.39, blue: 0.33, alpha: 1)
    })
    static let hero = Color(red: 0.05, green: 0.21, blue: 0.18)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let background = Color(uiColor: .systemGroupedBackground)
    static let vnd = Decimal.FormatStyle.Currency(code: "VND", locale: Locale(identifier: "vi_VN"))

    static func money(_ amount: Decimal) -> String { amount.formatted(vnd) }

    static func money(_ amount: Decimal, currency: String) -> String {
        amount.formatted(.number.locale(Locale(identifier: "vi_VN")).precision(.fractionLength(0...10))) + " " + currency
    }

    static func date(_ value: Date) -> String {
        value.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: "vi_VN")))
    }

    static func dateTime(_ value: Date) -> String {
        value.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale(identifier: "vi_VN")))
    }

    static func signedDecimal(_ value: String) -> Decimal? {
        let raw = BusinessFormat.cleaned(value)
        if raw.first == "-", let amount = BusinessFormat.parseDecimal(String(raw.dropFirst())) { return -amount }
        return BusinessFormat.parseDecimal(raw)
    }

    static func count(_ number: Int, unit: String) -> String {
        number.formatted(.number.locale(Locale(identifier: "vi_VN"))) + " " + unit
    }
}

struct ErrorNotice: ViewModifier {
    @Binding var error: String?

    func body(content: Content) -> some View {
        content.alert("Không thể thực hiện", isPresented: Binding(
            get: { error != nil },
            set: { if !$0 { error = nil } }
        )) {
            Button("Đóng", role: .cancel) { error = nil }
        } message: {
            Text(error ?? "")
        }
    }
}

extension View {
    func errorNotice(_ error: Binding<String?>) -> some View {
        modifier(ErrorNotice(error: error))
    }
}

struct EditorScreen<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    let title: String
    let commitTitle: String
    let save: () throws -> Void
    let onSaved: () -> Void
    let fields: Content

    init(
        _ title: String, commitTitle: String = "Lưu", save: @escaping () throws -> Void,
        onSaved: @escaping () -> Void = {}, @ViewBuilder fields: () -> Content
    ) {
        self.title = title
        self.commitTitle = commitTitle
        self.save = save
        self.onSaved = onSaved
        self.fields = fields()
    }

    var body: some View {
        NavigationStack {
            Form { fields }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(commitTitle) {
                            do {
                                try save()
                                onSaved()
                                dismiss()
                            } catch {
                                self.error = error.localizedDescription
                            }
                        }
                        .fontWeight(.semibold)
                    }
                }
                .errorNotice($error)
        }
    }
}

struct ReasonEditor: View {
    let heading: String
    let explanation: String
    let commit: (String) throws -> Void
    @State private var reason = ""

    var body: some View {
        EditorScreen(heading, commitTitle: "Xác nhận", save: { try commit(reason) }) {
            Section {
                TextField("Lý do", text: $reason, axis: .vertical)
                    .lineLimit(3...6)
            } footer: {
                Text(explanation)
            }
        }
    }
}

struct EmptyState: View {
    var title: String
    var icon: String
    var detail: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.brand)
                .frame(width: 52, height: 52)
                .background(Theme.brand.opacity(0.11), in: RoundedRectangle(cornerRadius: 17))
                .accessibilityHidden(true)
            Text(title).font(.headline)
            Text(detail)
                .foregroundStyle(.secondary)
                .font(.subheadline)
                .multilineTextAlignment(.center)
            if let action, let actionTitle {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 10)
        .listRowSeparator(.hidden)
    }
}

struct EntryRow: View {
    let title: String
    let subtitle: String
    var value: String? = nil
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.brand)
                    .frame(width: 36, height: 36)
                    .background(Theme.brand.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 10)
            if let value {
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct CancellationSection: View {
    let cancellation: Cancellation

    var body: some View {
        Section("Đã hủy") {
            LabeledContent("Người thao tác", value: cancellation.actor)
            LabeledContent("Thời gian", value: Theme.dateTime(cancellation.at))
            Text(cancellation.reason)
        }
    }
}
