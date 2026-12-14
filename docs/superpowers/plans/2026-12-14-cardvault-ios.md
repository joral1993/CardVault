# CardVault iOS Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build `CardVault`, a 100% offline, zero-dependency SwiftUI iOS 17+ personal bank/credit card collection, offline Vision OCR screenshot spending intake, and monthly per-card statistics app, packaged into an unsigned `.ipa` via XcodeGen + GitHub Actions (`macos-latest`) for SideStore sideloading.

**Architecture:** Single-target SwiftUI + SwiftData app with sensitive fields (`fullCardNumber`, `cvv`, `pinOrSecretNote`) isolated in iOS Keychain, custom card face images stored compressed in `Documents/CardFaces/`, pure-Swift testable domain engines (`CreditCardCycleEngine`, `ScreenshotBillParser`, `SpendingStatsEngine`, `BackupCryptoCodec`), and a GitHub Actions macOS CI workflow that builds, runs `XCTest` on iOS Simulator, and packages an unsigned `CardVault.ipa`.

**Tech Stack:** Swift 5.9+, SwiftUI, SwiftData, Vision (`VNRecognizeTextRequest`), PhotosUI (`PhotosPicker`), LocalAuthentication, Security (Keychain), UserNotifications, Charts, CryptoKit, XcodeGen (`project.yml`), GitHub Actions (`macos-latest`).

**Spec:** `docs/superpowers/specs/2026-12-14-cardvault-ios-design.md`

## Global Constraints

