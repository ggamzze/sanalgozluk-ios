import SwiftUI
import AVFoundation
import ARKit
import SceneKit
import UIKit

// MARK: - 1. ARKit TrueDepth 3B Yüz İzleme Görünümü

struct ARKitTryOnRepresentable: UIViewRepresentable {
    @ObservedObject var engine: CameraAndTrackingEngine

    func makeCoordinator() -> Coordinator {
        Coordinator(engine: engine)
    }

    func makeUIView(context: Context) -> ARSCNView {
        let sceneView = ARSCNView(frame: .zero)
        sceneView.automaticallyUpdatesLighting = true
        sceneView.autoenablesDefaultLighting = true
        sceneView.delegate = context.coordinator
        sceneView.session.delegate = context.coordinator

        let config = ARFaceTrackingConfiguration()
        config.isLightEstimationEnabled = true
        if ARFaceTrackingConfiguration.supportsWorldTracking {
            config.isWorldTrackingEnabled = false
        }
        sceneView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
        context.coordinator.sceneView = sceneView
        return sceneView
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {
        context.coordinator.updateGlassesModel(to: engine.selectedSpec)
    }

    static func dismantleUIView(_ uiView: ARSCNView, coordinator: Coordinator) {
        uiView.session.pause()
    }

    final class Coordinator: NSObject, ARSCNViewDelegate, ARSessionDelegate {
        let engine: CameraAndTrackingEngine
        weak var sceneView: ARSCNView?
        private var faceNode: SCNNode?
        private var glassesContainer: SCNNode?
        private var currentSpecId: String = ""

        init(engine: CameraAndTrackingEngine) {
            self.engine = engine
            super.init()
        }

        func updateGlassesModel(to spec: EyeglassSpec) {
            guard spec.id != currentSpecId, let container = glassesContainer else { return }
            currentSpecId = spec.id
            container.childNodes.forEach { $0.removeFromParentNode() }
            let node = GlassesNodeBuilder.buildNode(for: spec)
            container.addChildNode(node)
        }

        func renderer(_ renderer: SCNSceneRenderer, nodeFor anchor: ARAnchor) -> SCNNode? {
            guard anchor is ARFaceAnchor,
                  let sceneView,
                  let device = sceneView.device,
                  let faceGeometry = ARSCNFaceGeometry(device: device) else {
                return nil
            }

            let node = SCNNode()

            // Görünmez yüz derinlik maskesi (occlusion): gözlük sapları kafa döndüğünde doğal şekilde arkada kalır
            let occluderMat = SCNMaterial()
            occluderMat.colorBufferWriteMask = []
            occluderMat.writesToDepthBuffer = true
            occluderMat.readsFromDepthBuffer = true
            faceGeometry.materials = [occluderMat]
            let occluderNode = SCNNode(geometry: faceGeometry)
            occluderNode.renderingOrder = -1
            node.addChildNode(occluderNode)

            let container = SCNNode()
            let initialSpec = engine.selectedSpec
            currentSpecId = initialSpec.id
            container.addChildNode(GlassesNodeBuilder.buildNode(for: initialSpec))
            node.addChildNode(container)

            self.faceNode = node
            self.glassesContainer = container
            return node
        }

        func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
            guard let faceAnchor = anchor as? ARFaceAnchor,
                  let occluderNode = node.childNodes.first,
                  let faceGeometry = occluderNode.geometry as? ARSCNFaceGeometry else { return }
            faceGeometry.update(from: faceAnchor.geometry)

            guard let sceneView else { return }
            let viewSize = sceneView.bounds.size
            guard viewSize.width > 0, viewSize.height > 0 else { return }

            let t = faceAnchor.transform
            let yaw = atan2(-t.columns.2.x, t.columns.2.z) * 180.0 / .pi
            let pitch = asin(max(-1.0, min(1.0, t.columns.2.y))) * 180.0 / .pi
            let roll = atan2(t.columns.0.y, t.columns.0.x) * 180.0 / .pi

            func projectLocal(_ local: SIMD3<Float>) -> CGPoint {
                let world = simd_mul(t, SIMD4<Float>(local.x, local.y, local.z, 1.0))
                let proj = sceneView.projectPoint(SCNVector3(world.x, world.y, world.z))
                return CGPoint(x: CGFloat(proj.x) / viewSize.width, y: CGFloat(proj.y) / viewSize.height)
            }

            let leftEye = projectLocal(SIMD3<Float>(-0.032, 0.025, 0.045))
            let rightEye = projectLocal(SIMD3<Float>(0.032, 0.025, 0.045))
            let noseBridge = projectLocal(SIMD3<Float>(0.0, 0.020, 0.062))
            let leftTemple = projectLocal(SIMD3<Float>(-0.072, 0.026, 0.015))
            let rightTemple = projectLocal(SIMD3<Float>(0.072, 0.026, 0.015))

            let ambient = sceneView.session.currentFrame?.lightEstimate.map { Double($0.ambientIntensity) }
            let ts = sceneView.session.currentFrame?.timestamp ?? CACurrentMediaTime()

            engine.ingestARKitFrame(
                isDetected: faceAnchor.isTracked,
                leftEye: leftEye,
                rightEye: rightEye,
                noseBridge: noseBridge,
                leftTemple: leftTemple,
                rightTemple: rightTemple,
                yawDeg: Double(yaw),
                pitchDeg: Double(pitch),
                rollDeg: Double(roll),
                ambientIntensity: ambient,
                timestamp: ts
            )
        }

        func session(_ session: ARSession, didUpdate frame: ARFrame) {
            let hasFace = frame.anchors.contains { ($0 as? ARFaceAnchor)?.isTracked == true }
            if !hasFace {
                let ambient = frame.lightEstimate.map { Double($0.ambientIntensity) }
                engine.ingestARKitFrame(
                    isDetected: false,
                    leftEye: nil,
                    rightEye: nil,
                    noseBridge: nil,
                    leftTemple: nil,
                    rightTemple: nil,
                    yawDeg: 0,
                    pitchDeg: 0,
                    rollDeg: 0,
                    ambientIntensity: ambient,
                    timestamp: frame.timestamp
                )
            }
        }
    }
}

