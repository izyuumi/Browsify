// Draws the film as a pure function of time over the PNGs from Capture.swift.
// Usage: film <ui-dir> frames <first> <count>          raw BGRA frames on stdout
//        film <ui-dir> stills <output-dir> <seconds>…  PNG stills for review
//        film <ui-dir> audio <output.wav>
import AppKit
import SwiftUI

let fps = 30.0
let stage = CGSize(width: 1920, height: 1080)

/// Scene start times, in seconds. Scenes hand over with a short overlap.
enum Cut {
    static let click = 0.0, rules = 4.0, picker = 10.0, profile = 14.0, meetings = 16.5, trackers = 19.0, close = 22.0
    static let end = 25.5
}

// MARK: - Motion

func ramp(_ t: Double, _ start: Double, _ duration: Double) -> Double { min(max((t - start) / duration, 0), 1) }
func easeOut(_ x: Double) -> Double { 1 - pow(1 - x, 4) }
func easeIn(_ x: Double) -> Double { x * x * x }
func easeInOut(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
func mix(_ a: Double, _ b: Double, _ x: Double) -> Double { a + (b - a) * x }
func mix(_ a: CGPoint, _ b: CGPoint, _ x: Double) -> CGPoint { CGPoint(x: mix(a.x, b.x, x), y: mix(a.y, b.y, x)) }
/// 0 → 1 with a small overshoot.
func spring(_ t: Double, _ start: Double) -> Double { t <= start ? 0 : 1 - exp(-9 * (t - start)) * cos(11 * (t - start)) }
/// A quick 0 → 1 → 0 bump.
func pulse(_ t: Double, _ start: Double, _ duration: Double = 0.45) -> Double { sin(ramp(t, start, duration) * .pi) }

// MARK: - Look

extension Color {
    init(_ hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let navy = Color(0x06142D), ink = Color(0x0B1B3A), linkBlue = Color(0x0A66E8)
    static let cyan = Color(0x2CCBFF), violet = Color(0xA557F3), pink = Color(0xEC4CC6)
}

let backLink = LinearGradient(colors: [Color(0x73F7FF), .cyan, Color(0x3380FF)], startPoint: .topLeading, endPoint: .bottomTrailing)
let frontLink = LinearGradient(colors: [Color(0x8F7CFF), .violet, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)
let route = LinearGradient(colors: [.cyan, .violet, .pink], startPoint: .leading, endPoint: .trailing)

enum UI {
    static var directory = URL(fileURLWithPath: ".")
    private static var cache: [String: CGImage] = [:]

    /// A capture resampled once to its on-screen width, so moving it never softens it.
    static func image(_ name: String, width: CGFloat) -> Image {
        let key = "\(name)@\(width)"
        if cache[key] == nil {
            let url = directory.appendingPathComponent("\(name).png")
            guard let source = NSBitmapImageRep(data: (try? Data(contentsOf: url)) ?? Data())?.cgImage else {
                fatalError("Missing capture \(url.path)")
            }
            let height = (CGFloat(source.height) * width / CGFloat(source.width)).rounded()
            let context = bitmap(CGSize(width: width, height: height))
            context.interpolationQuality = .high
            context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
            cache[key] = context.makeImage()!
        }
        return Image(decorative: cache[key]!, scale: 1)
    }
}

func bitmap(_ size: CGSize) -> CGContext {
    CGContext(
        data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: Int(size.width) * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    )!
}

struct Backdrop: View {
    let t: Double
    var body: some View {
        ZStack {
            LinearGradient(colors: [.navy, Color(0x0D2354), Color(0x1D1244)], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(0x1E5BD8).opacity(0.5), .clear], center: .center, startRadius: 0, endRadius: 900)
                .frame(width: 1800, height: 1800)
                .position(x: 420 + 160 * sin(t * 0.25), y: 200)
            RadialGradient(colors: [Color(0x8A35C9).opacity(0.42), .clear], center: .center, startRadius: 0, endRadius: 850)
                .frame(width: 1700, height: 1700)
                .position(x: 1560 - 160 * sin(t * 0.22), y: 960)
            // The two links of the app icon, huge and barely there.
            Group {
                Capsule().strokeBorder(backLink, lineWidth: 90).frame(width: 1050, height: 420).position(x: 1500 - t * 9, y: 210)
                Capsule().strokeBorder(frontLink, lineWidth: 90).frame(width: 1050, height: 420).position(x: 380 + t * 9, y: 900)
            }
            .rotationEffect(.degrees(-30))
            .opacity(0.07)
        }
    }
}

struct Caption: View {
    let text: String
    let t: Double, start: Double, end: Double
    var body: some View {
        let shown = easeOut(ramp(t, start, 0.5)), gone = easeIn(ramp(t, end - 0.25, 0.25))
        Text(text)
            .font(.system(size: 88, weight: .bold))
            .tracking(-1)
            .foregroundStyle(.white)
            .opacity(shown - gone)
            .offset(y: 50 * (1 - shown) - 30 * gone)
            .position(x: 960, y: 158)
    }
}

/// A link, as a capsule. Every route in the film is one of these on the move.
struct LinkPill: View {
    let link: String
    var symbol = "link"
    var size: CGFloat = 30
    var body: some View {
        HStack(spacing: size * 0.4) {
            Image(systemName: symbol).font(.system(size: size * 0.8, weight: .bold)).foregroundStyle(Color.violet)
            Text(link.replacingOccurrences(of: "https://", with: "")).font(.system(size: size, weight: .semibold)).foregroundStyle(Color.linkBlue)
        }
        .fixedSize()
        .padding(.horizontal, size * 0.8)
        .padding(.vertical, size * 0.45)
        .background(Capsule().fill(.white))
        .overlay(Capsule().strokeBorder(route, lineWidth: size * 0.09))
        .shadow(color: .navy.opacity(0.35), radius: size * 0.5, y: size * 0.25)
    }
}

struct Halo: View {
    let rect: CGRect
    var radius: CGFloat = 18
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(route, lineWidth: 6)
            .shadow(color: .violet.opacity(0.7), radius: 16)
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
    }
}

struct Ripple: View {
    let t: Double, start: Double, at: CGPoint
    var body: some View {
        let x = ramp(t, start, 0.55)
        Circle().strokeBorder(route, lineWidth: 10 * (1 - x))
            .frame(width: 60 + 260 * easeOut(x), height: 60 + 260 * easeOut(x))
            .opacity(x > 0 && x < 1 ? 1 - x : 0)
            .position(at)
    }
}

struct Cursor: View {
    let at: CGPoint
    let press: Double
    var body: some View {
        let arrow = Path { path in
            path.addLines([(0, 0), (0, 17), (3.9, 13.4), (6.6, 19.4), (9.2, 18.3), (6.6, 12.5), (12, 12.5)].map { CGPoint(x: $0.0 * 4.4, y: $0.1 * 4.4) })
            path.closeSubpath()
        }
        ZStack {
            arrow.stroke(.white, style: StrokeStyle(lineWidth: 10, lineJoin: .round))
            arrow.fill(.black)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.4), radius: 8, y: 5)
        .frame(width: 60, height: 90)
        .scaleEffect(1 - 0.14 * press, anchor: .topLeading)
        .position(x: at.x + 30, y: at.y + 45)
    }
}

