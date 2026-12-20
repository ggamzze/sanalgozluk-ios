import Foundation
import CoreGraphics
import simd

enum TrackingMethod: String, CaseIterable, Identifiable, Codable {
    case arkitDeepLearning = "ARKit 3B"
    case visionCNN = "Vision CNN"
    case classicCIDetector = "Klasik"

    var id: String { rawValue }

    var fullTitle: String {
        switch self {
        case .arkitDeepLearning:
            return "ARKit 3B (Derin Öğrenme / TrueDepth)"
        case .visionCNN:
            return "Vision CNN (Derin Öğrenme / 76 Nokta)"
        case .classicCIDetector:
            return "CIDetector (Klasik Görüntü İşleme)"
        }
    }

    var shortBadge: String {
        switch self {
        case .arkitDeepLearning: return "Derin Öğrenme"
        case .visionCNN: return "Derin Öğrenme"
        case .classicCIDetector: return "Klasik Yaklaşım"
        }
    }

    var approachSummary: String {
        switch self {
        case .arkitDeepLearning:
            return "Apple Neural Engine ve TrueDepth sensörüyle 3B yüz ağı, 6-DoF baş pozu ve ortam ışığı kestirimi."
        case .visionCNN:
            return "VNDetectFaceLandmarksRequest (rev3) derin öğrenme modeliyle göz, burun ve yüz konturu referans noktaları."
        case .classicCIDetector:
            return "Klasik kaskad/özellik tabanlı CIDetector ile göz-ağız tespiti ve geometrik üçgenleme ile burun/şakak hesabı."
        }
    }
}

enum HeadAngleBin: String, CaseIterable, Identifiable, Codable {
    case frontal = "Ön (±10°)"
    case yawLeft = "Sol Yan"
    case yawRight = "Sağ Yan"
    case tilted = "Eğimli (Roll)"

    var id: String { rawValue }

    static func classify(yawDeg: Double, rollDeg: Double) -> HeadAngleBin {
        if abs(rollDeg) >= 14.0 {
            return .tilted
        } else if yawDeg <= -10.0 {
            return .yawLeft
        } else if yawDeg >= 10.0 {
            return .yawRight
        } else {
            return .frontal
        }
    }
}

enum LightingCondition: String, CaseIterable, Identifiable, Codable {
    case low = "Düşük Işık"
    case normal = "Normal Işık"
    case bright = "Yüksek Işık"

    var id: String { rawValue }

    static func classify(luminance: Double) -> LightingCondition {
        if luminance < 0.30 {
            return .low
        } else if luminance > 0.72 {
            return .bright
        } else {
            return .normal
        }
    }
}

struct FacePoseData {
    var isDetected: Bool = false
    /// Normalize edilmiş ekran koordinatları (0...1, sol üst (0,0), sağ alt (1,1))
    var leftEye: CGPoint?
    var rightEye: CGPoint?
    var noseBridge: CGPoint?
    var leftTemple: CGPoint?
    var rightTemple: CGPoint?
    var mouthCenter: CGPoint?
    var faceBounds: CGRect?

    /// Derece cinsinden baş açıları
    var yawDegrees: Double = 0
    var pitchDegrees: Double = 0
    var rollDegrees: Double = 0

    /// 0...1 ortalama kare parlaklığı
    var luminance: Double = 0.5
    /// ARKit varsa tahmini ortam ışığı (lümen/lux eşdeğeri)
    var ambientIntensity: Double?
    /// Geometrik yerleştirme kararlılığı / güven skoru (0...100)
    var stabilityScore: Double = 0
    var timestamp: TimeInterval = 0
}

struct LiveMetricsSnapshot {
    var method: TrackingMethod = .visionCNN
    var isFaceDetected: Bool = false
    var fps: Double = 0
    var avgFps: Double = 0
    var jitterPx: Double = 0
    var jitterDeg: Double = 0
    var accuracyScore: Double = 0
    var detectionRate: Double = 0
    var luminance: Double = 0.5
    var ambientIntensity: Double?
    var lighting: LightingCondition = .normal
    var headAngleBin: HeadAngleBin = .frontal
    var yawDegrees: Double = 0
    var pitchDegrees: Double = 0
    var rollDegrees: Double = 0
}

struct BenchmarkSession: Identifiable, Codable {
    var id: UUID = UUID()
    var method: TrackingMethod
    var date: Date = Date()
    var durationSeconds: Double
    var conditionLabel: String
    var smoothingEnabled: Bool
    var totalFrames: Int
    var detectedFrames: Int
    var avgFps: Double
    var minFps: Double
    var maxFps: Double
    var avgJitterPx: Double
    var avgJitterDeg: Double
    var avgAccuracyScore: Double
    var avgLuminance: Double
    var dominantLighting: LightingCondition
    var dominantAngle: HeadAngleBin

    var detectionRatePercent: Double {
        guard totalFrames > 0 else { return 0 }
        return (Double(detectedFrames) / Double(totalFrames)) * 100.0
    }
}

struct SUSResponse: Identifiable, Codable {
    var id: UUID = UUID()
    var participantCode: String
    var date: Date = Date()
    /// 10 madde, her biri 1 (Kesinlikle Katılmıyorum) ... 5 (Kesinlikle Katılıyorum)
    var answers: [Int]

    var score: Double {
        guard answers.count == 10 else { return 0 }
        var sum = 0
        for (idx, val) in answers.enumerated() {
            let clamped = max(1, min(5, val))
            if idx % 2 == 0 {
                // Tek numaralı sorular (0, 2, 4, 6, 8)
                sum += (clamped - 1)
            } else {
                // Çift numaralı sorular (1, 3, 5, 7, 9)
                sum += (5 - clamped)
            }
        }
        return Double(sum) * 2.5
    }

    var acceptabilityLabel: String {
        switch score {
        case 85...100: return "Mükemmel"
        case 70..<85: return "İyi"
        case 50..<70: return "Kabul Edilebilir"
        default: return "Geliştirilmeli"
        }
    }
}

enum SUSQuestionnaire {
    static let questions: [String] = [
        "1. Bu uygulamayı düzenli olarak kullanmak isterdim.",
        "2. Uygulamayı gereksiz yere karmaşık buldum.",
        "3. Uygulamanın kullanımının kolay olduğunu düşündüm.",
        "4. Bu uygulamayı kullanabilmek için teknik birinin desteğine ihtiyaç duyacağımı düşünüyorum.",
        "5. Uygulamadaki çeşitli işlevlerin (yöntem seçimi, çerçeve değiştirme, ölçüm) iyi bütünleştirildiğini gördüm.",
        "6. Uygulamada çok fazla tutarsızlık olduğunu düşündüm.",
        "7. Çoğu insanın bu uygulamayı çok hızlı öğreneceğini tahmin ediyorum.",
        "8. Uygulamayı kullanmayı çok hantal/zor buldum.",
        "9. Uygulamayı kullanırken kendimi çok güvende hissettim.",
        "10. Bu uygulamaya alışmadan önce pek çok şey öğrenmem gerekti."
    ]
}
