import SwiftUI

/// 1:1 software simulator of the Codex Micro face (spec FR-019, plan "Panel Visual
/// Design"): white shell, gray plate with corner screws, rotary knob (reasoning),
/// six frosted Agent Keys, black joystick (thread switcher), white command keys
/// ⚡ ✓ ✗ ↗, LED cluster + compact button, wide mic bar (new task), and a stop key.
/// Every control renders as a raised keycap with real press travel, like the
/// physical device. Brand engravings are intentionally not reproduced (FR-018).
struct DeviceFaceView: View {
    let appState: AppState
    let dispatcher: ActionDispatcher
    let presetsStore: WorkflowPresetsStore
    let reasoningStore: ReasoningLevelStore

    @State private var showingNewTask = false
    @State private var showingWorkflows = false

    private static let keysPerPage = 6

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "arrow.up")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.black.opacity(0.30))
                .accessibilityHidden(true)
            KeyRow {
                KnobView(store: reasoningStore)
                agentKey(at: 0)
                agentKey(at: 1)
                JoystickView(appState: appState)
            }
            KeyRow {
                agentKey(at: 2)
                agentKey(at: 3)
                agentKey(at: 4)
                agentKey(at: 5)
            }
            KeyRow {
                workflowKey
                CommandKey(symbol: "checkmark.circle", label: "Approve", enabled: hasApprovable) {
                    await dispatcher.perform(.approve, target: nil)
                }
                CommandKey(symbol: "xmark.circle", label: "Reject", enabled: hasApprovable) {
                    await dispatcher.perform(.reject, target: nil)
                }
                CommandKey(
                    symbol: "arrow.up.right", label: "Open in Codex",
                    enabled: appState.focusedThreadID != nil
                ) {
                    await dispatcher.perform(.focusThread, target: nil)
                }
            }
            bottomRow
            captionLine
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(DeviceChrome.plate)
        )
        .overlay(ScrewsOverlay())
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 28)
                .fill(DeviceChrome.shell)
        )
    }

    // MARK: - Rows

    private var bottomRow: some View {
        HStack(spacing: 10) {
            LedClusterView(connection: appState.connection) {
                appState.panelMode = .compact
            }
            .frame(width: DeviceChrome.keySize)
            if showingNewTask {
                NewTaskBarField(dispatcher: dispatcher, isPresented: $showingNewTask)
                    .frame(height: DeviceChrome.keySize * 0.78)
            } else {
                MicBarView {
                    showingNewTask = true
                }
                .frame(height: DeviceChrome.keySize * 0.78)
            }
            CommandKey(symbol: "stop.fill", label: "Stop thread", enabled: hasStoppable) {
                await dispatcher.perform(.stopThread, target: nil)
            }
        }
        .animation(.easeOut(duration: 0.15), value: showingNewTask)
    }

    private var captionLine: some View {
        Group {
            if let feedback = appState.actionFeedback {
                Text(feedback)
            } else if let focused = appState.target(explicit: nil) {
                Text("\(focused.displayName) — \(style(for: focused.state).label)\(pageSuffix)")
            } else {
                Text(
                    appState.slottedThreads.isEmpty
                        ? "No agent threads yet" : "Click a key or use the joystick\(pageSuffix)")
            }
        }
        .font(.caption)
        .foregroundStyle(.black.opacity(0.45))
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.15), value: appState.actionFeedback)
    }

    private var pageSuffix: String {
        let pages = pageCount
        return pages > 1 ? "  ·  page \(currentPage + 1)/\(pages)" : ""
    }

    // MARK: - Agent key paging (joystick moves focus; the grid follows it)

    private var pageCount: Int {
        max(1, (appState.slottedThreads.count + Self.keysPerPage - 1) / Self.keysPerPage)
    }

    private var currentPage: Int {
        let slotted = appState.slottedThreads
        guard let focused = appState.focusedThreadID,
            let index = slotted.firstIndex(where: { $0.id == focused })
        else { return 0 }
        return index / Self.keysPerPage
    }

    private func agentKey(at position: Int) -> some View {
        let slotted = appState.slottedThreads
        let index = currentPage * Self.keysPerPage + position
        let thread = index < slotted.count ? slotted[index] : nil
        return AgentKeyView(
            thread: thread,
            isFocused: thread != nil && thread?.id == appState.focusedThreadID
        ) {
            if let thread {
                appState.focusedThreadID = thread.id
            }
        }
    }

    private var workflowKey: some View {
        Button {
            showingWorkflows.toggle()
        } label: {
            CommandKeyFace(symbol: "bolt", enabled: true)
        }
        .buttonStyle(KeycapButtonStyle())
        .popover(isPresented: $showingWorkflows, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(presetsStore.presets) { preset in
                    Button {
                        showingWorkflows = false
                        Task { await dispatcher.perform(.workflow(presetID: preset.id), target: nil) }
                    } label: {
                        Text(preset.name)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .frame(minWidth: 130)
        }
        .help("Run a workflow")
        .accessibilityLabel("Workflow actions")
    }

    private var hasApprovable: Bool {
        appState.orderedThreads.contains { $0.pendingApproval != nil }
    }

    private var hasStoppable: Bool {
        appState.orderedThreads.contains { $0.state == .running }
    }
}

/// Chassis colors and metrics shared by the device parts.
enum DeviceChrome {
    static let shell = Color(red: 0.97, green: 0.97, blue: 0.96)
    static let plate = Color(red: 0.865, green: 0.865, blue: 0.855)
    static let keyWhite = Color(red: 0.985, green: 0.985, blue: 0.98)
    static let keyWhiteLower = Color(red: 0.93, green: 0.93, blue: 0.92)
    static let keySide = Color(red: 0.76, green: 0.76, blue: 0.74)
    static let frosted = Color(red: 0.84, green: 0.84, blue: 0.83)
    static let frostedSide = Color(red: 0.70, green: 0.70, blue: 0.69)
    static let stemIdle = Color(red: 0.62, green: 0.60, blue: 0.72)  // the purple switch stem
    static let keySize: CGFloat = 76
    static let keyCorner: CGFloat = 17
    /// Physical key travel in points when pressed.
    static let travel: CGFloat = 3
}

private struct KeyRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 10) { content }
            .frame(height: DeviceChrome.keySize + DeviceChrome.travel)
    }
}

