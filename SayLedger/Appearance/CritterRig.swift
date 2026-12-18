import SwiftUI

/// 吉祥物的繪製模板。新增一種 rig（例如 Rive、圖片序列）只要實作這個協定並在 registry 註冊。
protocol MascotRig {
    func draw(_ spec: MascotSpec, mood: MascotMood, time: Double, animated: Bool,
              in context: inout GraphicsContext, size: CGSize)
}

enum MascotRigRegistry {
    /// 依 JSON 的 `rig` 名稱挑選繪製模板。目前只有 critter；
    /// 之後新增（例如 "rive"、"frames"）時在這裡分派，未知名稱一律退回 critter。
    static func rig(named name: String?) -> any MascotRig {
        _ = name
        return CritterRig()
    }
}

/// 情緒 → 表情與動作。所有 critter 角色共用，換角色不用重做表情。
struct CritterExpression {
    enum Eyes { case open(ry: Double, dy: Double), happyArc, cross, sleepy }
    enum Mouth { case smile, round, flat, wavy, grin, frown, wail, bigSmile, tiny }
    enum Motion { case none, sway, hop, breath, shake }
    enum Prop { case coin, wallet, book, wave }

    var eyes: Eyes = .open(ry: 5, dy: 0)
    var brows = false
    var mouth: Mouth = .smile
    var blush = 0.55
    var earLeft = 0.0
    var earRight = 0.0
    var tilt = 0.0
    var motion: Motion = .none
    var earBob = false
    var tears = false
    var soundWaves = false
    var question = false
    var sleepZ = false
    var sweat = false
    var prop: Prop?

    init(_ mood: MascotMood) {
        switch mood {
        case .idle:
            motion = .sway
        case .listening:
            eyes = .open(ry: 5.6, dy: 0)
            mouth = .round
            earLeft = 9
            earRight = -9
            earBob = true
            soundWaves = true
        case .organizing:
            eyes = .open(ry: 3.6, dy: 3)
            mouth = .flat
            prop = .book
            motion = .sway
        case .confused:
            mouth = .wavy
            question = true
            tilt = -10
            earRight = 22
        case .happy:
            eyes = .happyArc
            mouth = .grin
            blush = 0.95
            prop = .coin
            motion = .hop
        case .worried:
            eyes = .open(ry: 4.4, dy: 0)
            brows = true
            mouth = .frown
            prop = .wallet
            sweat = true
            earLeft = -16
            earRight = 16
            motion = .shake
        case .crying:
            eyes = .cross
            brows = true
            mouth = .wail
            tears = true
            earLeft = -32
            earRight = 32
            motion = .shake
        case .empty:
            mouth = .bigSmile
            blush = 0.8
            prop = .wave
            motion = .sway
        case .sleeping:
            eyes = .sleepy
            mouth = .tiny
            sleepZ = true
            earLeft = -34
            earRight = 34
            motion = .breath
        }
    }
}

/// 參數化小動物模板。座標系統是 120×120，與設計稿的 SVG 相同。
struct CritterRig: MascotRig {
    private struct Palette {
        let body: Color
        let shade: Color
        let belly: Color
        let earInner: Color
        let feet: Color
        let cheek: Color
        let nose: Color
        let ink: Color
        let detail: Color

        init(_ colors: CritterColors) {
            func color(_ hex: String?, _ fallback: String) -> Color {
                Color(RGBA(hex: hex ?? fallback) ?? RGBA(hex: fallback) ?? .black)
            }
            body = color(colors.body, "#F6A452")
            shade = color(colors.bodyShade, colors.body)
            belly = color(colors.belly, "#FFF1DE")
            earInner = color(colors.earInner, colors.belly ?? "#FFCFA8")
            feet = color(colors.feet, colors.bodyShade ?? colors.body)
            cheek = color(colors.cheek, "#FF8C7A")
            nose = color(colors.nose, colors.ink ?? "#3A2416")
            ink = color(colors.ink, "#3A2416")
            detail = color(colors.detail, colors.ink ?? "#3A2416")
        }
    }

