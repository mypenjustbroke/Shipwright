import Foundation
import CoreGraphics

/// One weapon's idle sprite plus its anchor, as FTL defines it in animations.xml.
public struct WeaponArt {
    public var image: CGImage          // frame 0, pointing UP (game's native orientation)
    public var mountX: Int, mountY: Int // anchor pixel inside the frame
    /// The animation's "charged" frame (ready to fire), if the sheet has one.
    public var chargedImage: CGImage? = nil
    /// Every frame of the animation strip, and which ones mean charged / firing.
    public var frames: [CGImage] = []
    public var chargedFrame: Int = 0
    public var fireFrame: Int = 0
}

/// Where FTL draws a weapon for a mount: the sprite is mirrored horizontally (if `mirror`),
/// then rotated 90° clockwise (if `rotate`), and placed so its mountPoint lands on the mount pixel.
public struct WeaponPlacement: Equatable {
    /// Top-left of the transformed sprite, same coordinate space as the mount.
    public var x: Int, y: Int
    public var w: Int, h: Int
    public var rotate: Bool, mirror: Bool

    public init(mount: WeaponMount, frameW: Int, frameH: Int, anchorX: Int, anchorY: Int) {
        let ax = mount.mirror ? frameW - 1 - anchorX : anchorX
        let ay = anchorY
        rotate = mount.rotate; mirror = mount.mirror
        if mount.rotate {
            // clockwise: (x, y) -> (H-1-y, x); size becomes H × W
            w = frameH; h = frameW
            x = mount.x - (frameH - 1 - ay); y = mount.y - ax
        } else {
            w = frameW; h = frameH
            x = mount.x - ax; y = mount.y - ay
        }
    }

    public var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

public extension WeaponArt {
    func placement(for mount: WeaponMount) -> WeaponPlacement {
        WeaponPlacement(mount: mount, frameW: image.width, frameH: image.height, anchorX: mountX, anchorY: mountY)
    }

    /// The sprite transformed for a mount (mirror then rotate clockwise), ready to draw at placement.x/y.
    func transformed(for mount: WeaponMount, charged: Bool = false, frame: Int? = nil) -> CGImage {
        var src = charged ? (chargedImage ?? image) : image
        if let f = frame, frames.indices.contains(f) { src = frames[f] }
        let p = placement(for: mount)
        let cv = Canvas(w: p.w, h: p.h)
        let c = cv.ctx
        c.saveGState()
        // canvas is top-left origin; build the transform in that space
        if mount.rotate {
            c.translateBy(x: CGFloat(p.w), y: 0)
            c.rotate(by: .pi / 2)
        }
        if mount.mirror {
            c.translateBy(x: CGFloat(image.width), y: 0)
            c.scaleBy(x: -1, y: 1)
        }
        c.interpolationQuality = .none
        cv.draw(src, x: 0, y: 0)
        c.restoreGState()
        return cv.image()
    }
}

extension GameCatalog {
    /// Weapon art for a weapon blueprint name (nil if the game data lacks it).
    public func weaponArt(forWeapon name: String) -> WeaponArt? {
        artLock.lock(); defer { artLock.unlock() }
        if let cached = weaponArtCache[name] { return cached }
        guard let art = weaponArtName[name], let anim = weaponAnims[art], let sheet = animSheets[anim.sheet],
              let data = data("img/" + sheet.path), let full = PNG.image(data) else { return nil }
        let fx = anim.frameX * sheet.fw, fy = anim.frameY * sheet.fh
        guard let frame = full.cropping(to: CGRect(x: fx, y: fy, width: sheet.fw, height: sheet.fh)) else { return nil }
        var charged: CGImage?
        if anim.chargedFrame > 0 {
            let cx = (anim.frameX + anim.chargedFrame) * sheet.fw
            if cx + sheet.fw <= full.width { charged = full.cropping(to: CGRect(x: cx, y: fy, width: sheet.fw, height: sheet.fh)) }
        }
        var strip: [CGImage] = []
        for k in 0..<max(1, anim.length) {
            let x = (anim.frameX + k) * sheet.fw
            guard x + sheet.fw <= full.width, let f = full.cropping(to: CGRect(x: x, y: fy, width: sheet.fw, height: sheet.fh)) else { break }
            strip.append(f)
        }
        let wa = WeaponArt(image: frame, mountX: anim.mountX, mountY: anim.mountY, chargedImage: charged,
                           frames: strip, chargedFrame: anim.chargedFrame, fireFrame: anim.fireFrame)
        weaponArtCache[name] = wa
        return wa
    }
}

struct WeaponAnimDef { var sheet: String; var frameX: Int; var frameY: Int; var mountX: Int; var mountY: Int; var chargedFrame: Int = 0; var fireFrame: Int = 0; var length: Int = 1 }
struct AnimSheetDef { var path: String; var fw: Int; var fh: Int }
