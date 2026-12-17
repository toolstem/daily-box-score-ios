import SwiftUI
import UIKit
import UserNotifications

/// Sets up the reminder's tap handling at launch, before any tap that
/// opened the app is delivered.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        NotificationManager.shared.registerCategories()
        return true
    }
}

@main
struct DailyBoxScoreApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var feed = FeedService()
    @StateObject private var favorites = FavoritesStore()
    @StateObject private var store = StoreManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(feed)
                .environmentObject(favorites)
                .environmentObject(store)
                .onAppear {
                    NotificationManager.shared.requestAuthorization()
                    // The reminder toggle in Settings also manages this;
                    // this keeps the default ON state scheduled from first launch.
                    // It is a one-shot alarm, and the schedule check below
                    // replaces it with reminders for the mornings after
                    // game days.
                    if UserDefaults.standard.object(forKey: "dailyReminderEnabled") == nil {
                        NotificationManager.shared.scheduleDailyReminder()
                    }
                    Task {
                        await NotificationManager.shared.refreshReminders(using: feed)
                    }
                    Task {
                        await store.loadProducts()
                        await store.updatePurchasedProducts()
                    }
                }
        }
    }
}