/// Part of a captured window, in the window's own points, magnified onto the stage.
struct Window: View {
    let names: [(name: String, opacity: Double)]
    let points: CGSize
    let scale: CGFloat
    /// Top edge of the visible part.
    var top: CGFloat = 0
    let frame: CGRect
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white
            ForEach(names, id: \.name) { layer in
                UI.image(layer.name, width: (points.width * scale).rounded()).opacity(layer.opacity)
            }
            .offset(y: -top * scale)
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 16 * scale, style: .continuous))
        .compositingGroup()
        .shadow(color: .black.opacity(0.45), radius: 50, y: 26)
        .position(x: frame.midX, y: frame.midY)
    }
}

// MARK: - Scenes (t is local to the scene)

struct ClickScene: View {
    let t: Double
    static let click = 1.0
    static let arrivals = [2.15, 2.75, 3.35]
    private let hub = CGPoint(x: 960, y: 620), source = CGPoint(x: 400, y: 620)
    private let stops = [CGPoint(x: 1330, y: 400), CGPoint(x: 1330, y: 620), CGPoint(x: 1330, y: 840)]

    private func path(to stop: CGPoint) -> Path {
        Path { path in
            path.move(to: hub)
            path.addCurve(to: stop, control1: CGPoint(x: 1160, y: hub.y), control2: CGPoint(x: 1140, y: stop.y))
        }
    }

