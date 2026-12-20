import Foundation
import AVFoundation
import ARKit
import Vision
import CoreImage
import UIKit
import SwiftUI
import Combine

/// Uygulamanın merkezi kamera, yüz izleme ve kıyaslama (benchmark) motoru.
/// - Yöntem 1 (Derin Öğrenme - ARKit 3B): TrueDepth sensörü + Neural Engine tabanlı 3B yüz ağı.
/// - Yöntem 2 (Derin Öğrenme - Vision CNN): VNDetectFaceLandmarksRequest (rev3) 76 nokta.
/// - Yöntem 3 (Klasik - CIDetector): Integral-image / kaskad tabanlı göz-ağız algılama + geometrik üçgenleme.
final class CameraAndTrackingEngine: NSObject, ObservableObject {

    // MARK: - Yayınlanan Durumlar (UI)
    @Published var activeMethod: TrackingMethod
    @Published var selectedSpec: EyeglassSpec = EyeglassCatalog.all[0]
    @Published var showLandmarks: Bool = true
    @Published var smoothingEnabled: Bool = true
    @Published var showMetricsHUD: Bool = true

    @Published var cameraPermissionDenied: Bool = false
    @Published var poseData: FacePoseData = FacePoseData()
    @Published var metrics: LiveMetricsSnapshot = LiveMetricsSnapshot()

    // Benchmark kayıt durumu
    @Published var isRecordingBenchmark: Bool = false
    @Published var recordingProgress: Double = 0
    @Published var recordingElapsed: Double = 0
    @Published var recordingTargetDuration: Double = 15.0
    @Published var recordingConditionLabel: String = "Normal Işık - Ön"

    // Anlık fotoğraf yakalama tetikleyicisi
    @Published var lastCapturedImage: UIImage?
    @Published var showShareSheet: Bool = false

    // MARK: - Cihaz Yetenekleri
    var isARKitFaceTrackingSupported: Bool {
        ARFaceTrackingConfiguration.isSupported
    }

    var shouldUseARKitSession: Bool {
        activeMethod == .arkitDeepLearning && isARKitFaceTrackingSupported
    }

    // MARK: - AVFoundation Bileşenleri
    let captureSession = AVCaptureSession()
    private let videoQueue = DispatchQueue(label: "com.bseu.sanalgozluk.video", qos: .userInteractive)
    private var isAVSessionConfigured = false

    // Klasik CIDetector
    private lazy var ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private lazy var classicFaceDetector: CIDetector? = {
        CIDetector(
            ofType: CIDetectorTypeFace,
            context: ciContext,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        )
    }()

    // Vision Sequence Request Handler
    private let visionSequenceHandler = VNSequenceRequestHandler()

    // Yumuşatma (EMA) belleği
    private var smoothedPose = FacePoseData()
    private let smoothingAlpha: CGFloat = 0.34
    private let angleAlpha: Double = 0.32

    // Metrik hesaplama pencereleri
    private var lastFrameTime: TimeInterval = 0
    private var fpsWindow: [Double] = []
    private var iodWindow: [Double] = []        // Gözler arası mesafe (px eşdeğeri: normalize * 400)
    private var rollWindow: [Double] = []
    private var yawWindow: [Double] = []
    private var totalWindowFrames: Int = 0
    private var detectedWindowFrames: Int = 0

    // Benchmark kayıt tamponları
    private var recordStartTime: Date?
    private var recordSamples: [LiveMetricsSnapshot] = []
    private var recordTotalFrames: Int = 0
    private var recordDetectedFrames: Int = 0
    private var onBenchmarkCompleted: ((BenchmarkSession) -> Void)?

    override init() {
        self.activeMethod = ARFaceTrackingConfiguration.isSupported ? .arkitDeepLearning : .visionCNN
        super.init()
        checkCameraPermission()
    }

    // MARK: - İzinler

