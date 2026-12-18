import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var allCards: [BankCard]
    @Query private var allReminders: [CardReminder]

    @AppStorage("appLockEnabled") private var appLockEnabled = false
    @AppStorage("repaymentReminderEnabled") private var repaymentReminderEnabled = false
    @AppStorage("repaymentReminderLeadDays") private var repaymentReminderLeadDays = 3
    @AppStorage(AutoBackupService.enabledKey) private var autoBackupEnabled = true
    @AppStorage(AutoBackupService.hourKey) private var autoBackupHour = 6
    @AppStorage(AutoBackupService.minuteKey) private var autoBackupMinute = 0

    // Export state
    @State private var showingExportSheet = false
    @State private var exportIncludeSecrets = false
    @State private var exportPassphrase = ""
    @State private var exportDocument: CardVaultBackupDocument?
    @State private var showingFileExporter = false

    // Auto backup state
    @State private var showingFolderPicker = false
    @State private var localAutoBackups: [AutoBackupRecord] = []
    @State private var externalFolderName: String? = AutoBackupService.shared.externalFolderDisplayName

    // Import state
    @State private var showingFileImporter = false
    @State private var pendingImportData: Data?
    @State private var pendingImportIsEncrypted = false
    @State private var importPassphrase = ""
    @State private var importMode: RestoreMode = .merge
    @State private var showingImportConfirm = false
    @State private var showingReplaceAllWarning = false

    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showingAlert = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("启动与后台切回需要面容 ID / 锁屏密码", isOn: $appLockEnabled)
                } header: {
                    Text("隐私与安全")
                } footer: {
                    Text("无论此开关是否开启，在卡片详情页查看/复制完整卡号与 CVV 时都会单独进行生物识别或锁屏密码验证。")
                }

                Section {
                    Toggle("开启本地还款日提醒", isOn: $repaymentReminderEnabled)
                        .onChange(of: repaymentReminderEnabled) { _, enabled in
                            Task {
                                if enabled {
                                    let granted = await RepaymentNotificationService.requestAuthorization()
                                    if !granted {
                                        repaymentReminderEnabled = false
                                        showAlert(title: "未获得通知权限", message: "请在 iPhone「设置 → 通知 → 卡册」中允许通知。")
                                        return
                                    }
                                }
                                await RepaymentNotificationService.rescheduleAll(
                                    cards: allCards,
                                    leadDays: repaymentReminderLeadDays,
                                    enabled: repaymentReminderEnabled
                                )
                            }
                        }

                    if repaymentReminderEnabled {
                        Stepper("提前 \(repaymentReminderLeadDays) 天上午 9:00 提醒", value: $repaymentReminderLeadDays, in: 0...15)
                            .onChange(of: repaymentReminderLeadDays) { _, newValue in
                                Task {
                                    await RepaymentNotificationService.rescheduleAll(
                                        cards: allCards,
                                        leadDays: newValue,
                                        enabled: repaymentReminderEnabled
                                    )
                                }
                            }
                    }
                } header: {
                    Text("本地还款提醒")
                }

                Section {
                    Toggle("开启每日自动本地备份", isOn: $autoBackupEnabled)
                        .onChange(of: autoBackupEnabled) { _, _ in
                            DailyBackgroundSyncManager.shared.scheduleNextRefresh()
                        }

                    if autoBackupEnabled {
                        DatePicker(
                            "每日备份时间",
                            selection: Binding(
                                get: {
                                    Calendar.current.date(bySettingHour: autoBackupHour, minute: autoBackupMinute, second: 0, of: Date()) ?? Date()
                                },
                                set: { newDate in
                                    let c = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                                    autoBackupHour = c.hour ?? 6
                                    autoBackupMinute = c.minute ?? 0
                                    DailyBackgroundSyncManager.shared.scheduleNextRefresh()
                                }
                            ),
                            displayedComponents: .hourAndMinute
                        )

                        if let last = AutoBackupService.shared.lastBackupDate {
                            LabeledContent("最近自动备份", value: last.formatted(date: .abbreviated, time: .shortened))
                        }

                        Button {
                            showingFolderPicker = true
                        } label: {
                            HStack {
                                Label("同步保存到外部目录（防重装丢失）", systemImage: "folder.badge.plus")
                                Spacer()
                                Text(externalFolderName ?? "未绑定")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if externalFolderName != nil {
                            Button("解绑外部备份目录", role: .destructive) {
                                AutoBackupService.shared.clearExternalFolder()
                                externalFolderName = nil
                            }
                            .font(.caption)
                        }

                        Button {
                            runManualAutoBackup()
                        } label: {
                            Label("立即执行一次本地自动备份", systemImage: "arrow.triangle.2.circlepath")
                        }

                        Button {
                            UIPasteboard.general.string = "cardvault://daily-sync"
                            showAlert(
                                title: "已复制快捷指令链接",
                                message: "打开 iPhone「快捷指令 → 自动化 → 每天 06:00 → 打开 URL」粘贴 cardvault://daily-sync，即可每天早上 6:00 准点自动备份并拉取羊毛线报。"
                            )
                        } label: {
                            Label("复制早 6:00 快捷指令链接", systemImage: "link")
                        }

                        if !localAutoBackups.isEmpty {
                            DisclosureGroup("查看已保存的本地自动备份（最近 \(localAutoBackups.count) 份）") {
                                ForEach(localAutoBackups) { item in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.fileName).font(.caption.monospaced())
                                        Text("\(item.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(ByteCountFormatter.string(fromByteCount: Int64(item.byteCount), countStyle: .file))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                } header: {
                    Text("每日定时自动备份（默认早 6:00）")
                } footer: {
                    Text("自动备份默认保存在「文件 App → 我的 iPhone → CardVault → AutoBackups」（滚动保留最近 7 份，不含明文敏感密码）；绑定外部 iCloud 目录后可防止 SideStore 重装清空沙盒。")
                }

                Section {
                    Button {
                        exportIncludeSecrets = false
                        exportPassphrase = ""
                        showingExportSheet = true
                    } label: {
                        Label("导出备份到「文件」App", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        showingFileImporter = true
                    } label: {
                        Label("从「文件」App 导入恢复", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text("手动备份与恢复")
                } footer: {
                    Text("默认导入采用智能合并模式，不会误清空未导出的 Keychain 敏感字段。")
                }

                Section("关于卡册") {
                    LabeledContent("版本", value: "1.1.0")
                    LabeledContent("隐私模式", value: "账单与卡号纯本地 · 羊毛单向只读")
                    LabeledContent("已收录卡片", value: "\(allCards.count) 张")
                    LabeledContent("已保存提醒", value: "\(allReminders.count) 条")
                }
            }
            .navigationTitle("设置")
            .fileImporter(
                isPresented: $showingFolderPicker,
                allowedContentTypes: [.folder],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        do {
                            try AutoBackupService.shared.saveExternalFolder(url: url)
                            externalFolderName = AutoBackupService.shared.externalFolderDisplayName
                            showAlert(title: "绑定成功", message: "后续每日自动备份将同步保存到「\(url.lastPathComponent)」。")
                        } catch {
                            showAlert(title: "绑定目录失败", message: error.localizedDescription)
                        }
                    }
                case .failure(let error):
                    showAlert(title: "选择目录失败", message: error.localizedDescription)
                }
            }
            .sheet(isPresented: $showingExportSheet) {
                exportConfigSheet
            }
            .sheet(isPresented: $showingImportConfirm) {
                importConfigSheet
            }
            .fileExporter(
                isPresented: $showingFileExporter,
                document: exportDocument,
                contentType: .cardVaultBackup,
                defaultFilename: "CardVault-Backup-\(Date().formatted(.iso8601.year().month().day()))"
            ) { result in
                switch result {
                case .success:
                    showAlert(title: "导出成功", message: "备份文件已保存到「文件」App。")
                case .failure(let error):
                    showAlert(title: "导出失败", message: error.localizedDescription)
                }
            }
            .onAppear {
                localAutoBackups = AutoBackupService.shared.listLocalBackups()
                externalFolderName = AutoBackupService.shared.externalFolderDisplayName
            }
            .fileImporter(
                isPresented: $showingFileImporter,
                allowedContentTypes: [.cardVaultBackup, .json, .data],
                allowsMultipleSelection: false
            ) { result in
                handlePickedImportFile(result)
            }
            .alert(alertTitle, isPresented: $showingAlert) {
                Button("好", role: .cancel) {}
            } message: {
                Text(alertMessage)
            }
        }
    }

    private var exportConfigSheet: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("备份内容", value: "\(allCards.count) 张卡 · \(allReminders.count) 条提醒")
                    Toggle("包含敏感信息（完整卡号 / CVV / 密码）", isOn: $exportIncludeSecrets)
                    SecureField(
                        exportIncludeSecrets ? "设置备份加密口令（必填）" : "可选：设置加密口令",
                        text: $exportPassphrase
                    )
                } footer: {
                    Text(exportIncludeSecrets
                         ? "包含敏感信息时将强制使用 AES-256-GCM 加密，请牢记口令。"
                         : "不勾选敏感信息时，仅导出卡片基础信息、卡面图片与消费记录。")
                }
            }
            .navigationTitle("导出备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingExportSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("生成备份") {
                        Task { await prepareExport() }
                    }
                    .disabled(exportIncludeSecrets && exportPassphrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private var importConfigSheet: some View {
        NavigationStack {
            Form {
                if pendingImportIsEncrypted {
                    Section("此备份已加密") {
                        SecureField("输入备份口令", text: $importPassphrase)
                    }
                }

                Section {
                    Picker("恢复模式", selection: $importMode) {
                        Text("智能合并（推荐，保留已有敏感信息）").tag(RestoreMode.merge)
                        Text("清空本地并完全覆盖").tag(RestoreMode.replaceAll)
                    }
                    .pickerStyle(.inline)
                } footer: {
                    Text(importMode == .replaceAll
                         ? "⚠️ 将先删除当前设备上的所有卡片、记录和 Keychain 敏感数据，再用备份覆盖。"
                         : "按卡片和记录 ID 自动去重合并；若备份不含敏感字段，则保留本机已存的卡号/CVV。")
                }
            }
            .navigationTitle("导入恢复")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingImportConfirm = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(importMode == .replaceAll ? "确认覆盖" : "开始合并") {
                        if importMode == .replaceAll {
                            showingReplaceAllWarning = true
                        } else {
                            executeImport()
                        }
                    }
                    .disabled(pendingImportIsEncrypted && importPassphrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("确认清空本地数据并完全覆盖？", isPresented: $showingReplaceAllWarning) {
                Button("取消", role: .cancel) {}
                Button("清空并覆盖", role: .destructive) {
                    executeImport()
                }
            } message: {
                Text("此操作会删除当前设备上的所有卡片、消费记录与 Keychain 敏感信息，且不可撤销。")
            }
        }
    }

    @MainActor
    private func prepareExport() async {
        if exportIncludeSecrets {
            let ok = await BiometricAuthService.shared.authenticate(reason: "验证身份以导出包含敏感卡号与安全码的加密备份")
            guard ok else { return }
        }
        do {
            try? modelContext.save()
            let freshCards = (try? modelContext.fetch(FetchDescriptor<BankCard>())) ?? allCards
            let freshReminders = (try? modelContext.fetch(FetchDescriptor<CardReminder>())) ?? allReminders
            let data = try BackupService.exportBackup(
                cards: freshCards,
                reminders: freshReminders,
                includeSecrets: exportIncludeSecrets,
                passphrase: exportPassphrase.isEmpty ? nil : exportPassphrase
            )
            exportDocument = CardVaultBackupDocument(data: data)
            showingExportSheet = false
            showingFileExporter = true
        } catch {
            showAlert(title: "生成备份失败", message: error.localizedDescription)
        }
    }

    private func handlePickedImportFile(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            showAlert(title: "读取文件失败", message: error.localizedDescription)
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                pendingImportIsEncrypted = try BackupService.isBackupEncrypted(data: data)
                pendingImportData = data
                importPassphrase = ""
                importMode = .merge
                showingImportConfirm = true
            } catch {
                showAlert(title: "备份文件无效", message: error.localizedDescription)
            }
        }
    }

    @MainActor
    private func executeImport() {
        guard let data = pendingImportData else { return }
        do {
            let payload = try BackupService.decodeBackup(
                data: data,
                passphrase: pendingImportIsEncrypted ? importPassphrase : nil
            )
            let summary = try BackupService.applyRestore(
                payload: payload,
                mode: importMode,
                context: modelContext
            )
            let latestCards = (try? modelContext.fetch(FetchDescriptor<BankCard>())) ?? []
            let latestReminders = (try? modelContext.fetch(FetchDescriptor<CardReminder>())) ?? []
            Task {
                await RepaymentNotificationService.rescheduleFromDefaults(cards: latestCards)
                await RepaymentNotificationService.reschedulePerkReminders(latestReminders)
            }
            showingImportConfirm = false
            showAlert(
                title: "恢复成功",
                message: "已导入 \(summary.cardsImported) 张卡片、\(summary.recordsImported) 条消费记录、\(summary.remindersImported) 条提醒。"
            )
        } catch {
            showAlert(title: "恢复失败", message: error.localizedDescription)
        }
    }

    private func runManualAutoBackup() {
        do {
            try? modelContext.save()
            let freshCards = (try? modelContext.fetch(FetchDescriptor<BankCard>())) ?? allCards
            let freshReminders = (try? modelContext.fetch(FetchDescriptor<CardReminder>())) ?? allReminders
            if let url = try AutoBackupService.shared.performBackupIfNeeded(cards: freshCards, reminders: freshReminders, force: true) {
                localAutoBackups = AutoBackupService.shared.listLocalBackups()
                showAlert(
                    title: "自动备份成功",
                    message: "已保存到本地 AutoBackups/\(url.lastPathComponent)（含 \(freshCards.count) 张卡、\(freshReminders.count) 条提醒）。"
                )
            } else {
                showAlert(title: "暂无需备份", message: "请先在「卡册」中添加至少一张卡片或提醒。")
            }
        } catch {
            showAlert(title: "自动备份失败", message: error.localizedDescription)
        }
    }

    private func showAlert(title: String, message: String) {
        alertTitle = title
        alertMessage = message
        showingAlert = true
    }
}
