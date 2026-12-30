import SwiftUI

extension Color {
    #if os(iOS)
    static var jade:Color {KeyboardLook.current.prefs.palette(0x01665B, 0x7BEACA,amount:100)}
    static let accentInk = adaptive(0xFFFFFF, 0x062F2B)
    static var board:Color {KeyboardLook.current.prefs.palette(0xDCE3E6, 0x1D2529,amount:18)}
    static var cap:Color {KeyboardLook.current.prefs.palette(0xFDFEFE, 0x404C52,amount:5)}
    static var function:Color {KeyboardLook.current.prefs.palette(0xBAC9CF, 0x2D383F,amount:19)}
    static var panel:Color {KeyboardLook.current.prefs.palette(0xF5F9F9, 0x263338,amount:7)}
    static var mist:Color {KeyboardLook.current.prefs.palette(0xD3F0E6, 0x163D36,amount:16)}
    static let ink = adaptive(0x142D31, 0xF4F7F6)
    static let mutedInk = adaptive(0x486167, 0xBDCED1)
    static var paper:Color {KeyboardLook.current.prefs.palette(0xF2F6F4, 0x101A1D,amount:6)}
    static let sheetInk = adaptive(0xFFFFFF, 0x1B292C)
    static let leaf = adaptive(0xCCF48A, 0xCCF48A)
    #else
    static var jade:Color {KeyboardLook.current.prefs.palette(0x026B60, 0x71E4C7,amount:100)}
    static let accentInk = adaptive(0xFFFFFF, 0x062E28)
    static var board:Color {KeyboardLook.current.prefs.palette(0xDFE5E9, 0x20262D,amount:18)}
    static var cap:Color {KeyboardLook.current.prefs.palette(0xFFFFFF, 0x424A52,amount:5)}
    static var function:Color {KeyboardLook.current.prefs.palette(0xC4CED5, 0x303840,amount:19)}
    static var panel:Color {KeyboardLook.current.prefs.palette(0xF8FAFB, 0x2A323A,amount:7)}
    static var mist:Color {KeyboardLook.current.prefs.palette(0xE2F4EE, 0x1E403B,amount:16)}
    static let ink = adaptive(0x15252B, 0xF1F4F4)
    static let mutedInk = adaptive(0x4D606A, 0xC5CED6)
    #endif
    static func adaptive(_ light: Int, _ dark: Int) -> Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { style in
            let rgb = style.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
        #else
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
        #endif
    }
}
