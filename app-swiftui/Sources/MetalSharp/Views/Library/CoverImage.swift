import SwiftUI

struct CoverImage: View {
    @Environment(AppModel.self) private var model
    var app: SharpApp

    var body: some View {
        Color.secondary.opacity(0.12)
            .overlay {
                if let image = model.covers[app.id] {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .offset(
                            x: (50 - app.coverPositionX) * 0.4,
                            y: (50 - app.coverPositionY) * 0.4
                        )
                } else {
                    Image(systemName: "app.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                }
            }
            .clipped()
    }
}