// MARK: - Press mechanics (simulator feel)

private struct KeycapPressedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    fileprivate var keycapPressed: Bool {
        get { self[KeycapPressedKey.self] }
        set { self[KeycapPressedKey.self] = newValue }
    }
}

/// Feeds the button's pressed state into the keycap so its face travels down
/// onto the side wall — the click feels like the mechanical switch.
struct KeycapButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.keycapPressed, configuration.isPressed)
    }
}

/// A raised keycap: dark side wall below, travelling face on top.
private struct Keycap<Face: View>: View {
    let sideColor: Color
    var cornerRadius: CGFloat = DeviceChrome.keyCorner
    @ViewBuilder let face: Face

    @Environment(\.keycapPressed) private var pressed

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(sideColor)
                .offset(y: DeviceChrome.travel + 0.5)
                .shadow(color: .black.opacity(0.22), radius: 2.5, y: 2)
            face
                .offset(y: pressed ? DeviceChrome.travel : 0)
        }
        .animation(.spring(response: 0.14, dampingFraction: 0.65), value: pressed)
    }
}

// MARK: - Agent Key (frosted keycap with glowing switch)

private struct AgentKeyView: View {
    let thread: AgentThread?
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        let keyStyle = thread.map { style(for: $0.state) }
        let lit = keyStyle?.isLit == true
        Button(action: action) {
            Keycap(sideColor: DeviceChrome.frostedSide) {
                ZStack {
                    // Keycap face: frosted translucent, floods with color when lit.
                    RoundedRectangle(cornerRadius: DeviceChrome.keyCorner)
                        .fill(lit ? keyStyle!.color.opacity(0.60) : DeviceChrome.frosted)
                        .shadow(
                            color: lit ? keyStyle!.color.opacity(0.55) : .clear,
                            radius: 8)
                    // Inner frosted cap.
                    RoundedRectangle(cornerRadius: 11)
                        .fill(.white.opacity(lit ? 0.50 : 0.35))
                        .padding(9)
                    // The switch stem, visible through the cap like the hardware.
                    Circle()
                        .fill(lit ? keyStyle!.color : DeviceChrome.stemIdle.opacity(0.55))
                        .frame(width: 17, height: 17)
                        .shadow(color: lit ? keyStyle!.color.opacity(0.9) : .clear, radius: 6)
                    if let keyStyle, thread != nil {
                        Image(systemName: keyStyle.systemSymbol)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.black.opacity(lit ? 0.35 : 0.18))
                            .offset(x: 23, y: 23)
                            .symbolEffect(.pulse, options: .repeating, isActive: keyStyle.motion == .pulse)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: DeviceChrome.keyCorner)
                        .strokeBorder(
                            isFocused ? .black.opacity(0.45) : .black.opacity(0.06),
                            lineWidth: isFocused ? 1.5 : 1
                        )
                )
            }
            .frame(width: DeviceChrome.keySize, height: DeviceChrome.keySize)
        }
        .buttonStyle(KeycapButtonStyle())
        .disabled(thread == nil)
        .help(tooltip)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isFocused ? .isSelected : [])
    }

    private var tooltip: String {
        guard let thread else { return "Empty agent key" }
        if let approval = thread.pendingApproval {
            return "\(thread.displayName) — \(approval.summary)"
        }
        return "\(thread.displayName) — \(style(for: thread.state).label)"
    }

    private var accessibilityText: String {
        guard let thread else { return "Empty agent key" }
        return "\(thread.displayName), \(style(for: thread.state).label)"
    }
}

