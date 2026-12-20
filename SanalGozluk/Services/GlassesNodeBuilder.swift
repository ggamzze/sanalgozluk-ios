import Foundation
import SceneKit
import UIKit

/// Prosedürel 3B gözlük çerçevesi üreticisi (SceneKit).
/// Harici dosya gerektirmeden 6 farklı optik/güneş çerçevesini PBR malzemelerle oluşturur.
/// Ayrıca Resources/Models/ altına eklenen Blender .usdz dosyalarını doğrudan yükleyebilir.
enum GlassesNodeBuilder {

    static func buildNode(for spec: EyeglassSpec) -> SCNNode {
        // Özel .usdz dosyası varsa öncelikle onu yükle
        if let filename = spec.usdzFilename,
           let url = Bundle.main.url(forResource: filename.replacingOccurrences(of: ".usdz", with: ""),
                                     withExtension: "usdz"),
           let referenceNode = SCNReferenceNode(url: url) {
            referenceNode.load()
            let container = SCNNode()
            container.name = "glasses_\(spec.id)"
            container.addChildNode(referenceNode)
            return container
        }

        let root = SCNNode()
        root.name = "glasses_\(spec.id)"

        // Temel PBR malzemeleri
        let frameMat = SCNMaterial()
        frameMat.diffuse.contents = spec.frameUIColor
        frameMat.metalness.contents = spec.frameMetalness
        frameMat.roughness.contents = spec.frameRoughness
        frameMat.lightingModel = .physicallyBased

        let templeMat = SCNMaterial()
        templeMat.diffuse.contents = spec.templeUIColor
        templeMat.metalness.contents = spec.frameMetalness
        templeMat.roughness.contents = spec.frameRoughness
        templeMat.lightingModel = .physicallyBased

        let lensMat = SCNMaterial()
        lensMat.diffuse.contents = spec.lensUIColor.withAlphaComponent(spec.lensOpacity)
        lensMat.metalness.contents = spec.category == .gunes ? 0.35 : 0.08
        lensMat.roughness.contents = 0.06
        lensMat.transparency = 1.0
        lensMat.isDoubleSided = true
        lensMat.lightingModel = .physicallyBased
        lensMat.specular.contents = UIColor.white

        // Birim: metre (ARKit yüz koordinat sistemiyle birebir uyumlu)
        let totalW = spec.totalWidthMeters
        let bridgeW: Float = 0.018
        let lensW: Float = (totalW - bridgeW) * 0.44
        let lensH: Float = {
            switch spec.style {
            case .rectangular: return lensW * 0.62
            case .round: return lensW * 0.96
            case .square: return lensW * 0.80
            case .aviator: return lensW * 0.88
            case .wayfarer: return lensW * 0.72
            case .catEye: return lensW * 0.70
            }
        }()
        let ringThickness: Float = (spec.style == .round || spec.style == .aviator) ? 0.0022 : 0.0046
        let ringDepth: Float = 0.0042
        let eyeOffsetX: Float = (bridgeW * 0.5) + (lensW * 0.5)
        let templeLength: Float = 0.132

        // Sol ve Sağ çerçeve + cam
        for side: Float in [-1.0, 1.0] {
            let sideNode = SCNNode()
            sideNode.position = SCNVector3(side * eyeOffsetX, 0, 0)

            let path = makeLensPath(style: spec.style, width: CGFloat(lensW), height: CGFloat(lensH), side: side)

            // Dış çerçeve halkası
            let outerPath = makeLensPath(
                style: spec.style,
                width: CGFloat(lensW + ringThickness * 2.0),
                height: CGFloat(lensH + ringThickness * 2.0),
                side: side
            )
            // İç deliği kes (hollow rim)
            outerPath.append(path.reversing())
            outerPath.usesEvenOddFillRule = true

            let rimShape = SCNShape(path: outerPath, extrusionDepth: CGFloat(ringDepth))
            rimShape.chamferRadius = CGFloat(ringDepth * 0.25)
            rimShape.materials = [frameMat]
            let rimNode = SCNNode(geometry: rimShape)
            rimNode.position = SCNVector3(0, 0, -ringDepth * 0.5)
            sideNode.addChildNode(rimNode)

            // Cam (lens)
            let lensShape = SCNShape(path: path, extrusionDepth: 0.0014)
            lensShape.materials = [lensMat]
            let lensNode = SCNNode(geometry: lensShape)
            lensNode.position = SCNVector3(0, 0, -0.0007)
            sideNode.addChildNode(lensNode)

            // Menteşe (hinge)
            let hingeX = side * (lensW * 0.5 + ringThickness + 0.0025)
            let hingeY: Float = spec.style == .catEye ? lensH * 0.24 : lensH * 0.16
            let hingeGeo = SCNBox(width: 0.006, height: 0.0045, length: 0.005, chamferRadius: 0.001)
            hingeGeo.materials = [frameMat]
            let hingeNode = SCNNode(geometry: hingeGeo)
            hingeNode.position = SCNVector3(hingeX, hingeY, -ringDepth * 0.4)
            sideNode.addChildNode(hingeNode)

            // Gözlük sapı (temple)
            let templeGeo = SCNBox(width: 0.0032, height: 0.0048, length: CGFloat(templeLength), chamferRadius: 0.0012)
            templeGeo.materials = [templeMat]
            let templeNode = SCNNode(geometry: templeGeo)
            templeNode.position = SCNVector3(hingeX + side * 0.0012, hingeY - 0.002, -templeLength * 0.5 - 0.001)
            // Hafif dışa doğru doğal açı
            templeNode.eulerAngles = SCNVector3(-0.04, side * -0.03, 0)
            sideNode.addChildNode(templeNode)

            // Sap ucu (kulak kıvrımı)
            let tipLength: Float = 0.028
            let tipGeo = SCNBox(width: 0.004, height: 0.006, length: CGFloat(tipLength), chamferRadius: 0.0016)
            tipGeo.materials = [templeMat]
            let tipNode = SCNNode(geometry: tipGeo)
            tipNode.position = SCNVector3(
                hingeX + side * 0.0035,
                hingeY - 0.012,
                -templeLength - tipLength * 0.36
            )
            tipNode.eulerAngles = SCNVector3(-0.55, side * -0.03, 0)
            sideNode.addChildNode(tipNode)

            // Burun pedi (metal modellerde belirgin)
            if spec.style == .round || spec.style == .aviator {
                let padGeo = SCNCapsule(capRadius: 0.0024, height: 0.009)
                let padMat = SCNMaterial()
                padMat.diffuse.contents = UIColor.white.withAlphaComponent(0.65)
                padMat.roughness.contents = 0.25
                padGeo.materials = [padMat]
                let padNode = SCNNode(geometry: padGeo)
                padNode.position = SCNVector3(-side * (lensW * 0.42), -lensH * 0.12, -0.007)
                padNode.eulerAngles = SCNVector3(0.25, side * 0.3, 0)
                sideNode.addChildNode(padNode)
            }

            root.addChildNode(sideNode)
        }

        // Burun köprüsü (bridge)
        let bridgeY: Float = spec.style == .aviator ? lensH * 0.20 : lensH * 0.14
        let bridgeGeo = SCNCylinder(radius: CGFloat(ringThickness * 0.55), height: CGFloat(bridgeW + 0.006))
        bridgeGeo.materials = [frameMat]
        let bridgeNode = SCNNode(geometry: bridgeGeo)
        bridgeNode.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
        bridgeNode.position = SCNVector3(0, bridgeY, 0.001)
        root.addChildNode(bridgeNode)

        // Aviator için üst çift köprü (double brow bar)
        if spec.style == .aviator {
            let browBarGeo = SCNCylinder(radius: 0.0014, height: CGFloat(bridgeW + lensW * 0.45))
            browBarGeo.materials = [frameMat]
            let browBar = SCNNode(geometry: browBarGeo)
            browBar.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
            browBar.position = SCNVector3(0, lensH * 0.46, 0.001)
            root.addChildNode(browBar)
        }

        // ARKit yüz anchor'ına göre hafif öne ve burun köprüsüne hizalama ofseti
        root.position = SCNVector3(0, 0.022, 0.056)
        return root
    }

