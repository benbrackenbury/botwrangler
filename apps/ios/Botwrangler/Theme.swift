import UIKit

enum Theme {
  static let screenLight = UIColor(hex: 0xFCFCFC)
  static let screenDark = UIColor(hex: 0x0A0A0A)
  static let cardLight = UIColor.white
  static let cardDark = UIColor(hex: 0x18181B)
  static let groupedLight = UIColor(hex: 0xF4F4F5)
  static let groupedDark = UIColor(hex: 0x18181B)
  static let foregroundLight = UIColor(hex: 0x27272A)
  static let foregroundDark = UIColor(hex: 0xFAFAFA)
  static let mutedLight = UIColor(hex: 0x6F6F79)
  static let mutedDark = UIColor(hex: 0xA1A1AA)
  static let borderLight = UIColor(hex: 0xE4E4E7)
  static let borderDark = UIColor(hex: 0x3F3F46)
  static let primaryLight = UIColor(hex: 0x1B4ED8)
  static let primaryDark = UIColor(hex: 0xA3B3FF)
  static let workingLight = UIColor(hex: 0x0084D1)
  static let workingDark = UIColor(hex: 0x00BCFF)
  static let doneLight = UIColor(hex: 0x007A55)
  static let doneDark = UIColor(hex: 0x5EE9B5)
  static let warningLight = UIColor(hex: 0xBB4D00)
  static let warningDark = UIColor(hex: 0xFFB86A)
  static let dangerLight = UIColor(hex: 0xC10007)
  static let dangerDark = UIColor(hex: 0xFF637E)
  static let composerSurfaceLight = UIColor(hex: 0xF4F4F5).withAlphaComponent(0.94)
  static let composerSurfaceDark = UIColor(hex: 0x18181B).withAlphaComponent(0.94)

  static var screen: UIColor { dynamic(light: screenLight, dark: screenDark) }
  static var card: UIColor { dynamic(light: cardLight, dark: cardDark) }
  static var grouped: UIColor { dynamic(light: groupedLight, dark: groupedDark) }
  static var foreground: UIColor { dynamic(light: foregroundLight, dark: foregroundDark) }
  static var muted: UIColor { dynamic(light: mutedLight, dark: mutedDark) }
  static var border: UIColor { dynamic(light: borderLight, dark: borderDark) }
  static var primary: UIColor { dynamic(light: primaryLight, dark: primaryDark) }
  static var working: UIColor { dynamic(light: workingLight, dark: workingDark) }
  static var done: UIColor { dynamic(light: doneLight, dark: doneDark) }
  static var warning: UIColor { dynamic(light: warningLight, dark: warningDark) }
  static var danger: UIColor { dynamic(light: dangerLight, dark: dangerDark) }
  static var composerSurface: UIColor { dynamic(light: composerSurfaceLight, dark: composerSurfaceDark) }
  static var hairline: UIColor { border.withAlphaComponent(0.7) }

  static let titleFont = UIFont.systemFont(ofSize: 18, weight: .heavy)
  static let bodyFont = UIFont.systemFont(ofSize: 16, weight: .regular)
  static let secondaryFont = UIFont.systemFont(ofSize: 14, weight: .regular)
  static let captionFont = UIFont.systemFont(ofSize: 12, weight: .medium)

  static func applyChrome() {
    let appearance = UINavigationBarAppearance()
    if #available(iOS 26.0, *) {
      appearance.configureWithTransparentBackground()
    } else {
      appearance.configureWithDefaultBackground()
    }
    appearance.shadowColor = .clear
    appearance.titleTextAttributes = [
      .font: titleFont,
      .foregroundColor: foreground,
    ]
    appearance.largeTitleTextAttributes = [
      .font: UIFont.systemFont(ofSize: 32, weight: .heavy),
      .foregroundColor: foreground,
    ]
    let navigationBar = UINavigationBar.appearance()
    navigationBar.standardAppearance = appearance
    navigationBar.scrollEdgeAppearance = appearance
    navigationBar.compactAppearance = appearance
    navigationBar.compactScrollEdgeAppearance = appearance
    navigationBar.tintColor = primary

    let tab = UITabBarAppearance()
    tab.configureWithDefaultBackground()
    UITabBar.appearance().standardAppearance = tab
    UITabBar.appearance().scrollEdgeAppearance = tab
    UITabBar.appearance().tintColor = primary
  }

  private static func dynamic(light: UIColor, dark: UIColor) -> UIColor {
    UIColor { traits in
      traits.userInterfaceStyle == .dark ? dark : light
    }
  }
}

extension UIColor {
  convenience init(hex: UInt32, alpha: CGFloat = 1) {
    self.init(
      red: CGFloat((hex >> 16) & 0xFF) / 255,
      green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255,
      alpha: alpha
    )
  }
}
