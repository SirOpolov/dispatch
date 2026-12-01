import GlassUI
import SwiftUI
import UserNotifications

/// The orange of Dispatch, readable as text in light and dark mode.
let dispatchOrange = Shade(light: "#D96621", dark: "#FFAD66")

/// The look of Dispatch: the orange accent people may swap for a swatch or a colour of their own.
let brand = Brand(name: "Dispatch", accent: dispatchOrange, accentPolicy: .selectable([dispatchOrange] + accentSwatches))

@main
struct DispatchApp: App {
    @State private var store = Store()
    @State private var icons = Icons()

    var body: some Scene {
        let model = store
        WindowGroup {
            RootView()
                .environment(model)
                .environment(icons)
                .glassApp(brand)
        }
        .backgroundTask(.appRefresh(refreshTask)) {
            scheduleRefresh()
            await model.backgroundSync()
        }
    }
}

struct RootView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var phase
    @AppStorage("interval") private var interval = 60
    @State private var adding = false

    var body: some View {
        @Bindable var model = store
        Group {
            if store.accounts.isEmpty {
                welcome
            } else {
                MailboxView()
            }
        }
        .toast($model.toast)
        .sensoryFeedback(.error, trigger: store.failed)
        .sheet(isPresented: $adding) {
            NavigationStack {
                AccountForm()
            }
        }
        .task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        }
        .task(id: store.scope) {
            while !Task.isCancelled {
                await store.sync()
                try? await Task.sleep(for: .seconds(interval))
            }
        }
        .onChange(of: phase) {
            if phase == .active {
                Task {
                    await store.sync()
                }
            }
            if phase == .background {
                scheduleRefresh()
            }
        }
    }

    private var welcome: some View {
        VStack(spacing: 20) {
            Image(systemName: "envelope.fill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
            Text(verbatim: "Dispatch")
                .font(.largeTitle.bold())
            ProminentButton("Add Account", systemImage: "plus") {
                adding = true
            }
        }
    }
}