    var body: some View {
        let pan = easeInOut(ramp(t, 1.2, 0.6))
        ZStack {
            Caption(text: "Click a link.", t: t, start: 0, end: 1.35)
            Caption(text: "Browsify sends it to the right place.", t: t, start: 1.35, end: 4)
            ZStack {
                routes.opacity(pan)
                travellers
                hubIcon
                firstLink
                Ripple(t: t, start: Self.click, at: CGPoint(x: source.x + 60, y: source.y + 10))
            }
            .offset(x: (960 - source.x) * (1 - pan))
            let glide = easeInOut(ramp(t, 0.25, 0.65))
            Cursor(at: mix(CGPoint(x: 1560, y: 980), CGPoint(x: 1020, y: 630), glide), press: pulse(t, Self.click - 0.08, 0.25))
                .opacity(1 - ramp(t, 1.25, 0.2))
        }
    }

    private var routes: some View {
        ZStack {
            Path { $0.move(to: CGPoint(x: -700, y: hub.y)); $0.addLine(to: hub) }.stroke(.white.opacity(0.16), lineWidth: 8)
            ForEach(0..<3) { index in
                let glow = ramp(t, Self.arrivals[index] - 0.35, 0.35)
                path(to: stops[index]).stroke(.white.opacity(0.16), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                path(to: stops[index]).trimmedPath(from: 0, to: easeInOut(glow))
                    .stroke(route, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .shadow(color: .violet.opacity(0.8), radius: 14)
                destination(index).scaleEffect(1 + 0.08 * pulse(t, Self.arrivals[index]))
                    .position(x: stops[index].x + 225, y: stops[index].y)
            }
        }
    }

    private func destination(_ index: Int) -> some View {
        let lit = ramp(t, Self.arrivals[index], 0.15)
        return HStack(spacing: 22) {
            switch index {
            case 0: UI.image("icon-Google Chrome", width: 92)
            case 1: UI.image("icon-Safari", width: 92)
            default:
                Image(systemName: "video.fill").font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 74, height: 74).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(0x2D6BFF)))
                    .padding(9)
            }
            Text(["Chrome · Work", "Safari", "Zoom"][index]).font(.system(size: 38, weight: .semibold)).foregroundStyle(.white).fixedSize()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 26)
        .frame(width: 450, height: 136)
        .background(Capsule().fill(Color(0x132B5E)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 3))
        .overlay(Capsule().strokeBorder(route, lineWidth: 6).opacity(lit))
        .shadow(color: .violet.opacity(0.6 * lit), radius: 26)
    }

    private var hubIcon: some View {
        let bump = Self.arrivals.map { pulse(t, $0 - 0.45, 0.3) }.max()!
        return UI.image("icon-browsify", width: 300)
            .scaleEffect(spring(t, 1.25) * (1 + 0.07 * bump))
            .position(hub)
    }

    private var firstLink: some View {
        let fly = easeInOut(ramp(t, 1.3, 0.45))
        let press = pulse(t, Self.click - 0.05, 0.3)
        return LinkPill(link: Story.work, size: 44)
            .scaleEffect(max(spring(t, 0.05), 0.001) * (1 - 0.07 * press) * mix(1, 0.2, fly))
            .position(mix(source, hub, fly))
            .opacity(1 - ramp(t, 1.68, 0.08))
    }

    private var travellers: some View {
        ForEach(1..<3) { index in
            let fly = easeInOut(ramp(t, Self.arrivals[index] - 0.95, 0.55))
            LinkPill(link: index == 1 ? Story.docs : Story.zoom, size: 32)
                .scaleEffect(mix(1, 0.3, fly))
                .position(mix(CGPoint(x: -340, y: hub.y), hub, fly))
                .opacity(fly > 0 && fly < 1 ? 1 : 0)
        }
    }
}

struct RulesScene: View {
    let t: Double
    static let steps = [0.7, 2.4, 4.1]
    private let scale: CGFloat = 2.5
    private let origin = CGPoint(x: 85, y: 352)

    private func row(_ index: Int) -> CGRect {
        CGRect(x: origin.x + 8 * scale, y: origin.y + (86.5 + 45 * CGFloat(index)) * scale, width: 684 * scale, height: 44.5 * scale)
    }