// MARK: - 2. Standart Ön Kamera Önizleme (Vision CNN & Klasik CIDetector için)

struct AVCameraPreviewRepresentable: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> VideoPreviewUIView {
        let view = VideoPreviewUIView()
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: VideoPreviewUIView, context: Context) {
        if uiView.videoPreviewLayer.session !== session {
            uiView.videoPreviewLayer.session = session
        }
        if let conn = uiView.videoPreviewLayer.connection, conn.isVideoOrientationSupported {
            conn.videoOrientation = .portrait
        }
    }

    final class VideoPreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var videoPreviewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

// MARK: - 3. Vision CNN & Klasik CIDetector Modunda Gerçek Zamanlı Gözlük Çizim Katmanı

struct GlassesOverlayCanvas: View {
    let pose: FacePoseData
    let spec: EyeglassSpec

    var body: some View {
        GeometryReader { geo in
            if pose.isDetected, let lEye = pose.leftEye, let rEye = pose.rightEye {
                let lPt = CGPoint(x: lEye.x * geo.size.width, y: lEye.y * geo.size.height)
                let rPt = CGPoint(x: rEye.x * geo.size.width, y: rEye.y * geo.size.height)

                let eyeDist = hypot(rPt.x - lPt.x, rPt.y - lPt.y)
                let centerX = (lPt.x + rPt.x) * 0.5
                let centerY = (lPt.y + rPt.y) * 0.5
                let angleRad = atan2(rPt.y - lPt.y, rPt.x - lPt.x)

                // Yaw açısına göre perspektif sıkıştırması (doğal 3B hissi)
                let yawScaleX = max(0.55, cos(pose.yawDegrees * .pi / 180.0))

                let totalWidth = eyeDist * 2.25
                let lensWidth = totalWidth * 0.42
                let bridgeWidth = totalWidth * 0.14
                let lensHeight: CGFloat = {
                    switch spec.style {
                    case .rectangular: return lensWidth * 0.62
                    case .round: return lensWidth * 0.94
                    case .square: return lensWidth * 0.80
                    case .aviator: return lensWidth * 0.88
                    case .wayfarer: return lensWidth * 0.72
                    case .catEye: return lensWidth * 0.70
                    }
                }()
                let strokeW: CGFloat = (spec.style == .round || spec.style == .aviator)
                    ? max(2.2, totalWidth * 0.018)
                    : max(3.6, totalWidth * 0.036)

                let frameColor = Color(uiColor: spec.frameUIColor)
                let lensColor = Color(uiColor: spec.lensUIColor).opacity(spec.lensOpacity)

                ZStack {
                    // Sol & sağ camlar ve çerçeve
                    HStack(spacing: bridgeWidth) {
                        LensShape(style: spec.style, isRightSide: false)
                            .fill(lensColor)
                            .overlay(
                                LensShape(style: spec.style, isRightSide: false)
                                    .stroke(frameColor, lineWidth: strokeW)
                            )
                            .frame(width: lensWidth, height: lensHeight)

                        LensShape(style: spec.style, isRightSide: true)
                            .fill(lensColor)
                            .overlay(
                                LensShape(style: spec.style, isRightSide: true)
                                    .stroke(frameColor, lineWidth: strokeW)
                            )
                            .frame(width: lensWidth, height: lensHeight)
                    }
                    // Burun köprüsü
                    .overlay(alignment: .center) {
                        VStack(spacing: lensHeight * 0.16) {
                            if spec.style == .aviator {
                                Capsule()
                                    .fill(frameColor)
                                    .frame(width: bridgeWidth + lensWidth * 0.40, height: strokeW * 0.75)
                            }
                            Capsule()
                                .fill(frameColor)
                                .frame(width: bridgeWidth + strokeW * 1.4, height: strokeW * 0.95)
                                .offset(y: -lensHeight * 0.14)
                        }
                    }
                    // Hafif cam yansıması (specular glint)
                    .overlay {
                        HStack(spacing: bridgeWidth) {
                            LinearGradient(
                                colors: [Color.white.opacity(0.28), Color.clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .clipShape(LensShape(style: spec.style, isRightSide: false))
                            .frame(width: lensWidth, height: lensHeight)

                            LinearGradient(
                                colors: [Color.white.opacity(0.28), Color.clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .clipShape(LensShape(style: spec.style, isRightSide: true))
                            .frame(width: lensWidth, height: lensHeight)
                        }
                        .allowsHitTesting(false)
                    }
                }
                .scaleEffect(x: yawScaleX, y: 1.0)
                .rotationEffect(.radians(angleRad))
                .position(x: centerX, y: centerY + eyeDist * 0.04)
                .shadow(color: Color.black.opacity(0.28), radius: 6, x: 0, y: 3)
            }
        }
        .allowsHitTesting(false)
    }
}

struct LensShape: Shape {
    let style: EyeglassFrameStyle
    let isRightSide: Bool

    func path(in rect: CGRect) -> Path {
        switch style {
        case .round:
            return Path(ellipseIn: rect)
        case .rectangular:
            return Path(roundedRect: rect, cornerRadius: rect.height * 0.24)
        case .square:
            return Path(roundedRect: rect, cornerRadius: rect.height * 0.18)
        case .wayfarer:
            var p = Path()
            p.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.08))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.08))
            p.addQuadCurve(
                to: CGPoint(x: rect.maxX - rect.width * 0.12, y: rect.maxY - rect.height * 0.12),
                control: CGPoint(x: rect.maxX + rect.width * 0.02, y: rect.midY)
            )
            p.addQuadCurve(
                to: CGPoint(x: rect.minX + rect.width * 0.12, y: rect.maxY - rect.height * 0.12),
                control: CGPoint(x: rect.midX, y: rect.maxY + rect.height * 0.12)
            )
            p.addQuadCurve(
                to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.08),
                control: CGPoint(x: rect.minX - rect.width * 0.02, y: rect.midY)
            )
            p.closeSubpath()
            return p
        case .aviator:
            var p = Path()
            let outerX = isRightSide ? rect.maxX : rect.minX
            let innerX = isRightSide ? rect.minX : rect.maxX
            p.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.14))
            p.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.14),
                control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.04)
            )
            p.addCurve(
                to: CGPoint(x: rect.midX + (isRightSide ? rect.width * 0.06 : -rect.width * 0.06), y: rect.maxY),
                control1: CGPoint(x: outerX + (isRightSide ? rect.width * 0.05 : -rect.width * 0.05), y: rect.midY + rect.height * 0.15),
                control2: CGPoint(x: outerX - (isRightSide ? rect.width * 0.12 : -rect.width * 0.12), y: rect.maxY)
            )
            p.addCurve(
                to: CGPoint(x: innerX, y: rect.minY + rect.height * 0.14),
                control1: CGPoint(x: innerX + (isRightSide ? rect.width * 0.10 : -rect.width * 0.10), y: rect.maxY),
                control2: CGPoint(x: innerX - (isRightSide ? rect.width * 0.04 : -rect.width * 0.04), y: rect.midY)
            )
            p.closeSubpath()
            return p
        case .catEye:
            var p = Path()
            let leftTopY = isRightSide ? rect.minY + rect.height * 0.18 : rect.minY
            let rightTopY = isRightSide ? rect.minY : rect.minY + rect.height * 0.18
            p.move(to: CGPoint(x: rect.minX, y: leftTopY))
            p.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rightTopY),
                control: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.14)
            )
            p.addQuadCurve(
                to: CGPoint(x: rect.maxX - rect.width * 0.18, y: rect.maxY - rect.height * 0.08),
                control: CGPoint(x: rect.maxX + rect.width * 0.04, y: rect.midY)
            )
            p.addQuadCurve(
                to: CGPoint(x: rect.minX + rect.width * 0.18, y: rect.maxY - rect.height * 0.08),
                control: CGPoint(x: rect.midX, y: rect.maxY + rect.height * 0.10)
            )
            p.addQuadCurve(
                to: CGPoint(x: rect.minX, y: leftTopY),
                control: CGPoint(x: rect.minX - rect.width * 0.04, y: rect.midY)
            )
            p.closeSubpath()
            return p
        }
    }
}

