import PhotosUI
import SwiftData
import SwiftUI
import UIKit

struct CardFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let editingCard: BankCard?

    @State private var bankName = ""
    @State private var cardName = ""
    @State private var cardType: CardType = .credit
    @State private var network: CardNetwork = .unionPay
    @State private var lastFourDigits = ""
    @State private var expiryDisplay = ""
    @State private var openingBranch = ""

    @State private var creditLimitText = ""
    @State private var temporaryLimitText = ""
    @State private var hasTempLimitExpiry = false
    @State private var temporaryLimitExpiry = Date()

    @State private var hasBillingCycle = true
    @State private var billingDay = 10
    @State private var dueModeIsAfterBilling = false
    @State private var dueDay = 28
    @State private var dueDaysAfterBilling = 20

    @State private var annualFeeAmountText = ""
    @State private var annualFeeTargetSwipesText = ""
    @State private var annualFeeCycleStartMonth = 1

    @State private var themePresetId = "cmb"
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var scanCardPhotoItem: PhotosPickerItem?
    @State private var isScanningCard = false
    @State private var scanSummaryText: String?
    @State private var customImage: UIImage?
    @State private var isVerticalFace = false
    @State private var displayVerticalAsHorizontal = false
    @State private var didModifyImage = false
    @State private var notes = ""

    // Keychain sensitive fields
    @State private var fullCardNumber = ""
    @State private var cvv = ""
    @State private var pinOrSecretNote = ""
    @State private var secretsUnlocked = true

    @State private var errorMessage: String?

    init(card: BankCard?) {
        self.editingCard = card
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        CardFaceView(
                            bankName: bankName,
                            cardName: cardName,
                            cardType: cardType,
                            network: network,
                            lastFourDigits: lastFourDigits,
                            expiryDisplay: expiryDisplay.isEmpty ? nil : expiryDisplay,
                            themePresetId: themePresetId,
                            customImage: customImage,
                            isVerticalFace: isVerticalFace,
                            displayVerticalAsHorizontal: displayVerticalAsHorizontal
                        )
                        Spacer()
                    }
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                    .listRowBackground(Color.clear)
                }

                Section {
                    PhotosPicker(selection: $scanCardPhotoItem, matching: .images) {
                        HStack(spacing: 10) {
                            Image(systemName: "creditcard.viewfinder")
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("识图自动填卡（实体卡照片 / 云闪付・银行截图）")
                                    .font(.subheadline.bold())
                                Text("纯本地离线 OCR，识别后可任意修改再保存")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if isScanningCard {
                                ProgressView()
                            }
                        }
                    }
                    if let scanSummaryText {
                        Text(scanSummaryText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("卡面外观") {
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        Label(customImage == nil ? "从相册选择自定义卡面（支持横版/竖版）" : "更换自定义卡面", systemImage: "photo.on.rectangle")
                    }
                    if customImage != nil {
                        Picker("卡面版式", selection: $isVerticalFace) {
                            Text("横版卡面").tag(false)
                            Text("竖版卡面").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: isVerticalFace) { _, _ in
                            didModifyImage = true
                        }

                        if isVerticalFace {
                            Toggle("展示时将竖版切换为横版", isOn: $displayVerticalAsHorizontal)
                        }

                        Button("恢复内置渐变卡面", role: .destructive) {
                            customImage = nil
                            isVerticalFace = false
                            displayVerticalAsHorizontal = false
                            didModifyImage = true
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(BankPresets.all) { preset in
                                Button {
                                    themePresetId = preset.id
                                    let isGenericTheme = ["obsidian", "champagne", "midnight"].contains(preset.id)
                                    let isPresetBankName = BankPresets.all.contains { $0.bankName == bankName }
                                    if !isGenericTheme && (bankName.isEmpty || isPresetBankName) {
                                        bankName = preset.bankName
                                    }
                                } label: {
                                    VStack(spacing: 4) {
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(preset.gradient)
                                            .frame(width: 48, height: 30)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .stroke(themePresetId == preset.id ? Color.accentColor : .clear, lineWidth: 2.5)
                                            )
                                        Text(preset.shortName)
                                            .font(.caption2)
                                            .foregroundStyle(.primary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("基础信息") {
                    TextField("银行名称（如：招商银行）", text: $bankName)
                        .onChange(of: bankName) { _, newValue in
                            if editingCard == nil && customImage == nil {
                                themePresetId = BankPresets.suggestPresetId(for: newValue)
                            }
                        }
                    TextField("卡片昵称（如：经典白、工资卡）", text: $cardName)
                    Picker("卡种", selection: $cardType) {
                        ForEach(CardType.allCases) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("卡组织", selection: $network) {
                        ForEach(CardNetwork.allCases) { net in
                            Text(net.displayName).tag(net)
                        }
                    }

                    TextField("卡号后 4 位", text: $lastFourDigits)
                        .keyboardType(.numberPad)
                    TextField("有效期（如 08/29，可选）", text: $expiryDisplay)
                    TextField("开户行（可选，储蓄卡常用）", text: $openingBranch)
                }

                if cardType == .credit {
                    Section("信用卡额度与账单日") {
                        TextField("固定额度（元，可选）", text: $creditLimitText)
                            .keyboardType(.decimalPad)
                        TextField("临时额度（元，可选）", text: $temporaryLimitText)
                            .keyboardType(.decimalPad)
                        if !temporaryLimitText.isEmpty {
                            Toggle("设置临时额度到期日", isOn: $hasTempLimitExpiry)
                            if hasTempLimitExpiry {
                                DatePicker("临额到期日", selection: $temporaryLimitExpiry, displayedComponents: .date)
                            }
                        }

                        Toggle("启用账单日与还款日", isOn: $hasBillingCycle)
                        if hasBillingCycle {
                            Picker("每月账单日", selection: $billingDay) {
                                ForEach(1...28, id: \.self) { day in
                                    Text("每月 \(day) 日").tag(day)
                                }
                            }
                            Picker("还款日规则", selection: $dueModeIsAfterBilling) {
                                Text("固定每月几日").tag(false)
                                Text("账单日后 N 天").tag(true)
                            }
                            .pickerStyle(.segmented)

                            if dueModeIsAfterBilling {
                                Stepper("账单日后 \(dueDaysAfterBilling) 天还款", value: $dueDaysAfterBilling, in: 10...30)
                            } else {
                                Picker("每月还款日", selection: $dueDay) {
                                    ForEach(1...28, id: \.self) { day in
                                        Text("每月 \(day) 日").tag(day)
                                    }
                                }
                            }
                        }
                    }

                    Section("年费与刷免进度（可选）") {
                        TextField("年费金额（元）", text: $annualFeeAmountText)
                            .keyboardType(.decimalPad)
                        TextField("免年费需刷卡笔数（如 6）", text: $annualFeeTargetSwipesText)
                            .keyboardType(.numberPad)
                        Picker("年费统计起始月", selection: $annualFeeCycleStartMonth) {
                            ForEach(1...12, id: \.self) { m in
                                Text("\(m) 月").tag(m)
                            }
                        }
                    }
                }

                Section {
                    if secretsUnlocked {
                        TextField("完整卡号（加密存入 Keychain）", text: $fullCardNumber)
                            .keyboardType(.numberPad)
                            .onChange(of: fullCardNumber) { _, newValue in
                                let digits = newValue.filter(\.isNumber)
                                if digits.count >= 4 {
                                    lastFourDigits = String(digits.suffix(4))
                                }
                            }
                        TextField("CVV / 安全码（可选）", text: $cvv)
                            .keyboardType(.numberPad)
                        TextField("查询密码 / 取款密码备注（可选）", text: $pinOrSecretNote)
                    } else {
                        Button {
                            Task {
                                let ok = await BiometricAuthService.shared.authenticate(reason: "验证身份以查看或编辑完整卡号、CVV 与密码")
                                if ok, let card = editingCard {
                                    if let secret = KeychainSecretStore.shared.load(for: card.id) {
                                        fullCardNumber = secret.fullCardNumber ?? ""
                                        cvv = secret.cvv ?? ""
                                        pinOrSecretNote = secret.pinOrSecretNote ?? ""
                                    }
                                    secretsUnlocked = true
                                }
                            }
                        } label: {
                            Label("验证面容 ID 以编辑完整卡号 / CVV / 密码", systemImage: "faceid")
                        }
                    }
                } header: {
                    Text("敏感信息（Keychain 独立加密）")
                } footer: {
                    Text("以上三项不会明文写入数据库，仅在通过面容 ID 或锁屏密码验证后才可查看或修改。")
                }

                Section("备注") {
                    TextField("权益、羊毛活动、绑定场景等备注", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(editingCard == nil ? "添加卡片" : "编辑卡片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { saveCard() }
                        .disabled(bankName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { populateIfEditing() }
            .onChange(of: selectedPhotoItem) { _, newItem in
                Task {
                    guard let newItem,
                          let data = try? await newItem.loadTransferable(type: Data.self),
                          let img = UIImage(data: data) else { return }
                    customImage = img
                    isVerticalFace = img.size.height > img.size.width
                    didModifyImage = true
                }
            }
            .onChange(of: scanCardPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task { await scanCardFromPhoto(newItem) }
            }
            .alert("保存失败", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("好", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    @MainActor
    private func scanCardFromPhoto(_ item: PhotosPickerItem) async {
        isScanningCard = true
        scanSummaryText = nil
        defer { isScanningCard = false }

        guard let data = try? await item.loadTransferable(type: Data.self),
              let img = UIImage(data: data) else {
            scanSummaryText = "无法读取所选图片"
            return
        }

        do {
            let blocks = try await VisionOCRService.recognizeTextBlocks(from: img)
            let draft = CardInfoOCRParser.parse(blocks: blocks)

            if let b = draft.bankName { bankName = b }
            if let p = draft.themePresetId { themePresetId = p }
            if let t = draft.cardType { cardType = t }
            if let n = draft.network { network = n }
            if let full = draft.fullCardNumber {
                if secretsUnlocked {
                    fullCardNumber = full
                }
                lastFourDigits = String(full.suffix(4))
            } else if let tail = draft.lastFourDigits {
                lastFourDigits = tail
            }
            if let exp = draft.expiryDisplay { expiryDisplay = exp }
            if let limit = draft.creditLimit { creditLimitText = "\(limit)" }
            if let bDay = draft.billingDay {
                hasBillingCycle = true
                billingDay = bDay
            }
            if let dDay = draft.dueDay {
                hasBillingCycle = true
                dueModeIsAfterBilling = false
                dueDay = dDay
            }

            scanSummaryText = draft.recognizedFieldSummary
        } catch {
            scanSummaryText = "识别失败：\(error.localizedDescription)"
        }
    }

    private func populateIfEditing() {
        guard let card = editingCard else { return }
        bankName = card.bankName
        cardName = card.cardName
        cardType = card.cardType
        network = card.network
        lastFourDigits = card.lastFourDigits
        expiryDisplay = card.expiryDisplay ?? ""
        openingBranch = card.openingBranch
        creditLimitText = card.creditLimit.map { "\($0)" } ?? ""
        temporaryLimitText = card.temporaryLimit.map { "\($0)" } ?? ""
        if let exp = card.temporaryLimitExpiry {
            hasTempLimitExpiry = true
            temporaryLimitExpiry = exp
        }
        if let bDay = card.billingDay {
            hasBillingCycle = true
            billingDay = bDay
            if let after = card.dueDaysAfterBilling, after > 0 {
                dueModeIsAfterBilling = true
                dueDaysAfterBilling = after
            } else if let dDay = card.dueDay {
                dueModeIsAfterBilling = false
                dueDay = dDay
            }
        } else {
            hasBillingCycle = false
        }
        annualFeeAmountText = card.annualFeeAmount.map { "\($0)" } ?? ""
        annualFeeTargetSwipesText = card.annualFeeTargetSwipes.map { "\($0)" } ?? ""
        annualFeeCycleStartMonth = card.annualFeeCycleStartMonth
        themePresetId = card.themePresetId
        customImage = CardFaceStorage.shared.loadImage(filename: card.customImageFilename)
        isVerticalFace = card.isVerticalFace
        displayVerticalAsHorizontal = card.shouldDisplayAsHorizontal
        notes = card.notes
        secretsUnlocked = false
    }

    private func saveCard() {
        let trimmedBank = bankName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBank.isEmpty else { return }

        let cleanedLastFour = String(lastFourDigits.filter(\.isNumber).suffix(4))
        let card = editingCard ?? BankCard(bankName: trimmedBank, cardName: cardName, lastFourDigits: cleanedLastFour)

        card.bankName = trimmedBank
        card.cardName = cardName.trimmingCharacters(in: .whitespacesAndNewlines)
        card.cardType = cardType
        card.network = network
        card.lastFourDigits = cleanedLastFour
        card.expiryDisplay = expiryDisplay.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : expiryDisplay.trimmingCharacters(in: .whitespacesAndNewlines)
        card.openingBranch = openingBranch.trimmingCharacters(in: .whitespacesAndNewlines)
        card.themePresetId = themePresetId
        card.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)

        if cardType == .credit {
            card.creditLimit = Decimal(string: creditLimitText.trimmingCharacters(in: .whitespacesAndNewlines))
            card.temporaryLimit = Decimal(string: temporaryLimitText.trimmingCharacters(in: .whitespacesAndNewlines))
            card.temporaryLimitExpiry = (card.temporaryLimit != nil && hasTempLimitExpiry) ? temporaryLimitExpiry : nil
            if hasBillingCycle {
                card.billingDay = billingDay
                if dueModeIsAfterBilling {
                    card.dueDaysAfterBilling = dueDaysAfterBilling
                    card.dueDay = nil
                } else {
                    card.dueDay = dueDay
                    card.dueDaysAfterBilling = nil
                }
            } else {
                card.billingDay = nil
                card.dueDay = nil
                card.dueDaysAfterBilling = nil
            }
            card.annualFeeAmount = Decimal(string: annualFeeAmountText.trimmingCharacters(in: .whitespacesAndNewlines))
            card.annualFeeTargetSwipes = Int(annualFeeTargetSwipesText.trimmingCharacters(in: .whitespacesAndNewlines))
            card.annualFeeCycleStartMonth = annualFeeCycleStartMonth
        } else {
            card.creditLimit = nil
            card.temporaryLimit = nil
            card.temporaryLimitExpiry = nil
            card.billingDay = nil
            card.dueDay = nil
            card.dueDaysAfterBilling = nil
            card.annualFeeAmount = nil
            card.annualFeeTargetSwipes = nil
        }

        card.isVerticalFace = (customImage != nil) ? isVerticalFace : false
        card.shouldDisplayAsHorizontal = (customImage != nil && isVerticalFace) ? displayVerticalAsHorizontal : false

        if didModifyImage {
            if let customImage {
                do {
                    card.customImageFilename = try CardFaceStorage.shared.saveCroppedImage(
                        customImage,
                        for: card.id,
                        isVertical: isVerticalFace
                    )
                } catch {
                    errorMessage = "保存自定义卡面失败：\(error.localizedDescription)"
                    return
                }
            } else {
                CardFaceStorage.shared.deleteImage(filename: card.customImageFilename)
                card.customImageFilename = nil
            }
        }

        if editingCard == nil {
            modelContext.insert(card)
        }

        do {
            try modelContext.save()
            if secretsUnlocked {
                let secret = CardSecretPayload(
                    fullCardNumber: fullCardNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : fullCardNumber.trimmingCharacters(in: .whitespacesAndNewlines),
                    cvv: cvv.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : cvv.trimmingCharacters(in: .whitespacesAndNewlines),
                    pinOrSecretNote: pinOrSecretNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : pinOrSecretNote.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                try KeychainSecretStore.shared.save(secret, for: card.id)
            }
            let latestCards = (try? modelContext.fetch(FetchDescriptor<BankCard>())) ?? []
            Task { await RepaymentNotificationService.rescheduleFromDefaults(cards: latestCards) }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
