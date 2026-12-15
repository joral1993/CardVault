import SwiftUI
import UIKit

struct CardFaceView: View {
    let bankName: String
    let cardName: String
    let cardType: CardType
    let network: CardNetwork
    let lastFourDigits: String
    let expiryDisplay: String?
    let themePresetId: String
    let customImage: UIImage?
    var isVerticalFace: Bool = false
    var displayVerticalAsHorizontal: Bool = false
    var monthlySpendText: String? = nil
    var compact: Bool = false

    init(
        card: BankCard,
        monthlySpendText: String? = nil,
        compact: Bool = false
    ) {
        self.bankName = card.bankName
        self.cardName = card.cardName
        self.cardType = card.cardType
        self.network = card.network
        self.lastFourDigits = card.lastFourDigits
        self.expiryDisplay = card.expiryDisplay
        self.themePresetId = card.themePresetId
        self.customImage = CardFaceStorage.shared.loadImage(filename: card.customImageFilename)
        self.isVerticalFace = card.isVerticalFace
        self.displayVerticalAsHorizontal = card.shouldDisplayAsHorizontal
        self.monthlySpendText = monthlySpendText
        self.compact = compact
    }

    init(
        bankName: String,
        cardName: String,
        cardType: CardType,
        network: CardNetwork,
        lastFourDigits: String,
        expiryDisplay: String?,
        themePresetId: String,
        customImage: UIImage?,
        isVerticalFace: Bool = false,
        displayVerticalAsHorizontal: Bool = false,
        monthlySpendText: String? = nil,
        compact: Bool = false
    ) {
        self.bankName = bankName
        self.cardName = cardName
        self.cardType = cardType
        self.network = network
        self.lastFourDigits = lastFourDigits
        self.expiryDisplay = expiryDisplay
        self.themePresetId = themePresetId
        self.customImage = customImage
        self.isVerticalFace = isVerticalFace
        self.displayVerticalAsHorizontal = displayVerticalAsHorizontal
        self.monthlySpendText = monthlySpendText
        self.compact = compact
    }

    private var rendersVertically: Bool {
        customImage != nil && isVerticalFace && !displayVerticalAsHorizontal && !compact
    }

    private var renderedCustomImage: UIImage? {
        guard let customImage else { return nil }
        if isVerticalFace && (displayVerticalAsHorizontal || compact) {
            return CardFaceStorage.rotatedToHorizontal(customImage)
        }
        return customImage
    }

    var body: some View {
        ZStack {
            if let displayImage = renderedCustomImage {
                Image(uiImage: displayImage)
                    .resizable()
                    .scaledToFill()
                    .overlay(
                        LinearGradient(
                            colors: [.black.opacity(0.28), .clear, .black.opacity(0.45)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            } else {
                BankPresets.preset(for: themePresetId).gradient
                    .overlay(
                        Circle()
                            .fill(Color.white.opacity(0.08))
                            .scaleEffect(1.4)
                            .offset(x: 90, y: -70)
                    )
            }

            VStack(alignment: .leading, spacing: compact ? 6 : 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bankName.isEmpty ? "银行名称" : bankName)
                            .font(compact ? .subheadline.bold() : .headline.bold())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if !cardName.isEmpty {
                            Text(cardName)
                                .font(compact ? .caption2 : .caption)
                                .foregroundStyle(Color.white.opacity(0.85))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Text(cardType.displayName)
                        .font(.system(size: compact ? 9 : 11, weight: .semibold))
                        .padding(.horizontal, compact ? 6 : 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.22), in: Capsule())
                        .foregroundStyle(.white)
                }

                Spacer()

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(maskedNumber)
                            .font(.system(size: compact ? 12 : 17, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.25), radius: 1, y: 1)

                        if let expiry = expiryDisplay, !expiry.isEmpty, !compact {
                            Text("VALID \(expiry)")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.8))
                        }
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 4) {
                        if let spend = monthlySpendText, !compact {
                            Text("本月 \(spend)")
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.32), in: Capsule())
                                .foregroundStyle(.white)
                        }
                        Text(network.shortBadge)
                            .font(.system(size: compact ? 10 : 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.95))
                    }
                }
            }
            .padding(compact ? 10 : 16)
        }
        .aspectRatio(rendersVertically ? (1.0 / BankPresets.cardAspectRatio) : BankPresets.cardAspectRatio, contentMode: .fit)
        .frame(maxWidth: rendersVertically ? 240 : .infinity)
        .clipShape(RoundedRectangle(cornerRadius: compact ? 12 : 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: compact ? 12 : 18, style: .continuous)
                .stroke(Color.white.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: compact ? 4 : 8, x: 0, y: 4)
    }

    private var maskedNumber: String {
        let tail = lastFourDigits.isEmpty ? "••••" : lastFourDigits
        return compact ? "•••• \(tail)" : "•••• •••• •••• \(tail)"
    }
}