- Deployment target: `iOS 17.0+`, single app target (1 App ID only; no Share Extension, no Widget, no App Groups).
- Zero third-party SPM/CocoaPods dependencies; Apple native frameworks only.
- Zero network requests; 100% offline. No paid Apple Developer entitlements (no iCloud CloudKit, Push Notifications, Apple Pay, Keychain Sharing Group).
- Sensitive fields (`fullCardNumber`, `cvv`, `pinOrSecretNote`) must never be stored in SwiftData; stored only in Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`).
- Build output: unsigned `CardVault.ipa` built via `xcodebuild CODE_SIGNING_ALLOWED=NO` in GitHub Actions (`macos-latest`).

## Review Focus

- **Cross-year & month-end billing/due dates:** Billing day 28–31 or due day in next month across Feb 28/29 and Dec→Jan must never crash or produce negative interest-free days.
- **Noisy Chinese bill screenshots:** OCR lines containing balances/limits (`可用额度 50,000.00`, `余额 1,234.56`), status bar times (`15:09`), or card tails (`尾号8848`) must not be parsed as spending transactions.
- **Duplicate screenshot imports:** Re-importing an overlapping long screenshot must flag matching `(card, same calendar day, same amount)` records as potential duplicates and uncheck them by default.
- **Backup restore without secrets:** Importing a `.cardvault` backup exported *without* sensitive fields in default merge mode must preserve existing local Keychain secrets for matching card UUIDs.
- **Archived cards (`isArchived == true`):** Must stay excluded from main Card Vault list, repayment reminders, interest-free ranking, and OCR card auto-matching, while still appearing in historical monthly spending stats.

---

## File Structure

- `project.yml` — XcodeGen spec defining `CardVault` iOS app target + `CardVaultTests` unit test target.
- `.github/workflows/build-ipa.yml` — GitHub Actions macOS CI: install XcodeGen, generate `.xcodeproj`, run `xcodebuild test` on iOS Simulator, build unsigned Release `.app` and package `CardVault.ipa` as Artifact (and Release on tag).
- `.gitignore` & `README.md` — Standard ignores + concise SideStore installation & GitHub Actions verification guide.
- `CardVault/App/CardVaultApp.swift` & `RootTabView.swift` — App entry, `ModelContainer`, 4-Tab navigation, app-level Face ID lock overlay (`scenePhase` blur + `deviceOwnerAuthentication`).
- `CardVault/Models/CardModels.swift` — SwiftData `@Model` types (`BankCard`, `SpendingRecord`) and enums (`CardType`, `CardNetwork`, `SpendingCategory`, `EntrySource`).
- `CardVault/Models/BankPresets.swift` — Built-in presets for 20+ major Chinese banks (name, gradient colors, badge style) + card face aspect ratio (`1.586:1`).
- `CardVault/Services/KeychainSecretStore.swift` — Keychain CRUD for `CardSecretPayload` + `BiometricAuthService` (`LAPolicy.deviceOwnerAuthentication`).
- `CardVault/Services/CardFaceStorage.swift` — Crop/compress (`1.586:1`, <=500KB JPEG) & load/delete custom card face images in `Documents/CardFaces/`.
- `CardVault/Services/CreditCardCycleEngine.swift` — Pure-Swift interest-free period calculator, next due date / countdown, billing cycle date range, and annual-fee swipe progress calculator.
- `CardVault/Services/ScreenshotBillParser.swift` — Pure-Swift layout-aware OCR line grouping & Chinese bank/UnionPay/WeChat/Alipay transaction parser + duplicate detector, plus `VisionOCRService` wrapper around `VNRecognizeTextRequest`.
- `CardVault/Services/SpendingStatsEngine.swift` — Pure-Swift monthly/billing-cycle aggregation (by card, by bank, 6-month trend, refund deduction, summary + itemized summation).
- `CardVault/Services/RepaymentNotificationService.swift` — `UNUserNotificationCenter` local monthly reminder scheduler (excludes archived cards).
- `CardVault/Services/BackupService.swift` — `.cardvault` JSON + optional `CryptoKit.AES.GCM` encrypted export/import with smart UUID merge & full-replace modes.
- `CardVault/Views/Cards/` — `CardVaultView.swift`, `CardFaceView.swift`, `CardFormView.swift`, `CardDetailView.swift`.
- `CardVault/Views/OCR/` — `ScreenshotImportView.swift`, `ManualRecordSheet.swift`.
- `CardVault/Views/Stats/` — `StatsView.swift`, `CardMonthlyDetailView.swift`.
- `CardVault/Views/Repayment/` — `RepaymentView.swift`.
- `CardVault/Views/Settings/` — `SettingsView.swift`.
- `CardVaultTests/` — `CreditCardCycleEngineTests.swift`, `ScreenshotBillParserTests.swift`, `SpendingStatsEngineTests.swift`, `BackupServiceTests.swift`.

---

### Task 1: Project Scaffolding, XcodeGen Spec & GitHub Actions CI

**Files:**
- Create: `project.yml`
- Create: `.github/workflows/build-ipa.yml`
- Create: `.gitignore`
- Create: `CardVault/Resources/Info.plist`
- Create: `CardVault/Resources/Assets.xcassets/Contents.json`
- Create: `CardVault/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json`
- Create: `CardVault/Resources/Assets.xcassets/AccentColor.colorset/Contents.json`

**Interfaces:**
- Produces: XcodeGen project with targets `CardVault` (`iOS 17.0`, `com.personal.cardvault`, no paid entitlements) and `CardVaultTests`, plus GitHub Actions workflow producing `CardVault.ipa`.

- [ ] **Step 1: Initialize git repo and create `.gitignore`**
  Ignore `.build/`, `*.xcodeproj/`, `DerivedData/`, `*.ipa`, `.DS_Store`.
- [ ] **Step 2: Create `project.yml` for XcodeGen**
  Define `CardVault` app target (`IPHONEOS_DEPLOYMENT_TARGET: "17.0"`, `SWIFT_VERSION: "5.9"`, `CODE_SIGNING_ALLOWED: "NO"`, `NSFaceIDUsageDescription`, `NSPhotoLibraryUsageDescription`) and `CardVaultTests` unit test bundle target.
- [ ] **Step 3: Create `Info.plist` and minimal `Assets.xcassets`**
  Include Chinese usage descriptions for Face ID and Photo Library, `UIApplicationSupportsIndirectInputEvents`, and default `AppIcon` / `AccentColor` entries.
- [ ] **Step 4: Create `.github/workflows/build-ipa.yml`**
  On `push` / `workflow_dispatch` / tag `v*`: checkout on `macos-latest`, `brew install xcodegen`, `xcodegen generate`, run `xcodebuild test` on iPhone Simulator, run `xcodebuild build -configuration Release -sdk iphoneos CODE_SIGNING_ALLOWED=NO`, zip `Payload/CardVault.app` into `CardVault.ipa`, upload artifact (and create GitHub Release when pushed tag matches `v*`).
- [ ] **Step 5: Validate YAML syntax and commit**
  Run local YAML / structure check, then `git add` & `git commit -m "chore: scaffold XcodeGen project and macOS IPA CI workflow"`.

---

### Task 2: Data Models, Bank Presets, Keychain & Card Face Storage

**Files:**
- Create: `CardVault/Models/CardModels.swift`
- Create: `CardVault/Models/BankPresets.swift`
- Create: `CardVault/Services/KeychainSecretStore.swift`
- Create: `CardVault/Services/CardFaceStorage.swift`

**Interfaces:**
- Produces:
  - `@Model final class BankCard` (all fields from Spec 5.2 including `expiryDisplay`, `openingBranch`, `creditLimit`, `temporaryLimit`, `temporaryLimitExpiry`, `billingDay`, `dueDay`, `dueDaysAfterBilling`, `annualFeeAmount`, `annualFeeTargetSwipes`, `annualFeeCycleStartMonth`, `themePresetId`, `customImageFilename`, `isArchived`, `records`)
  - `@Model final class SpendingRecord` (`id`, `card`, `amount`, `date`, `merchant`, `category`, `entrySource`, `swipeCount`, `isRefund`, `notes`, `createdAt`)
  - `struct CardSecretPayload: Codable, Equatable` (`fullCardNumber`, `cvv`, `pinOrSecretNote`)
  - `protocol SecretStoring` + `final class KeychainSecretStore: SecretStoring` (`save(_:for:)`, `load(for:)`, `delete(for:)`)
  - `final class BiometricAuthService` (`authenticate(reason:) async -> Bool` using `LAPolicy.deviceOwnerAuthentication`)
  - `struct BankPreset` + `BankPresets.all` (20+ Chinese banks) + `BankPresets.preset(for:)`
  - `final class CardFaceStorage` (`saveCroppedImage(_:for:) throws -> String`, `loadImage(filename:) -> UIImage?`, `deleteImage(filename:)`, `loadImageData(filename:) -> Data?`, `saveRawImageData(_:filename:) throws`)

- [ ] **Step 1: Implement `CardModels.swift` and `BankPresets.swift`**
  Define SwiftData models, Codable enums with Chinese display names, and 20+ Chinese bank gradient presets.
- [ ] **Step 2: Implement `KeychainSecretStore.swift` and `CardFaceStorage.swift`**
  Implement `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` Keychain wrapper, `BiometricAuthService`, and `1.586:1` center-crop + JPEG compression (`<= 500KB`) image storage under `Documents/CardFaces/`.
- [ ] **Step 3: Commit**
  `git add` & `git commit -m "feat: add SwiftData models, bank presets, Keychain store, and card face storage"`.

---

### Task 3: Pure-Swift Core Engines & Unit Tests (`CreditCardCycleEngine`, `SpendingStatsEngine`)

**Files:**
- Create: `CardVault/Services/CreditCardCycleEngine.swift`
- Create: `CardVault/Services/SpendingStatsEngine.swift`
- Test: `CardVaultTests/CreditCardCycleEngineTests.swift`
- Test: `CardVaultTests/SpendingStatsEngineTests.swift`

**Interfaces:**
- Consumes: `BankCard`, `SpendingRecord` from Task 2.
- Produces:
  - `struct CreditCardCycleEngine`:
    - `static func interestFreeDays(billingDay: Int, dueDay: Int?, dueDaysAfterBilling: Int?, on today: Date, calendar: Calendar) -> Int`
    - `static func nextDueDate(billingDay: Int, dueDay: Int?, dueDaysAfterBilling: Int?, from today: Date, calendar: Calendar) -> Date?`
    - `static func billingCycleRange(billingDay: Int, containing date: Date, calendar: Calendar) -> DateInterval`
    - `static func annualFeeSwipeProgress(records: [SpendingRecord], cycleStartMonth: Int, targetSwipes: Int, on today: Date, calendar: Calendar) -> (completed: Int, target: Int)`
  - `struct SpendingStatsEngine`:
    - `static func monthlyCardTotals(cards: [BankCard], records: [SpendingRecord], year: Int, month: Int, calendar: Calendar) -> [CardSpendingSummary]`
    - `static func monthlyBankTotals(cardTotals: [CardSpendingSummary]) -> [BankSpendingSummary]`
    - `static func sixMonthTrend(records: [SpendingRecord], endingYear: Int, endingMonth: Int, calendar: Calendar) -> [MonthlyTrendPoint]`
    - `static func cycleTotal(records: [SpendingRecord], in interval: DateInterval) -> Decimal`

- [ ] **Step 1: Write unit tests in `CreditCardCycleEngineTests.swift` and `SpendingStatsEngineTests.swift`**
  Cover Review Focus cases: Feb 28/29 & Dec→Jan billing/due transitions, `dueDaysAfterBilling` vs fixed `dueDay`, refunds deducting from totals and contributing `0` swipes, `monthlySummary` adding to itemized records and honoring custom `swipeCount`, and archived cards included in historical monthly stats.
- [ ] **Step 2: Implement `CreditCardCycleEngine.swift` and `SpendingStatsEngine.swift`**
  Implement pure date-safe calculations (clamping day to month's max day) and aggregation structs.
- [ ] **Step 3: Commit**
  `git add` & `git commit -m "feat: implement credit card cycle engine, spending stats engine, and tests"`.

---

### Task 4: Offline Vision OCR & Chinese Bill Screenshot Parser + Unit Tests

**Files:**
- Create: `CardVault/Services/ScreenshotBillParser.swift`
- Create: `CardVault/Services/VisionOCRService.swift`
- Test: `CardVaultTests/ScreenshotBillParserTests.swift`

**Interfaces:**
- Consumes: `BankCard`, `SpendingRecord`, `SpendingCategory` from Task 2.
- Produces:
  - `struct OCRTextBlock: Equatable` (`text: String`, `minX: Double`, `midY: Double`)
  - `struct ParsedTransactionDraft: Identifiable, Equatable` (`id`, `amount`, `date`, `merchant`, `category`, `isRefund`, `suggestedCardId`, `isPossibleDuplicate`, `isSelected`)
  - `struct ScreenshotBillParser`:
    - `static func parse(blocks: [OCRTextBlock], cards: [BankCard], existingRecords: [SpendingRecord], referenceDate: Date, calendar: Calendar) -> [ParsedTransactionDraft]`
  - `final class VisionOCRService`:
    - `static func recognizeTextBlocks(from image: UIImage) async throws -> [OCRTextBlock]`

- [ ] **Step 1: Write unit tests in `ScreenshotBillParserTests.swift`**
  Cover Review Focus cases: WeChat/Alipay/UnionPay/CMB/ICBC multi-row layouts (`midY` grouping), filtering out noise (`可用额度 50,000.00`, `余额 1,234.56`, `15:09`, `尾号8848`), refund detection (`+` / `退款`), auto-matching non-archived card by bank name or last 4 digits (excluding archived cards), and duplicate flagging `(card, same day, same amount)` with `isSelected == false`.
- [ ] **Step 2: Implement `ScreenshotBillParser.swift` and `VisionOCRService.swift`**
  Implement layout-aware `midY` clustering, Chinese keyword noise filter, regex date/amount extraction, card matcher, duplicate detector, and `VNRecognizeTextRequest` (`zh-Hans`, `en-US`, `.accurate`).
- [ ] **Step 3: Commit**
  `git add` & `git commit -m "feat: add offline Vision OCR service, Chinese bill parser, and tests"`.

---

### Task 5: Encrypted `.cardvault` Backup Service & Local Repayment Notifications + Unit Tests

**Files:**
- Create: `CardVault/Services/BackupService.swift`
- Create: `CardVault/Services/RepaymentNotificationService.swift`
- Test: `CardVaultTests/BackupServiceTests.swift`

**Interfaces:**
- Consumes: `BankCard`, `SpendingRecord`, `SecretStoring`, `CardFaceStorage`, `CreditCardCycleEngine`.
- Produces:
  - `enum RestoreMode { case merge, replaceAll }`
  - `struct BackupEnvelope: Codable` (plain or `AES.GCM` encrypted with PBKDF2/SHA256-derived key)
  - `final class BackupService`:
    - `static func exportBackup(cards: [BankCard], includeSecrets: Bool, passphrase: String?, secretStore: SecretStoring, faceStorage: CardFaceStorage) throws -> Data`
    - `static func decodeBackup(data: Data, passphrase: String?) throws -> BackupPayload`
    - `static func applyRestore(payload: BackupPayload, mode: RestoreMode, context: ModelContext, secretStore: SecretStoring, faceStorage: CardFaceStorage) throws -> RestoreSummary`
  - `final class RepaymentNotificationService`:
    - `static func requestAuthorization() async -> Bool`
    - `static func rescheduleAll(cards: [BankCard], leadDays: Int, enabled: Bool) async`

- [ ] **Step 1: Write unit tests in `BackupServiceTests.swift`**
  Cover encrypted round-trip (wrong passphrase fails cleanly), plain export excludes secrets, and Review Focus case: importing a secretless backup in `.merge` mode preserves existing local Keychain secrets for matching card UUIDs while `.replaceAll` replaces local data.
- [ ] **Step 2: Implement `BackupService.swift` and `RepaymentNotificationService.swift`**
  Use `CryptoKit.AES.GCM` + `SHA256` iterated key derivation with random salt & nonce; schedule monthly `UNCalendarNotificationTrigger` only for active (`!isArchived`) credit cards with due dates.
- [ ] **Step 3: Commit**
  `git add` & `git commit -m "feat: add encrypted backup service, local notifications, and tests"`.

---

### Task 6: SwiftUI Views — Card Vault, Card Face, Card Form & Card Detail

**Files:**
- Create: `CardVault/Views/Cards/CardFaceView.swift`
- Create: `CardVault/Views/Cards/CardVaultView.swift`
- Create: `CardVault/Views/Cards/CardFormView.swift`
- Create: `CardVault/Views/Cards/CardDetailView.swift`

**Interfaces:**
- Consumes: `BankCard`, `BankPresets`, `KeychainSecretStore`, `BiometricAuthService`, `CardFaceStorage`, `CreditCardCycleEngine`, `SpendingStatsEngine`.
- Produces: Complete Tab 1 (`CardVaultView`) with credit/debit/archived filter, search, grid/list toggle, quick action buttons (`+ 添加卡片`, `截图记账`), realistic `1.586:1` `CardFaceView`, add/edit form with `PhotosPicker` card-face photo cropping, and `CardDetailView` with biometric-gated reveal/copy of full card number/CVV/PIN and archive/unarchive toggle.

- [ ] **Step 1: Build `CardFaceView.swift` and `CardVaultView.swift`**
  Render `1.586:1` card face with custom photo or bank gradient, subtle specular border, network badge, last 4 digits, expiry, and monthly spending badge.
- [ ] **Step 2: Build `CardFormView.swift` and `CardDetailView.swift`**
  Support debit & credit specific fields (opening branch, credit limit, temporary limit + expiry, billing day, due day / days after billing, annual fee target swipes), Keychain secret editing, biometric reveal/copy, and archive toggle.
- [ ] **Step 3: Commit**
  `git add` & `git commit -m "feat: add Card Vault, Card Face, Card Form, and Card Detail views"`.

---

### Task 7: SwiftUI Views — Screenshot OCR Import, Stats, Repayment, Settings & App Root

**Files:**
- Create: `CardVault/Views/OCR/ScreenshotImportView.swift`
- Create: `CardVault/Views/OCR/ManualRecordSheet.swift`
- Create: `CardVault/Views/Stats/StatsView.swift`
- Create: `CardVault/Views/Stats/CardMonthlyDetailView.swift`
- Create: `CardVault/Views/Repayment/RepaymentView.swift`
- Create: `CardVault/Views/Settings/SettingsView.swift`
- Create: `CardVault/App/RootTabView.swift`
- Create: `CardVault/App/CardVaultApp.swift`
- Create: `README.md`

**Interfaces:**
- Consumes: All models, engines, services, and Task 6 views.
- Produces: Complete runnable 4-Tab iOS application (`CardVaultApp`) with `scenePhase` Face ID lock screen + background blur, `ScreenshotImportView` (multi-photo picker -> Vision OCR -> editable draft checklist with duplicate warning -> batch save), `ManualRecordSheet` (single entry + monthly summary with `swipeCount`), `StatsView` (`Charts` bar + 6-month trend + natural-month / billing-cycle drilldown), `RepaymentView` (interest-free ranking, due countdown, annual-fee progress), `SettingsView` (biometric lock, reminder lead days, `.cardvault` fileExporter/fileImporter), and `README.md` with SideStore verification instructions.

- [ ] **Step 1: Build `ScreenshotImportView.swift` and `ManualRecordSheet.swift`**
- [ ] **Step 2: Build `StatsView.swift`, `CardMonthlyDetailView.swift`, and `RepaymentView.swift`**
- [ ] **Step 3: Build `SettingsView.swift`, `RootTabView.swift`, `CardVaultApp.swift`, and `README.md`**
- [ ] **Step 4: Commit**
  `git add` & `git commit -m "feat: complete OCR import, stats, repayment, settings, and app root"`.