    var body: some View {
        let rise = easeOut(ramp(t, 0, 0.7)), leave = easeIn(ramp(t, 5.7, 0.4))
        ZStack {
            Caption(text: "Rules for the routine.", t: t, start: 0.05, end: 6)
            matchTypes.opacity(ramp(t, 0.3, 0.3) - ramp(t, 5.75, 0.25))
            ZStack {
                Window(
                    names: [("rules-1", 1), ("rules-2", ramp(t, Self.steps[1], 0.25)), ("rules-3", ramp(t, Self.steps[2], 0.25))],
                    points: CGSize(width: 700, height: 692), scale: scale,
                    frame: CGRect(x: origin.x, y: origin.y, width: 700 * scale, height: 692 * scale)
                )
                highlight
                ForEach(0..<3) { traveller($0) }
            }
            .offset(y: 800 * (1 - rise) + 900 * leave)
        }
    }

    private var step: Double {
        easeInOut(ramp(t, Self.steps[1] - 0.05, 0.35)) + easeInOut(ramp(t, Self.steps[2] - 0.05, 0.35))
    }

    private var highlight: some View {
        Halo(rect: row(0).offsetBy(dx: 0, dy: 45 * scale * step)).opacity(ramp(t, Self.steps[0], 0.25))
    }

    private var matchTypes: some View {
        HStack(spacing: 24) {
            ForEach(0..<3) { index in
                let active = 1 - min(abs(step - Double(index)), 1)
                Text(["Domain", "Part of a URL", "Source app"][index])
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62 + 0.38 * active))
                    .padding(.horizontal, 34).padding(.vertical, 13)
                    .background(Capsule().fill(route).opacity(0.75 * active))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 2))
            }
        }
        .position(x: 960, y: 268)
    }

    private func traveller(_ index: Int) -> some View {
        let start = Self.steps[index] + 0.1
        let enter = easeOut(ramp(t, start, 0.45)), go = easeIn(ramp(t, start + 0.95, 0.35))
        let y = row(index).midY
        let rest = CGPoint(x: origin.x + 325 * scale, y: y), target = CGPoint(x: origin.x + [494, 588, 474][index] * scale, y: y)
        return ZStack {
            LinkPill(link: [Story.work, Story.docs, "Link from Mail"][index], symbol: index == 2 ? "envelope.fill" : "link", size: 27)
                .scaleEffect(mix(1, 0.15, go))
                .position(go > 0 ? mix(rest, target, go) : mix(CGPoint(x: -300, y: y), rest, enter))
                .opacity(enter > 0 && go < 1 ? 1 : 0)
            Ripple(t: t, start: start + 1.27, at: target)
        }
    }
}

struct PickerScene: View {
    let t: Double
    static let press = 2.1
    private let scale: CGFloat = 3
    private let center = CGPoint(x: 960, y: 610)

    var body: some View {
        let open = spring(t, 0.45), close = easeIn(ramp(t, Self.press + 0.35, 0.25))
        let chrome = CGPoint(x: center.x, y: center.y + 13.5 * scale)
        let hero = easeInOut(ramp(t, Self.press + 0.35, 0.5))
        let size = CGSize(width: 264 * scale, height: 165 * scale)
        ZStack {
            Caption(text: "No rule? Just press a key.", t: t, start: 0.1, end: 4)
            // The unmatched link arrives and opens into the picker.
            LinkPill(link: Story.unmatched, size: 44)
                .position(mix(CGPoint(x: -400, y: center.y), center, easeOut(ramp(t, 0.05, 0.45))))
                .opacity(1 - ramp(t, 0.5, 0.12))
            ZStack {
                UI.image("picker", width: size.width)
                    .background(RoundedRectangle(cornerRadius: 18 * scale, style: .continuous).fill(.white))
                    .clipShape(RoundedRectangle(cornerRadius: 18 * scale, style: .continuous))
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.5), radius: 50, y: 26)
                    .position(center)
                Halo(rect: CGRect(x: chrome.x - 35 * scale, y: center.y - 34 * scale, width: 70 * scale, height: 84 * scale), radius: 36)
                    .opacity(ramp(t, Self.press, 0.1))
            }
            .scaleEffect((0.4 + 0.6 * open) * (1 - 0.12 * close), anchor: UnitPoint(x: 0.5, y: center.y / stage.height))
            .opacity(ramp(t, 0.45, 0.12) - close)