    private static func makeLensPath(style: EyeglassFrameStyle, width: CGFloat, height: CGFloat, side: Float) -> UIBezierPath {
        let rect = CGRect(x: -width / 2, y: -height / 2, width: width, height: height)

        switch style {
        case .round:
            return UIBezierPath(ovalIn: rect)

        case .rectangular:
            return UIBezierPath(roundedRect: rect, cornerRadius: height * 0.24)

        case .square:
            return UIBezierPath(roundedRect: rect, cornerRadius: height * 0.20)

        case .wayfarer:
            let p = UIBezierPath()
            let hw = width / 2
            let hh = height / 2
            p.move(to: CGPoint(x: -hw, y: hh))
            p.addLine(to: CGPoint(x: hw, y: hh))
            p.addQuadCurve(to: CGPoint(x: hw * 0.88, y: -hh * 0.72), controlPoint: CGPoint(x: hw * 1.02, y: -hh * 0.05))
            p.addQuadCurve(to: CGPoint(x: -hw * 0.88, y: -hh * 0.72), controlPoint: CGPoint(x: 0, y: -hh * 1.15))
            p.addQuadCurve(to: CGPoint(x: -hw, y: hh), controlPoint: CGPoint(x: -hw * 1.02, y: -hh * 0.05))
            p.close()
            return p

        case .aviator:
            let p = UIBezierPath()
            let hw = width / 2
            let hh = height / 2
            let innerLift: CGFloat = side > 0 ? -0.18 : 0.18
            p.move(to: CGPoint(x: -hw, y: hh * 0.82))
            p.addQuadCurve(to: CGPoint(x: hw, y: hh * 0.82), controlPoint: CGPoint(x: 0, y: hh * 1.06))
            p.addCurve(
                to: CGPoint(x: 0, y: -hh),
                controlPoint1: CGPoint(x: hw * 1.06, y: -hh * 0.10),
                controlPoint2: CGPoint(x: hw * (0.72 + innerLift * 0.2), y: -hh * 0.96)
            )
            p.addCurve(
                to: CGPoint(x: -hw, y: hh * 0.82),
                controlPoint1: CGPoint(x: -hw * (0.72 - innerLift * 0.2), y: -hh * 0.96),
                controlPoint2: CGPoint(x: -hw * 1.06, y: -hh * 0.10)
            )
            p.close()
            return p

        case .catEye:
            let p = UIBezierPath()
            let hw = width / 2
            let hh = height / 2
            let outerIsRight = side > 0
            let leftTopY: CGFloat = outerIsRight ? hh * 0.72 : hh * 1.16
            let rightTopY: CGFloat = outerIsRight ? hh * 1.16 : hh * 0.72

            p.move(to: CGPoint(x: -hw, y: leftTopY))
            p.addQuadCurve(to: CGPoint(x: hw, y: rightTopY), controlPoint: CGPoint(x: 0, y: hh * 0.88))
            p.addQuadCurve(to: CGPoint(x: hw * 0.72, y: -hh * 0.85), controlPoint: CGPoint(x: hw * 1.05, y: -hh * 0.10))
            p.addQuadCurve(to: CGPoint(x: -hw * 0.72, y: -hh * 0.85), controlPoint: CGPoint(x: 0, y: -hh * 1.08))
            p.addQuadCurve(to: CGPoint(x: -hw, y: leftTopY), controlPoint: CGPoint(x: -hw * 1.05, y: -hh * 0.10))
            p.close()
            return p
        }
    }
}
