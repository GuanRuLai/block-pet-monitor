import AppKit

struct RNG: RandomNumberGenerator {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
    mutating func unit() -> Double { Double(next() % 10_000) / 10_000 }
}

func shade(_ c: UInt32, _ k: Double) -> UInt32 {
    func f(_ v: UInt32) -> UInt32 { UInt32(min(255, max(0, Double(v) * k))) }
    return f(c >> 16 & 255) << 16 | f(c >> 8 & 255) << 8 | f(c & 255)
}
func color(_ c: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(c >> 16 & 255) / 255, green: CGFloat(c >> 8 & 255) / 255, blue: CGFloat(c & 255) / 255, alpha: a)
}

/// Builds an image one pixel at a time; nil is transparent. y runs from the top.
func pixels(_ w: Int, _ h: Int, _ f: (Int, Int) -> UInt32?) -> CGImage {
    var d = [UInt8](repeating: 0, count: w * h * 4)
    for y in 0..<h { for x in 0..<w { if let c = f(x, y) {
        let i = (y * w + x) * 4
        d[i] = UInt8(c >> 16 & 255); d[i+1] = UInt8(c >> 8 & 255); d[i+2] = UInt8(c & 255); d[i+3] = 255
    } } }
    return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                   provider: CGDataProvider(data: Data(d) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}

enum Sprite {
    static let palette: [Character: UInt32] = [
        "Y": 0xFFD83D, "G": 0x3FA34D, "K": 0x24332A, "B": 0x7A4E24, "L": 0xB57A3A, "W": 0xFFFFFF, "R": 0xE0403A,
        "P": 0xFFB3AC, "M": 0xFFF0A8, "S": 0x8A939C, "C": 0x8FDCF5, "O": 0xE79A45, "D": 0x33241B, "E": 0xFFF0D9,
        "I": 0xF2EAD3, "Z": 0xDCE9FF, "X": 0x8B8B8B,
        "N": 0x5A5768, "T": 0x41A883, "U": 0x8B5E3C, "V": 0xE8CFA6, "F": 0xF08A4B, "H": 0xF2B233,
    ]
    /// Parses rows of palette letters and adds a one-pixel dark outline.
    static func make(_ rows: [String], outline: UInt32? = 0x2A211C, mono: UInt32? = nil) -> CGImage {
        let g = rows.map(Array.init), h = g.count, w = g.map(\.count).max()!
        func at(_ x: Int, _ y: Int) -> UInt32? {
            guard y >= 0, y < h, x >= 0, x < g[y].count else { return nil }
            return palette[g[y][x]].map { mono ?? $0 }
        }
        return pixels(w + 2, h + 2) { px, py in
            let x = px - 1, y = py - 1
            if let c = at(x, y) { return c }
            guard let o = outline else { return nil }
            return (at(x-1, y) ?? at(x+1, y) ?? at(x, y-1) ?? at(x, y+1)) != nil ? o : nil
        }
    }
    static let bolt = make(["....YYYY..", "...YYYY...", "..YYYY....", ".YYYYYYY..", "....YYY...", "...YYY....", "...YY.....", "..YY......", "..Y......."])
    static let ram = make(["GGGGGGGGGG", "GKKGKKGKKG", "GKKGKKGKKG", "GKKGKKGKKG", "GGGGGGGGGG", "YYYY.YYYYY"])
    static let chest = make([".BBBBBBBB.", "BLLLLLLLLB", "BLLLLLLLLB", "BBBBWWBBBB", "BLLLWWLLLB", "BLLLLLLLLB", "BLLLLLLLLB", "BBBBBBBBBB"])
    static let bone = make([".......II.", ".......III", "......IIII", ".....IIII.", "....III...", "...III....", ".IIII.....", "IIII......", "III.......", ".II......."])
    private static let smallBone = ["....II.", "....III", "...III.", "..III..", ".III...", "III....", ".II...."]
    static let boneFull = make(smallBone)
    static let boneEmpty = make(smallBone, outline: 0x6E6E6E, mono: 0x9A9A9A)
    static let ball = make(["...RRRR...", "..RRRRRR..", ".RRPRRRRR.", ".RPRRRRRR.", ".WWWWWWWW.", ".WWWWWWWW.", ".RRRRRRRR.", "..RRRRRR..", "...RRRR..."])
    static let moon = make(["...MMMM...", "..MMM.....", ".MMM......", ".MMM......", ".MMM......", ".MMMM...M.", "..MMMMMMM.", "...MMMMM.."])
    static let sun = make(["....YY....", ".Y.YYYY.Y.", "..YYYYYY..", ".YYMMYYYY.", "YYYMYYYYYY", ".YYYYYYYY.", "..YYYYYY..", ".Y.YYYY.Y.", "....YY...."])
    static let lens = make(["..SSSS....", ".SCCCCS...", "SCWWCCCS..", "SCWCCCCS..", "SCCCCCCS..", ".SCCCCS...", "..SSSSBB..", "......BBB.", ".......BBB"])
    static let chat = make([".WWWWWWWW.", "WWWWWWWWWW", "WDDWDDWDDW", "WDDWDDWDDW", "WWWWWWWWWW", ".WWWWWWWW.", "..WWW.....", "..WW......", "..W......."])
    static let pick = make(["..SSSSS...", "......SSS.", "......LBSS", ".....LB.SS", "....LB...S", "...LB....S", "..LB.....S", ".LB.......", "LB........"])
    static let book = make([".RRRRRRRR.", "RRRRRRRRRR", "RRYYYYYYRR", "RRRRRRRRRR", "RRRRRRRRRR", "RRRRRRRRRR", "WWWWWWWWWR", "IIIIIIIIIR", "RRRRRRRRRR"])
    static let hammer = make([".SSSSSS...", "SSSSSSSS..", "SSSSSSSS..", ".SSLBSS...", "...LB.....", "...LB.....", "...LB.....", "...LB.....", "...LB....."])
    static let compass = make(["..YYYYYY..", ".YIIIIRIY.", "YIIIIRRIIY", "YIIIRRIIIY", "YIIISSIIIY", "YIISSIIIIY", ".YSIIIIIY.", "..YYYYYY.."])
    static let bang = make(["YY", "YY", "YY", "YY", "..", "YY"])
    static let dots = make(["W.W.W"])
    static let star = make(["...Y...", "..YYY..", "YYYYYYY", ".YYYYY.", ".YY.YY.", "Y.....Y"])
    static func forJob(_ j: Job) -> CGImage {
        switch j { case .mine: return pick; case .read: return book; case .craft: return hammer; case .explore: return compass; case .ask: return bang; case .think: return dots }
    }
    static let portraits = [face,
        make(["N.......N", "NN.....NN", "NPNNNNNPN", "NNNNNNNNN", "NYDNNNDYN", "NYDNNNDYN", "PWWWPWWWP", "NWWDWDWWN", ".WWWWWWW."]),
        make(["Y.......Y", "YY.....YY", ".TTTTTTT.", "TTTTTTTTT", "TDWTTTDWT", "TDDTTTDDT", "PTMMMMMTP", "TTMDMDMTT", ".MMMMMMM."]),
        make(["UU.....UU", "UPU...UPU", "UUUUUUUUU", "UUUUUUUUU", "UDWUUUDWU", "UDDVVVDDU", "PUVVDVVUP", "UUVVVVVUU", ".UUUUUUU."])]
    static let foods = [bone,
        make(["...CCC....", "C.CCCCCC..", "CCCCCCWDC.", "CCCCCCCCCC", "CCCCCCCCC.", "C.CCCCCC..", "...CC....."]),
        make(["......LLL.", "....LLLLLL", "...LFFLLLL", "...LFLLLLL", "...LLLLLL.", "..ILLLL...", "IIII......", "III.......", ".I........"]),
        make(["..LLLLLL..", ".HHHHHHHH.", ".HMHHHHHH.", "HHMHHHHHHH", "HIIIIIIIIH", "HIHHHHHHIH", "HIIIIIIIIH", "HHHHHHHHHH", ".HHHHHHHH."])]
    static let person = make(["..BBBB..", ".BBBBBB.", ".BVVVVB.", "..VVVV..", ".GGGGGG.", "G.GGGG.G", "..GGGG..", "..SSSS..", "..S..S.."])
    static let clock = make(["..YYYY..", ".YIIDIY.", "YIIIDIIY", "YIIIDDDY", "YIIIIIIY", ".YIIIIY.", "..YYYY.."])
    static let dusk = make(["...FF...", "F.FFFF.F", "..FHHF..", ".FHHHHF.", "FFFFFFFF", "........", "NNNNNNNN"])
    static let fast = make(["Y...Y...", "YY..YY..", "YYY.YYY.", "YYYYYYYY", "YYY.YYY.", "YY..YY..", "Y...Y..."])
    static let note = make(["..CCCCC.", "..C...C.", "..C...C.", "..C...C.", "CCC.CCC.", "CCC.CCC."])
    static let soft = make(["...W.W..", "..WW..W.", "WWWW..W.", "WWWW..W.", "..WW..W.", "...W.W.."])
    static let mute = make(["...X....", "..XXR..R", "XXXX.RR.", "XXXX.RR.", "..XXR..R", "...X...."])
    static let shrink = make(["W......W", ".WW..WW.", ".WW..WW.", "........", ".WW..WW.", ".WW..WW.", "W......W"])
    static let grow = make(["WWW..WWW", "WW....WW", "W......W", "........", "W......W", "WW....WW", "WWW..WWW"])
    static let cross = make(["R....R", "RR..RR", ".RRRR.", "..RR..", ".RRRR.", "RR..RR", "R....R"])
    static let bag = make(["...BBBB...", "..B....B..", ".LLLLLLLL.", "LLLLLLLLLL", "LLLLLLLLLL", "BBBBYYBBBB", "LLLLYYLLLL", "LLLLLLLLLL", ".LLLLLLLL."])
    static let house = make(["....RR....", "...RRRR...", "..RRRRRR..", ".RRRRRRRR.", "RRRRRRRRRR", ".LLLLLLLL.", ".LLBBBBLL.", ".LLBDDBLL.", ".LLBDDBLL."])
    static let fiend = make(["I.......I", "II.....II", ".INNNNNI.", "NNNNNNNNN", "NRRNNNRRN", "NNRRNRRNN", "NNNNNNNNN", "NIRIRIRIN", ".NNNNNNN."])
    static let swords = make(["Z.......Z", "ZZ.....ZZ", ".ZZ...ZZ.", "..ZZ.ZZ..", "...ZZZ...", "..ZZ.ZZ..", "BBZ...ZBB", ".BB...BB.", "B.B...B.B"])
    static let crossWhite = make(["W....W", "WW..WW", ".WWWW.", "..WW..", ".WWWW.", "WW..WW", "W....W"])
    static let bin = make(["...SSSS...", "SZZZZZZZZS", "..........", ".ZSZSSZSZ.", ".ZSZSSZSZ.", ".ZSZSSZSZ.", ".ZSZSSZSZ.", ".ZSSSSSSZ.", "..ZZZZZZ.."])
    static let binFull = make(["..WW.III..", ".WWWIIIWW.", "SZZZZZZZZS", ".ZSZSSZSZ.", ".ZSZSSZSZ.", ".ZSZSSZSZ.", ".ZSZSSZSZ.", ".ZSSSSSSZ.", "..ZZZZZZ.."])
    static let battery = make(["SSSSSSSSS.", "SGGGGGGGSS", "SGGGGGGGSS", "SGGGGGGGSS", "SSSSSSSSS."])
    static let batteryLow = make(["SSSSSSSSS.", "SRR.....SS", "SRR.....SS", "SRR.....SS", "SSSSSSSSS."])
    static let paper = make([".WW.", "WIWW", "WWIW", ".WW."])
    static let heart = make([".RR.RR.", "RPRRRRR", "RRRRRRR", ".RRRRR.", "..RRR..", "...R..."])
    static let zed = make(["ZZZZ", "..Z.", ".Z..", "ZZZZ"], outline: 0x39507A)
    static let drop = make(["..C..", ".CCC.", "CWCCC", "CCCCC", ".CCC."], outline: 0x2C6F8E)
    static let crumb = make(["IL", "LI"], outline: nil)
    static let chip = make(["CS", "SC"], outline: nil)
    static let face = make(["O.......O", "OO.....OO", "OOOOOOOOO", "OOEOOOEOO", "ODWOOODWO", "ODDEEEDDO", "PEEEDEEEP", "EEEEEEEEE", ".EEEEEEE."])
}

/// Text drawn without smoothing at two pixels per point: visibly blocky, yet dense Chinese characters stay readable.
enum PixelText {
    private static var cache: [String: NSImage] = [:]
    static func image(_ s: String, size: CGFloat = 13, color c: UInt32 = 0x3A3A3A, bold: Bool = false) -> NSImage {
        let key = "\(s)|\(size)|\(c)|\(bold)"
        if let i = cache[key] { return i }
        if cache.count > 300 { cache.removeAll() }
        let font = NSFont(name: bold ? "PingFangTC-Semibold" : "PingFangTC-Medium", size: size * 2) ?? .systemFont(ofSize: size * 2, weight: .medium)
        let str = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color(c)])
        let sz = str.size(), w = max(1, Int(ceil(sz.width)) + 1), h = max(1, Int(ceil(sz.height)))
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setAllowsAntialiasing(false); ctx.setShouldAntialias(false); ctx.setShouldSmoothFonts(false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        str.draw(at: .zero)
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(cgImage: ctx.makeImage()!, size: NSSize(width: CGFloat(w) / 2, height: CGFloat(h) / 2))
        cache[key] = img
        return img
    }
    enum Align { case left, right, center }
    @discardableResult
    static func draw(_ s: String, x: CGFloat, midY: CGFloat, align: Align = .left, size: CGFloat = 13, color: UInt32 = 0x3A3A3A,
                     shadow: UInt32? = nil, bold: Bool = false) -> CGFloat {
        let img = image(s, size: size, color: color, bold: bold), w = img.size.width
        let ox = (align == .left ? x : align == .right ? x - w : x - w / 2).rounded()
        let oy = (midY - img.size.height / 2).rounded()
        if let sh = shadow { blit(image(s, size: size, color: sh, bold: bold), NSRect(x: ox + 1, y: oy + 1, width: w, height: img.size.height)) }
        blit(img, NSRect(x: ox, y: oy, width: w, height: img.size.height))
        return w
    }
    /// Shortens text with an ellipsis until it fits.
    static func fit(_ s: String, _ width: CGFloat, size: CGFloat = 13) -> String {
        if image(s, size: size).size.width <= width { return s }
        var t = s
        while !t.isEmpty, image(t + "…", size: size).size.width > width { t.removeLast() }
        return t + "…"
    }
}

