import SwiftUI
import Charts

struct BenchmarkView: View {
    @EnvironmentObject var dataStore: DataStore

    private struct MethodSummary: Identifiable {
        let id: String
        let method: TrackingMethod
        let avgFps: Double
        let avgJitterPx: Double
        let avgAccuracy: Double
        let avgDetectionRate: Double
        let count: Int
    }

    private var summaries: [MethodSummary] {
        TrackingMethod.allCases.compactMap { method in
            let subset = dataStore.sessions.filter { $0.method == method }
            guard !subset.isEmpty else { return nil }
            let n = Double(subset.count)
            return MethodSummary(
                id: method.rawValue,
                method: method,
                avgFps: subset.map(\.avgFps).reduce(0, +) / n,
                avgJitterPx: subset.map(\.avgJitterPx).reduce(0, +) / n,
                avgAccuracy: subset.map(\.avgAccuracyScore).reduce(0, +) / n,
                avgDetectionRate: subset.map(\.detectionRatePercent).reduce(0, +) / n,
                count: subset.count
            )
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if dataStore.sessions.isEmpty {
                    emptyState
                } else {
                    List {
                        Section("Kare Hızı (Ort. FPS)") {
                            Chart(summaries) { item in
                                BarMark(
                                    x: .value("Yöntem", item.method.rawValue),
                                    y: .value("FPS", item.avgFps)
                                )
                                .foregroundStyle(by: .value("Yöntem", item.method.rawValue))
                                .annotation(position: .top) {
                                    Text(String(format: "%.1f", item.avgFps))
                                        .font(.caption2.bold())
                                }
                            }
                            .frame(height: 170)
                            .padding(.vertical, 6)
                        }

                        Section("Görüntü Titremesi / Jitter (px — Düşük Daha İyi)") {
                            Chart(summaries) { item in
                                BarMark(
                                    x: .value("Yöntem", item.method.rawValue),
                                    y: .value("Titreme", item.avgJitterPx)
                                )
                                .foregroundStyle(by: .value("Yöntem", item.method.rawValue))
                                .annotation(position: .top) {
                                    Text(String(format: "%.2f", item.avgJitterPx))
                                        .font(.caption2.bold())
                                }
                            }
                            .frame(height: 170)
                            .padding(.vertical, 6)
                        }

                        Section("Yerleştirme Kararlılığı & Algılama Oranı (%)") {
                            ForEach(summaries) { item in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(item.method.fullTitle)
                                            .font(.subheadline.weight(.semibold))
                                        Spacer()
                                        Text("\(item.count) test")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    HStack(spacing: 16) {
                                        Label(String(format: "Doğruluk: %.1f%%", item.avgAccuracy), systemImage: "scope")
                                        Label(String(format: "Algılama: %.1f%%", item.avgDetectionRate), systemImage: "face.smiling")
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                        }

                        Section("Kayıtlı Test Oturumları (\(dataStore.sessions.count))") {
                            ForEach(dataStore.sessions) { session in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(session.method.rawValue)
                                            .font(.subheadline.weight(.bold))
                                        Text("· \(session.conditionLabel)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text(session.smoothingEnabled ? "EMA Açık" : "Ham")
                                            .font(.system(size: 10, weight: .semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.blue.opacity(0.14), in: Capsule())
                                    }
                                    HStack(spacing: 12) {
                                        Text(String(format: "%.1f FPS", session.avgFps))
                                        Text(String(format: "±%.2f px", session.avgJitterPx))
                                        Text(String(format: "%.0f%%", session.detectionRatePercent))
                                        Text(session.dominantLighting.rawValue)
                                    }
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 2)
                            }
                            .onDelete(perform: dataStore.deleteSessions)
                        }
                    }
                }
            }
            .navigationTitle("Yöntem Kıyaslama")
            .toolbar {
                if !dataStore.sessions.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            ShareLink(
                                item: dataStore.makeBenchmarkCSV(),
                                preview: SharePreview("yuz_izleme_kiyaslama.csv")
                            ) {
                                Label("CSV Olarak Paylaş (Excel/SPSS)", systemImage: "tablecells")
                            }
                            ShareLink(
                                item: dataStore.makeBenchmarkJSON(),
                                preview: SharePreview("yuz_izleme_kiyaslama.json")
                            ) {
                                Label("JSON Olarak Paylaş", systemImage: "curlybraces")
                            }
                            Button(role: .destructive) {
                                dataStore.clearSessions()
                            } label: {
                                Label("Tüm Kayıtları Sil", systemImage: "trash")
                            }
                        } label: {
                            Label("Dışa Aktar", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Henüz Kıyaslama Kaydı Yok")
                .font(.headline)
            Text("Sanal Deneme sekmesinden 'Test Kaydet' butonuna basarak ARKit 3B, Vision CNN ve Klasik CIDetector yöntemlerini aynı ışık ve baş açısı koşullarında ölçüp burada karşılaştırabilirsiniz.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
        }
    }
}
