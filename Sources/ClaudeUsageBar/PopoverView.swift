import AppKit
import SwiftUI
import ClaudeUsageBarCore

/// ステータスアイテムをクリックしたときに表示されるドロップダウン。アカウントごとに
/// 1行（セッション/週次のバーとリセット時刻）を並べ、フッターに refresh / settings / quit を置く。
struct PopoverView: View {
    @EnvironmentObject var model: AppModel
    /// `model.settings` 越しに読むだけでは設定の変更で描き直されない。
    @EnvironmentObject var settings: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let sourceError = model.snapshot.sourceError {
                sourceBanner(sourceError)
            }

            if let pool = model.snapshot.pool {
                AccountCard(account: pool, settings: settings.displaySettings,
                            visible: settings.popoverPoolWindows,
                            subtitle: "\(model.snapshot.accounts.count) accounts, caps applied")
                Text("Accounts")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }

            if model.snapshot.accounts.isEmpty {
                if model.snapshot.sourceError == nil { emptyState }
            } else {
                // スクロールしない — ポップオーバーは内容に合わせてサイズが決まる。
                ForEach(model.snapshot.accounts) { account in
                    AccountCard(account: account, settings: settings.displaySettings,
                                visible: settings.popoverAccountWindows)
                }
            }

            Divider()

            footer
        }
        .padding(12)
        .frame(width: 340)
    }

    private func sourceBanner(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
        .foregroundStyle(SeverityColor.color(.error))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("No accounts found")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if model.isRefreshing {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button(action: { model.refresh() }) {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh usage")
            }
            Text("Updated \(Self.updatedString(model.snapshot.generatedAt))")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Settings…") { model.openSettings() }
            Button("Quit") { model.quit() }
        }
    }

    /// フッターのタイムスタンプ。空スナップショットの `.distantPast` は "never" として描画される。
    private static func updatedString(_ date: Date) -> String {
        if date == .distantPast { return "never" }
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
}

// MARK: - アカウントカード

/// 1アカウント分: email ＋ フォルダ、続けてエラーか usage window のいずれかを表示。
private struct AccountCard: View {
    let account: AccountUsage
    let settings: DisplaySettings
    let visible: Set<PopoverWindow>
    /// フォルダ名の代わりに出す副題。プール合算のカードが使う。
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                // このアカウント専用の Clawd: 色＋ゲージがこのアカウントの状態を反映する。
                Image(nsImage: badge)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(account.email)
                        .font(.subheadline.bold())
                    // 匿名の "default" フォルダは隠し、実名のフォルダだけ表示する。
                    let named = account.folders.filter { $0 != "default" }
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if !named.isEmpty {
                        Text(named.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if account.hasError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(account.error ?? "Unavailable")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption)
                .foregroundStyle(SeverityColor.color(.error))
            } else if windows.isEmpty {
                Text("No usage data yet")
                    .font(.caption)
                    .foregroundStyle(SeverityColor.color(.stale))
            } else {
                ForEach(windows, id: \.kind) { window in
                    WindowRow(window: window, settings: settings)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private var windows: [RateWindow] { account.windows(showing: visible) }

    /// このアカウントの Clawd: メニューバーのグリフと同じ規則（`BarTitleFormatter.icon`）で
    /// 最も逼迫した window の色（緑/アンバー/赤）に塗り、ゲージはその window の使用量まで満たす。
    /// 同じ規則を共有しているので、メニューバーが赤いのにポップオーバーのバッジは緑、という
    /// 食い違いが起きない。
    private var badge: NSImage {
        let icon = BarTitleFormatter.icon(for: account, settings: settings)
        return ClawdGlyph.badge(fraction: icon.fraction, color: SeverityColor.ns(icon.severity), height: 22)
    }
}

// MARK: - Window 行

/// 1つの usage window: ラベル、塗りバー、パーセント、リセット時刻。
private struct WindowRow: View {
    let window: RateWindow
    let settings: DisplaySettings

    var body: some View {
        let color = SeverityColor.color(BarTitleFormatter.windowSeverity(
            window, warningAt: settings.warningThreshold, criticalAt: settings.criticalThreshold))
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(window.label)
                    .font(.caption)
                    .foregroundStyle(color)
                Spacer()
                Text(percentText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(color)
            }
            UsageBar(fraction: window.usedPercent / 100, color: color)
            if !resetText.isEmpty {
                Text(resetText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var percentText: String {
        let remaining = settings.percentBasis == .remaining
        let value = remaining ? window.remainingPercent : window.usedPercent
        let word = remaining ? "remaining" : "used"
        return "\(Int(value.rounded()))% \(word)"
    }

    private var resetText: String {
        guard window.resetsAt != nil else { return "" }
        let jst = DateFormatting.jstResetString(window.resetsAt)
        let countdown = DateFormatting.countdownString(to: window.resetsAt)
        return countdown.isEmpty ? "resets \(jst)" : "resets \(jst) · \(countdown)"
    }
}

// MARK: - 使用量バー

/// 水平の塗りバー。`fraction` は使用済み予算の 0...1。
///
/// GeometryReader ベースのバーではなく ProgressView を使う: GeometryReader は貪欲で、
/// 自動サイズのポップオーバー内ではレイアウト再帰の警告を招く（同種のメニューバーアプリで
/// 知られた落とし穴）。ProgressView は行幅にきれいに収まる。
private struct UsageBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        ProgressView(value: max(0, min(1, fraction)))
            .progressViewStyle(.linear)
            .tint(color)
    }
}
