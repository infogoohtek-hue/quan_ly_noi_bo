
import SwiftUI
import UIKit
import UserNotifications

@main
@MainActor
struct SoXuatNhapApp: App {
    @UIApplicationDelegateAdaptor(NotificationDelegate.self) private var notificationDelegate
    @StateObject private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if let storageError = store.storageError {
                    ContentUnavailableView {
                        Label("Không mở được dữ liệu", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text(storageError)
                    } actions: {
                        Button("Thử lại") { store.load() }
                            .buttonStyle(.borderedProminent)
                    }
                } else if store.isReady {
                    MainTabs()
                        .environmentObject(store)
                } else {
                    ProgressView("Đang mở dữ liệu…")
                }
            }
            .tint(Theme.brand)
            .environment(\.locale, Locale(identifier: "vi_VN"))
            .task { store.load() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { store.refreshReminders() }
            }
        }
    }
}

final class NotificationDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

struct MainTabs: View {
    @EnvironmentObject private var store: AppStore
    @State private var migration = false
    @State private var error: String?
    var body: some View {
        TabView {
            NavigationStack { DashboardView() }
                .tabItem { Label("Tổng quan", systemImage: "square.grid.2x2") }
            NavigationStack { CatalogView() }
                .tabItem { Label("Danh mục", systemImage: "shippingbox") }
            NavigationStack { StockView() }
                .tabItem { Label("Kho", systemImage: "arrow.up.arrow.down.square") }
            NavigationStack { FinanceView() }
                .tabItem { Label("Tài chính", systemImage: "banknote") }
            NavigationStack { NotesView() }
                .tabItem { Label("Công việc", systemImage: "checklist") }
        }
        .safeAreaInset(edge: .top) {
            if store.ledger.baseCurrency == "VND" {
                HStack {
                    Text(store.viewingOriginalVND ? "Đang xem sổ VND gốc (chỉ đọc)" : "Sổ cũ dùng VND. Chuyển sang CNY để tiếp tục.")
                        .font(.caption)
                    Spacer()
                    Button(store.viewingOriginalVND ? "Về sổ CNY" : "Chuyển CNY") {
                        if store.viewingOriginalVND {
                            do { try store.showOriginalVND(false) } catch { self.error = error.localizedDescription }
                        } else { migration = true }
                    }
                    .font(.caption.weight(.semibold))
                }
                .padding(12)
                .background(.regularMaterial)
            }
        }
        .sheet(isPresented: $migration) { CurrencyMigrationView() }
        .errorNotice($error)
    }
}
