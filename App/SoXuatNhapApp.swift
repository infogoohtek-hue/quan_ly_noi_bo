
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
    }
}
