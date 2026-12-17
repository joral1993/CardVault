import SwiftData
import SwiftUI

struct RootTabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @AppStorage("appLockEnabled") private var appLockEnabled = false

    @State private var isUnlocked = false
    @State private var isInBackground = false
    @State private var isAuthenticating = false
    @State private var syncBannerText: String?

    var body: some View {
        ZStack {
            TabView {
                CardVaultView()
                    .tabItem {
                        Label("卡册", systemImage: "creditcard.fill")
                    }

                StatsView()
                    .tabItem {
                        Label("统计", systemImage: "chart.bar.fill")
                    }

                RepaymentView()
                    .tabItem {
                        Label("提醒与羊毛", systemImage: "bell.badge.fill")
                    }

                SettingsView()
                    .tabItem {
                        Label("设置", systemImage: "gearshape.fill")
                    }
            }
            .blur(radius: shouldShowLockOverlay || isInBackground ? 18 : 0)

            if shouldShowLockOverlay {
                VStack(spacing: 20) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(Color.accentColor)
                    Text("卡册已锁定")
                        .font(.title2.bold())
                    Text("请使用面容 ID 或设备密码解锁查看卡片与消费数据")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Button {
                        Task { await requestUnlock() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "faceid")
                            Text("解锁卡册")
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.ultraThinMaterial)
            }
            if let banner = syncBannerText {
                VStack {
                    Text(banner)
                        .font(.footnote.bold())
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 12)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onAppear {
            if !appLockEnabled {
                isUnlocked = true
            } else {
                Task { await requestUnlock() }
            }
            Task { await runScheduledTasksIfNeeded(forceBackup: false, forceFeedSync: false) }
        }
        .onOpenURL { url in
            guard url.scheme?.lowercased() == "cardvault" else { return }
            let host = (url.host ?? "").lowercased()
            Task {
                switch host {
                case "auto-backup":
                    await runScheduledTasksIfNeeded(forceBackup: true, forceFeedSync: false, showBanner: true)
                case "sync-perks":
                    await runScheduledTasksIfNeeded(forceBackup: false, forceFeedSync: true, showBanner: true)
                default:
                    await runScheduledTasksIfNeeded(forceBackup: true, forceFeedSync: true, showBanner: true)
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                isInBackground = false
                if appLockEnabled && !isUnlocked && !isAuthenticating {
                    Task { await requestUnlock() }
                }
                Task { await runScheduledTasksIfNeeded(forceBackup: false, forceFeedSync: false) }
            case .inactive:
                isInBackground = true
            case .background:
                isInBackground = true
                DailyBackgroundSyncManager.shared.scheduleNextRefresh()
                if appLockEnabled {
                    isUnlocked = false
                }
            @unknown default:
                break
            }
        }
    }

    private var shouldShowLockOverlay: Bool {
        appLockEnabled && !isUnlocked
    }

    @MainActor
    private func runScheduledTasksIfNeeded(forceBackup: Bool, forceFeedSync: Bool, showBanner: Bool = false) async {
        let cards = (try? modelContext.fetch(FetchDescriptor<BankCard>())) ?? []
        let reminders = (try? modelContext.fetch(FetchDescriptor<CardReminder>())) ?? []
        let result = await DailyBackgroundSyncManager.shared.runDailyTasks(
            cards: cards,
            reminders: reminders,
            forceBackup: forceBackup,
            forceFeedSync: forceFeedSync
        )
        if showBanner {
            var parts: [String] = []
            if result.didBackup { parts.append("已完成本地备份") }
            if let feed = result.feedResult { parts.append("已同步 \(feed.totalItems) 条线报") }
            let msg = parts.isEmpty ? "同步完成" : parts.joined(separator: " · ")
            withAnimation { syncBannerText = msg }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            withAnimation { syncBannerText = nil }
        }
    }

    private func requestUnlock() async {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let ok = await BiometricAuthService.shared.authenticate(reason: "解锁卡册")
        if ok {
            isUnlocked = true
        }
    }
}
