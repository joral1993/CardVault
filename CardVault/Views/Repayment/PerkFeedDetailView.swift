import SwiftUI
import UIKit

struct PerkFeedDetailView: View {
    @Environment(\.openURL) private var openURL

    let item: RemotePerkItem
    let isAdded: Bool
    let onAddReminder: () async -> Void

    @State private var localAdded: Bool = false
    @State private var copiedKeywordHint: String?

    private var effectiveAdded: Bool {
        isAdded || localAdded
    }

    private var searchKeyword: String {
        let cleaned = item.title
            .replacingOccurrences(of: "·", with: " ")
            .replacingOccurrences(of: "（", with: " ")
            .replacingOccurrences(of: "）", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(cleaned.prefix(24))
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(item.title)
                        .font(.title3.bold())

                    HStack(spacing: 6) {
                        Text(item.sourceName)
                            .font(.caption.bold())
                            .foregroundStyle(Color.accentColor)
                        if let pub = item.publishedAt {
                            Text("· \(pub.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(item.parsedChannels) { ch in
                                Text(ch.displayName)
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(channelColor(ch).opacity(0.14), in: Capsule())
                                    .foregroundStyle(channelColor(ch))
                            }
                            ForEach(item.bankNames, id: \.self) { bank in
                                Text(bank)
                                    .font(.caption2)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.secondary.opacity(0.14), in: Capsule())
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(item.cities, id: \.self) { city in
                                Text(city)
                                    .font(.caption2)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.orange.opacity(0.14), in: Capsule())
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Section("活动详情与参与路径") {
                Text(item.summary.isEmpty ? item.title : item.summary)
                    .font(.body)
                    .lineSpacing(5)
                    .textSelection(.enabled)
                    .padding(.vertical, 4)
            }

            Section {
                Button {
                    Task {
                        await onAddReminder()
                        localAdded = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: effectiveAdded ? "checkmark.circle.fill" : "bell.badge.fill")
                        Text(effectiveAdded ? "已加入我的提醒" : "一键加入我的提醒")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(effectiveAdded ? .secondary : .accentColor)
                .disabled(effectiveAdded)
                .listRowBackground(Color.clear)

                if let link = item.linkURL, let url = URL(string: link) {
                    Button {
                        openURL(url)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "safari")
                            Text("在浏览器中查看原文")
                        }
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .listRowBackground(Color.clear)
                }
            }

            Section("去社区搜实时攻略与最新名额") {
                Button {
                    openCommunitySearch(baseURL: "https://www.xiaohongshu.com/search_result?keyword=")
                } label: {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.red)
                        Text("去小红书搜「\(searchKeyword)」")
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    openCommunitySearch(baseURL: "https://www.flyert.com/search.php?mod=forum&srchtxt=")
                } label: {
                    HStack {
                        Image(systemName: "airplane.circle.fill")
                            .foregroundStyle(.blue)
                        Text("去飞客茶馆搜「\(searchKeyword)」")
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    openCommunitySearch(baseURL: "https://search.smzdm.com/?c=home&s=")
                } label: {
                    HStack {
                        Image(systemName: "tag.fill")
                            .foregroundStyle(.orange)
                        Text("去什么值得买搜「\(searchKeyword)」")
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    UIPasteboard.general.string = searchKeyword
                    copiedKeywordHint = "已复制关键词：\(searchKeyword)"
                } label: {
                    HStack {
                        Image(systemName: "doc.on.doc")
                            .foregroundStyle(.secondary)
                        Text(copiedKeywordHint ?? "复制活动关键词")
                            .foregroundStyle(.secondary)
                    }
                    .font(.footnote)
                }
            }
        }
        .navigationTitle("线报详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func openCommunitySearch(baseURL: String) {
        let encoded = searchKeyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: baseURL + encoded) {
            openURL(url)
        }
    }

    private func channelColor(_ ch: PerkChannel) -> Color {
        switch ch {
        case .alipay: return .blue
        case .unionpay: return .red
        case .bank: return .green
        case .city: return .orange
        case .other: return .secondary
        }
    }
}