func blit(_ img: NSImage, _ r: NSRect, alpha: CGFloat = 1) {
    // Text holds two pixels per point, so a non-Retina screen has to blend rather than drop every other one.
    let shrink = CGFloat(img.representations.first?.pixelsWide ?? 0) > r.width * abs(NSGraphicsContext.current?.cgContext.ctm.a ?? 2) + 1
    let mode: NSImageInterpolation = shrink ? .high : .none
    img.draw(in: r, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: [.interpolation: mode.rawValue])
}
func blit(_ img: CGImage, x: CGFloat, y: CGFloat, scale: CGFloat, alpha: CGFloat = 1) {
    let s = NSSize(width: CGFloat(img.width) * scale, height: CGFloat(img.height) * scale)
    blit(NSImage(cgImage: img, size: s), NSRect(origin: NSPoint(x: x, y: y), size: s), alpha: alpha)
}
func fill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: UInt32, _ a: CGFloat = 1) {
    color(c, a).setFill(); NSRect(x: x, y: y, width: w, height: h).fill(using: .sourceOver)
}
/// A raised or sunken bevelled box. Views here are flipped, so y grows downward.
func bevel(_ r: NSRect, face: UInt32, light: UInt32, dark: UInt32, t: CGFloat = 2) {
    fill(r.minX, r.minY, r.width, r.height, face)
    fill(r.minX, r.minY, r.width - t, t, light); fill(r.minX, r.minY, t, r.height - t, light)
    fill(r.minX + t, r.maxY - t, r.width - t, t, dark); fill(r.maxX - t, r.minY + t, t, r.height - t, dark)
}
