import SwiftUI

struct BallView: View {
    @ObservedObject var store: UsageStore
    let onToggleDetails: () -> Void
    let onRefresh: () -> Void
    let onToggleLaunchAtLogin: (Bool) -> Void
    let onQuit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fiveHourBucket: LimitBucket? {
        store.snapshot?.fiveHourBucket
    }

    private var sevenDayBucket: LimitBucket? {
        store.snapshot?.sevenDayBucket
    }

    private var mainBucket: LimitBucket? {
        fiveHourBucket ?? store.tightestBucket
    }

    private var mainRemainingPercent: Int {
        mainBucket?.remainingPercent ?? 0
    }

    private var mainWindowLabel: String {
        switch mainBucket?.windowDurationMinutes {
        case 300:
            "5小时"
        case 10_080:
            "7天"
        default:
            "剩余"
        }
    }

    private var textColor: Color {
        Color(red: 0.055, green: 0.075, blue: 0.13)
    }

    var body: some View {
        Button(action: onToggleDetails) {
            ballContent
        }
        .buttonStyle(.plain)
        .contentShape(Circle())
        .contextMenu {
            Button("查看详情", action: onToggleDetails)
            Button("立即刷新", action: onRefresh)
                .disabled(!store.isTrackingActive)
            Divider()
            Button(store.launchAtLoginEnabled ? "关闭登录时启动" : "登录时启动") {
                onToggleLaunchAtLogin(!store.launchAtLoginEnabled)
            }
            Divider()
            Button("退出用量提示球", action: onQuit)
        }
        .help(
            store.isTrackingActive
                ? usageHelpText
                : "\(store.selectedProvider.displayName) 在后台，用量更新已暂停；点击查看上次用量"
        )
        .accessibilityLabel("查看\(store.selectedProvider.displayName)用量详情")
        .frame(width: 72, height: 72)
    }