// MARK: - Knob (reasoning dial)

private struct KnobView: View {
    let store: ReasoningLevelStore

    var body: some View {
        Button {
            store.cycle()
        } label: {
            KnobFace(store: store)
        }
        .buttonStyle(KeycapButtonStyle())
        .help("Reasoning effort: \(store.selected) — click to change")
        .accessibilityLabel("Reasoning effort dial")
        .accessibilityValue(store.selected)
    }
}

private struct KnobFace: View {
    let store: ReasoningLevelStore

    @Environment(\.keycapPressed) private var pressed

    var body: some View {
        ZStack {
            // Cylinder body with machined rim.
            Circle()
                .fill(
                    RadialGradient(
                        colors: [DeviceChrome.keyWhite, DeviceChrome.keyWhiteLower],
                        center: .init(x: 0.4, y: 0.35), startRadius: 4, endRadius: 42
                    )
                )
                .shadow(color: .black.opacity(0.25), radius: 2.5, y: 2)
            Circle()
                .strokeBorder(.black.opacity(0.08), lineWidth: 1)
            // Diagonal-cut shading, like the machined flat on the hardware knob.
            Circle()
                .trim(from: 0, to: 0.5)
                .fill(.black.opacity(0.06))
                .padding(1)
                .rotationEffect(indicatorAngle)
            // Indicator line rotates with the selected level.
            Capsule()
                .fill(.black.opacity(0.55))
                .frame(width: 3, height: DeviceChrome.keySize * 0.42)
                .offset(y: -DeviceChrome.keySize * 0.21)
                .rotationEffect(indicatorAngle)
        }
        .frame(width: DeviceChrome.keySize, height: DeviceChrome.keySize)
        .scaleEffect(pressed ? 0.955 : 1.0)
        .animation(.spring(duration: 0.25), value: store.selected)
        .animation(.spring(response: 0.14, dampingFraction: 0.65), value: pressed)
    }

    private var indicatorAngle: Angle {
        let levels = store.available
        guard levels.count > 1, let index = levels.firstIndex(of: store.selected) else {
            return .degrees(0)
        }
        let fraction = Double(index) / Double(levels.count - 1)
        return .degrees(-120 + fraction * 240)
    }
}

// MARK: - Joystick (thread switcher, tilts like the real stick)

private struct JoystickView: View {
    let appState: AppState

    @State private var tilt: CGFloat = 0

    var body: some View {
        ZStack {
            // The hardware marks the joystick with a dashed square outline.
            RoundedRectangle(cornerRadius: DeviceChrome.keyCorner)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.3, dash: [4, 3]))
                .foregroundStyle(.black.opacity(0.4))
            // The stick cap tilts toward the pressed side.
            ZStack {
                Circle()
                    .fill(.black.opacity(0.9))
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1.5)
                ForEach(0..<4, id: \.self) { index in
                    Circle()
                        .fill(.white.opacity(0.30))
                        .frame(width: 4, height: 4)
                        .offset(
                            x: [0, 0, -18, 18][index],
                            y: [-18, 18, 0, 0][index]
                        )
                }
            }
            .padding(8)
            .offset(x: tilt)
            .rotation3DEffect(.degrees(tilt * 3), axis: (x: 0, y: 1, z: 0))
            HStack(spacing: 0) {
                Button {
                    nudge(-1)
                    appState.focusPrevious()
                } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Previous thread")
                Button {
                    nudge(1)
                    appState.focusNext()
                } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next thread")
            }
            .clipShape(Circle())
        }
        .frame(width: DeviceChrome.keySize, height: DeviceChrome.keySize)
        .help("Switch focused thread")
    }

    private func nudge(_ direction: CGFloat) {
        withAnimation(.spring(response: 0.12, dampingFraction: 0.5)) {
            tilt = direction * 3.5
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(140))
            withAnimation(.spring(response: 0.18, dampingFraction: 0.55)) {
                tilt = 0
            }
        }
    }
}

// MARK: - Command keys (white keycaps)

private struct CommandKey: View {
    let symbol: String
    let label: String
    let enabled: Bool
    let action: @MainActor () async -> ActionOutcome

