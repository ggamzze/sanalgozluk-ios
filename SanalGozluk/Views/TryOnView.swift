import SwiftUI
import UIKit

struct TryOnView: View {
    @EnvironmentObject var engine: CameraAndTrackingEngine
    @EnvironmentObject var dataStore: DataStore

    @State private var selectedCategory: EyeglassCategory = .all
    @State private var showRecordSheet: Bool = false
    @State private var recordDuration: Double = 15
    @State private var recordConditionLabel: String = "Normal Işık - Ön"
    @State private var toastMessage: String?

    private var filteredModels: [EyeglassSpec] {
        EyeglassCatalog.filtered(by: selectedCategory)
    }

    var body: some View {
        ZStack {
            // MARK: - Tam Ekran Kamera & AR Katmanı
            Group {
                if engine.cameraPermissionDenied {
                    cameraPermissionPlaceholder
                } else if engine.shouldUseARKitSession {
                    ARKitTryOnRepresentable(engine: engine)
                        .ignoresSafeArea()
                } else {
                    ZStack {
                        AVCameraPreviewRepresentable(session: engine.captureSession)
                            .ignoresSafeArea()
                        GlassesOverlayCanvas(pose: engine.poseData, spec: engine.selectedSpec)
                            .ignoresSafeArea()
                    }
                }

                if engine.showLandmarks && !engine.cameraPermissionDenied {
                    LandmarkOverlayCanvas(pose: engine.poseData, method: engine.activeMethod)
                        .ignoresSafeArea()
                }
            }

            // MARK: - Üst ve Alt Kontrol Arayüzü
            VStack(spacing: 10) {
                topControlsBar
                if engine.showMetricsHUD {
                    liveMetricsHUD
                }
                if engine.isRecordingBenchmark {
                    recordingBanner
                }
                Spacer()
                if let toast = toastMessage {
                    Text(toast)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.75), in: Capsule())
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                bottomDrawer
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
        .sheet(isPresented: $showRecordSheet) {
            BenchmarkConfigSheet(
                method: engine.activeMethod,
                duration: $recordDuration,
                conditionLabel: $recordConditionLabel
            ) {
                showRecordSheet = false
                engine.startBenchmarkRecording(
                    duration: recordDuration,
                    conditionLabel: recordConditionLabel
                ) { session in
                    dataStore.addSession(session)
                    showToast("Test kaydedildi (\(session.method.rawValue): \(String(format: "%.1f", session.avgFps)) FPS)")
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $engine.showShareSheet) {
            if let img = engine.lastCapturedImage {
                ShareSheet(items: [img])
            }
        }
        .onAppear {
            if !engine.shouldUseARKitSession && !engine.cameraPermissionDenied {
                engine.configureAndStartAVSession()
            }
        }
        .onDisappear {
            engine.stopAVSession()
        }
    }

    // MARK: - Üst Araç Çubuğu
    private var topControlsBar: some View {
        VStack(spacing: 8) {
            Picker("Yüz İzleme Yöntemi", selection: Binding(
                get: { engine.activeMethod },
                set: { engine.switchMethod(to: $0) }
            )) {
                ForEach(TrackingMethod.allCases) { method in
                    Text(method.rawValue).tag(method)
                }
            }
            .pickerStyle(.segmented)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 8) {
                toggleChip(
                    title: "Noktalar",
                    icon: "circle.dotted",
                    isActive: engine.showLandmarks
                ) {
                    engine.showLandmarks.toggle()
                }

                toggleChip(
                    title: "Yumuşatma",
                    icon: "waveform.path.ecg",
                    isActive: engine.smoothingEnabled
                ) {
                    engine.smoothingEnabled.toggle()
                }

                toggleChip(
                    title: "Metrik",
                    icon: "speedometer",
                    isActive: engine.showMetricsHUD
                ) {
                    engine.showMetricsHUD.toggle()
                }

                Spacer()

                Button {
                    captureSnapshot()
                } label: {
                    Image(systemName: "camera.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(.white)
                        .shadow(radius: 4)
                }
                .accessibilityLabel("Ekran görüntüsü al")
            }

            if engine.activeMethod == .arkitDeepLearning && !engine.isARKitFaceTrackingSupported {
                Text("Bu cihazda TrueDepth sensörü yok — otomatik olarak Vision CNN (derin öğrenme) çalışıyor.")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.orange.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func toggleChip(title: String, icon: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isActive ? .black : .white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    isActive ? Color.white.opacity(0.92) : Color.black.opacity(0.45),
                    in: Capsule()
                )
        }
    }

    // MARK: - Canlı Kıyaslama HUD Paneli
    private var liveMetricsHUD: some View {
        HStack(spacing: 10) {
            metricCell(title: "FPS", value: String(format: "%.1f", engine.metrics.avgFps))
            metricCell(title: "Titreme", value: String(format: "%.2f px", engine.metrics.jitterPx))
            metricCell(title: "Doğruluk", value: String(format: "%.0f%%", engine.metrics.accuracyScore))
            metricCell(title: "Işık", value: engine.metrics.lighting.rawValue.replacingOccurrences(of: " Işık", with: ""))
            metricCell(title: "Açı", value: String(format: "%.0f°", engine.metrics.yawDegrees))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func metricCell(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Kayıt İlerleme Çubuğu
    private var recordingBanner: some View {
        VStack(spacing: 4) {
            HStack {
                Circle()
                    .fill(.red)
                    .frame(width: 8, height: 8)
                Text("Kıyaslama Kaydı: \(engine.recordingConditionLabel)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(String(format: "%.0f / %.0f sn", engine.recordingElapsed, engine.recordingTargetDuration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.9))
                Button("Durdur") {
                    engine.stopBenchmarkRecording(save: true)
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(.yellow)
            }
            ProgressView(value: engine.recordingProgress)
                .tint(.red)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Alt Çerçeve Seçim ve Test Başlatma Paneli
    private var bottomDrawer: some View {
        VStack(spacing: 10) {
            HStack {
                Picker("Kategori", selection: $selectedCategory) {
                    ForEach(EyeglassCategory.allCases) { cat in
                        Text(cat.rawValue).tag(cat)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)

                Spacer()

                Button {
                    if engine.isRecordingBenchmark {
                        engine.stopBenchmarkRecording(save: true)
                    } else {
                        showRecordSheet = true
                    }
                } label: {
                    Label(
                        engine.isRecordingBenchmark ? "Durdur" : "Test Kaydet",
                        systemImage: engine.isRecordingBenchmark ? "stop.circle.fill" : "record.circle"
                    )
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(engine.isRecordingBenchmark ? Color.red : Color.blue, in: Capsule())
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(filteredModels) { spec in
                        let isSelected = spec.id == engine.selectedSpec.id
                        Button {
                            engine.selectedSpec = spec
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(spec.previewColor)
                                        .frame(width: 24, height: 14)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(Color.white.opacity(0.6), lineWidth: 1)
                                        )
                                    Text(spec.category.rawValue)
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                                Text(spec.name)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(spec.subtitle)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .frame(width: 152, alignment: .leading)
                            .background(
                                isSelected ? Color.blue.opacity(0.22) : Color(.secondarySystemBackground).opacity(0.88),
                                in: RoundedRectangle(cornerRadius: 12)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(isSelected ? Color.blue : Color.clear, lineWidth: 2)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var cameraPermissionPlaceholder: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.fill")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Kamera Erişimi Gerekli")
                .font(.headline)
            Text("Sanal gözlük çerçevesi deneme ve yüz izleme kıyaslaması için ön kamera izni vermelisiniz.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Button("Ayarları Aç") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }

    private func captureSnapshot() {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = windowScene.windows.first else { return }
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let image = renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        engine.lastCapturedImage = image
        engine.showShareSheet = true
    }

    private func showToast(_ text: String) {
        withAnimation { toastMessage = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
            withAnimation { toastMessage = nil }
        }
    }
}

struct BenchmarkConfigSheet: View {
    let method: TrackingMethod
    @Binding var duration: Double
    @Binding var conditionLabel: String
    let onStart: () -> Void

    private let presets = [
        "Normal Işık - Ön",
        "Düşük Işık - Ön",
        "Yüksek Işık - Ön",
        "Normal Işık - Sağ/Sol Yan",
        "Normal Işık - Eğimli Baş"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Seçili Yöntem") {
                    Text(method.fullTitle)
                        .font(.subheadline.weight(.semibold))
                }
                Section("Test Koşulu") {
                    TextField("Koşul etiketi", text: $conditionLabel)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(presets, id: \.self) { p in
                                Button(p) { conditionLabel = p }
                                    .buttonStyle(.bordered)
                                    .font(.caption)
                            }
                        }
                    }
                }
                Section("Kayıt Süresi: \(Int(duration)) saniye") {
                    Slider(value: $duration, in: 5...60, step: 5)
                }
                Section {
                    Button {
                        onStart()
                    } label: {
                        Label("Ölçümü Başlat", systemImage: "record.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }
            }
            .navigationTitle("Kıyaslama Testi")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
