import BreezeCore
import SwiftUI

extension ACOffTimer {
    static func label(for minutes: Int) -> String {
        let (hours, remainder) = minutes.quotientAndRemainder(dividingBy: 60)
        if hours == 0 { return "\(remainder) 分钟" }
        if remainder == 0 { return "\(hours) 小时" }
        return "\(hours) 小时 \(remainder) 分钟"
    }
}

struct OffTimerSheet: View {
    let viewModel: ACControlViewModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var minutes: Int

    init(viewModel: ACControlViewModel) {
        self.viewModel = viewModel
        let timer = viewModel.state?.offTimer
        let current = timer?.isEnabled == true ? timer?.durationMinutes : nil
        let delays = ACOffTimer.supportedDelays
        _minutes = State(initialValue: current.flatMap { delays.contains($0) ? $0 : nil } ?? delays[0])
    }

    private var canSetTimer: Bool {
        viewModel.state?.power == true && !viewModel.isWriteInFlight
    }

    private var hasTimer: Bool { viewModel.state?.offTimer.isEnabled == true }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if viewModel.state?.power != true {
                        Text("空调已关机，开机后可设置定时。")
                            .foregroundStyle(.secondary)
                    }
                    if typeSize.isAccessibilitySize {
                        Text(ACOffTimer.label(for: minutes))
                            .font(.title.bold())
                            .multilineTextAlignment(.center)
                    } else {
                        OffTimerDial(minutes: $minutes, durationLabel: ACOffTimer.label(for: minutes))
                            .frame(maxWidth: 280)
                    }
                    HStack(spacing: 12) {
                        let delays = ACOffTimer.supportedDelays
                        let index = delays.firstIndex(of: minutes) ?? 0
                        AdjustmentButton(increment: false, label: "减少 30 分钟") {
                            minutes = delays[max(index - 1, delays.startIndex)]
                        }
                        .disabled(index == delays.startIndex)
                        Text("每次 30 分钟")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                        AdjustmentButton(increment: true, label: "增加 30 分钟") {
                            minutes = delays[min(index + 1, delays.count - 1)]
                        }
                        .disabled(index == delays.count - 1)
                    }
                    .frame(maxWidth: 300)
                    if hasTimer {
                        Button("取消定时", role: .destructive) {
                            dismiss()
                            viewModel.cancelOffTimer()
                        }
                        .frame(minHeight: 44)
                    }
                }
                .disabled(!canSetTimer)
                .frame(maxWidth: .infinity)
                .padding(20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle("延时关机")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("返回") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("设定") {
                        dismiss()
                        viewModel.setOffTimer(minutes: minutes)
                    }
                    .disabled(!canSetTimer)
                }
            }
        }
        .tint(.breezeBlue)
        .presentationDetents(typeSize.isAccessibilitySize ? [.medium, .large] : [.height(hasTimer ? 510 : 450), .large])
    }
}

private struct OffTimerDial: View {
    @Binding var minutes: Int
    let durationLabel: String

    @Environment(\.isEnabled) private var isEnabled
    @GestureState private var isDragging = false
    @State private var dragAngle: Double?

    private static let delays = ACOffTimer.supportedDelays
    private static let startAngle = 135.0
    private static let sweep = 270.0
    private let thumbSize: CGFloat = 30
    private let trackStyle = StrokeStyle(lineWidth: 12, lineCap: .round)

    private var selectedIndex: Int { Self.delays.firstIndex(of: minutes) ?? 0 }
    private var lastIndex: Int { Self.delays.count - 1 }
    private var progress: Double { Double(selectedIndex) / Double(lastIndex) }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = max(0, (min(size.width, size.height) - thumbSize) / 2)
            let thumbAngle = (Self.startAngle + progress * Self.sweep) * .pi / 180

            ZStack {
                ZStack {
                    Circle()
                        .trim(from: 0, to: Self.sweep / 360)
                        .stroke(.secondary.opacity(0.2), style: trackStyle)
                    Circle()
                        .trim(from: 0, to: progress * Self.sweep / 360)
                        .stroke(Color.breezeBlue, style: trackStyle)
                }
                .frame(width: 2 * radius, height: 2 * radius)
                .rotationEffect(.degrees(Self.startAngle))

                VStack(spacing: 4) {
                    Text(durationLabel)
                        .font(.title.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Text("设定时长")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(width: 1.5 * radius)

                Circle()
                    .fill(Color(.systemBackground))
                    .overlay { Circle().strokeBorder(Color.breezeBlue, lineWidth: 4) }
                    .frame(width: thumbSize, height: thumbSize)
                    .position(x: center.x + radius * cos(thumbAngle), y: center.y + radius * sin(thumbAngle))
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isDragging) { _, dragging, _ in dragging = true }
                    .onChanged { drag in
                        guard isEnabled else { return }
                        let x = drag.location.x - center.x
                        let y = drag.location.y - center.y
                        guard hypot(x, y) >= radius * 0.55 else { return }

                        let angle = Self.angleForDrag(x: x, y: y, previous: dragAngle)
                        dragAngle = angle
                        let fraction = min(max(angle, 0), Self.sweep) / Self.sweep
                        let index = Int((fraction * Double(lastIndex)).rounded())
                        minutes = Self.delays[index]
                    }
            )
            .onChange(of: isDragging) { _, dragging in
                if !dragging { dragAngle = nil }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .opacity(isEnabled ? 1 : 0.5)
        .sensoryFeedback(.selection, trigger: minutes)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("关机时长")
        .accessibilityValue(durationLabel)
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            switch direction {
            case .increment:
                minutes = Self.delays[min(selectedIndex + 1, lastIndex)]
            case .decrement:
                minutes = Self.delays[max(selectedIndex - 1, 0)]
            @unknown default:
                break
            }
        }
    }

    private static func angleForDrag(x: CGFloat, y: CGFloat, previous: Double?) -> Double {
        let degrees = Double(atan2(y, x)) * 180 / .pi
        let offset = (degrees - startAngle + 360).truncatingRemainder(dividingBy: 360)
        if let previous {
            // 保持拖动角度连续，越过圆环缺口时仍停在同一端。
            return offset + 360 * ((previous - offset) / 360).rounded()
        }
        return offset > (sweep + 360) / 2 ? offset - 360 : offset
    }
}
