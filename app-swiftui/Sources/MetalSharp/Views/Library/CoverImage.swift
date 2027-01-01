import SwiftUI

struct CoverImage: View {
    @Environment(AppModel.self) private var model
    var app: SharpApp

    var body: some View {
        Color.secondary.opacity(0.12)
            .overlay {
                GeometryReader { proxy in
                    if let image = model.covers[app.id] {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .offset(
                                x: (50 - app.coverPositionX) / 100 * proxy.size.width * 0.4,
                                y: (50 - app.coverPositionY) / 100 * proxy.size.height * 0.4
                            )
                    } else {
                        Image(systemName: "app.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                }
            }
            .clipped()
    }
}