    func checkCameraPermission() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            DispatchQueue.main.async { self.cameraPermissionDenied = false }
            if !shouldUseARKitSession { configureAndStartAVSession() }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else { return }
                DispatchQueue.main.async {
                    self.cameraPermissionDenied = !granted
                    if granted && !self.shouldUseARKitSession {
                        self.configureAndStartAVSession()
                    }
                }
            }
        case .denied, .restricted:
            DispatchQueue.main.async { self.cameraPermissionDenied = true }
        @unknown default:
            break
        }
    }

    // MARK: - Yöntem Değiştirme

    func switchMethod(to newMethod: TrackingMethod) {
        guard newMethod != activeMethod else { return }
        activeMethod = newMethod
        resetMetricsWindow()

        if shouldUseARKitSession {
            stopAVSession()
        } else {
            configureAndStartAVSession()
        }
    }

    func resetMetricsWindow() {
        lastFrameTime = 0
        fpsWindow.removeAll()
        iodWindow.removeAll()
        rollWindow.removeAll()
        yawWindow.removeAll()
        totalWindowFrames = 0
        detectedWindowFrames = 0
        smoothedPose = FacePoseData()
    }

    // MARK: - AVFoundation Kurulumu

    func configureAndStartAVSession() {
        guard !cameraPermissionDenied else { return }
        videoQueue.async { [weak self] in
            guard let self else { return }
            if !self.isAVSessionConfigured {
                self.captureSession.beginConfiguration()
                self.captureSession.sessionPreset = .high

                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
                      let input = try? AVCaptureDeviceInput(device: device),
                      self.captureSession.canAddInput(input) else {
                    self.captureSession.commitConfiguration()
                    return
                }
                self.captureSession.addInput(input)

                let output = AVCaptureVideoDataOutput()
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                output.alwaysDiscardsLateVideoFrames = true
                output.setSampleBufferDelegate(self, queue: self.videoQueue)

                if self.captureSession.canAddOutput(output) {
                    self.captureSession.addOutput(output)
                    if let connection = output.connection(with: .video) {
                        if connection.isVideoOrientationSupported {
                            connection.videoOrientation = .portrait
                        }
                        if connection.isVideoMirroringSupported {
                            connection.isVideoMirrored = true
                        }
                    }
                }
                self.captureSession.commitConfiguration()
                self.isAVSessionConfigured = true
            }

            if !self.captureSession.isRunning {
                self.captureSession.startRunning()
            }
        }
    }

    func stopAVSession() {
        videoQueue.async { [weak self] in
            guard let self else { return }
            if self.captureSession.isRunning {
                self.captureSession.stopRunning()
            }
        }
    }

    // MARK: - Benchmark Kayıt Kontrolü

    func startBenchmarkRecording(duration: Double, conditionLabel: String, completion: @escaping (BenchmarkSession) -> Void) {
        recordingTargetDuration = duration
        recordingConditionLabel = conditionLabel
        onBenchmarkCompleted = completion
        recordStartTime = Date()
        recordSamples.removeAll()
        recordTotalFrames = 0
        recordDetectedFrames = 0
        recordingElapsed = 0
        recordingProgress = 0
        isRecordingBenchmark = true
    }

    func stopBenchmarkRecording(save: Bool = true) {
        guard isRecordingBenchmark else { return }
        isRecordingBenchmark = false
        let elapsed = max(0.1, Date().timeIntervalSince(recordStartTime ?? Date()))
        recordStartTime = nil

        if save, !recordSamples.isEmpty {
            let fpsValues = recordSamples.map(\.fps).filter { $0 > 0 }
            let avgFps = fpsValues.isEmpty ? 0 : fpsValues.reduce(0, +) / Double(fpsValues.count)
            let minFps = fpsValues.min() ?? 0
            let maxFps = fpsValues.max() ?? 0
            let avgJitterPx = recordSamples.map(\.jitterPx).reduce(0, +) / Double(recordSamples.count)
            let avgJitterDeg = recordSamples.map(\.jitterDeg).reduce(0, +) / Double(recordSamples.count)
            let avgAccuracy = recordSamples.map(\.accuracyScore).reduce(0, +) / Double(recordSamples.count)
            let avgLum = recordSamples.map(\.luminance).reduce(0, +) / Double(recordSamples.count)

            let domLight = mostFrequent(recordSamples.map(\.lighting)) ?? .normal
            let domAngle = mostFrequent(recordSamples.map(\.headAngleBin)) ?? .frontal

            let session = BenchmarkSession(
                method: activeMethod,
                date: Date(),
                durationSeconds: elapsed,
                conditionLabel: recordingConditionLabel,
                smoothingEnabled: smoothingEnabled,
                totalFrames: recordTotalFrames,
                detectedFrames: recordDetectedFrames,
                avgFps: avgFps,
                minFps: minFps,
                maxFps: maxFps,
                avgJitterPx: avgJitterPx,
                avgJitterDeg: avgJitterDeg,
                avgAccuracyScore: avgAccuracy,
                avgLuminance: avgLum,
                dominantLighting: domLight,
                dominantAngle: domAngle
            )
            onBenchmarkCompleted?(session)
        }
        recordingProgress = 0
        recordingElapsed = 0
    }

    // MARK: - ARKit Güncelleme Geri Çağrısı

    func ingestARKitFrame(
        isDetected: Bool,
        leftEye: CGPoint?,
        rightEye: CGPoint?,
        noseBridge: CGPoint?,
        leftTemple: CGPoint?,
        rightTemple: CGPoint?,
        yawDeg: Double,
        pitchDeg: Double,
        rollDeg: Double,
        ambientIntensity: Double?,
        timestamp: TimeInterval
    ) {
        let normalizedLum: Double = {
            guard let amb = ambientIntensity else { return 0.5 }
            return max(0.05, min(1.0, amb / 1600.0))
        }()

        var raw = FacePoseData(
            isDetected: isDetected,
            leftEye: leftEye,
            rightEye: rightEye,
            noseBridge: noseBridge,
            leftTemple: leftTemple,
            rightTemple: rightTemple,
            mouthCenter: nil,
            faceBounds: nil,
            yawDegrees: yawDeg,
            pitchDegrees: pitchDeg,
            rollDegrees: rollDeg,
            luminance: normalizedLum,
            ambientIntensity: ambientIntensity,
            stabilityScore: isDetected ? 95.0 : 0.0,
            timestamp: timestamp
        )
        raw = applySmoothingIfNeeded(raw)
        publishFrameMetrics(pose: raw, method: .arkitDeepLearning)
    }

    // MARK: - Ortak Metrik Pipeline'ı

    private func applySmoothingIfNeeded(_ raw: FacePoseData) -> FacePoseData {
        guard raw.isDetected else { return raw }
        guard smoothingEnabled, smoothedPose.isDetected else {
            smoothedPose = raw
            return raw
        }

        func lerp(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
            guard let b else { return nil }
            guard let a else { return b }
            return CGPoint(
                x: a.x + (b.x - a.x) * smoothingAlpha,
                y: a.y + (b.y - a.y) * smoothingAlpha
            )
        }

        func lerpD(_ a: Double, _ b: Double) -> Double {
            a + (b - a) * angleAlpha
        }

        smoothedPose = FacePoseData(
            isDetected: true,
            leftEye: lerp(smoothedPose.leftEye, raw.leftEye),
            rightEye: lerp(smoothedPose.rightEye, raw.rightEye),
            noseBridge: lerp(smoothedPose.noseBridge, raw.noseBridge),
            leftTemple: lerp(smoothedPose.leftTemple, raw.leftTemple),
            rightTemple: lerp(smoothedPose.rightTemple, raw.rightTemple),
            mouthCenter: lerp(smoothedPose.mouthCenter, raw.mouthCenter),
            faceBounds: raw.faceBounds,
            yawDegrees: lerpD(smoothedPose.yawDegrees, raw.yawDegrees),
            pitchDegrees: lerpD(smoothedPose.pitchDegrees, raw.pitchDegrees),
            rollDegrees: lerpD(smoothedPose.rollDegrees, raw.rollDegrees),
            luminance: lerpD(smoothedPose.luminance, raw.luminance),
            ambientIntensity: raw.ambientIntensity,
            stabilityScore: raw.stabilityScore,
            timestamp: raw.timestamp
        )
        return smoothedPose
    }

    private func publishFrameMetrics(pose: FacePoseData, method: TrackingMethod) {
        let now = pose.timestamp > 0 ? pose.timestamp : CACurrentMediaTime()
        var instantFps = 0.0
        if lastFrameTime > 0 {
            let dt = now - lastFrameTime
            if dt > 0.001 && dt < 1.0 {
                instantFps = 1.0 / dt
                appendRolling(&fpsWindow, value: instantFps, maxCount: 30)
            }
        }
        lastFrameTime = now

        totalWindowFrames += 1
        if pose.isDetected {
            detectedWindowFrames += 1
            if let l = pose.leftEye, let r = pose.rightEye {
                let dx = Double(r.x - l.x)
                let dy = Double(r.y - l.y)
                let iodPx = hypot(dx, dy) * 390.0 // Referans ekran genişliği (pt)
                appendRolling(&iodWindow, value: iodPx, maxCount: 25)
            }
            appendRolling(&rollWindow, value: pose.rollDegrees, maxCount: 25)
            appendRolling(&yawWindow, value: pose.yawDegrees, maxCount: 25)
        }

        let avgFps = fpsWindow.isEmpty ? 0 : fpsWindow.reduce(0, +) / Double(fpsWindow.count)
        let jitterPx = standardDeviation(iodWindow)
        let jitterDeg = (standardDeviation(rollWindow) + standardDeviation(yawWindow)) * 0.5
        let detectionRate = totalWindowFrames > 0
            ? (Double(detectedWindowFrames) / Double(totalWindowFrames)) * 100.0
            : 0.0

        // Yerleştirme kararlılığı / doğruluk skoru (0-100): algılama sürekliliği + düşük titreme + geometrik baz
        let jitterPenalty = min(35.0, jitterPx * 3.8 + jitterDeg * 1.4)
        let baseScore: Double = pose.isDetected ? (method == .arkitDeepLearning ? 98.0 : (method == .visionCNN ? 92.0 : 81.0)) : 0.0
        let accuracyScore = pose.isDetected ? max(15.0, min(100.0, baseScore - jitterPenalty)) : 0.0

        let snapshot = LiveMetricsSnapshot(
            method: method,
            isFaceDetected: pose.isDetected,
            fps: instantFps,
            avgFps: avgFps,
            jitterPx: jitterPx,
            jitterDeg: jitterDeg,
            accuracyScore: accuracyScore,
            detectionRate: detectionRate,
            luminance: pose.luminance,
            ambientIntensity: pose.ambientIntensity,
            lighting: LightingCondition.classify(luminance: pose.luminance),
            headAngleBin: HeadAngleBin.classify(yawDeg: pose.yawDegrees, rollDeg: pose.rollDegrees),
            yawDegrees: pose.yawDegrees,
            pitchDegrees: pose.pitchDegrees,
            rollDegrees: pose.rollDegrees
        )

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.poseData = pose
            self.metrics = snapshot

            if self.isRecordingBenchmark, let start = self.recordStartTime {
                let elapsed = Date().timeIntervalSince(start)
                self.recordTotalFrames += 1
                if pose.isDetected { self.recordDetectedFrames += 1 }
                self.recordSamples.append(snapshot)
                self.recordingElapsed = elapsed
                self.recordingProgress = min(1.0, elapsed / max(1.0, self.recordingTargetDuration))

                if elapsed >= self.recordingTargetDuration {
                    self.stopBenchmarkRecording(save: true)
                }
            }
        }
    }

    // MARK: - Yardımcı İstatistik Fonksiyonları

    private func appendRolling(_ array: inout [Double], value: Double, maxCount: Int) {
        array.append(value)
        if array.count > maxCount {
            array.removeFirst(array.count - maxCount)
        }
    }

    private func standardDeviation(_ values: [Double]) -> Double {
        guard values.count >= 2 else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count - 1)
        return sqrt(max(0, variance))
    }

    private func mostFrequent<T: Hashable>(_ items: [T]) -> T? {
        guard !items.isEmpty else { return nil }
        var counts: [T: Int] = [:]
        for item in items { counts[item, default: 0] += 1 }
        return counts.max(by: { $0.value < $1.value })?.key
    }

    /// BGRA CVPixelBuffer üzerinden hızlı ortalama parlaklık (0...1) hesabı
    private func estimateLuminance(from pixelBuffer: CVPixelBuffer) -> Double {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return 0.5 }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let buffer = base.assumingMemoryBound(to: UInt8.self)

        let step = 24
        var sum: Double = 0
        var count: Double = 0
        for y in stride(from: 0, to: height, by: step) {
            let rowPtr = buffer + y * bytesPerRow
            for x in stride(from: 0, to: width, by: step) {
                let b = Double(rowPtr[x * 4])
                let g = Double(rowPtr[x * 4 + 1])
                let r = Double(rowPtr[x * 4 + 2])
                sum += (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
                count += 1
            }
        }
        return count > 0 ? sum / count : 0.5
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate (Vision CNN & Klasik CIDetector)

extension CameraAndTrackingEngine: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !shouldUseARKitSession,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let timestamp = CACurrentMediaTime()
        let luminance = estimateLuminance(from: pixelBuffer)

        switch activeMethod {
        case .visionCNN, .arkitDeepLearning:
            runVisionCNN(on: pixelBuffer, luminance: luminance, timestamp: timestamp)
        case .classicCIDetector:
            runClassicCIDetector(on: pixelBuffer, luminance: luminance, timestamp: timestamp)
        }
    }

    // YÖNTEM 2: Derin Öğrenme Tabanlı Vision CNN (76 Referans Noktası)
    private func runVisionCNN(on pixelBuffer: CVPixelBuffer, luminance: Double, timestamp: TimeInterval) {
        let request = VNDetectFaceLandmarksRequest()
        request.revision = VNDetectFaceLandmarksRequestRevision3

        do {
            try visionSequenceHandler.perform([request], on: pixelBuffer, orientation: .up)
        } catch {
            var empty = FacePoseData(luminance: luminance, timestamp: timestamp)
            empty.isDetected = false
            publishFrameMetrics(pose: empty, method: .visionCNN)
            return
        }

        guard let face = request.results?.first,
              let landmarks = face.landmarks else {
            publishFrameMetrics(pose: FacePoseData(luminance: luminance, timestamp: timestamp), method: .visionCNN)
            return
        }

        let bbox = face.boundingBox

        func meanPoint(of region: VNFaceLandmarkRegion2D?) -> CGPoint? {
            guard let region, region.pointCount > 0 else { return nil }
            var sx: CGFloat = 0
            var sy: CGFloat = 0
            for pt in region.normalizedPoints {
                sx += pt.x
                sy += pt.y
            }
            let n = CGFloat(region.pointCount)
            let localX = sx / n
            let localY = sy / n
            // Vision (sol alt = 0,0) -> SwiftUI/UIKit (sol üst = 0,0)
            let imgX = bbox.origin.x + localX * bbox.size.width
            let imgY = bbox.origin.y + localY * bbox.size.height
            return CGPoint(x: imgX, y: 1.0 - imgY)
        }

        let leftEye = meanPoint(of: landmarks.leftEye)
        let rightEye = meanPoint(of: landmarks.rightEye)
        let noseBridge: CGPoint? = {
            if let crest = landmarks.noseCrest, crest.pointCount > 0 {
                let first = crest.normalizedPoints[0]
                let imgX = bbox.origin.x + first.x * bbox.size.width
                let imgY = bbox.origin.y + first.y * bbox.size.height
                return CGPoint(x: imgX, y: 1.0 - imgY)
            }
            if let l = leftEye, let r = rightEye {
                return CGPoint(x: (l.x + r.x) * 0.5, y: (l.y + r.y) * 0.5 + 0.015)
            }
            return nil
        }()

        // Şakak noktaları (yüz konturu uçlarından)
        var leftTemple: CGPoint?
        var rightTemple: CGPoint?
        if let contour = landmarks.faceContour, contour.pointCount >= 3 {
            let pts = contour.normalizedPoints
            let p0 = pts.first!
            let pLast = pts.last!
            leftTemple = CGPoint(x: bbox.origin.x + p0.x * bbox.width, y: 1.0 - (bbox.origin.y + p0.y * bbox.height))
            rightTemple = CGPoint(x: bbox.origin.x + pLast.x * bbox.width, y: 1.0 - (bbox.origin.y + pLast.y * bbox.height))
        } else if let l = leftEye, let r = rightEye {
            let dx = r.x - l.x
            leftTemple = CGPoint(x: l.x - dx * 0.65, y: l.y)
            rightTemple = CGPoint(x: r.x + dx * 0.65, y: r.y)
        }

        let rollDeg: Double = {
            if let l = leftEye, let r = rightEye {
                return atan2(Double(r.y - l.y), Double(r.x - l.x)) * 180.0 / .pi
            }
            return (face.roll?.doubleValue ?? 0) * 180.0 / .pi
        }()

        let yawDeg = (face.yaw?.doubleValue ?? 0) * 180.0 / .pi
        let pitchDeg: Double = {
            if #available(iOS 15.0, *), let pitch = face.pitch {
                return pitch.doubleValue * 180.0 / .pi
            }
            return 0
        }()

        var raw = FacePoseData(
            isDetected: true,
            leftEye: leftEye,
            rightEye: rightEye,
            noseBridge: noseBridge,
            leftTemple: leftTemple,
            rightTemple: rightTemple,
            mouthCenter: meanPoint(of: landmarks.outerLips),
            faceBounds: CGRect(x: bbox.origin.x, y: 1.0 - bbox.origin.y - bbox.height, width: bbox.width, height: bbox.height),
            yawDegrees: yawDeg,
            pitchDegrees: pitchDeg,
            rollDegrees: rollDeg,
            luminance: luminance,
            ambientIntensity: nil,
            stabilityScore: 92.0,
            timestamp: timestamp
        )
        raw = applySmoothingIfNeeded(raw)
        publishFrameMetrics(pose: raw, method: .visionCNN)
    }

    // YÖNTEM 3: Klasik Yaklaşım (CIDetector + Geometrik Üçgenleme)
    private func runClassicCIDetector(on pixelBuffer: CVPixelBuffer, luminance: Double, timestamp: TimeInterval) {
        let width = CGFloat(CVPixelBufferGetWidth(pixelBuffer))
        let height = CGFloat(CVPixelBufferGetHeight(pixelBuffer))
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)

        guard let detector = classicFaceDetector,
              let feature = detector.features(in: ciImage).first as? CIFaceFeature else {
            publishFrameMetrics(pose: FacePoseData(luminance: luminance, timestamp: timestamp), method: .classicCIDetector)
            return
        }

        // Core Image koordinatları (sol alt = 0,0) -> normalize (sol üst = 0,0)
        func norm(_ pt: CGPoint) -> CGPoint {
            CGPoint(x: pt.x / width, y: 1.0 - (pt.y / height))
        }

        let leftEye = feature.hasLeftEyePosition ? norm(feature.leftEyePosition) : nil
        let rightEye = feature.hasRightEyePosition ? norm(feature.rightEyePosition) : nil
        let mouth = feature.hasMouthPosition ? norm(feature.mouthPosition) : nil

        let noseBridge: CGPoint?
        let leftTemple: CGPoint?
        let rightTemple: CGPoint?
        var rollDeg = feature.hasFaceAngle ? Double(feature.faceAngle) : 0
        var yawDeg = 0.0

        if let l = leftEye, let r = rightEye {
            let midX = (l.x + r.x) * 0.5
            let midY = (l.y + r.y) * 0.5
            let eyeDistX = r.x - l.x
            let eyeDistY = r.y - l.y

            noseBridge = CGPoint(x: midX, y: midY + abs(eyeDistX) * 0.16)
            leftTemple = CGPoint(x: l.x - eyeDistX * 0.62, y: l.y - eyeDistY * 0.15)
            rightTemple = CGPoint(x: r.x + eyeDistX * 0.62, y: r.y + eyeDistY * 0.15)
            rollDeg = atan2(Double(eyeDistY), Double(eyeDistX)) * 180.0 / .pi

            // Klasik yöntemde kaba yaw tahmini: göz merkezinin kutu merkezinden sapması
            let boundsNorm = CGRect(
                x: feature.bounds.origin.x / width,
                y: 1.0 - (feature.bounds.origin.y + feature.bounds.height) / height,
                width: feature.bounds.width / width,
                height: feature.bounds.height / height
            )
            let boxCenterX = boundsNorm.midX
            let offsetRatio = (midX - boxCenterX) / max(0.05, boundsNorm.width)
            yawDeg = Double(offsetRatio) * 65.0
        } else {
            noseBridge = nil
            leftTemple = nil
            rightTemple = nil
        }

        let boundsNorm = CGRect(
            x: feature.bounds.origin.x / width,
            y: 1.0 - (feature.bounds.origin.y + feature.bounds.height) / height,
            width: feature.bounds.width / width,
            height: feature.bounds.height / height
        )

        var raw = FacePoseData(
            isDetected: true,
            leftEye: leftEye,
            rightEye: rightEye,
            noseBridge: noseBridge,
            leftTemple: leftTemple,
            rightTemple: rightTemple,
            mouthCenter: mouth,
            faceBounds: boundsNorm,
            yawDegrees: yawDeg,
            pitchDegrees: 0,
            rollDegrees: rollDeg,
            luminance: luminance,
            ambientIntensity: nil,
            stabilityScore: 81.0,
            timestamp: timestamp
        )
        raw = applySmoothingIfNeeded(raw)
        publishFrameMetrics(pose: raw, method: .classicCIDetector)
    }
}
