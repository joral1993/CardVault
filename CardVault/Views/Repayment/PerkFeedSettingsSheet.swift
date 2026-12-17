import SwiftUI
import UIKit

struct PerkFeedSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage(PerkFeedService.feedEnabledKey) private var autoSyncEnabled = true
    @AppStorage(PerkFeedService.preferredCitiesKey) private var preferredCitiesText = ""

    @State private var sources: [PerkFeedSource] = []
    @State private var newName = ""
    @State private var newURL = ""
    @State private var newKind: PerkFeedSourceKind = .rss
    @State private var copiedHint = false

    let onSaved: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("启用每日自动拉取羊毛线报", isOn: $autoSyncEnabled)
                    TextField("关注城市（逗号分隔，如：苏州,长沙,昆明）", text: $preferredCitiesText)
                } header: {
                    Text("拉取与城市专区偏好")
                } footer: {
                    Text("拉取仅为单向只读 GET 请求，绝不上传你的卡号、账单或城市；所有银行卡匹配与城市过滤均在手机本地完成。")
                }

                Section {
                    ForEach($sources) { $source in
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle(source.name, isOn: $source.isEnabled)
                                .font(.subheadline.bold())
                            Text("\(source.kind.displayName) · \(source.urlString)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .onDelete { offsets in
                        sources.remove(atOffsets: offsets)
                    }

                    Button("恢复默认订阅源（含小红书 / 飞客 / 值得买）") {
                        sources = PerkFeedService.defaultSources
                    }
                    .font(.caption)
                } header: {
                    Text("已配置的订阅源（支持 JSON / RSS）")
                } footer: {
                    Text("小红书、飞客、什么值得买通过公开 RSSHub 节点自动容错拉取；如遇公共节点限流，仍会自动展示每日精选与最近缓存，也可在下方填入你自建的 RSSHub 链接。")
                }

                Section("新增自定义订阅源（如 RSSHub / 值得买 / 飞客 RSS）") {
                    TextField("名称（如：飞客茶馆信用卡）", text: $newName)
                    TextField("订阅 URL（https://...）", text: $newURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("格式", selection: $newKind) {
                        ForEach(PerkFeedSourceKind.allCases) { k in
                            Text(k.displayName).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)

                    Button("添加订阅源") {
                        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                        let url = newURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty, url.hasPrefix("http") else { return }
                        sources.append(
                            PerkFeedSource(
                                id: "custom_\(UUID().uuidString.prefix(8))",
                                name: name,
                                urlString: url,
                                kind: newKind,
                                isEnabled: true
                            )
                        )
                        newName = ""
                        newURL = ""
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !newURL.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("http"))
                }

                Section {
                    Button {
                        UIPasteboard.general.string = "cardvault://daily-sync"
                        copiedHint = true
                    } label: {
                        Label(copiedHint ? "已复制：cardvault://daily-sync" : "复制快捷指令自动化链接", systemImage: "doc.on.doc")
                    }
                } header: {
                    Text("iOS 快捷指令准点自动化")
                } footer: {
                    Text("在 iPhone「快捷指令 → 自动化 → 特定时间（如每天 06:00）→ 打开 URL」填入 cardvault://daily-sync，即可每天准点自动备份 + 拉取最新羊毛线报。")
                }
            }
            .navigationTitle("羊毛订阅与偏好")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        PerkFeedService.shared.saveSources(sources)
                        DailyBackgroundSyncManager.shared.scheduleNextRefresh()
                        onSaved()
                        dismiss()
                    }
                }
            }
            .onAppear {
                sources = PerkFeedService.shared.loadSources()
            }
        }
    }
}