// MARK: - 4. Yüz Referans Noktaları (Göz, Burun, Şakak) Görselleştirme Katmanı

struct LandmarkOverlayCanvas: View {
    let pose: FacePoseData
    let method: TrackingMethod

    var body: some View {
        Canvas { context, size in
            guard pose.isDetected else { return }

            func pt(_ normalized: CGPoint) -> CGPoint {
                CGPoint(x: normalized.x * size.width, y: normalized.y * size.height)
            }

            // İsteğe bağlı yüz kutusu (Klasik ve Vision modunda)
            if let bbox = pose.faceBounds, method != .arkitDeepLearning {
                let rect = CGRect(
                    x: bbox.origin.x * size.width,
                    y: bbox.origin.y * size.height,
                    width: bbox.width * size.width,
                    height: bbox.height * size.height
                )
                context.stroke(
                    Path(roundedRect: rect, cornerRadius: 10),
                    with: .color(method == .classicCIDetector ? .orange.opacity(0.65) : .cyan.opacity(0.65)),
                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                )
            }

            // Göz ekseni ve şakak bağlantısı
            if let l = pose.leftEye, let r = pose.rightEye {
                var line = Path()
                line.move(to: pt(l))
                line.addLine(to: pt(r))
                context.stroke(line, with: .color(.mint.opacity(0.75)), lineWidth: 1.5)
            }

            let points: [(CGPoint?, Color, String)] = [
                (pose.leftEye, .green, "Sol Göz"),
                (pose.rightEye, .green, "Sağ Göz"),
                (pose.noseBridge, .yellow, "Burun"),
                (pose.leftTemple, .cyan, "Şakak"),
                (pose.rightTemple, .cyan, "Şakak")
            ]

            for (maybePt, color, _) in points {
                guard let norm = maybePt else { continue }
                let p = pt(norm)
                let dotRect = CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)
                context.fill(Path(ellipseIn: dotRect), with: .color(color))
                context.stroke(Path(ellipseIn: dotRect), with: .color(.white.opacity(0.85)), lineWidth: 1.2)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 5. Anlık Ekran Görüntüsü Paylaşım Sayfası

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
