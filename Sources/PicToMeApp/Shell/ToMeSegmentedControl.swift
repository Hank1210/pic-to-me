import AppKit
import SwiftUI

/// Segment-Schalter für die Toolbar. Anders als der `Picker` von SwiftUI kennt er für jedes Segment einen eigenen
/// Hinweis und kann einzelne sperren.
struct ToMeSegmentedControl: NSViewRepresentable {
    struct Segment: Equatable {
        let title: String
        let help: String
        var isEnabled = true
    }

    let label: String
    let segments: [Segment]
    let selection: Int?
    let select: (Int) -> Void

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: segments.map(\.title), trackingMode: .selectOne,
                                         target: context.coordinator, action: #selector(Coordinator.changed(_:)))
        control.setContentHuggingPriority(.required, for: .horizontal)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.owner = self
        control.segmentCount = segments.count
        for (index, segment) in segments.enumerated() {
            control.setLabel(segment.title, forSegment: index)
            control.setToolTip(segment.help, forSegment: index)
            control.setEnabled(segment.isEnabled, forSegment: index)
        }
        control.selectedSegment = selection ?? -1
        control.setAccessibilityLabel(label)
    }

    func makeCoordinator() -> Coordinator { Coordinator(owner: self) }

    @MainActor final class Coordinator: NSObject {
        var owner: ToMeSegmentedControl

        init(owner: ToMeSegmentedControl) { self.owner = owner }

        @objc func changed(_ sender: NSSegmentedControl) {
            let chosen = sender.selectedSegment
            // Die Auswahl folgt dem Modell: Lehnt es den Wechsel ab, bleibt das bisherige Segment markiert.
            sender.selectedSegment = owner.selection ?? -1
            owner.select(chosen)
        }
    }
}