    private static let tearColor = Color(RGBA(hex: "#5DB8EE") ?? .black)
    private static let coinColor = Color(RGBA(hex: "#FFC83D") ?? .black)
    private static let coinEdge = Color(RGBA(hex: "#D99A12") ?? .black)
    private static let mouthFill = Color(RGBA(hex: "#C2412D") ?? .black)
    private static let accentOrange = Color(RGBA(hex: "#E86A1C") ?? .black)
    private static let accentPurple = Color(RGBA(hex: "#7C6CF0") ?? .black)
    private static let walletInner = Color(RGBA(hex: "#5B4BD6") ?? .black)
    private static let waveGreen = Color(RGBA(hex: "#1FA67A") ?? .black)

    func draw(_ spec: MascotSpec, mood: MascotMood, time: Double, animated: Bool,
              in context: inout GraphicsContext, size: CGSize) {
        let parts = spec.parts
        let palette = Palette(spec.colors)
        let face = CritterExpression(mood)

        var canvas = context
        canvas.scaleBy(x: size.width / 120, y: size.height / 120)

        var figure = canvas
        applyMotion(face.motion, time: animated ? time : 0, animated: animated, to: &figure)

        var body = figure
        rotate(&body, degrees: face.tilt, around: CGPoint(x: 60, y: 90))

        if parts.tail == .curl || parts.tail == .nub { drawTail(parts.tail, palette, in: &body) }

        switch parts.build {
        case .headAndBody:
            body.fill(ellipse(60, 102, 24, 15), with: .color(palette.body))
            body.fill(ellipse(60, 105, 14, 10), with: .color(palette.belly))
            drawLegs(parts.legs, palette, in: &body)
            drawEars(parts.ears, palette, face, time: time, animated: animated, in: &body)
            body.fill(ellipse(60, 64, 34, 27), with: .color(palette.body))
            body.fill(ellipse(60, 75, 21, 14), with: .color(palette.belly))
        case .round:
            drawEars(parts.ears, palette, face, time: time, animated: animated, in: &body)
            body.fill(ellipse(60, 70, 40, parts.bodyRadiusY ?? 36), with: .color(palette.body))
            if parts.belly == true {
                body.fill(ellipse(60, 86, 26, 22), with: .color(palette.belly))
            }
        }

        drawExtra(parts.extra, palette, in: &body)
        drawNose(parts.nose, palette, in: &body)
        drawFace(parts, palette, face, in: &body)

        if parts.build == .round { drawLegs(parts.legs, palette, in: &body) }
        if parts.tail == .stub { drawTail(.stub, palette, in: &body) }
        if let prop = face.prop { drawProp(prop, palette, in: &body) }

        drawOverlays(face, parts: parts, in: &figure)
    }

    // MARK: - 動作

    private func applyMotion(_ motion: CritterExpression.Motion, time: Double, animated: Bool, to context: inout GraphicsContext) {
        guard animated else { return }
        let pivot = CGPoint(x: 60, y: 112)
        switch motion {
        case .none:
            break
        case .sway:
            rotate(&context, degrees: 2 * sin(2 * .pi * time / 3.2), around: pivot)
        case .hop:
            let phase = (time / 0.9).truncatingRemainder(dividingBy: 1)
            context.translateBy(x: 0, y: -7 * sin(.pi * phase))
        case .breath:
            let wave = sin(2 * .pi * time / 3.4)
            context.translateBy(x: pivot.x, y: pivot.y)
            context.scaleBy(x: 1 + 0.02 * wave, y: 1 - 0.02 * wave)
            context.translateBy(x: -pivot.x, y: -pivot.y)
        case .shake:
            context.translateBy(x: 2 * sin(2 * .pi * time / 0.5), y: 0)
        }
    }

    private func rotate(_ context: inout GraphicsContext, degrees: Double, around pivot: CGPoint) {
        guard degrees != 0 else { return }
        context.translateBy(x: pivot.x, y: pivot.y)
        context.rotate(by: .degrees(degrees))
        context.translateBy(x: -pivot.x, y: -pivot.y)
    }

    // MARK: - 部件