            ForEach(0..<3) { keycap($0) }

            Ripple(t: t, start: 3.05, at: center)
            // After the picker closes, the link lands in the chosen browser.
            UI.image("icon-Google Chrome", width: 340)
                .shadow(color: .violet.opacity(0.5), radius: 60)
                .scaleEffect(mix(56 * scale / 340, 1, hero) * (1 + 0.06 * pulse(t, 3.05)))
                .position(mix(chrome, CGPoint(x: 960, y: 600), hero))
                .opacity(ramp(t, Self.press + 0.33, 0.05) - ramp(t, 3.75, 0.25))
            let land = easeIn(ramp(t, 2.7, 0.35))
            LinkPill(link: Story.unmatched, size: 40)
                .scaleEffect(mix(1, 0.15, land))
                .position(mix(CGPoint(x: 960, y: 930), CGPoint(x: 960, y: 640), land))
                .opacity(land < 1 ? ramp(t, 2.55, 0.1) : 0)
        }
    }

    private func keycap(_ index: Int) -> some View {
        let down = index == 1 ? pulse(t, Self.press - 0.1, 0.35) : 0
        return Text("\(index + 1)")
            .font(.system(size: 50, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 104, height: 96)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(0x1B3670)))
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(route).opacity(index == 1 ? 1 : 0).blur(radius: 22 * down))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(route).opacity(0.9 * down))
            .overlay(Text("\(index + 1)").font(.system(size: 50, weight: .semibold, design: .rounded)).foregroundStyle(.white).opacity(down))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.3), lineWidth: 3))
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(0x0A1A3D)).offset(y: 10 * (1 - down)))
            .offset(y: 8 * down + 60 * (1 - easeOut(ramp(t, 0.7 + 0.07 * Double(index), 0.4))))
            .opacity(ramp(t, 0.7 + 0.07 * Double(index), 0.2) - ramp(t, Self.press + 0.3, 0.15))
            .position(x: 960 + CGFloat(index - 1) * 88 * scale, y: 965)
    }
}

/// A captured window sliding in from the right and out to the left.
struct Slide<Content: View>: View {
    let t: Double, length: Double
    @ViewBuilder let content: Content
    var body: some View {
        content.offset(x: 2000 * (1 - easeOut(ramp(t, 0, 0.6))) - 2000 * easeIn(ramp(t, length - 0.3, 0.35)))
    }
}

struct ProfileScene: View {
    let t: Double
    static let highlight = 1.15
    var body: some View {
        let scale: CGFloat = 2.8, frame = CGRect(x: 260, y: 290, width: 1400, height: 660)
        let top = mix(0, 384.3, easeInOut(ramp(t, 0.45, 0.7)))
        ZStack {
            Caption(text: "Pick the exact browser profile.", t: t, start: 0.1, end: 2.5)
            Slide(t: t, length: 2.5) {
                ZStack {
                    Window(names: [("editor", 1)], points: CGSize(width: 500, height: 620), scale: scale, top: top, frame: frame)
                    Halo(rect: CGRect(x: frame.minX + 24 * scale, y: frame.minY + (478 - 384.3) * scale, width: 452 * scale, height: 72 * scale))
                        .opacity(ramp(t, Self.highlight, 0.2))
                }
            }
        }
    }
}

struct MeetingsScene: View {
    let t: Double
    static let arrivals = [1.0, 1.35, 1.7]
    var body: some View {
        let scale: CGFloat = 2.2, frame = CGRect(x: 190, y: 262, width: 700 * scale, height: 692 * scale)
        ZStack {
            Caption(text: "Meeting links open in their apps.", t: t, start: 0.1, end: 2.5)
            Slide(t: t, length: 2.5) {
                ZStack {
                    Window(names: [("rules-6", 1)], points: CGSize(width: 700, height: 692), scale: scale, frame: frame)
                    ForEach(0..<3) { index in
                        let y = frame.minY + (243.5 + 45 * CGFloat(index)) * scale
                        let start = Self.arrivals[index] - 0.55
                        let go = easeInOut(ramp(t, start, 0.55))
                        let label = [593, 530, 594][index] * scale, edge = 642 * scale
                        let target = CGPoint(x: frame.minX + (label + edge) / 2, y: y)
                        LinkPill(link: [Story.zoom, Story.teams, Story.slack][index],
                                 symbol: "video.fill", size: 27)
                            .scaleEffect(mix(1, 0.2, easeIn(ramp(t, start + 0.3, 0.25))))
                            .position(mix(CGPoint(x: 880, y: y), target, go))
                            .opacity(ramp(t, 0.3, 0.2) - ramp(t, Self.arrivals[index] - 0.04, 0.04))
                        Halo(rect: CGRect(x: frame.minX + label, y: y - 14 * scale, width: edge - label, height: 28 * scale), radius: 30)
                            .opacity(ramp(t, Self.arrivals[index], 0.12))
                    }
                }
            }
        }
    }
}

