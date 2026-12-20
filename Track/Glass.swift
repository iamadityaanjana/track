import SwiftUI

extension View {
    /// Liquid Glass on iOS 26+, tinted material on earlier systems.
    /// Glass refracts what is behind it, so it must sit over `TrackBackground` or other content, never over flat white.
    @ViewBuilder
    func liquidGlass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(glass(tint: tint, interactive: interactive), in: shape)
        } else if let tint {
            self.background(tint, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }

    @available(iOS 26.0, *)
    private func glass(tint: Color?, interactive: Bool) -> Glass {
        var glass = Glass.regular
        if let tint { glass = glass.tint(tint) }
        if interactive { glass = glass.interactive() }
        return glass
    }
}

/// Groups nearby glass elements so they blend and morph together, as Apple recommends.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// Soft colour field behind every screen so glass has something to refract.
struct TrackBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.62, green: 0.84, blue: 0.97),
                    Color(red: 0.84, green: 0.93, blue: 0.99),
                    Color(red: 0.93, green: 0.96, blue: 0.99),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            Circle()
                .fill(Color(red: 0.45, green: 0.78, blue: 0.98).opacity(0.55))
                .frame(width: 320, height: 320)
                .blur(radius: 60)
                .offset(x: -120, y: -260)
            Circle()
                .fill(Color(red: 0.70, green: 0.62, blue: 0.98).opacity(0.28))
                .frame(width: 280, height: 280)
                .blur(radius: 70)
                .offset(x: 150, y: 120)
            Circle()
                .fill(Color(red: 0.55, green: 0.90, blue: 0.86).opacity(0.35))
                .frame(width: 300, height: 300)
                .blur(radius: 70)
                .offset(x: -80, y: 380)
        }
        .ignoresSafeArea()
    }
}
