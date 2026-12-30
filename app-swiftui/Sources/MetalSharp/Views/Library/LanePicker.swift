import SwiftUI

struct LanePicker<Label: View>: View {
    let variant: Variant
    let engine: String
    let select: (Lane) -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Picker(selection: Binding<Lane?>(
            get: { variant.lane(for: engine) },
            set: { if let lane = $0 { select(lane) } }
        )) {
            ForEach(variant.lanes) { lane in
                Text(lane.title).tag(Optional(lane))
            }
        } label: {
            label
        }
    }
}

extension LanePicker where Label == Text {
    init(_ title: String, variant: Variant, engine: String, select: @escaping (Lane) -> Void) {
        self.init(variant: variant, engine: engine, select: select) { Text(title) }
    }
}
