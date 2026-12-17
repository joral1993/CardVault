import Foundation

struct AutoBackupRecord: Identifiable, Equatable {
    let id: String
    let fileName: String
    let url: URL
    let createdAt: Date
    let byteCount: Int
}

final class AutoBackupService {
    static let shared = AutoBackupService()

    static let enabledKey = "autoBackupEnabled"
    static let hourKey = "autoBackupHour"
    static let minuteKey = "autoBackupMinute"
    static let lastBackupDayKey = "autoBackupLastDayKey"
    static let lastBackupTimestampKey = "autoBackupLastTimestamp"
    static let externalFolderBookmarkKey = "autoBackupExternalFolderBookmark"
    static let externalFolderNameKey = "autoBackupExternalFolderName"

    private let backupDirURL: URL
    private let defaults: UserDefaults
    private let maxRetainedFiles: Int

    init(baseDirectory: URL? = nil, defaults: UserDefaults = .standard, maxRetainedFiles: Int = 7) {
        let docs = baseDirectory
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.backupDirURL = docs.appendingPathComponent("AutoBackups", isDirectory: true)
        self.defaults = defaults
        self.maxRetainedFiles = max(1, maxRetainedFiles)
        try? FileManager.default.createDirectory(at: backupDirURL, withIntermediateDirectories: true)
    }

    var isEnabled: Bool {
        get { defaults.bool(forKey: Self.enabledKey) }
        set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    var scheduledHour: Int {
        get {
            if defaults.object(forKey: Self.hourKey) == nil { return 6 }
            return min(max(defaults.integer(forKey: Self.hourKey), 0), 23)
        }
        set { defaults.set(min(max(newValue, 0), 23), forKey: Self.hourKey) }
    }

    var scheduledMinute: Int {
        get { min(max(defaults.integer(forKey: Self.minuteKey), 0), 59) }
        set { defaults.set(min(max(newValue, 0), 59), forKey: Self.minuteKey) }
    }

    var lastBackupDate: Date? {
        let ts = defaults.double(forKey: Self.lastBackupTimestampKey)
        return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
    }

    var externalFolderDisplayName: String? {
        defaults.string(forKey: Self.externalFolderNameKey)
    }

    func saveExternalFolder(url: URL) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        defaults.set(bookmark, forKey: Self.externalFolderBookmarkKey)
        defaults.set(url.lastPathComponent, forKey: Self.externalFolderNameKey)
    }

    func clearExternalFolder() {
        defaults.removeObject(forKey: Self.externalFolderBookmarkKey)
        defaults.removeObject(forKey: Self.externalFolderNameKey)
    }

    func shouldRunBackup(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard isEnabled else { return false }
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let currentMins = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let targetMins = scheduledHour * 60 + scheduledMinute
        guard currentMins >= targetMins else { return false }

        let todayKey = Self.dayKey(for: now, calendar: calendar)
        return defaults.string(forKey: Self.lastBackupDayKey) != todayKey
    }

    @discardableResult
    func performBackupIfNeeded(
        cards: [BankCard],
        reminders: [CardReminder] = [],
        force: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current,
        secretStore: SecretStoring = KeychainSecretStore.shared,
        faceStorage: CardFaceStorage = CardFaceStorage.shared
    ) throws -> URL? {
        guard force || shouldRunBackup(now: now, calendar: calendar) else {
            return nil
        }
        guard !cards.isEmpty || !reminders.isEmpty else {
            return nil
        }

        try FileManager.default.createDirectory(at: backupDirURL, withIntermediateDirectories: true)
        let data = try BackupService.exportBackup(
            cards: cards,
            reminders: reminders,
            includeSecrets: false,
            passphrase: nil,
            secretStore: secretStore,
            faceStorage: faceStorage
        )

        let dayStr = Self.dayKey(for: now, calendar: calendar)
        let fileName = "CardVault-Auto-\(dayStr).cardvault"
        let localURL = backupDirURL.appendingPathComponent(fileName)
        try data.write(to: localURL, options: .atomic)

        pruneOldBackups(in: backupDirURL)
        mirrorToExternalFolderIfConfigured(data: data, fileName: fileName)

        defaults.set(dayStr, forKey: Self.lastBackupDayKey)
        defaults.set(now.timeIntervalSince1970, forKey: Self.lastBackupTimestampKey)
        return localURL
    }

    func listLocalBackups() -> [AutoBackupRecord] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: backupDirURL,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return urls
            .filter { $0.pathExtension == "cardvault" }
            .compactMap { url in
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                return AutoBackupRecord(
                    id: url.lastPathComponent,
                    fileName: url.lastPathComponent,
                    url: url,
                    createdAt: values?.contentModificationDate ?? Date.distantPast,
                    byteCount: values?.fileSize ?? 0
                )
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private func pruneOldBackups(in directory: URL) {
        let records = listLocalBackups()
        guard records.count > maxRetainedFiles else { return }
        for old in records.dropFirst(maxRetainedFiles) {
            try? FileManager.default.removeItem(at: old.url)
        }
    }

    private func mirrorToExternalFolderIfConfigured(data: Data, fileName: String) {
        guard let bookmark = defaults.data(forKey: Self.externalFolderBookmarkKey) else { return }
        var isStale = false
        guard let folderURL = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale) else {
            return
        }
        let accessed = folderURL.startAccessingSecurityScopedResource()
        defer { if accessed { folderURL.stopAccessingSecurityScopedResource() } }
        let targetURL = folderURL.appendingPathComponent(fileName)
        try? data.write(to: targetURL, options: .atomic)
    }

    static func nextScheduledDate(hour: Int, minute: Int, from now: Date = Date(), calendar: Calendar = .current) -> Date {
        var comps = calendar.dateComponents([.year, .month, .day], from: now)
        comps.hour = min(max(hour, 0), 23)
        comps.minute = min(max(minute, 0), 59)
        comps.second = 0
        let todayTarget = calendar.date(from: comps) ?? now
        if todayTarget > now {
            return todayTarget
        }
        return calendar.date(byAdding: .day, value: 1, to: todayTarget) ?? now.addingTimeInterval(3600 * 24)
    }

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }
}
