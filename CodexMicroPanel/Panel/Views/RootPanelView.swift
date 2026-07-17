import SwiftUI

/// Root content of the floating panel: the device face itself (spec FR-019), with an
/// aura around the chassis glowing in the aggregate status color like the hardware.
struct RootPanelView: View {
    let appState: AppState
    let dispatcher: ActionDispatcher
    let presetsStore: WorkflowPresetsStore
    let reasoningStore: ReasoningLevelStore

    var body: some View {
        let aura = style(for: appState.aggregate)
        Group {
            if case .connected = appState.connection {
                if appState.panelMode == .compact {
                    CompactStripView(appState: appState) {
                        appState.panelMode = .expanded
                    }
                    .fixedSize()
                } else {
                    DeviceFaceView(
                        appState: appState,
                        dispatcher: dispatcher,
                        presetsStore: presetsStore,
                        reasoningStore: reasoningStore
                    )
                }
            } else {
                // Disconnected states render on the same chassis (FR-014).
                DisconnectedView(connection: appState.connection)
                    .frame(width: 280)
                    .padding(11)
                    .background(
                        RoundedRectangle(cornerRadius: 22)
                            .fill(DeviceChrome.shell)
                    )
            }
        }
        // The device aura: rim light in the aggregate state color, like the product shots.
        .shadow(color: aura.color.opacity(aura.isLit ? 0.32 : 0.14), radius: 13)
        .environment(\.colorScheme, .light)
        .padding(12)  // Breathing room for the glow.
    }
}
