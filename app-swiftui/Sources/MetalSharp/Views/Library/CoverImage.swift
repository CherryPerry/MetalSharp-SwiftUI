import SwiftUI

struct CoverImage: View {
    @EnvironmentObject private var model: AppModel
    var app: SharpApp

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.12)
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
