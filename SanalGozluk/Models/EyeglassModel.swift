import Foundation
import SwiftUI
import UIKit

enum EyeglassCategory: String, CaseIterable, Identifiable, Codable {
    case all = "Tümü"
    case optik = "Optik"
    case gunes = "Güneş"

    var id: String { rawValue }
}

enum EyeglassFrameStyle: String, Codable {
    case rectangular
    case round
    case square
    case aviator
    case wayfarer
    case catEye
}

struct EyeglassSpec: Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let category: EyeglassCategory
    let style: EyeglassFrameStyle
    let frameHex: UInt32
    let templeHex: UInt32
    let lensHex: UInt32
    let lensOpacity: CGFloat
    let frameMetalness: CGFloat
    let frameRoughness: CGFloat
    /// Metre cinsinden genişlik (ARKit 3B ölçeklendirme için; ortalama insan yüz genişliği ~0.145m)
    let totalWidthMeters: Float
    /// İsteğe bağlı Blender/RealityKit .usdz dosya adı (Resources/Models/ altında)
    let usdzFilename: String?

    var frameUIColor: UIColor { UIColor(hex: frameHex) }
    var templeUIColor: UIColor { UIColor(hex: templeHex) }
    var lensUIColor: UIColor { UIColor(hex: lensHex) }
    var previewColor: Color { Color(uiColor: frameUIColor) }
}

enum EyeglassCatalog {
    static let all: [EyeglassSpec] = [
        EyeglassSpec(
            id: "optik_klasik_dikdortgen",
            name: "Klasik Dikdörtgen",
            subtitle: "Siyah Asetat · Optik",
            category: .optik,
            style: .rectangular,
            frameHex: 0x1A1A1D,
            templeHex: 0x222226,
            lensHex: 0xDCEEF8,
            lensOpacity: 0.16,
            frameMetalness: 0.15,
            frameRoughness: 0.30,
            totalWidthMeters: 0.142,
            usdzFilename: nil
        ),
        EyeglassSpec(
            id: "optik_yuvarlak_retro",
            name: "Yuvarlak Retro",
            subtitle: "Altın Metal · Optik",
            category: .optik,
            style: .round,
            frameHex: 0xC6A259,
            templeHex: 0xB8934A,
            lensHex: 0xE8F3FA,
            lensOpacity: 0.14,
            frameMetalness: 0.88,
            frameRoughness: 0.22,
            totalWidthMeters: 0.136,
            usdzFilename: nil
        ),
        EyeglassSpec(
            id: "optik_koseli_kristal",
            name: "Köşeli Kristal",
            subtitle: "Şeffaf Gri · Optik",
            category: .optik,
            style: .square,
            frameHex: 0x8F9BA6,
            templeHex: 0x7A8793,
            lensHex: 0xE4F1F7,
            lensOpacity: 0.18,
            frameMetalness: 0.10,
            frameRoughness: 0.18,
            totalWidthMeters: 0.144,
            usdzFilename: nil
        ),
        EyeglassSpec(
            id: "gunes_aviator",
            name: "Aviator",
            subtitle: "Altın / Koyu Yeşil Cam",
            category: .gunes,
            style: .aviator,
            frameHex: 0xD4AF5A,
            templeHex: 0xC29C47,
            lensHex: 0x1B362A,
            lensOpacity: 0.78,
            frameMetalness: 0.92,
            frameRoughness: 0.18,
            totalWidthMeters: 0.146,
            usdzFilename: nil
        ),
        EyeglassSpec(
            id: "gunes_wayfarer",
            name: "Wayfarer",
            subtitle: "Mat Siyah / Füme Cam",
            category: .gunes,
            style: .wayfarer,
            frameHex: 0x151517,
            templeHex: 0x1E1E21,
            lensHex: 0x1C1E22,
            lensOpacity: 0.84,
            frameMetalness: 0.08,
            frameRoughness: 0.55,
            totalWidthMeters: 0.148,
            usdzFilename: nil
        ),
        EyeglassSpec(
            id: "gunes_cateye",
            name: "Cat-Eye Bordo",
            subtitle: "Bordo / Kahve Cam",
            category: .gunes,
            style: .catEye,
            frameHex: 0x5E1F2A,
            templeHex: 0x4E1922,
            lensHex: 0x36221B,
            lensOpacity: 0.76,
            frameMetalness: 0.18,
            frameRoughness: 0.25,
            totalWidthMeters: 0.142,
            usdzFilename: nil
        )
    ]

    static func filtered(by category: EyeglassCategory) -> [EyeglassSpec] {
        guard category != .all else { return all }
        return all.filter { $0.category == category }
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: alpha)
    }
}