struct TrackersScene: View {
    let t: Double
    static let toggle = 1.0
    var body: some View {
        let scale: CGFloat = 2.4, frame = CGRect(x: 120, y: 290, width: 1680, height: 440)
        let toggle = CGPoint(x: frame.minX + 652 * scale, y: frame.minY + 116.5 * scale)
        let on = ramp(t, Self.toggle, 0.12)
        ZStack {
            Caption(text: "Remove trackers, if you like.", t: t, start: 0.1, end: 3)
            Slide(t: t, length: 3) {
                ZStack {
                    Window(names: [("preferences-off", 1), ("preferences-on", on)], points: CGSize(width: 700, height: 692), scale: scale, frame: frame)
                    Ripple(t: t, start: Self.toggle, at: toggle)
                }
            }
            url.position(x: 960, y: 880)
                .scaleEffect(1 - 0.3 * easeIn(ramp(t, 2.7, 0.3)), anchor: UnitPoint(x: 0.5, y: 880 / 1080))
                .opacity(ramp(t, 0.35, 0.25) - ramp(t, 2.85, 0.15))
            Cursor(at: mix(CGPoint(x: 1500, y: 1000), toggle, easeInOut(ramp(t, 0.35, 0.6))), press: pulse(t, Self.toggle - 0.08, 0.25))
                .opacity(ramp(t, 0.35, 0.1) - ramp(t, 1.35, 0.2))
        }
    }

    /// The tracking half drops off once the switch is on, and the link closes up.
    private var url: some View {
        let size: CGFloat = 44
        let drop = easeIn(ramp(t, 1.35, 0.4)), shut = easeInOut(ramp(t, 1.5, 0.45))
        let font = Font.system(size: size, weight: .semibold)
        let trackerWidth = (Story.trackers as NSString)
            .size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold)]).width
        return HStack(spacing: 0) {
            Image(systemName: "link").font(.system(size: size * 0.8, weight: .bold)).foregroundStyle(Color.violet).padding(.trailing, 18)
            Text(Story.cleaned.replacingOccurrences(of: "https://", with: "")).font(font).foregroundStyle(Color.linkBlue)
            Text(Story.trackers).font(font).foregroundStyle(Color.pink)
                .strikethrough(t > 1.12, color: .pink)
                .fixedSize()
                .offset(y: 190 * drop)
                .rotationEffect(.degrees(5 * drop), anchor: .leading)
                .opacity(1 - drop)
                .frame(width: trackerWidth * (1 - shut), alignment: .leading)
        }
        .fixedSize()
        .padding(.horizontal, 36).padding(.vertical, 22)
        .background(Capsule().fill(.white).shadow(color: .navy.opacity(0.4), radius: 24, y: 12))
        .overlay(Capsule().strokeBorder(route, lineWidth: 5))
    }
}

struct CloseScene: View {
    let t: Double
    static let join = 0.55
    var body: some View {
        // Geometry of Browsify/AppIcon.icon: two 528×264 links, 70 thick, turned -30°, on a 1024 canvas.
        // macOS draws that canvas at 824/1024 of the icon image.
        let iconSize: CGFloat = 420, unit = iconSize * 824 / 1024 / 1024
        let center = CGPoint(x: 960, y: 400)
        let come = easeOut(ramp(t, 0, Self.join)), icon = ramp(t, Self.join, 0.2)
        ZStack {
            Ripple(t: t, start: Self.join + 0.12, at: center).scaleEffect(2.4, anchor: UnitPoint(x: 0.5, y: center.y / 1080))
            Group {
                link(backLink, from: CGPoint(x: 2200, y: -150), to: CGPoint(x: center.x + 58 * unit, y: center.y - 142 * unit), unit, come)
                link(frontLink, from: CGPoint(x: -280, y: 950), to: CGPoint(x: center.x - 58 * unit, y: center.y + 142 * unit), unit, come)
            }
            .opacity(1 - icon)
            UI.image("icon-browsify", width: iconSize)
                .shadow(color: Color(0x3380FF).opacity(0.5), radius: 70)
                .scaleEffect(1 + 0.08 * pulse(t, Self.join, 0.4))
                .position(center).opacity(icon)
            line("Browsify", size: 120, weight: .bold, y: 700, start: 0.75)
            line("Every link, right place.", size: 60, weight: .semibold, y: 815, start: 0.95)
        }
        .scaleEffect(1 + 0.012 * t)
    }

