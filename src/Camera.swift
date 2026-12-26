import SceneKit
import simd

/// Wide landscape fighting camera:
/// - tracks the X/Y midpoint of both fighters
/// - zooms in on close footsies and out on long distance / knockbacks
/// - bunts super and K.O. cuts and always returns to the fight framing
/// - adds directional hit shake that decays to zero
final class CameraRig {
    private weak var camera: SCNNode?
    private var pos = SIMD3<Float>(0, 1.7, 6.2)
    private var look = SIMD3<Float>(0, 1.02, 0)
    private var dist: Float = 6.2
    private var shake: Float = 0
    private var shakeDir: Float = 1
    private let yaw: Float = 0.30
    private let fov: Float = 56

    func attach(camera: SCNNode) {
        self.camera = camera
        camera.camera?.projectionDirection = .horizontal
        camera.camera?.fieldOfView = CGFloat(fov)
        camera.camera?.zNear = 0.1
        camera.camera?.zFar = 140
    }

    func kick(dir: Float, power: Float) {
        shake = min(0.32, max(shake, power))
        shakeDir = dir
    }

    func update(a: Fighter, b: Fighter, freeze: Int, ended: Bool, tick: Int) {
        guard let cam = camera else { return }
        let half = fov * .pi / 360
        let gap = abs(a.x - b.x)
        var fx = (a.x + b.x) / 2
        var fy: Float = 1.02 + max(a.y, b.y) * 0.45
        var want = (gap / 2 + 1.4) / tan(half)
        if gap < 1.4 { want = max(4.2, want * 0.9) }        // close footsies zoom-in
        if gap > 4.2 { want += 0.5 }                        // long distance zoom-out
        want = min(max(want, 4.2), 9.6)
        var speed: Float = 0.09
        // Super and K.O. cuts.
        var focus = -1
        for (i, f) in [a, b].enumerated() where (f.move?.rank ?? 0) >= 6 && freeze > 0 { focus = i }
        if ended { focus = a.hp >= b.hp ? 0 : 1 }
        if focus >= 0 {
            let f = focus == 0 ? a : b
            fx = max(stageMinX + 0.7, min(stageMaxX - 0.7, f.x + (focus == 0 ? 0.35 : -0.35)))
            fy = 0.95
            want = min(want, ended ? 5.0 : 4.7)
            speed = 0.16
        } else {
            fx = max(stageMinX + 1.0, min(fx, stageMaxX - 1.0))
            let reach = max(abs(a.x - fx), abs(b.x - fx)) + 1.15
            want = min(10.5, max(want, reach / tan(half)))
        }
        dist += (want - dist) * min(1, speed * 1.6)
        let goalX = fx + sin(yaw) * dist
        let goalZ = cos(yaw) * dist
        let goalY = fy + 0.55 + dist * 0.04
        pos += (SIMD3<Float>(goalX, goalY, goalZ) - pos) * speed
        look += (SIMD3<Float>(fx, fy, 0) - look) * speed

        shake *= 0.86
        if shake < 0.002 { shake = 0 }
        let dirSign: Float = shakeDir >= 0 ? 1 : -1
        let jx = CGFloat(sin(Float(tick) * 2.7) * shake * 0.6 + dirSign * shake * 0.5)
        let jy = CGFloat(cos(Float(tick) * 3.3) * shake * 0.45)
        sceneTx {
            cam.position = SCNVector3(pos.x + Float(jx), pos.y + Float(jy), pos.z)
            cam.look(at: SCNVector3(look.x + dirSign * shake * 0.25, look.y, look.z))
        }
    }
}
