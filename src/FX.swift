import UIKit
import SceneKit

/// Runs a SceneKit mutation with implicit animations disabled. Always on the main thread.
func sceneTx(_ body: () -> Void) {
    SCNTransaction.begin()
    SCNTransaction.animationDuration = 0
    SCNTransaction.disableActions = true
    body()
    SCNTransaction.commit()
}

let arcImage: UIImage = paint(CGSize(width: 256, height: 128)) { c in
    c.setLineCap(.round)
    for i in 0..<5 {
        let t = CGFloat(i) / 4
        let w = 46 - t * 34
        UIColor(white: 1, alpha: 0.16 + t * 0.75).setStroke()
        c.setLineWidth(w)
        c.addArc(center: CGPoint(x: 8, y: 64), radius: 112 - t * 16, startAngle: -1.0, endAngle: 1.0, clockwise: false)
        c.strokePath()
    }
}
let streakImage: UIImage = paint(CGSize(width: 64, height: 160)) { c in
    let colors = [UIColor(white: 1, alpha: 0), UIColor(white: 1, alpha: 0.9), UIColor(white: 1, alpha: 0)].map { $0.cgColor }
    if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.5, 1]) {
        c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 160), options: [])
    }
}

private func fxMaterial(_ image: UIImage, tint: UIColor, additive: Bool) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .constant
    m.diffuse.contents = image
    m.multiply.contents = tint
    m.isDoubleSided = true
    m.writesToDepthBuffer = false
    m.readsFromDepthBuffer = false
    if additive { m.blendMode = .add }
    return m
}

/// Bright slash arc on normals, specials and supers.
func spawnSlash(in scene: SCNScene, at pos: SCNVector3, dir: Float, color: UIColor, big: Bool) {
    let plane = SCNPlane(width: big ? 2.6 : 1.7, height: big ? 1.3 : 0.85)
    plane.firstMaterial = fxMaterial(arcImage, tint: color, additive: true)
    let n = SCNNode(geometry: plane)
    n.position = pos
    n.eulerAngles = SCNVector3(0, 0, Float.random(in: -0.45...0.45))
    n.scale = SCNVector3(dir * 0.7, 0.7, 1)
    sceneTx { scene.rootNode.addChildNode(n) }
    n.runAction(.sequence([
        .group([
            .scale(to: big ? 1.4 : 1.12, duration: 0.16),
            .rotateBy(x: 0, y: 0, z: CGFloat(-dir * 1.3), duration: 0.16),
            .fadeOut(duration: 0.18)
        ]),
        .removeFromParentNode()
    ]))
}

/// Brief streak afterimage for dashes and barrages.
func spawnAfterimage(in scene: SCNScene, x: Float, y: Float, dir: Float, color: UIColor, height: CGFloat) {
    let plane = SCNPlane(width: 0.55, height: max(1.2, min(2.2, height)))
    plane.firstMaterial = fxMaterial(streakImage, tint: color, additive: true)
    let n = SCNNode(geometry: plane)
    n.position = SCNVector3(x - dir * 0.15, y + 1.0, 0.25)
    n.opacity = 0.55
    sceneTx { scene.rootNode.addChildNode(n) }
    n.runAction(.sequence([
        .group([.fadeOut(duration: 0.24), .moveBy(x: CGFloat(-dir * 0.45), y: 0, z: 0, duration: 0.24)]),
        .removeFromParentNode()
    ]))
}
