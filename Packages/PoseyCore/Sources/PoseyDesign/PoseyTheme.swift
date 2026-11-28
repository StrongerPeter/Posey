import SwiftUI

// Placeholder tokens. Peter's design session replaces this file; keep the names.
public enum PoseyTheme {
    public static let silhouette = Color(red: 0.95, green: 0.27, blue: 0.50)
    public static let silhouetteOpacity: Double = 0.6
    public static let perfect = Color(red: 0.25, green: 0.84, blue: 0.66)
    public static let good = Color(red: 1.0, green: 0.79, blue: 0.29)
    public static let miss = Color(red: 1.0, green: 0.42, blue: 0.61)
    public static let ink = Color(red: 0.93, green: 0.93, blue: 0.98)
    public static let ground = Color(red: 0.075, green: 0.067, blue: 0.157)
    public static let card = Color(red: 0.114, green: 0.102, blue: 0.22)
    public static let line = Color(red: 0.196, green: 0.18, blue: 0.34)
    public static let accent = Color(red: 0.95, green: 0.27, blue: 0.50)
    public static let onAccent = Color.white
    public static let radius: CGFloat = 20
    public static let unit: CGFloat = 8

    public static func displayFont(size: CGFloat) -> Font { .system(size: size, weight: .heavy, design: .rounded) }
    public static func bodyFont(size: CGFloat) -> Font { .system(size: size, weight: .medium, design: .rounded) }
}
