import SwiftUI

let surfaceRGB: UInt32 = 0xffffff
let surfaceColor = Color(rgb: surfaceRGB)
let textStrongRGB: UInt32 = 0x303744
let textStrong = Color(rgb: textStrongRGB)
let textSecondary = Color(rgb: 0x626b7b)
let hourLabelColor = Color(rgb: 0x5f636e)
let line = Color(rgb: 0xf4f4f5)
let accent = Color(rgb: 0xff6b50)

let birthdaysRGB: UInt32 = 0xf2ad3d
let personalRGB: UInt32 = 0xe86bb5
let workRGB: UInt32 = 0x7283db
let healthRGB: UInt32 = 0x42beb9

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

func mixed(_ first: UInt32, _ second: UInt32, weight: Double) -> Color {
    let rgb = [16, 8, 0].reduce(UInt32(0)) { value, shift in
        let a = Double((first >> shift) & 255)
        let b = Double((second >> shift) & 255)
        return value | (UInt32((a * weight + b * (1 - weight)).rounded()) << shift)
    }
    return Color(rgb: rgb)
}
