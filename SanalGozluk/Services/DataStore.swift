import Foundation
import SwiftUI

final class DataStore: ObservableObject {
    @Published var sessions: [BenchmarkSession] = []
    @Published var susResponses: [SUSResponse] = []

    private let sessionsURL: URL
    private let susURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.sessionsURL = docs.appendingPathComponent("benchmark_sessions.json")
        self.susURL = docs.appendingPathComponent("sus_responses.json")
        load()
    }

    func addSession(_ session: BenchmarkSession) {
        sessions.insert(session, at: 0)
        saveSessions()
    }

    func deleteSessions(at offsets: IndexSet) {
        sessions.remove(atOffsets: offsets)
        saveSessions()
    }

    func clearSessions() {
        sessions.removeAll()
        saveSessions()
    }

    func addSUSResponse(_ response: SUSResponse) {
        susResponses.insert(response, at: 0)
        saveSUS()
    }

    func deleteSUS(at offsets: IndexSet) {
        susResponses.remove(atOffsets: offsets)
        saveSUS()
    }

    var averageSUSScore: Double? {
        guard !susResponses.isEmpty else { return nil }
        return susResponses.map(\.score).reduce(0, +) / Double(susResponses.count)
    }

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let data = try? Data(contentsOf: sessionsURL),
           let decoded = try? decoder.decode([BenchmarkSession].self, from: data) {
            sessions = decoded
        }
        if let data = try? Data(contentsOf: susURL),
           let decoded = try? decoder.decode([SUSResponse].self, from: data) {
            susResponses = decoded
        }
    }

    private func saveSessions() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(sessions) {
            try? data.write(to: sessionsURL, options: .atomic)
        }
    }

    private func saveSUS() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(susResponses) {
            try? data.write(to: susURL, options: .atomic)
        }
    }

    // MARK: - Dışa Aktarma (Tez Grafikleri / Excel / SPSS için)

    func makeBenchmarkCSV() -> String {
        let df = ISO8601DateFormatter()
        var lines: [String] = [
            "Tarih,Yontem,Kosul,Yumusatma,Sure_sn,Toplam_Kare,Algilanan_Kare,Algilama_Orani_Yuzde,Ort_FPS,Min_FPS,Max_FPS,Ort_Titreme_px,Ort_Titreme_derece,Ort_Dogruluk_Skoru,Ort_Parlaklik,Isik_Kosulu,Baskin_Bas_Acisi"
        ]
        for s in sessions {
            let safeCond = s.conditionLabel.replacingOccurrences(of: ",", with: ";")
            let row = String(
                format: "%@,%@,%@,%@,%.1f,%d,%d,%.2f,%.2f,%.2f,%.2f,%.3f,%.3f,%.2f,%.3f,%@,%@",
                df.string(from: s.date),
                s.method.rawValue,
                safeCond,
                s.smoothingEnabled ? "Acik" : "Kapali",
                s.durationSeconds,
                s.totalFrames,
                s.detectedFrames,
                s.detectionRatePercent,
                s.avgFps,
                s.minFps,
                s.maxFps,
                s.avgJitterPx,
                s.avgJitterDeg,
                s.avgAccuracyScore,
                s.avgLuminance,
                s.dominantLighting.rawValue,
                s.dominantAngle.rawValue
            )
            lines.append(row)
        }
        return lines.joined(separator: "\n")
    }

    func makeBenchmarkJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(sessions),
              let str = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return str
    }

    func makeSUSCSV() -> String {
        let df = ISO8601DateFormatter()
        var lines: [String] = [
            "Tarih,Katilimci_Kodu,S1,S2,S3,S4,S5,S6,S7,S8,S9,S10,SUS_Skoru,Degerlendirme"
        ]
        for r in susResponses {
            let safeCode = r.participantCode.replacingOccurrences(of: ",", with: ";")
            let answersStr = r.answers.map(String.init).joined(separator: ",")
            let row = String(
                format: "%@,%@,%@,%.1f,%@",
                df.string(from: r.date),
                safeCode,
                answersStr,
                r.score,
                r.acceptabilityLabel
            )
            lines.append(row)
        }
        return lines.joined(separator: "\n")
    }
}