    private func drawEars(_ ears: CritterParts.Ears, _ palette: Palette, _ face: CritterExpression,
                          time: Double, animated: Bool, in context: inout GraphicsContext) {
        var layer = context
        if face.earBob, animated {
            layer.translateBy(x: 0, y: -3 * (0.5 + 0.5 * sin(2 * .pi * time / 0.9)))
        }
        let pivots: (CGPoint, CGPoint)
        switch ears {
        case .tallPointed: pivots = (CGPoint(x: 44, y: 52), CGPoint(x: 76, y: 52))
        case .triangle: pivots = (CGPoint(x: 40, y: 40), CGPoint(x: 80, y: 40))
        case .round: pivots = (CGPoint(x: 36, y: 34), CGPoint(x: 84, y: 34))
        }
        for (isLeft, angle, pivot) in [(true, face.earLeft, pivots.0), (false, face.earRight, pivots.1)] {
            var ear = layer
            rotate(&ear, degrees: angle, around: pivot)
            let flip = isLeft ? CGAffineTransform.identity : CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 120, ty: 0)
            switch ears {
            case .tallPointed:
                let outer = Path { p in
                    p.move(to: CGPoint(x: 36, y: 56))
                    p.addCurve(to: CGPoint(x: 22, y: 8), control1: CGPoint(x: 22, y: 40), control2: CGPoint(x: 16, y: 16))
                    p.addCurve(to: CGPoint(x: 54, y: 46), control1: CGPoint(x: 34, y: 10), control2: CGPoint(x: 50, y: 30))
                    p.closeSubpath()
                }
                let inner = Path { p in
                    p.move(to: CGPoint(x: 38, y: 50))
                    p.addCurve(to: CGPoint(x: 27, y: 15), control1: CGPoint(x: 28, y: 38), control2: CGPoint(x: 24, y: 22))
                    p.addCurve(to: CGPoint(x: 48, y: 44), control1: CGPoint(x: 35, y: 19), control2: CGPoint(x: 45, y: 32))
                    p.closeSubpath()
                }
                ear.fill(outer.applying(flip), with: .color(palette.body))
                ear.fill(inner.applying(flip), with: .color(palette.earInner))
            case .triangle:
                let shape = Path { p in
                    p.move(to: CGPoint(x: 30, y: 46))
                    p.addLine(to: CGPoint(x: 34, y: 26))
                    p.addLine(to: CGPoint(x: 48, y: 38))
                    p.closeSubpath()
                }.applying(flip)
                ear.fill(shape, with: .color(palette.shade))
                ear.stroke(shape, with: .color(palette.shade), style: StrokeStyle(lineWidth: 4, lineJoin: .round))
            case .round:
                let cx = isLeft ? 36.0 : 84.0
                ear.fill(circle(cx, 34, 11), with: .color(palette.shade))
                ear.fill(circle(cx, 34, 6), with: .color(palette.earInner))
            }
        }
    }

    private func drawTail(_ tail: CritterParts.Tail, _ palette: Palette, in context: inout GraphicsContext) {
        switch tail {
        case .curl:
            let shape = Path { p in
                p.move(to: CGPoint(x: 78, y: 104))
                p.addCurve(to: CGPoint(x: 104, y: 78), control1: CGPoint(x: 100, y: 110), control2: CGPoint(x: 112, y: 92))
                p.addCurve(to: CGPoint(x: 80, y: 97), control1: CGPoint(x: 100, y: 90), control2: CGPoint(x: 92, y: 97))
                p.closeSubpath()
            }
            context.fill(shape, with: .color(palette.shade))
            context.fill(circle(104, 80, 5.5), with: .color(palette.belly))
        case .nub:
            context.fill(ellipse(22, 78, 6, 4), with: .color(palette.earInner))
        case .stub:
            context.fill(ellipse(60, 96, 7, 5), with: .color(palette.detail))
        case .none:
            break
        }
    }

    private func drawLegs(_ legs: CritterParts.Legs, _ palette: Palette, in context: inout GraphicsContext) {
        switch legs {
        case .feet:
            context.fill(ellipse(49, 115, 7, 4), with: .color(palette.feet))
            context.fill(ellipse(71, 115, 7, 4), with: .color(palette.feet))
        case .stubby:
            context.fill(Path(roundedRect: CGRect(x: 36, y: 98, width: 12, height: 14), cornerRadius: 5), with: .color(palette.feet))
            context.fill(Path(roundedRect: CGRect(x: 72, y: 98, width: 12, height: 14), cornerRadius: 5), with: .color(palette.feet))
        case .paws:
            context.fill(ellipse(52, 92, 6, 5), with: .color(palette.feet))
            context.fill(ellipse(68, 92, 6, 5), with: .color(palette.feet))
        }
    }

    private func drawExtra(_ extra: CritterParts.Extra, _ palette: Palette, in context: inout GraphicsContext) {
        switch extra {
        case .none:
            break
        case .coinSlot:
            context.fill(Path(roundedRect: CGRect(x: 48, y: 38, width: 24, height: 5), cornerRadius: 2.5), with: .color(palette.detail))
            context.fill(circle(60, 30, 9), with: .color(Self.coinColor))
            context.stroke(circle(60, 30, 9), with: .color(Self.coinEdge), lineWidth: 2)
        case .cheekPouches:
            context.fill(circle(30, 72, 15), with: .color(palette.belly))
            context.fill(circle(90, 72, 15), with: .color(palette.belly))
            var tint = context
            tint.opacity = 0.85
            tint.fill(circle(28, 74, 6), with: .color(Self.coinColor))
            tint.fill(circle(92, 74, 6), with: .color(Self.coinColor))
        }
    }

    private func drawNose(_ nose: CritterParts.Nose, _ palette: Palette, in context: inout GraphicsContext) {
        switch nose {
        case .dot:
            context.fill(ellipse(60, 70.5, 3.2, 2.3), with: .color(palette.nose))
        case .snout:
            context.fill(ellipse(60, 78, 13, 10), with: .color(palette.earInner))
            context.fill(ellipse(55, 78, 2.4, 3.2), with: .color(palette.detail))
            context.fill(ellipse(65, 78, 2.4, 3.2), with: .color(palette.detail))
        case .small:
            context.fill(ellipse(60, 66, 3, 2.2), with: .color(palette.nose))
        }
    }

    // MARK: - 臉

    private func drawFace(_ parts: CritterParts, _ palette: Palette, _ face: CritterExpression, in context: inout GraphicsContext) {
        let eyeY = parts.eyeY
        let left = 60 - parts.eyeDX
        let right = 60 + parts.eyeDX
        let line = StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)

        var blush = context
        blush.opacity = face.blush
        blush.fill(ellipse(60 - parts.blushDX, parts.blushY, 5, 3), with: .color(palette.cheek))
        blush.fill(ellipse(60 + parts.blushDX, parts.blushY, 5, 3), with: .color(palette.cheek))

        switch face.eyes {
        case .open(let ry, let dy):
            for cx in [left, right] {
                context.fill(ellipse(cx, eyeY + dy, 4.2, ry), with: .color(palette.ink))
                context.fill(circle(cx + 1.6, eyeY + dy - 2, 1.4), with: .color(.white))
            }
        case .happyArc:
            for cx in [left, right] {
                context.stroke(Path { p in
                    p.move(to: CGPoint(x: cx - 6, y: eyeY + 2))
                    p.addQuadCurve(to: CGPoint(x: cx + 6, y: eyeY + 2), control: CGPoint(x: cx, y: eyeY - 6))
                }, with: .color(palette.ink), style: line)
            }
        case .cross:
            context.stroke(Path { p in
                p.move(to: CGPoint(x: left - 6, y: eyeY - 4))
                p.addLine(to: CGPoint(x: left + 3, y: eyeY))
                p.addLine(to: CGPoint(x: left - 6, y: eyeY + 4))
                p.move(to: CGPoint(x: right + 6, y: eyeY - 4))
                p.addLine(to: CGPoint(x: right - 3, y: eyeY))
                p.addLine(to: CGPoint(x: right + 6, y: eyeY + 4))
            }, with: .color(palette.ink), style: line)
        case .sleepy:
            for cx in [left, right] {
                context.stroke(Path { p in
                    p.move(to: CGPoint(x: cx - 6, y: eyeY))
                    p.addQuadCurve(to: CGPoint(x: cx + 6, y: eyeY), control: CGPoint(x: cx, y: eyeY + 5))
                }, with: .color(palette.ink), style: line)
            }
        }

        if face.brows {
            context.stroke(Path { p in
                p.move(to: CGPoint(x: left - 8, y: eyeY - 7))
                p.addLine(to: CGPoint(x: left + 3, y: eyeY - 10))
                p.move(to: CGPoint(x: right + 8, y: eyeY - 7))
                p.addLine(to: CGPoint(x: right - 3, y: eyeY - 10))
            }, with: .color(palette.ink), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }

        drawMouth(face.mouth, at: CGPoint(x: 60, y: parts.mouthY), palette, in: &context)

        if face.tears {
            context.stroke(Path { p in
                p.move(to: CGPoint(x: left - 4, y: eyeY + 6))
                p.addQuadCurve(to: CGPoint(x: left - 3, y: eyeY + 25), control: CGPoint(x: left - 7, y: eyeY + 16))
                p.move(to: CGPoint(x: right + 4, y: eyeY + 6))
                p.addQuadCurve(to: CGPoint(x: right + 3, y: eyeY + 25), control: CGPoint(x: right + 7, y: eyeY + 16))
            }, with: .color(Self.tearColor), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        }
    }

    private func drawMouth(_ mouth: CritterExpression.Mouth, at origin: CGPoint, _ palette: Palette, in context: inout GraphicsContext) {
        let x = origin.x
        let y = origin.y
        let stroke = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
        func pt(_ dx: Double, _ dy: Double) -> CGPoint { CGPoint(x: x + dx, y: y + dy) }

        switch mouth {
        case .round:
            context.fill(circle(x, y + 1.5, 3), with: .color(palette.ink))
        case .grin, .wail:
            let shape = Path { p in
                if case .grin = mouth {
                    p.move(to: pt(-7, -1))
                    p.addQuadCurve(to: pt(7, -1), control: pt(0, 10))
                } else {
                    p.move(to: pt(-7, 5))
                    p.addQuadCurve(to: pt(7, 5), control: pt(0, -4))
                }
                p.closeSubpath()
            }
            context.fill(shape, with: .color(Self.mouthFill))
            context.stroke(shape, with: .color(palette.ink), style: stroke)
        default:
            let shape = Path { p in
                switch mouth {
                case .smile:
                    p.move(to: pt(-5, 0))
                    p.addQuadCurve(to: pt(5, 0), control: pt(0, 4.5))
                case .flat:
                    p.move(to: pt(-4, 1))
                    p.addLine(to: pt(4, 1))
                case .wavy:
                    p.move(to: pt(-6, 1))
                    p.addQuadCurve(to: pt(0, 1), control: pt(-3, -1))
                    p.addQuadCurve(to: pt(6, 1), control: pt(3, 3))
                case .frown:
                    p.move(to: pt(-5, 3))
                    p.addQuadCurve(to: pt(5, 3), control: pt(0, -0.5))
                case .bigSmile:
                    p.move(to: pt(-6, -1))
                    p.addQuadCurve(to: pt(6, -1), control: pt(0, 6.5))
                case .tiny:
                    p.move(to: pt(-2, 2))
                    p.addQuadCurve(to: pt(2, 2), control: pt(0, 3.5))
                default:
                    break
                }
            }
            context.stroke(shape, with: .color(palette.ink), style: stroke)
        }
    }

    // MARK: - 道具與特效

    private func drawProp(_ prop: CritterExpression.Prop, _ palette: Palette, in context: inout GraphicsContext) {
        switch prop {
        case .coin:
            context.fill(circle(60, 97, 10), with: .color(Self.coinColor))
            context.stroke(circle(60, 97, 10), with: .color(Self.coinEdge), lineWidth: 2)
            context.stroke(Path { p in
                p.move(to: CGPoint(x: 60, y: 92))
                p.addLine(to: CGPoint(x: 60, y: 102))
            }, with: .color(Self.coinEdge), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            context.fill(ellipse(48, 99, 5.5, 4.5), with: .color(palette.body))
            context.fill(ellipse(72, 99, 5.5, 4.5), with: .color(palette.body))
        case .wallet:
            context.fill(Path(roundedRect: CGRect(x: 44, y: 89, width: 32, height: 20), cornerRadius: 5), with: .color(Self.accentPurple))
            context.fill(Path(roundedRect: CGRect(x: 60, y: 95, width: 16, height: 8), cornerRadius: 3), with: .color(Self.walletInner))
            context.fill(circle(66, 99, 1.8), with: .color(Self.coinColor))
            context.fill(ellipse(45, 97, 5.5, 4.5), with: .color(palette.body))
            context.fill(ellipse(75, 97, 5.5, 4.5), with: .color(palette.body))
        case .book:
            let page = Path(roundedRect: CGRect(x: 41, y: 88, width: 38, height: 22), cornerRadius: 3)
            context.fill(page, with: .color(.white))
            context.stroke(page, with: .color(palette.ink), lineWidth: 1.6)
            context.stroke(Path { p in
                p.move(to: CGPoint(x: 60, y: 88))
                p.addLine(to: CGPoint(x: 60, y: 110))
                for y in [94.0, 99.0] {
                    p.move(to: CGPoint(x: 45, y: y))
                    p.addLine(to: CGPoint(x: 56, y: y))
                    p.move(to: CGPoint(x: 64, y: y))
                    p.addLine(to: CGPoint(x: y == 94 ? 75 : 72, y: y))
                }
            }, with: .color(palette.ink), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
            context.fill(ellipse(42, 99, 5, 4.5), with: .color(palette.body))
            context.fill(ellipse(78, 99, 5, 4.5), with: .color(palette.body))
        case .wave:
            context.fill(ellipse(101, 64, 6.5, 7.5), with: .color(palette.body))
            context.stroke(Path { p in
                p.move(to: CGPoint(x: 110, y: 52))
                p.addQuadCurve(to: CGPoint(x: 113, y: 66), control: CGPoint(x: 115, y: 58))
                p.move(to: CGPoint(x: 106, y: 48))
                p.addQuadCurve(to: CGPoint(x: 110, y: 53), control: CGPoint(x: 109, y: 50))
            }, with: .color(Self.accentOrange), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }

    private func drawOverlays(_ face: CritterExpression, parts: CritterParts, in context: inout GraphicsContext) {
        if face.soundWaves {
            context.stroke(Path { p in
                for (inner, outer) in [(14.0, 7.0)] {
                    p.move(to: CGPoint(x: inner, y: 58))
                    p.addQuadCurve(to: CGPoint(x: inner, y: 74), control: CGPoint(x: inner - 6, y: 66))
                    p.move(to: CGPoint(x: outer, y: 53))
                    p.addQuadCurve(to: CGPoint(x: outer, y: 79), control: CGPoint(x: outer - 8, y: 66))
                    p.move(to: CGPoint(x: 120 - inner, y: 58))
                    p.addQuadCurve(to: CGPoint(x: 120 - inner, y: 74), control: CGPoint(x: 126 - inner, y: 66))
                    p.move(to: CGPoint(x: 120 - outer, y: 53))
                    p.addQuadCurve(to: CGPoint(x: 120 - outer, y: 79), control: CGPoint(x: 128 - outer, y: 66))
                }
            }, with: .color(Self.waveGreen), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
        }
        if face.question {
            context.draw(Text("?").font(.system(size: 26, weight: .black, design: .rounded)).foregroundStyle(Self.accentOrange),
                         at: CGPoint(x: 107, y: 44))
        }
        if face.sleepZ {
            context.draw(Text("z Z").font(.system(size: 16, weight: .heavy, design: .rounded)).foregroundStyle(Self.accentPurple),
                         at: parts.extra == .coinSlot ? CGPoint(x: 98, y: 22) : CGPoint(x: 54, y: 18))
        }
        if face.sweat {
            context.fill(Path { p in
                p.move(to: CGPoint(x: 92, y: 40))
                p.addQuadCurve(to: CGPoint(x: 92, y: 52), control: CGPoint(x: 97, y: 48))
                p.addQuadCurve(to: CGPoint(x: 92, y: 40), control: CGPoint(x: 87, y: 48))
            }, with: .color(Self.tearColor))
        }
    }

    // MARK: - 形狀工具

    private func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> Path {
        Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
    }

    private func circle(_ cx: Double, _ cy: Double, _ r: Double) -> Path {
        ellipse(cx, cy, r, r)
    }
}
