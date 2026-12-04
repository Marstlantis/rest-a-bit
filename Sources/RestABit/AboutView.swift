import AppKit
import SwiftUI

struct AboutView: View {
    private static let repository = URL(string: "https://github.com/Marstlantis/rest-a-bit")!
    private static let license = repository.appendingPathComponent("blob/main/LICENSE")

    static var title: String { Copy.text("关于歇哈嘛", "About Rest a Bit") }
    let chinese: Bool

    var body: some View {
        VStack(spacing: 15) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 92, height: 92)
                .accessibilityHidden(true)

            Text(chinese ? "歇哈嘛，世界不止屏幕" : "Take a breather.\nThere’s a world beyond your screen.")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                Text(chinese ? "版本 \(version)" : "Version \(version)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 7) {
                Link(chinese ? "MIT 开源许可证" : "MIT License", destination: Self.license)
                Link("github.com/Marstlantis/rest-a-bit", destination: Self.repository)
            }
            .font(.subheadline)
        }
        .padding(.horizontal, 26)
        .padding(.top, 15)
        .padding(.bottom, 26)
        .frame(width: 355)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