    private var ballContent: some View {
        ZStack {
            WaterSphereView(
                remainingPercent: mainRemainingPercent,
                skin: store.ballSkin,
                isActive: store.isTrackingActive,
                reduceMotion: reduceMotion,
                isCritical: mainBucket?.severity == .critical
            )
            .padding(5)

            if let sevenDayBucket, sevenDayBucket.id != mainBucket?.id {
                WeeklyUsageRing(
                    remainingPercent: sevenDayBucket.remainingPercent,
                    skin: store.ballSkin,
                    isCritical: sevenDayBucket.severity == .critical
                )
                .padding(1.5)
            }

            VStack(spacing: 0) {
                Text(store.selectedProvider.badge)
                    .font(.system(size: 7, weight: .heavy, design: .rounded))
                    .padding(.bottom, 1)
                if let mainBucket {
                    Text("\(mainBucket.remainingPercent)%")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text(mainWindowLabel)
                        .font(.system(size: 8.5, weight: .semibold))

                    if let sevenDayBucket, sevenDayBucket.id != mainBucket.id {
                        Text("7天 \(sevenDayBucket.remainingPercent)%")
                            .font(.system(size: 7.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(.white.opacity(0.58), in: Capsule())
                            .padding(.top, 1)
                    }
                } else if store.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                        .tint(store.ballSkin.swiftUIColors[1])
                } else {
                    Image(systemName: "exclamationmark")
                        .font(.system(size: 18, weight: .bold))
                    Text("--")
                        .font(.caption2)
                }
            }
            .foregroundStyle(textColor)
            .shadow(
                color: .white.opacity(0.96),
                radius: 0.8
            )
            .shadow(
                color: .white.opacity(0.72),
                radius: 1.7
            )

            if case .unavailable = store.connectionState, store.hasCachedData {
                Image(systemName: "exclamationmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .orange)
                    .font(.system(size: 13))
                    .offset(x: 23, y: -23)
            } else if !store.isTrackingActive {
                Image(systemName: "pause.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, store.ballSkin.swiftUIColors[1])
                    .font(.system(size: 13))
                    .offset(x: 23, y: -23)
            }
        }
        .clipShape(Circle())
        .contentShape(Circle())
        .frame(width: 72, height: 72)
    }

    private var usageHelpText: String {
        guard let mainBucket else {
            return "点击查看 \(store.selectedProvider.displayName) 用量"
        }

        if let fiveHourBucket, let sevenDayBucket {
            return "5 小时剩余 \(fiveHourBucket.remainingPercent)% · 7 天剩余 \(sevenDayBucket.remainingPercent)%"
        }
        return "\(mainBucket.displayTitle)：剩余 \(mainBucket.remainingPercent)%"
    }
}

struct WaterSphereView: View {
    let remainingPercent: Int
    let skin: BallSkin
    let isActive: Bool
    let reduceMotion: Bool
    var isCritical = false

    private var level: CGFloat {
        CGFloat(min(100, max(0, remainingPercent))) / 100
    }

    private var activeColors: [Color] {
        if isCritical {
            return [
                Color(red: 1.00, green: 0.72, blue: 0.74),
                Color(red: 0.96, green: 0.25, blue: 0.30),
                Color(red: 0.64, green: 0.04, blue: 0.11)
            ]
        }
        return skin.swiftUIColors
    }

    var body: some View {
        TimelineView(
            .animation(
                minimumInterval: 1 / 30,
                paused: reduceMotion || !isActive
            )
        ) { context in
            let elapsed = context.date.timeIntervalSinceReferenceDate
            let phase = reduceMotion ? 0 : CGFloat(elapsed * 1.35)
            let amplitude: CGFloat = level <= 0.02 || level >= 0.98 ? 0 : 2.2

            ZStack {
                glassTint

                if level > 0 {
                    waterLayer(phase: phase, amplitude: amplitude)
                    refractionLayer(phase: phase, amplitude: amplitude)
                    bubbleLayer(phase: phase, amplitude: amplitude)
                }

                glassRim
                glassHighlight
            }
            .clipShape(Circle())
        }
    }

    private var glassTint: some View {
        return Circle()
            .inset(by: 2.4)
            .fill(
                RadialGradient(
                    colors: isCritical
                        ? [
                            Color(red: 1.00, green: 0.91, blue: 0.92),
                            Color(red: 1.00, green: 0.79, blue: 0.81),
                            Color(red: 0.98, green: 0.66, blue: 0.69)
                        ]
                        : [
                            skin.colors[0].mixedWithWhite(0.52),
                            skin.colors[0].mixedWithWhite(0.20),
                            skin.colors[1].mixedWithWhite(0.62)
                        ],
                    center: .topLeading,
                    startRadius: 3,
                    endRadius: 54
                )
            )
    }

    private func waterLayer(phase: CGFloat, amplitude: CGFloat) -> some View {
        ZStack {
            WaterWaveShape(level: level, phase: phase, amplitude: amplitude)
                .fill(
                    LinearGradient(
                        colors: activeColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            WaterWaveShape(
                level: level,
                phase: phase + .pi * 0.85,
                amplitude: amplitude * 0.72
            )
            .fill(
                LinearGradient(
                    colors: [
                        .white.opacity(0.28),
                        activeColors[0].opacity(0.16),
                        activeColors[2].opacity(0.08)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .offset(y: 1.1)
        }
    }

    private func refractionLayer(phase: CGFloat, amplitude: CGFloat) -> some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [
                        .clear,
                        activeColors[1].opacity(0.05),
                        activeColors[2].opacity(0.48)
                    ],
                    center: .topLeading,
                    startRadius: 8,
                    endRadius: 52
                )
            )
            .mask(
                WaterWaveShape(
                    level: level,
                    phase: phase,
                    amplitude: amplitude
                )
            )
    }

    private func bubbleLayer(phase: CGFloat, amplitude: CGFloat) -> some View {
        ZStack {
            bubble(size: 4.2, x: -18, y: 18)
            bubble(size: 2.8, x: 16, y: 11)
            bubble(size: 3.2, x: 8, y: 24)
        }
        .opacity(level > 0.18 ? 0.46 : 0)
        .mask(
            WaterWaveShape(
                level: level,
                phase: phase,
                amplitude: amplitude
            )
        )
    }

    private func bubble(size: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Circle()
            .stroke(.white.opacity(0.72), lineWidth: 0.8)
            .frame(width: size, height: size)
            .offset(x: x, y: y)
    }

    private var glassRim: some View {
        ZStack {
            Circle()
                .strokeBorder(
                    AngularGradient(
                        colors: [
                            .white.opacity(0.92),
                            activeColors[0].opacity(0.72),
                            .white.opacity(0.18),
                            activeColors[2].opacity(0.78),
                            .white.opacity(0.92)
                        ],
                        center: .center
                    ),
                    lineWidth: 2.3
                )

            Circle()
                .inset(by: 3.2)
                .stroke(.white.opacity(0.24), lineWidth: 0.8)

            Circle()
                .inset(by: 1)
                .stroke(activeColors[2].opacity(0.18), lineWidth: 0.7)
        }
    }

    private var glassHighlight: some View {
        ZStack {
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.72),
                            .white.opacity(0.12),
                            .clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 27, height: 10)
                .rotationEffect(.degrees(-31))
                .offset(x: -13, y: -19)

            Circle()
                .fill(.white.opacity(0.52))
                .frame(width: 3.2, height: 3.2)
                .offset(x: -23, y: -10)
        }
        .blendMode(.screen)
    }
}

struct WeeklyUsageRing: View {
    let remainingPercent: Int
    let skin: BallSkin
    var isCritical = false

    private var progress: CGFloat {
        CGFloat(min(100, max(0, remainingPercent))) / 100
    }

    private var ringColors: [Color] {
        isCritical
            ? [Color(red: 1.00, green: 0.48, blue: 0.50), .red, Color(red: 0.58, green: 0.02, blue: 0.08)]
            : skin.swiftUIColors
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(.black.opacity(0.14), lineWidth: 3)

            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    AngularGradient(colors: ringColors, center: .center),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: ringColors[1].opacity(0.38), radius: 1.2)
        }
    }
}

struct WaterWaveShape: Shape {
    let level: CGFloat
    let phase: CGFloat
    let amplitude: CGFloat

    func path(in rect: CGRect) -> Path {
        let clampedLevel = min(1, max(0, level))
        let baseY = rect.height * (1 - clampedLevel)
        var path = Path()
        path.move(to: CGPoint(x: 0, y: baseY))

        let step = max(1, rect.width / 40)
        var x: CGFloat = 0
        while x <= rect.width {
            let normalizedX = x / max(1, rect.width)
            let y = baseY + sin(normalizedX * .pi * 2.25 + phase) * amplitude
            path.addLine(to: CGPoint(x: x, y: y))
            x += step
        }

        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        path.addLine(to: CGPoint(x: 0, y: rect.height))
        path.closeSubpath()
        return path
    }
}