    var body: some View {
        Button {
            Task { _ = await action() }
        } label: {
            CommandKeyFace(symbol: symbol, enabled: enabled)
        }
        .buttonStyle(KeycapButtonStyle())
        .disabled(!enabled)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct CommandKeyFace: View {
    let symbol: String
    let enabled: Bool

    var body: some View {
        Keycap(sideColor: DeviceChrome.keySide) {
            ZStack {
                RoundedRectangle(cornerRadius: DeviceChrome.keyCorner)
                    .fill(
                        LinearGradient(
                            colors: [
                                DeviceChrome.keyWhite.opacity(enabled ? 1.0 : 0.75),
                                DeviceChrome.keyWhiteLower.opacity(enabled ? 1.0 : 0.75),
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                // Thin-outline glyph, like the hardware's engraved keycaps.
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(.black.opacity(enabled ? 0.7 : 0.2))
            }
        }
        .frame(width: DeviceChrome.keySize, height: DeviceChrome.keySize)
    }
}

// MARK: - Bottom row: LEDs, mic bar, new-task field

private struct LedClusterView: View {
    let connection: CodexConnection
    let toggleCompact: () -> Void

    @State private var dotPressed = false

    var body: some View {
        HStack(spacing: 6) {
            VStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { index in
                    Capsule()
                        .fill(ledColor(index))
                        .frame(width: 9, height: 4.5)
                        .rotationEffect(.degrees(-30))
                }
            }
            .accessibilityLabel(connectionLabel)
            Button(action: toggleCompact) {
                Circle()
                    .fill(.black.opacity(0.85))
                    .frame(width: 22, height: 22)
                    .scaleEffect(dotPressed ? 0.85 : 1.0)
            }
            .buttonStyle(.plain)
            .pressAction($dotPressed)
            .help("Compact mode")
            .accessibilityLabel("Switch to compact mode")
        }
    }

    private func ledColor(_ index: Int) -> Color {
        if case .connected = connection {
            return HardwarePalette.unread.opacity(index == 0 ? 1 : 0.45)
        }
        return .black.opacity(0.15)
    }

    private var connectionLabel: String {
        if case .connected = connection { return "Connected to Codex" }
        return "Not connected to Codex"
    }
}

extension View {
    /// Tracks raw press state for non-keycap controls (the compact dot).
    fileprivate func pressAction(_ pressed: Binding<Bool>) -> some View {
        simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed.wrappedValue = true }
                .onEnded { _ in pressed.wrappedValue = false }
        )
        .animation(.spring(response: 0.14, dampingFraction: 0.65), value: pressed.wrappedValue)
    }
}

private struct MicBarView: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Keycap(sideColor: DeviceChrome.keySide, cornerRadius: 15) {
                RoundedRectangle(cornerRadius: 15)
                    .fill(
                        LinearGradient(
                            colors: [DeviceChrome.keyWhite, DeviceChrome.keyWhiteLower],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    .overlay(
                        Image(systemName: "mic")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.black.opacity(0.6))
                    )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(KeycapButtonStyle())
        .help("Start a new Codex task")
        .accessibilityLabel("New task")
    }
}

private struct NewTaskBarField: View {
    let dispatcher: ActionDispatcher
    @Binding var isPresented: Bool
    @State private var prompt = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            TextField("New task for Codex…", text: $prompt)
                .textFieldStyle(.plain)
                .font(.caption)
                .foregroundStyle(.black)
                .focused($focused)
                .onSubmit { submit() }
                .padding(.leading, 10)
            Button {
                submit()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .foregroundStyle(.black.opacity(0.6))
            }
            .buttonStyle(.plain)
            .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .padding(.trailing, 6)
        }
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 15)
                .fill(.white)
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1.5)
        )
        .onAppear { focused = true }
        .onExitCommand { isPresented = false }
        .accessibilityLabel("New task prompt")
    }

    private func submit() {
        let text = prompt
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        prompt = ""
        isPresented = false
        Task { _ = await dispatcher.submitNewTask(prompt: text) }
    }
}

// MARK: - Chassis screws

private struct ScrewsOverlay: View {
    var body: some View {
        GeometryReader { proxy in
            ForEach(corners(in: proxy.size), id: \.debugDescription) { point in
                ZStack {
                    Circle().fill(.black.opacity(0.55))
                    Image(systemName: "hexagon")
                        .font(.system(size: 4, weight: .bold))
                        .foregroundStyle(.white.opacity(0.4))
                }
                .frame(width: 10, height: 10)
                .position(point)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func corners(in size: CGSize) -> [CGPoint] {
        let inset: CGFloat = 11
        return [
            CGPoint(x: inset, y: inset),
            CGPoint(x: size.width - inset, y: inset),
            CGPoint(x: inset, y: size.height - inset),
            CGPoint(x: size.width - inset, y: size.height - inset),
        ]
    }
}
