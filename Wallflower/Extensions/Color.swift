//
//  Color.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 11/07/2020.
//

import Foundation
import SwiftUI

extension Color {
    static public var textColor: Color {
        Color("TextColor")
    }
    
    static public var invertedTextColor: Color {
        Color("InvertedTextColor")
    }
    
    /// Deep sage from the app icon's leaf. The same in light and dark mode, so white text on it
    /// stays readable (flair, for example).
    static public var fern: Color {
        Color("Fern")
    }
    
    /// The yellow of the icon's flower centre.
    static public var pollen: Color {
        Color("Pollen")
    }
    
    /// A soft neutral grey for placeholders.
    static public var mist: Color {
        Color("Mist")
    }
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (1, 1, 1, 0)
        }
        
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue:  Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
