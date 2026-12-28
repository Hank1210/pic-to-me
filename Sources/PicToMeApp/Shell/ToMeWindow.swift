import SwiftUI

/// Das gemeinsame Fenster: Seitenleiste, Arbeitsfläche mit Statusleiste, Inspektor. Die Toolbar gehört zur Arbeitsfläche
/// und kommt über `.toolbar` am Inhalt herein.
struct ToMeWindow<Sidebar: View, Canvas: View, Inspector: View, Status: View, StatusTools: View>: View {
    @Bindable var state: ToMeShellState
    let title: String
    let subtitle: String
    let badge: ToMeBadge
    @ViewBuilder let sidebar: Sidebar
    @ViewBuilder let canvas: Canvas
    @ViewBuilder let inspector: Inspector
    @ViewBuilder let status: Status
    @ViewBuilder let statusTools: StatusTools

    var body: some View {
        NavigationSplitView(columnVisibility: sidebarVisibility) {
            sidebar
                .navigationSplitViewColumnWidth(min: ToMeTokens.sidebarWidth.lowerBound,
                                                ideal: ToMeTokens.idealSidebarWidth,
                                                max: ToMeTokens.sidebarWidth.upperBound)
        } detail: {
            VStack(spacing: 0) {
                canvas.frame(maxWidth: .infinity, maxHeight: .infinity)
                ToMeStatusBar(badge: badge) { status } trailing: { statusTools }
            }
            .frame(minWidth: ToMeTokens.minimumCanvasWidth)
            .navigationTitle(title)
            .navigationSubtitle(Text(verbatim: subtitle))
            .inspector(isPresented: $state.showsInspector) {
                inspector
                    .inspectorColumnWidth(min: ToMeTokens.inspectorWidth.lowerBound,
                                          ideal: ToMeTokens.idealInspectorWidth,
                                          max: ToMeTokens.inspectorWidth.upperBound)
            }
        }
        .frame(minWidth: ToMeTokens.minimumWindow.width, minHeight: ToMeTokens.minimumWindow.height)
    }

    private var sidebarVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(get: { state.showsSidebar ? .all : .detailOnly }, set: { state.showsSidebar = $0 != .detailOnly })
    }
}