    private func link(_ fill: LinearGradient, from: CGPoint, to: CGPoint, _ unit: CGFloat, _ x: Double) -> some View {
        Capsule().strokeBorder(fill, lineWidth: 70 * unit)
            .frame(width: 528 * unit, height: 264 * unit)
            .rotationEffect(.degrees(mix(120, -30, x)))
            .scaleEffect(mix(2.4, 1, x))
            .position(mix(from, to, x))
    }

    private func line(_ text: String, size: CGFloat, weight: Font.Weight, y: CGFloat, start: Double) -> some View {
        let shown = easeOut(ramp(t, start, 0.55))
        return Text(text).font(.system(size: size, weight: weight)).tracking(-size * 0.012).foregroundStyle(.white)
            .opacity(shown).position(x: 960, y: y + 50 * (1 - shown))
    }
}

struct Film: View {
    let t: Double
    var body: some View {
        ZStack {
            Backdrop(t: t)
            if t < Cut.rules + 0.35 {
                let gone = easeIn(ramp(t, Cut.rules - 0.15, 0.3))
                ClickScene(t: t).scaleEffect(1 - 0.08 * gone).opacity(1 - gone)
            }
            if t >= Cut.rules && t < Cut.picker + 0.15 { RulesScene(t: t - Cut.rules) }
            if t >= Cut.picker && t < Cut.profile { PickerScene(t: t - Cut.picker) }
            if t >= Cut.profile && t < Cut.meetings + 0.1 { ProfileScene(t: t - Cut.profile) }
            if t >= Cut.meetings && t < Cut.trackers + 0.1 { MeetingsScene(t: t - Cut.meetings) }
            if t >= Cut.trackers && t < Cut.close + 0.1 { TrackersScene(t: t - Cut.trackers) }
            if t >= Cut.close - 0.1 { CloseScene(t: t - Cut.close + 0.1) }
        }
        .frame(width: stage.width, height: stage.height)
        .clipped()
        .environment(\.colorScheme, .light)
    }
}

// MARK: - Output

@main
enum Main {
    static func main() {
        let arguments = CommandLine.arguments
        UI.directory = URL(fileURLWithPath: arguments[1])
        switch arguments[2] {
        case "frames":
            let first = Int(arguments[3])!, count = Int(arguments[4])!
            for frame in first..<min(first + count, Int(Cut.end * fps)) {
                autoreleasepool {
                    let context = draw(at: Double(frame) / fps)
                    FileHandle.standardOutput.write(Data(bytesNoCopy: context.data!, count: context.bytesPerRow * context.height, deallocator: .none))
                }
            }
        case "stills":
            for seconds in arguments[4...] {
                let image = NSBitmapImageRep(cgImage: draw(at: Double(seconds)!).makeImage()!)
                let url = URL(fileURLWithPath: arguments[3]).appendingPathComponent("\(seconds).png")
                try! image.representation(using: .png, properties: [:])!.write(to: url)
            }
        case "audio":
            try! Soundtrack.wav().write(to: URL(fileURLWithPath: arguments[3]))
        default:
            fatalError("Unknown command \(arguments[2])")
        }
    }

    private static func draw(at t: Double) -> CGContext {
        let renderer = ImageRenderer(content: Film(t: t))
        renderer.scale = 1
        renderer.isOpaque = true
        guard let image = renderer.cgImage else { fatalError("Could not draw \(t)s") }
        let context = bitmap(stage)
        context.draw(image, in: CGRect(origin: .zero, size: stage))
        return context
    }
}
