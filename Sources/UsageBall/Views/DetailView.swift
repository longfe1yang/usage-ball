import SwiftUI

struct DetailView: View {
    @ObservedObject var store: UsageStore
    let onClose: () -> Void
    let onQuit: () -> Void

    @State private var showingSettings = false
    @State private var confirmingReset = false

    var body: some View {
        VStack(spacing: 14) {
            header

            if !store.isTrackingActive {
                pausedBanner
            }

            if case .unavailable(let message) = store.connectionState {
                errorBanner(message)
            }

            ScrollView {
                VStack(spacing: 10) {
                    if let snapshot = store.snapshot, !snapshot.visibleBuckets.isEmpty {
                        ForEach(snapshot.visibleBuckets) { bucket in
                            LimitCard(bucket: bucket)
                        }
                        if store.selectedProvider == .chatGPT {
                            ResetCard(
                                summary: snapshot.resetCredits,
                                isResetting: store.isResetting,
                                isEnabled: store.isTrackingActive,
                                confirming: $confirmingReset,
                                onConfirm: {
                                    Task {
                                        await store.consumeOneReset()
                                    }
                                }
                            )
                        }
                    } else {
                        emptyState
                    }

                    if let statusMessage = store.statusMessage {
                        statusBanner(statusMessage)
                    }

                    if showingSettings {
                        settings
                    }
                }
                .padding(.vertical, 1)
            }

            footer
        }
        .padding(16)
        .frame(width: 360, height: 520)
        .adaptiveGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onChange(of: store.selectedProvider) { _ in confirmingReset = false }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill((store.tightestBucket?.severity.color ?? .secondary).opacity(0.18))
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .foregroundStyle(store.tightestBucket?.severity.color ?? .secondary)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 1) {
                Text("\(store.selectedProvider.displayName) 用量")
                    .font(.headline)
                if let fetchedAt = store.snapshot?.fetchedAt {
                    Text(
                        store.isTrackingActive
                            ? "更新于 \(fetchedAt.formatted(.dateTime.hour().minute().second()))"
                            : "后台 · 已暂停"
                    )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(store.isTrackingActive ? "正在连接" : "后台 · 已暂停")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if store.isRefreshing {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 28, height: 28)
            } else {
                iconButton(
                    "arrow.clockwise",
                    help: store.isTrackingActive ? "立即刷新" : "切回 \(store.selectedProvider.displayName) 后自动刷新",
                    disabled: !store.isTrackingActive
                ) {
                    Task {
                        await store.refresh()
                    }
                }
            }
            iconButton("gearshape", help: "设置") {
                withAnimation {
                    showingSettings.toggle()
                }
            }
            iconButton("xmark", help: "关闭详情", action: onClose)
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("重试") {
                Task {
                    await store.refresh()
                }
            }
            .buttonStyle(.link)
        }
        .padding(10)
        .background(.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 11))
    }

    private var pausedBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "pause.circle.fill")
                .foregroundStyle(.blue)
            Text("当前保留 \(store.selectedProvider.displayName) 的上次用量。切到 ChatGPT/Codex 或 Antigravity 后会自动切换并刷新。")
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text("尚未读取到用量")
                .font(.headline)
            Text(store.selectedProvider == .chatGPT
                ? "请确认 ChatGPT 或 Codex CLI 已登录，然后切回对应应用。"
                : "请打开并登录 Antigravity，等待本机服务启动后自动读取额度。")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 260)
            Button("重新检测") {
                Task {
                    await store.refresh()
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
    }

    private func statusBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(.blue)
            Text(message)
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                store.clearStatusMessage()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("设置")
                .font(.subheadline.weight(.semibold))

            Toggle(
                "登录时自动启动",
                isOn: Binding(
                    get: { store.launchAtLoginEnabled },
                    set: { store.setLaunchAtLogin($0) }
                )
            )

            HStack {
                Text("自动刷新")
                Spacer()
                Text("跟随前台应用，每 2 分钟")
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("球体皮肤")
                HStack(spacing: 10) {
                    ForEach(BallSkin.allCases) { skin in
                        SkinButton(
                            skin: skin,
                            isSelected: store.ballSkin == skin
                        ) {
                            store.setBallSkin(skin)
                        }
                    }
                }
            }

            Text("自动跟随 ChatGPT/Codex 与 Antigravity。只连接各应用的本机服务；两家的额度分别缓存，不保存账号登录令牌。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .padding(12)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
    }

    private var footer: some View {
        HStack {
            if let planType = store.snapshot?.planType {
                Text(planType.uppercased())
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.primary.opacity(0.08), in: Capsule())
            }
            Text(store.selectedProvider == .chatGPT ? "Agent/Codex 用量" : "Antigravity · Gemini 额度")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("退出", action: onQuit)
                .buttonStyle(.link)
        }
    }

    private func iconButton(
        _ symbol: String,
        help: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 28, height: 28)
                .background(.primary.opacity(0.07), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.42 : 1)
        .help(help)
    }
}

private struct SkinButton: View {
    let skin: BallSkin
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: skin.swiftUIColors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Circle()
                        .stroke(.white.opacity(0.65), lineWidth: 1)
                        .padding(2)
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.25), radius: 1)
                    }
                }
                .frame(width: 30, height: 30)

                Text(skin.displayName)
                    .font(.caption2)
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                isSelected ? skin.swiftUIColors[1].opacity(0.13) : .clear,
                in: RoundedRectangle(cornerRadius: 10)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct LimitCard: View {
    let bucket: LimitBucket

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    StatusDot(color: bucket.severity.color)
                    Text(bucket.displayTitle)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(bucket.remainingPercent)%")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(bucket.severity.color)
                }

                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.primary.opacity(0.09))
                        Capsule()
                            .fill(bucket.severity.color.gradient)
                            .frame(
                                width: geometry.size.width * CGFloat(bucket.remainingPercent) / 100
                            )
                    }
                }
                .frame(height: 7)

                HStack {
                    Text("已用 \(bucket.usedPercent)%")
                    Spacer()
                    if let resetsAt = bucket.resetsAt {
                        Text(CountdownFormatter.string(until: resetsAt, now: context.date))
                            .fontWeight(.medium)
                        Text("· \(resetsAt.formatted(.dateTime.month().day().hour().minute()))")
                    } else {
                        Text("暂无重置时间")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
        }
    }
}

private struct ResetCard: View {
    let summary: ResetCreditSummary
    let isResetting: Bool
    let isEnabled: Bool
    @Binding var confirming: Bool
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "arrow.counterclockwise.circle.fill")
                    .foregroundStyle(summary.availableCount > 0 ? .purple : .secondary)
                Text("用量 Reset")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("可用 \(summary.availableCount) 次")
                    .font(.subheadline.weight(.bold))
            }

            if let expiration = summary.nearestExpiration {
                Text("最近一张将在 \(expiration.formatted(.dateTime.month().day().hour().minute())) 到期")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if summary.availableCount > 0 {
                Text("OpenAI 仅返回了可用数量，未提供到期明细。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if confirming {
                Text("确认消耗 1 次 reset？当前符合条件的用量窗口会立即重置，此操作不能撤销。")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("取消") {
                        confirming = false
                    }
                    Spacer()
                    Button("确认使用") {
                        confirming = false
                        onConfirm()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                }
            } else {
                Button {
                    confirming = true
                } label: {
                    if isResetting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("使用 1 次 reset")
                    }
                }
                .frame(maxWidth: .infinity)
                .disabled(summary.availableCount == 0 || isResetting || !isEnabled)
            }
        }
        .padding(12)
        .background(.purple.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
    }
}
