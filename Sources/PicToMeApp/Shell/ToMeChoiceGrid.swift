import SwiftUI

/// Feste Werte als gleich breite Knöpfe im Raster; höchstens einer ist gewählt.
struct ToMeChoiceGrid<Value: Hashable>: View {
    let values: [Value]
    let selected: Value?
    var columns = 3
    let title: (Value) -> String
    let help: (Value) -> String
    /// `nil`, wenn der gewählte Wert noch einmal angeklickt wird.
    let select: (Value?) -> Void

    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(Array(stride(from: 0, to: values.count, by: columns)), id: \.self) { start in
                GridRow {
                    ForEach(values[start..<min(start + columns, values.count)], id: \.self) { value in
                        Toggle(isOn: Binding(get: { selected == value }, set: { select($0 ? value : nil) })) {
                            Text(verbatim: title(value)).monospacedDigit().frame(maxWidth: .infinity)
                        }
                        .toggleStyle(.button)
                        .help(help(value))
                    }
                }
            }
        }
    }
}
