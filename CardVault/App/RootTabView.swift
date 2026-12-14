import SwiftUI

struct RootTabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appLockEnabled") private var appLockEnabled = false

    @State private var isUnlocked = false
    @State private var isInBackground = false
    @State private var isAuthenticating = false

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
                        Label("还款与免息", systemImage: "calendar.badge.clock")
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
                        Label("解锁卡册", systemImage: "faceid")
                            .padding(.horizontal, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.ultraThinMaterial)
            }
        }
        .onAppear {
            if !appLockEnabled {
                isUnlocked = true
            } else {
                Task { await requestUnlock() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                isInBackground = false
                if appLockEnabled && !isUnlocked && !isAuthenticating {
                    Task { await requestUnlock() }
                }
            case .inactive:
                isInBackground = true
            case .background:
                isInBackground = true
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
