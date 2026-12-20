import SwiftUI

enum AppFont {
    static func regular(_ size: CGFloat) -> Font {
        .custom("OpenSauceSans-Regular", size: size)
    }

    static func medium(_ size: CGFloat) -> Font {
        .custom("OpenSauceSans-Medium", size: size)
    }

    static func semibold(_ size: CGFloat) -> Font {
        .custom("OpenSauceSans-SemiBold", size: size)
    }

    static func bold(_ size: CGFloat) -> Font {
        .custom("OpenSauceSans-Bold", size: size)
    }

    static func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        switch weight {
        case .medium:
            medium(size)
        case .semibold:
            semibold(size)
        case .bold, .heavy, .black:
            bold(size)
        default:
            regular(size)
        }
    }
}
