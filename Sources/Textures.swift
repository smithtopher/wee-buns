import Foundation
import Metal
import CoreGraphics
import ImageIO
import CoreText

/// Photo-scanned CC0 materials from Poly Haven, packed into two texture arrays, plus a drawn leaf cluster for the trees.
final class Materials {
    /// Order matches the T_ constants in the shader; the number is the real-world width of the scan in metres.
    static let layers: [(name: String, metres: Float)] = [("asphalt_04",4.04),("factory_brick",1.5),("concrete_wall_008",2.71),("roof_slates_03",3),("concrete_pavement",1.8),("leafy_grass",2),("sandstone_blocks_08",3),("bark_brown_02",1),("white_stucco",2),("asphalt_02",3),("red_brick_03",1)]
    let colour: MTLTexture, normal: MTLTexture, leaf: MTLTexture, signs: MTLTexture; var info: [V4] = []        // xyz mean linear colour, w metres
    static let N = 1024

    static func dir() -> String { let r = Bundle.main.resourcePath ?? ""; return FileManager.default.fileExists(atPath: r+"/tex") ? r+"/tex" : FileManager.default.currentDirectoryPath+"/Resources/tex" }
    static func pixels(_ path: String) -> [UInt8]? {
        guard let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
        var px = [UInt8](repeating: 255, count: N*N*4); let cs = i.colorSpace?.model == .rgb ? i.colorSpace! : CGColorSpace(name: CGColorSpace.sRGB)!
        // drawing in the image's own space keeps the numbers untouched
        guard let c = CGContext(data: &px, width: N, height: N, bitsPerComponent: 8, bytesPerRow: N*4, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high; c.draw(i, in: CGRect(x: 0, y: 0, width: N, height: N)); return px
    }
    init(_ dev: MTLDevice, _ q: MTLCommandQueue) {
        let N = Materials.N, n = Materials.layers.count, folder = Materials.dir()
        func make(_ f: MTLPixelFormat, _ size: Int, _ count: Int) -> MTLTexture { let d = MTLTextureDescriptor(); d.textureType = count > 1 ? .type2DArray : .type2D; d.pixelFormat = f; d.width = size; d.height = size; d.arrayLength = count; d.mipmapLevelCount = Int(log2(Double(size)))+1; d.usage = .shaderRead; d.storageMode = .managed; return dev.makeTexture(descriptor: d)! }
        colour = make(.rgba8Unorm_srgb, N, n); normal = make(.rgba8Unorm, N, n); leaf = make(.rgba8Unorm_srgb, 512, 1)
        let sd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 1024, height: 2048, mipmapped: true); sd.usage = .shaderRead; sd.storageMode = .managed; signs = dev.makeTexture(descriptor: sd)!; signs.replace(region: MTLRegionMake2D(0,0,1024,2048), mipmapLevel: 0, withBytes: Materials.drawSigns(), bytesPerRow: 1024)
        var means = [V4](repeating: V4(0.3,0.3,0.3,1), count: n); let lk = NSLock(); let col = colour, nor = normal
        let lin = (0..<256).map { Float(pow(Double($0)/255, 2.2)) }
        DispatchQueue.concurrentPerform(iterations: n) { k in let name = Materials.layers[k].name
            var c = Materials.pixels("\(folder)/\(name)_diff.jpg") ?? [UInt8](repeating: 150, count: N*N*4); var m = Materials.pixels("\(folder)/\(name)_nor_gl.jpg") ?? (0..<N*N*4).map { [128,128,255,255][$0%4] }; let r = Materials.pixels("\(folder)/\(name)_rough.jpg") ?? [UInt8](repeating: 215, count: N*N*4)
            var s = SIMD3<Double>.zero
            c.withUnsafeMutableBufferPointer { c in m.withUnsafeMutableBufferPointer { m in r.withUnsafeBufferPointer { r in
                for i in 0..<N*N { let o = i*4; s += SIMD3(Double(lin[Int(c[o])]), Double(lin[Int(c[o+1])]), Double(lin[Int(c[o+2])])); m[o+3] = 255; m[o+2] = r[o]; c[o+3] = 255 } } } }     // roughness lives in the normal map's blue channel
            s /= Double(N*N); lk.lock(); means[k] = V4(Float(s.x), Float(s.y), Float(s.z), Materials.layers[k].metres); lk.unlock()
            let g = MTLRegionMake2D(0, 0, N, N); col.replace(region: g, mipmapLevel: 0, slice: k, withBytes: c, bytesPerRow: N*4, bytesPerImage: N*N*4); nor.replace(region: g, mipmapLevel: 0, slice: k, withBytes: m, bytesPerRow: N*4, bytesPerImage: N*N*4) }
        info = means
        leaf.replace(region: MTLRegionMake2D(0, 0, 512, 512), mipmapLevel: 0, withBytes: Materials.drawLeaves(512), bytesPerRow: 2048)
        let cb = q.makeCommandBuffer()!, b = cb.makeBlitCommandEncoder()!; for t in [colour, normal, leaf, signs] { b.generateMipmaps(for: t) }; b.endEncoding(); cb.commit(); cb.waitUntilCompleted()
    }
    /// Invented shop names, 14 to a trade: general, clothes, cafes, food. The last few rows are for landmarks.
    static let shopNames = ["The Book Neuk","Lagan Records","Wee Gifts","Cavehill Cycles","Farset Hardware","Toy Barracks","Linen Hall Prints","Odds & Sods","The Card Press","Blackstaff Books","Dander Outdoors","Half Bap Phones","Smithwick Keys","The Yarn Shed",
        "Thran & Sons","Sunday Best","Shankly's Shoes","Aran & Co","The Wedding Loft","Glad Rags","Wee Dotes Kidswear","Linen Quarter Suits","Boke Street Vintage","Kicks","Madam Rosa","The Hat Stand","Duds","Purdy Dresses",
        "The Dander Inn","Sliced Pan Cafe","Black Mountain Coffee","The Quare Brew","Cup O' Tay","The Snug","Farl & Bean","The Steeple Bar","Ormeau Roast","Wee Nook Cafe","The Hatfield Arms","Slipway Coffee","Tilly's Tearoom","The Lamplighter",
        "Fadge & Farl","The Butter Bap","Lough Fish Bar","Mourne Butchers","Pastie Supper","Greens Grocer","Soda Stop","Golden Chippy","The Sweetie Jar","Comber Spuds","Champ!","Dulse & Yellowman","The Cheese Press","Hot Loaf Bakery",
        "EUROPA","ULSTER MUSEUM","","","GRAND OPERA HOUSE","","TITANIC",""]
    static func drawSigns() -> [UInt8] { var px = [UInt8](repeating: 0, count: 1024*2048); let faces = ["Georgia-Bold","AvenirNext-Bold","Baskerville-Bold","GillSans-Bold","Futura-Medium","Didot-Bold","Copperplate-Bold"]
        px.withUnsafeMutableBytes { b in guard let c = CGContext(data: b.baseAddress!, width: 1024, height: 2048, bitsPerComponent: 8, bytesPerRow: 1024, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return }
            for (k,name) in shopNames.enumerated() where !name.isEmpty { let big = k >= 56; func line(_ s: CGFloat) -> CTLine { let f = CTFontCreateWithName((k == 62 ? "AvenirNextCondensed-Heavy" : big ? "Copperplate-Bold" : faces[k*5%7]) as CFString, s, nil); return CTLineCreateWithAttributedString(NSAttributedString(string: name, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f, NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)])) }
                var l = line(46), r = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds); let s = min(484/r.width, 48/r.height); l = line(46*min(s, k == 62 || k == 56 ? 9 : 1.15)); r = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
                let sx: CGFloat = k == 62 ? 484/r.width : k == 56 ? min(1.7,484/r.width) : 1; c.saveGState(); c.translateBy(x: CGFloat(k%2)*512+256, y: 2048-CGFloat(k/2)*64-32); c.scaleBy(x: sx, y: 1); c.textPosition = CGPoint(x: -r.midX, y: -r.midY); CTLineDraw(l, c); c.restoreGState() } }
        return px }
    /// A spray of overlapping leaves on twigs. Colour and coverage are drawn separately so the edges don't pick up a halo.
    static func drawLeaves(_ S: Int) -> [UInt8] {
        let sp = CGColorSpace(name: CGColorSpace.sRGB)!; var a = [UInt8](repeating: 0, count: S*S*4), b = a
        func ctx(_ p: UnsafeMutableRawPointer) -> CGContext { CGContext(data: p, width: S, height: S, bitsPerComponent: 8, bytesPerRow: S*4, space: sp, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)! }
        a.withUnsafeMutableBytes { pa in b.withUnsafeMutableBytes { pb in let c = ctx(pa.baseAddress!), m = ctx(pb.baseAddress!); var r = RNG(11); let W = CGFloat(S), mid = CGPoint(x: W/2, y: W/2)
            c.setFillColor(CGColor(red: 0.42, green: 0.52, blue: 0.26, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: S, height: S)); m.setFillColor(CGColor(gray: 0, alpha: 1)); m.fill(CGRect(x: 0, y: 0, width: S, height: S))
            var tips: [(CGPoint, CGFloat)] = []
            for k in 0..<11 { let an = CGFloat(k)/11*6.283+CGFloat(r.r(-0.2,0.2)); let len = W*CGFloat(r.r(0.30,0.44)); for (x, g) in [(c, false), (m, true)] { x.setStrokeColor(g ? CGColor(gray: 1, alpha: 1) : CGColor(red: 0.30, green: 0.24, blue: 0.17, alpha: 1)); x.setLineWidth(3); x.move(to: mid); x.addLine(to: CGPoint(x: mid.x+cos(an)*len, y: mid.y+sin(an)*len)); x.strokePath() }
                for j in 1...9 { let t = CGFloat(j)/9*len; tips.append((CGPoint(x: mid.x+cos(an)*t, y: mid.y+sin(an)*t), an)) } }
            for pass in 0..<2 { for (p, an) in tips { let side: CGFloat = r.f() < 0.5 ? 1 : -1; let rot = an+side*CGFloat(r.r(0.4,1.2)), l = W*CGFloat(r.r(0.060,0.095)), w = l*CGFloat(r.r(0.42,0.58)); let v = CGFloat(r.r(0.62,1.12))*(pass == 0 ? 0.72 : 1), warm = CGFloat(r.r(-0.05,0.07))
                let path = CGMutablePath(); path.move(to: .zero); path.addQuadCurve(to: CGPoint(x: l, y: 0), control: CGPoint(x: l*0.42, y: w)); path.addQuadCurve(to: .zero, control: CGPoint(x: l*0.42, y: -w))
                for (x, g) in [(c, false), (m, true)] { x.saveGState(); x.translateBy(x: p.x, y: p.y); x.rotate(by: rot); x.addPath(path); x.setFillColor(g ? CGColor(gray: 1, alpha: 1) : CGColor(red: (0.42+warm)*v, green: 0.54*v, blue: 0.24*v, alpha: 1)); x.fillPath(); if !g { x.setStrokeColor(CGColor(red: 0.58*v, green: 0.66*v, blue: 0.40*v, alpha: 0.8)); x.setLineWidth(1.4); x.move(to: .zero); x.addLine(to: CGPoint(x: l*0.92, y: 0)); x.strokePath() }; x.restoreGState() } } } } }
        for i in 0..<S*S { a[i*4+3] = b[i*4] }; return a
    }
}
