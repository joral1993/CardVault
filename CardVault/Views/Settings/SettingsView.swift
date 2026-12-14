import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var allCards: [BankCard]

    @AppStorage("appLockEnabled") private var appLockEnabled = false
    @AppStorage("repaymentReminderEnabled") private var repaymentReminderEnabled = false
    @AppStorage("repaymentReminderLeadDays") private var repaymentReminderLeadDays = 3

    // Export state
    @State private var showingExportSheet = false
    @State private var exportIncludeSecrets = false
    @State private var exportPassphrase = ""
    @State private var exportDocument: CardVaultBackupDocument?
    @State private var showingFileExporter = false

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
                    Text("数据备份（防 SideStore 重装丢数据）")
                } footer: {
                    Text("建议定期将 .cardvault 备份文件导出到 iPhone「文件」或 iCloud 云盘。默认导入采用智能合并模式，不会误清空未导出的 Keychain 敏感字段。")
                }

                Section("关于卡册") {
                    LabeledContent("版本", value: "1.0.0")
                    LabeledContent("网络权限", value: "100% 纯离线 · 零联网")
                    LabeledContent("已收录卡片", value: "\(allCards.count) 张")
                }
            }
            .navigationTitle("设置")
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
            .fileImporter(
                isPresented: $showingFileImporter,
                allowedContentTypes: [.json, .data],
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
            let data = try BackupService.exportBackup(
                cards: allCards,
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
            Task { await RepaymentNotificationService.rescheduleFromDefaults(cards: latestCards) }
            showingImportConfirm = false
            showAlert(
                title: "恢复成功",
                message: "已导入 \(summary.cardsImported) 张卡片、\(summary.recordsImported) 条消费记录。"
            )
        } catch {
            showAlert(title: "恢复失败", message: error.localizedDescription)
        }
    }

    private func showAlert(title: String, message: String) {
        alertTitle = title
        alertMessage = message
        showingAlert = true
    }
}
