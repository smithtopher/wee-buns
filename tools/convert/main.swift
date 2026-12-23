// Converts OpenStreetMap + terrain tiles into Resources/belfast.dat
import Foundation
import ImageIO
import CoreGraphics
typealias P = SIMD2<Double>
let lat0 = 54.5965, lon0 = -5.9301, MX = 64635.0, MZ = 111317.0
func proj(_ lat: Double, _ lon: Double) -> P { P((lon-lon0)*MX, -(lat-lat0)*MZ) }
let X0 = -2700.0, Z0 = -3050.0, X1 = 3230.0, Z1 = 2720.0
let root = CommandLine.arguments[1]
func load(_ n: String) -> [[String: Any]] {
    let d = try! Data(contentsOf: URL(fileURLWithPath: "\(root)/data_raw/\(n).json"))
    return (try! JSONSerialization.jsonObject(with: d) as! [String: Any])["elements"] as! [[String: Any]]
}
func num(_ a: Any?) -> Double? { (a as? NSNumber)?.doubleValue }
func geom(_ a: Any?) -> [P] {
    ((a as? [Any]) ?? []).compactMap { g in
        guard let g = g as? [String: Any], let la = num(g["lat"]), let lo = num(g["lon"]) else { return nil }
        return proj(la, lo) }
}
func parseNum(_ s: String?) -> Double? {
    guard let s = s else { return nil }
    let t = s.trimmingCharacters(in: .whitespaces).prefix { $0.isNumber || $0 == "." }
    return Double(t)
}
func hash(_ i: Int) -> Double { var x = UInt64(bitPattern: Int64(i)) &* 0x9E3779B97F4A7C15; x ^= x >> 29; x = x &* 0xBF58476D1CE4E5B9; x ^= x >> 32; return Double(x % 100000)/100000 }
func area(_ p: [P]) -> Double { var a = 0.0; for i in 0..<p.count { let q = p[(i+1)%p.count]; a += p[i].x*q.y - q.x*p[i].y }; return a/2 }
func centroid(_ p: [P]) -> P { p.reduce(P(0,0), +) / Double(max(1,p.count)) }
func inside(_ q: P, _ p: [P]) -> Bool {
    var c = false; var j = p.count-1
    for i in 0..<p.count { if (p[i].y > q.y) != (p[j].y > q.y), q.x < (p[j].x-p[i].x)*(q.y-p[i].y)/(p[j].y-p[i].y)+p[i].x { c.toggle() }; j = i }
    return c
}
func rings(_ e: [String: Any]) -> (outer: [[P]], inner: [[P]]) {
    if e["type"] as? String == "way" { return ([geom(e["geometry"])], []) }
    var o: [[P]] = [], n: [[P]] = []
    for m in (e["members"] as? [[String: Any]]) ?? [] where m["type"] as? String == "way" {
        let g = geom(m["geometry"]); if g.count < 2 { continue }
        if m["role"] as? String == "inner" { n.append(g) } else { o.append(g) }
    }
    func join(_ a: [[P]]) -> [[P]] {
        var src = a, out: [[P]] = []
        while var cur = src.popLast() {
            var go = true
            while go && simd_dist(cur.first!, cur.last!) > 0.05 {
                go = false
                for i in 0..<src.count {
                    if simd_dist(src[i].first!, cur.last!) < 0.05 { cur += src[i].dropFirst(); src.remove(at: i); go = true; break }
                    if simd_dist(src[i].last!, cur.last!) < 0.05 { cur += src[i].reversed().dropFirst(); src.remove(at: i); go = true; break }
                }
            }
            out.append(cur)
        }
        return out
    }
    return (join(o), join(n))
}
func simd_dist(_ a: P, _ b: P) -> Double { let d = a-b; return (d.x*d.x+d.y*d.y).squareRoot() }

// ---------- output ----------
var out = Data()
func w<T>(_ v: T) { withUnsafeBytes(of: v) { out.append(contentsOf: $0) } }
func wi(_ v: Int) { w(Int32(v)) }
func wf(_ v: Double) { w(Float(v)) }
func ws(_ s: String) { let u = Array(s.utf8.prefix(250)); w(UInt8(u.count)); out.append(contentsOf: u) }

// ---------- terrain ----------
let Z = 13, TX0 = 3957, TX1 = 3965, TY0 = 2602, TY1 = 2610
let DW = (TX1-TX0+1)*256, DH = (TY1-TY0+1)*256
var dem = [Float](repeating: 0, count: DW*DH)
for tx in TX0...TX1 { for ty in TY0...TY1 {
    let u = URL(fileURLWithPath: "\(root)/data_raw/t_13_\(tx)_\(ty).png")
    let im = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(u as CFURL, nil)!, 0, nil)!
    let d = im.dataProvider!.data! as Data, bpp = im.bitsPerPixel/8, bpr = im.bytesPerRow
    d.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
        for y in 0..<256 { for x in 0..<256 { let o = y*bpr+x*bpp
            dem[((ty-TY0)*256+y)*DW+(tx-TX0)*256+x] = Float(b[o])*256+Float(b[o+1])+Float(b[o+2])/256-32768 } }
    }
}}
func demAt(_ p: P) -> Double {
    let lat = lat0-p.y/MZ, lon = lon0+p.x/MX, n = Double(1<<Z)
    let fx = ((lon+180)/360*n-Double(TX0))*256-0.5, fy = ((1-asinh(tan(lat * .pi/180)) / .pi)/2*n-Double(TY0))*256-0.5
    let cx = min(max(fx,0),Double(DW)-1.01), cy = min(max(fy,0),Double(DH)-1.01)
    let ix = Int(cx), iy = Int(cy), a = Float(cx-Double(ix)), b = Float(cy-Double(iy))
    let t = dem[iy*DW+ix]*(1-a)+dem[iy*DW+ix+1]*a, u = dem[(iy+1)*DW+ix]*(1-a)+dem[(iy+1)*DW+ix+1]*a
    return Double(t*(1-b)+u*b)
}
let C = 10.0, GW = Int((X1-X0)/C)+1, GH = Int((Z1-Z0)/C)+1
var hg = [Double](repeating: 0, count: GW*GH)
for j in 0..<GH { for i in 0..<GW { hg[j*GW+i] = max(0, demAt(P(X0+Double(i)*C, Z0+Double(j)*C))) } }
for _ in 0..<5 { // smooth: the source includes building noise
    for pass in 0..<2 { var t = hg
        for j in 0..<GH { for i in 0..<GW { var s = 0.0
            for k in -3...3 { let a = pass == 0 ? min(max(i+k,0),GW-1) : i, b = pass == 0 ? j : min(max(j+k,0),GH-1); s += hg[b*GW+a] }
            t[j*GW+i] = s/7 } }
        hg = t }
}
for i in 0..<hg.count { hg[i] = 2.6 + max(0, hg[i]-2.0) }
func ground(_ p: P) -> Double {
    let fx = min(max((p.x-X0)/C,0),Double(GW)-1.001), fz = min(max((p.y-Z0)/C,0),Double(GH)-1.001)
    let i = Int(fx), j = Int(fz), a = fx-Double(i), b = fz-Double(j)
    return (hg[j*GW+i]*(1-a)+hg[j*GW+i+1]*a)*(1-b)+(hg[(j+1)*GW+i]*(1-a)+hg[(j+1)*GW+i+1]*a)*b
}
out.append(contentsOf: Array("WEEBUNS3".utf8))
wf(X0); wf(Z0); wf(C); wi(GW); wi(GH); for h in hg { wf(h) }
let FC = 150.0, FN = 150, F0 = -11250.0
wf(F0); wf(FC); wi(FN)
for j in 0..<FN { for i in 0..<FN { wf(demAt(P(F0+Double(i)*FC, F0+Double(j)*FC))) } }
print("terrain", GW, GH, hg.min()!, hg.max()!, "centre", ground(P(0,0)))

// ---------- raster masks ----------
let R = 4096, PX = (X1-X0)/Double(R), PZ = (Z1-Z0)/Double(R)
var water = [UInt8](repeating: 0, count: R*R), grass = water, paved = water, wood = water
func fill(_ m: inout [UInt8], _ rs: [[P]], _ v: UInt8) {
    var es: [(Double,Double,Double,Double)] = []
    for r in rs { for i in 0..<r.count { let a = r[i], b = r[(i+1)%r.count]; if a.y != b.y { es.append((a.x,a.y,b.x,b.y)) } } }
    guard !es.isEmpty else { return }
    let lo = max(0, Int((es.map{min($0.1,$0.3)}.min()!-Z0)/PZ)), hi = min(R-1, Int((es.map{max($0.1,$0.3)}.max()!-Z0)/PZ))
    if lo > hi { return }
    for y in lo...hi { let z = Z0+(Double(y)+0.5)*PZ; var xs: [Double] = []
        for e in es where (e.1 > z) != (e.3 > z) { xs.append(e.0+(z-e.1)/(e.3-e.1)*(e.2-e.0)) }
        xs.sort(); var k = 0
        while k+1 < xs.count { let a = max(0, Int(((xs[k]-X0)/PX).rounded())), b = min(R, Int(((xs[k+1]-X0)/PX).rounded())); if a < b { for x in a..<b { m[y*R+x] = v } }; k += 2 }
    }
}
let areas = load("areas")
var quays: [[P]] = [], coast: [[P]] = [], woods: [([P],Double)] = []
for e in areas {
    let t = (e["tags"] as? [String: String]) ?? [:]
    if t["natural"] == "coastline" { coast.append(geom(e["geometry"])); continue }
    let r = rings(e); let all = r.outer + r.inner
    if t["natural"] == "water" || t["waterway"] == "dock" || t["waterway"] == "riverbank" {
        let ok = r.outer.filter { $0.count > 3 && simd_dist($0.first!,$0.last!) < 1 }
        if ok.isEmpty { continue }
        fill(&water, ok, 255); for i in r.inner { fill(&water, [i], 0) }
        if t["tunnel"] == nil { quays += ok + r.inner }; continue
    }
    guard r.outer.allSatisfy({ $0.count > 3 }) else { continue }
    let l = t["landuse"] ?? "", s = t["leisure"] ?? "", n = t["natural"] ?? ""
    if ["grass","recreation_ground","meadow","forest","cemetery","flowerbed","allotments","village_green"].contains(l) || ["park","pitch","garden","golf_course","nature_reserve","playground"].contains(s) || ["wood","scrub"].contains(n) { fill(&grass, all, 255) }
    if t["amenity"] == "parking" || ["industrial","commercial","retail","railway","construction"].contains(l) || t["man_made"] == "pier" { fill(&paved, all, 255) }
    if n == "wood" || l == "forest" { fill(&wood, all, 255); for o in r.outer { woods.append((o, 75)) } }
    else if n == "scrub" { for o in r.outer { woods.append((o,160)) } }
    else if s == "park" || l == "cemetery" { for o in r.outer { woods.append((o,900)) } }
}
do { // sea: flood fill bounded by the coastline
    var bar = [Bool](repeating: false, count: R*R); var seeds: [(Int,Int)] = []
    func px(_ p: P) -> (Int,Int) { (Int(((p.x-X0)/PX).rounded(.down)), Int(((p.y-Z0)/PZ).rounded(.down))) }
    for c in coast { for i in 0..<max(0,c.count-1) { let a = c[i], b = c[i+1], n = max(1, Int(simd_dist(a,b)/0.5))
        for k in 0...n { let (x,y) = px(a+(b-a)*Double(k)/Double(n)); for d in [(0,0),(1,0),(0,1)] { let X = x+d.0, Y = y+d.1; if X>=0,Y>=0,X<R,Y<R { bar[Y*R+X] = true } } }
        let L = simd_dist(a,b); if L > 12 { let d = (b-a)/L; let q = px((a+b)/2 + P(-d.y, d.x)*6); if q.0>=0,q.1>=0,q.0<R,q.1<R { seeds.append(q) } } } }
    var st = seeds; var c = 0
    while let (x,y) = st.popLast() { if x<0||y<0||x>=R||y>=R { continue }; let i = y*R+x; if bar[i] || water[i] == 254 { continue }
        water[i] = 254; c += 1; st.append((x+1,y)); st.append((x-1,y)); st.append((x,y+1)); st.append((x,y-1)) }
    print("coast ways", coast.count, "sea share", Double(c)/Double(R*R))
    quays += coast
}
for e in areas { let t = (e["tags"] as? [String: String]) ?? [:]; if t["man_made"] == "pier" { let r = rings(e); if r.outer.allSatisfy({ $0.count > 3 && simd_dist($0.first!,$0.last!) < 1 }) { fill(&water, r.outer, 0); quays += r.outer } } }
func isWater(_ p: P) -> Bool { let x = Int((p.x-X0)/PX), y = Int((p.y-Z0)/PZ); return x>=0&&y>=0&&x<R&&y<R&&water[y*R+x] > 0 }
let M = 2048
func soften(_ m: [UInt8]) -> [UInt8] {
    var o = [UInt8](repeating: 0, count: M*M)
    for y in 0..<M { for x in 0..<M { var s = 0, c = 0
        for b in -1...2 { for a in -1...2 { let X = min(max(x*2+a,0),R-1), Y = min(max(y*2+b,0),R-1); s += m[Y*R+X] > 0 ? 255 : 0; c += 1 } }
        o[y*M+x] = UInt8(s/c) } }
    return o
}
let ch = [soften(water), soften(grass), soften(paved), soften(wood)]
wi(M); var inter = [UInt8](repeating: 0, count: M*M*4)
for i in 0..<M*M { for k in 0..<4 { inter[i*4+k] = ch[k][i] } }
out.append(contentsOf: inter)

// ---------- buildings ----------
struct B { var rs: [[P]]; var t: [String:String]; var id: Int; var part: Bool; var c: P; var ar: Double; var h = 0.0; var minH = 0.0; var roofH = 0.0; var roof = 0; var kind = 0; var col = (0,0,0); var levels = 0; var ridge = 0.0; var skip: [[Bool]] = [] }
var bs: [B] = []
for e in load("buildings") {
    let t = (e["tags"] as? [String: String]) ?? [:]; let part = t["building:part"] != nil && t["building"] == nil
    if t["building:part"] == "no" || t["location"] == "underground" { continue }
    if e["type"] as? String == "relation" && t["type"] != "multipolygon" { continue }
    let r = rings(e)
    for (k, var o) in r.outer.enumerated() {
        if o.count < 4 || simd_dist(o.first!, o.last!) > 0.3 { continue }
        func clean(_ p: [P]) -> [P] { var q: [P] = []; for v in p.dropLast() { if q.isEmpty || simd_dist(q.last!, v) > 0.05 { q.append(v) } }; return q }
        o = clean(o); if o.count < 3 { continue }
        if area(o) < 0 { o.reverse() }
        let ar = abs(area(o)); if ar < 4 { continue }
        let c = centroid(o); if c.x < X0+15 || c.x > X1-15 || c.y < Z0+15 || c.y > Z1-15 { continue }
        var inn: [[P]] = []
        for i in r.inner { var q = clean(i); if q.count >= 3 && inside(q[0], o) { if area(q) > 0 { q.reverse() }; inn.append(q) } }
        bs.append(B(rs: [o]+inn, t: t, id: (e["id"] as! NSNumber).intValue &+ k, part: part, c: c, ar: ar - inn.reduce(0) { $0+abs(area($1)) }))
    }
}
// drop outlines that are modelled by parts
struct K: Hashable { var a: Int; var b: Int }
var bg: [K: [Int]] = [:]
for (i,b) in bs.enumerated() where !b.part { let xs = b.rs[0].map(\.x), ys = b.rs[0].map(\.y)
    for a in Int(floor(xs.min()!/50))...Int(floor(xs.max()!/50)) { for c in Int(floor(ys.min()!/50))...Int(floor(ys.max()!/50)) { bg[K(a:a,b:c),default:[]].append(i) } } }
var cov = [Double](repeating: 0, count: bs.count); var parent: [Int:Int] = [:]
for (i,b) in bs.enumerated() where b.part { for j in bg[K(a:Int(floor(b.c.x/50)),b:Int(floor(b.c.y/50)))] ?? [] where inside(b.c, bs[j].rs[0]) { cov[j] += (parseNum(b.t["min_height"]) ?? 0) < 0.5 && b.t["building:min_level"] == nil ? b.ar : 0; parent[i] = j; break } }
var keep = [Bool](repeating: true, count: bs.count)
for i in 0..<bs.count where !bs[i].part && cov[i] > bs[i].ar*0.5 { keep[i] = false }
let named: [String:(Int,Int,Int)] = ["grey":(140,140,138),"gray":(140,140,138),"white":(232,230,224),"lightgrey":(196,196,194),"darkgrey":(88,90,92),"black":(40,40,42),"red":(150,62,48),"brown":(112,76,56),"beige":(214,198,168),"cream":(232,220,190),"yellow":(208,180,96),"blue":(80,112,150),"green":(92,124,96),"silver":(180,184,188),"brick":(150,80,62)]
func color(_ s: String?) -> (Int,Int,Int)? { guard let s = s?.lowercased() else { return nil }; if let n = named[s] { return n }
    if s.hasPrefix("#"), s.count == 7, let v = Int(s.dropFirst(), radix: 16) { return (v>>16, (v>>8)&255, v&255) }; return nil }
let bricks = [(148,78,60),(156,86,66),(136,70,56),(162,96,74),(128,72,60),(170,104,82)], renders = [(222,214,200),(206,200,190),(232,228,218),(198,188,170)], stones = [(196,178,146),(182,166,138),(170,158,136)], moderns = [(176,178,178),(150,110,90),(204,200,192),(120,124,128)]
for i in 0..<bs.count where keep[i] {
    var b = bs[i]; let t0 = b.t; var t = t0
    if b.part, let p = parent[i] { t = bs[p].t.merging(t0) { $1 }; for k in ["height","min_height","building:levels","building:min_level","roof:height","roof:levels","roof:shape"] { t[k] = t0[k] } }
    let ty = t["building"] ?? "yes", d = simd_dist(b.c, P(0,-200)), hs = hash(b.id), centre = d < 850
    let house = ["house","semidetached_house","detached","terrace","residential","bungalow"].contains(ty)
    var lv = parseNum(t["building:levels"]) ?? 0
    if lv == 0 { switch ty {
        case "house","semidetached_house","detached","terrace","residential": lv = 2
        case "garage","garages","shed","bungalow","roof","kiosk","hut","service","toilets","greenhouse","carport": lv = 1
        case "apartments": lv = hs < 0.6 ? 3 : 4
        case "retail","commercial","office","hotel": lv = centre ? (b.ar < 60 ? 2 : 3+floor(hs*2.6)) : (b.ar > 1500 ? 2 : 2)
        case "industrial","warehouse": lv = 2
        case "church","cathedral","chapel": lv = 2.5
        case "school","university","college","hospital","public","civic": lv = 3
        default: lv = b.ar < 40 ? 1 : centre ? 3+floor(hs*2.6) : (b.ar < 160 ? 2 : 2+floor(hs*1.8)) } }
    let shapes = ["flat":0,"gabled":1,"hipped":2,"pyramidal":3,"dome":4,"skillion":5,"cone":3,"round":1,"mansard":2,"half-hipped":2,"side_hipped":2,"gambrel":1,"onion":4]
    var roof = shapes[t["roof:shape"] ?? ""] ?? -1
    let shed = ["garage","garages","shed","roof","kiosk","hut","service","greenhouse","carport"].contains(ty)
    if roof < 0 { roof = b.part ? 0 : house ? 1 : ["church","cathedral","chapel"].contains(ty) ? 1 : (!shed && lv <= 4 && b.ar < 420 && b.ar > 40 && b.rs[0].count < 11 && b.rs.count == 1) ? 1 : (["industrial","warehouse"].contains(ty) && b.ar < 3500 && b.rs[0].count < 7) ? 1 : 0 }
    let xs = b.rs[0]
    // ridge axis from the longest edge
    var best = 0.0, ang = 0.0; for k in 0..<xs.count { let v = xs[(k+1)%xs.count]-xs[k], L = simd_dist(v,P(0,0)); if L > best { best = L; ang = atan2(v.y, v.x) } }
    if let od = parseNum(t["roof:direction"]), roof == 5 { ang = (od+180) * .pi/180 }
    b.ridge = ang
    let nrm = P(-sin(ang), cos(ang)); let ds = xs.map { $0.x*nrm.x+$0.y*nrm.y }; let span = ds.max()!-ds.min()!
    var rh = parseNum(t["roof:height"]) ?? 0
    if rh == 0 && roof > 0 { switch roof { case 1,2: rh = min(ty == "church" ? 9 : 4.2, span*0.36); case 5: rh = min(2.5, span*0.2); case 4: rh = span*0.5; default: rh = min(12, span*0.6) } }
    let fl = house ? 2.75 : (["apartments"].contains(ty) ? 3.0 : ["industrial","warehouse"].contains(ty) ? 4.0 : 3.5)
    if let h = parseNum(t["height"]), h > 1 { b.h = max(h - (roof > 0 ? min(rh, h*0.6) : 0), 0.4); if roof > 0 { rh = min(rh, h*0.6) } } else { b.h = shed ? 2.5 : lv*fl + (house ? 0.1 : 0.6) }
    b.minH = parseNum(t["min_height"]) ?? (parseNum(t["building:min_level"]).map { $0*fl } ?? (ty == "roof" ? b.h-0.4 : 0))
    if ty == "roof" && b.minH < 0.1 { b.minH = max(0,b.h-0.4) }
    if b.part && b.h < b.minH { b.h = b.minH + 0.3 }
    b.roof = roof; b.roofH = roof == 0 ? 0 : rh
    b.levels = max(1, min(60, Int(((b.h-b.minH)/fl).rounded())))
    let mat = t["building:material"] ?? t["building:facade:material"] ?? ""
    // kinds: 0 house 1 brick block 2 shop 3 office glass 4 apartments 5 stone civic 6 industrial 7 plain 8 church
    b.kind = house ? 0 : shed || ty == "roof" ? 7 : ["church","cathedral","chapel"].contains(ty) ? 8 : ["industrial","warehouse"].contains(ty) || mat == "metal" ? 6 : mat == "glass" || mat == "mirror" ? 3 : ["apartments","dormitory"].contains(ty) ? 4 : ["retail","commercial","hotel"].contains(ty) || t["shop"] != nil || ["pub","bar","restaurant","cafe","fast_food","bank"].contains(t["amenity"] ?? "") ? 2 : mat.contains("stone") ? 5 : ty == "office" ? 3 : (ty == "yes" && centre) ? (hs < 0.6 ? 2 : hs < 0.8 ? 3 : 1) : 1
    if b.kind == 2 && b.levels > 7 { b.kind = 3 }
    if b.part && (b.h-b.minH < 2.2 || ty == "yes" && mat.isEmpty && b.ar < 12) { b.kind = 7 }
    let q = Int(hash(b.id/64)*997)
    b.col = color(t["building:colour"]) ?? { switch b.kind { case 0: return mat == "plaster" || mat == "pebbledash" || (mat.isEmpty && hash(b.id*7) > 0.86) ? renders[q%4] : bricks[q%6]
        case 1,2: return hs < 0.62 ? bricks[q%6] : hs < 0.8 ? renders[q%4] : stones[q%3]
        case 3: return [(96,118,134),(110,126,134),(86,104,116)][q%3]; case 4: return moderns[q%4]; case 5,8: return stones[q%3]; case 6: return [(150,158,162),(120,136,150),(172,170,160)][q%3]; default: return hs < 0.5 ? (128,124,118) : (146,96,78) } }()
    b.t = t; bs[i] = b
}
bs = zip(bs, keep).filter { $1 }.map { $0.0 }
// shared party walls
struct E2: Hashable { var a: Int, b: Int, c: Int, d: Int }
func ek(_ a: P, _ b: P) -> E2 { E2(a: Int((a.x*20).rounded()), b: Int((a.y*20).rounded()), c: Int((b.x*20).rounded()), d: Int((b.y*20).rounded())) }
var em: [E2: Int] = [:]
for (i,b) in bs.enumerated() { for r in b.rs { for k in 0..<r.count { em[ek(r[k], r[(k+1)%r.count])] = i } } }
var skipped = 0
for i in 0..<bs.count { var best = 0.0
    for r in bs[i].rs { var s: [Bool] = []; for k in 0..<r.count { let a = r[k], b = r[(k+1)%r.count]
        if let j = em[ek(b,a)], j != i, bs[j].minH <= bs[i].minH+0.1 { let L = simd_dist(a,b)
            if bs[i].kind == 0 && L > best && L > 4 { best = L; bs[i].ridge = atan2(b.y-a.y, b.x-a.x) + .pi/2 }
            let sk = bs[j].h + 0.15 >= bs[i].h; s.append(sk); if sk { skipped += 1 } } else { s.append(false) } }
        bs[i].skip.append(s) } }
wi(bs.count)
for b in bs { w(UInt8(b.kind)); w(UInt8(b.roof)); w(UInt8(b.levels)); w(UInt8(Int(hash(b.id)*255))); w(UInt8(b.col.0)); w(UInt8(b.col.1)); w(UInt8(b.col.2)); w(UInt8(b.rs.count))
    wf(b.h); wf(b.minH); wf(b.roofH); wf(b.ridge)
    for (r,s) in zip(b.rs,b.skip) { w(UInt16(r.count)); for (p,k) in zip(r,s) { wf(p.x); wf(p.y); w(UInt8(k ? 1 : 0)) } } }
print("buildings", bs.count, "party walls skipped", skipped, "parts", bs.filter(\.part).count)

// ---------- roads ----------
struct N { var p: P; var lift = 0.0; var fl = 0; var links: [(Int,Double,Bool)] = [] }
struct W { var cls: Int; var width: Double; var lanes: Int; var one: Bool; var bridge: Bool; var side: Bool; var speed: Double; var name: String; var n: [Int]; var layer: Int }
var ns: [N] = [], nid: [Int:Int] = [:], wsr: [W] = []
let cl = ["motorway":0,"trunk":1,"primary":2,"secondary":3,"tertiary":4,"unclassified":5,"residential":6,"living_street":6,"service":7,"busway":7,"pedestrian":8,"footway":9,"path":9,"cycleway":9,"track":9,"steps":9]
let baseW = [11.0,8.0,8.0,7.6,7.2,6.6,6.0,4.2,7.0,2.0], sp = [27.0,20,15,14,13.4,12,10,5,3,2]
for e in load("roads") { let t = (e["tags"] as? [String:String]) ?? [:]; let g = geom(e["geometry"]), ids = ((e["nodes"] as? [NSNumber]) ?? []).map(\.intValue)
    if g.count != ids.count || g.count < 2 { continue }
    if t["area"] == "yes" || t["indoor"] == "yes" || t["footway"] == "sidewalk" || t["footway"] == "crossing" { continue }
    var c: Int, link = false; var hw = t["highway"] ?? ""
    if hw.isEmpty { if ["yard","siding","spur"].contains(t["service"] ?? "") || t["tunnel"] != nil { continue }; c = 10 } else {
        if hw.hasSuffix("_link") { hw = String(hw.dropLast(5)); link = true }
        guard let k = cl[hw] else { continue }; c = k }
    if c == 9 && t["tunnel"] != nil { continue }
    if c == 7 && t["tunnel"] != nil && t["tunnel"] != "building_passage" { continue }
    let one = t["oneway"] == "yes" || t["oneway"] == "-1" || (hw == "motorway") || t["junction"] == "roundabout"
    var lanes = Int(parseNum(t["lanes"]) ?? (one ? (c == 0 ? 2 : link ? 1 : c <= 2 ? 2 : 1) : (c >= 7 ? 1 : 2))); lanes = max(1,min(6,lanes))
    var wd = c == 10 ? 3.4 : c <= 6 ? max(Double(lanes)*3.2+(c == 0 ? 1.6 : 0.6), one ? 4.2 : 5.6) : baseW[c]
    if let q = parseNum(t["width"]), q > 1.5, q < 25 { wd = q }
    let speed = t["maxspeed"].flatMap { parseNum($0) }.map { $0*0.447 } ?? (c < 10 ? sp[c] : 0)
    var idx: [Int] = []
    var gg = g, ii = ids; if t["oneway"] == "-1" { gg.reverse(); ii.reverse() }
    for k in 0..<gg.count { if !(gg[k].x > X0+5 && gg[k].x < X1-5 && gg[k].y > Z0+5 && gg[k].y < Z1-5) {
            if idx.count > 1 { break } else { idx = []; continue } }
        let n: Int; if let q = nid[ii[k]] { n = q } else { n = ns.count; nid[ii[k]] = n; ns.append(N(p: gg[k])) }
        if let l = idx.last { let a = ns[l].p, L = simd_dist(a,gg[k]), m = Int(ceil(L/18)); if m > 1 { for q in 1..<m { idx.append(ns.count); ns.append(N(p: a+(gg[k]-a)*Double(q)/Double(m))) } } }
        idx.append(n) }
    if idx.count < 2 { continue }
    let bridge = t["bridge"] != nil && t["bridge"] != "no"
    wsr.append(W(cls: c, width: wd, lanes: lanes, one: one, bridge: bridge, side: c >= 2 && c <= 6 && !link && !(t["sidewalk"] == "no"), speed: speed, name: t["name"] ?? t["ref"] ?? "", n: idx, layer: Int(t["layer"] ?? "") ?? (bridge ? 1 : 0)))
}
// lift for bridges that cross other roads/rail
struct S { var a: P; var b: P; var w: Int }
var sg: [K:[S]] = [:]
for (i,r) in wsr.enumerated() where r.cls != 9 && r.cls != 8 { for k in 0..<r.n.count-1 { let s = S(a: ns[r.n[k]].p, b: ns[r.n[k+1]].p, w: i)
    for a in Int(floor(min(s.a.x,s.b.x)/40))...Int(floor(max(s.a.x,s.b.x)/40)) { for c in Int(floor(min(s.a.y,s.b.y)/40))...Int(floor(max(s.a.y,s.b.y)/40)) { sg[K(a:a,b:c),default:[]].append(s) } } } }
func cross(_ a: P,_ b: P,_ c: P,_ d: P) -> Bool { func o(_ p: P,_ q: P,_ r: P) -> Double { (q.x-p.x)*(r.y-p.y)-(q.y-p.y)*(r.x-p.x) }; return o(a,b,c)*o(a,b,d) < -1e-6 && o(c,d,a)*o(c,d,b) < -1e-6 }
var lifted = 0
for (i,r) in wsr.enumerated() where r.bridge { var need = 0.0
    for k in 0..<r.n.count-1 { let a = ns[r.n[k]].p, b = ns[r.n[k+1]].p
        if isWater((a+b)/2) { need = max(need, 1.2) }
        for x in Int(floor(min(a.x,b.x)/40))...Int(floor(max(a.x,b.x)/40)) { for y in Int(floor(min(a.y,b.y)/40))...Int(floor(max(a.y,b.y)/40)) { for s in sg[K(a:x,b:y)] ?? [] where s.w != i && wsr[s.w].layer < r.layer { if cross(a,b,s.a,s.b) { need = max(need, r.cls == 9 ? 5.2 : 5.8*Double(max(1,min(2,r.layer - max(0,wsr[s.w].layer))))) } } } } }
    if need > 2 { lifted += 1 }
    for n in r.n { ns[n].lift = max(ns[n].lift, need) } }
for r in wsr { for k in 0..<r.n.count-1 { let a = r.n[k], b = r.n[k+1], L = simd_dist(ns[a].p,ns[b].p); let g = r.cls == 10 ? 0.03 : r.cls == 9 ? 0.16 : 0.07; ns[a].links.append((b,L*g,false)); ns[b].links.append((a,L*g,false)) } }
var qu = ns.indices.filter { ns[$0].lift > 0 }; var qi = 0
while qi < qu.count { let a = qu[qi]; qi += 1; for l in ns[a].links { let v = ns[a].lift-l.1; if v > ns[l.0].lift+0.02 { ns[l.0].lift = v; qu.append(l.0) } } }
let pts = load("points")
for e in pts { let t = (e["tags"] as? [String:String]) ?? [:]; if let i = nid[(e["id"] as! NSNumber).intValue] { if t["highway"] == "traffic_signals" { ns[i].fl |= 1 }; if t["highway"] == "crossing" { ns[i].fl |= 2 } } }
wi(ns.count); for n in ns { wf(n.p.x); wf(n.p.y); wf(ground(n.p)+n.lift); wf(n.lift); w(UInt8(n.fl)) }
wi(wsr.count); for r in wsr { w(UInt8(r.cls)); w(UInt8(r.lanes)); w(UInt8((r.one ? 1:0)|(r.bridge ? 2:0)|(r.side ? 4:0))); wf(r.width); wf(r.speed); ws(r.name); wi(r.n.count); for i in r.n { wi(i) } }
print("roads", wsr.count, "nodes", ns.count, "lifted bridges", lifted, "max lift", ns.map(\.lift).max()!)

// ---------- quays, trees, places ----------
quays = quays.filter { $0.count > 1 }
wi(quays.count); for q in quays { wi(q.count); for p in q { wf(p.x); wf(p.y) } }
var trees: [P] = []
for e in pts where (e["tags"] as? [String:String])?["natural"] == "tree" { if let la = num(e["lat"]), let lo = num(e["lon"]) { trees.append(proj(la,lo)) } }
let osmTrees = trees.count
func nearRoad(_ p: P) -> Bool { for s in sg[K(a:Int(floor(p.x/40)),b:Int(floor(p.y/40)))] ?? [] { let d = s.b-s.a, L = d.x*d.x+d.y*d.y; let q = p-s.a; let u = max(0,min(1,(q.x*d.x+q.y*d.y)/max(L,1e-6))); if simd_dist(p, s.a+d*u) < wsr[s.w].width/2+2 { return true } }; return false }
var hsd = 1
for (r,per) in woods { let xs = r.map(\.x), ys = r.map(\.y); let n = min(500, Int(abs(area(r))/per)); let a = P(xs.min()!,ys.min()!), s = P(xs.max()!,ys.max()!)-a
    for _ in 0..<n { for _ in 0..<6 { hsd += 2; let p = a+P(hash(hsd)*s.x, hash(hsd+1)*s.y); if inside(p,r) && !isWater(p) && !nearRoad(p) { trees.append(p); break } } } }
trees = trees.filter { $0.x > X0+5 && $0.x < X1-5 && $0.y > Z0+5 && $0.y < Z1-5 }
wi(trees.count); for t in trees { wf(t.x); wf(t.y) }
var places: [(String,Int,P)] = []
for e in pts { let t = (e["tags"] as? [String:String]) ?? [:]; guard let n = t["name"] else { continue }
    let c = e["center"] as? [String:Any] ?? e; guard let la = num(c["lat"]), let lo = num(c["lon"]) else { continue }
    var k = -1; if ["suburb","neighbourhood","quarter"].contains(t["place"] ?? "") { k = 0 } else if t["amenity"] == "hospital" { k = 1 } else if t["amenity"] == "police" { k = 2 } else if t["amenity"] == "fuel" { k = 3 } else if t["tourism"] == "attraction" || t["tourism"] == "museum" || t["historic"] == "monument" { k = 4 }
    if k >= 0 { places.append((n,k,proj(la,lo))) } }
wi(places.count); for p in places { ws(p.0); w(UInt8(p.1)); wf(p.2.x); wf(p.2.y) }
print("quays", quays.count, "trees", osmTrees, trees.count, "places", places.count, "bytes", out.count)
try! out.write(to: URL(fileURLWithPath: "\(root)/Resources/belfast.dat"))
// debug map
let S2 = 1400; let cx = CGContext(data: nil, width: S2, height: S2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let buf = cx.data!.assumingMemoryBound(to: UInt8.self)
for y in 0..<S2 { for x in 0..<S2 { let i = (y*M/S2)*M+x*M/S2; let o = y*cx.bytesPerRow+x*4; let c: (UInt8,UInt8,UInt8) = ch[0][i] > 127 ? (90,140,200) : ch[1][i] > 127 ? (150,200,130) : ch[2][i] > 127 ? (205,200,195) : (235,232,225); buf[o]=c.0;buf[o+1]=c.1;buf[o+2]=c.2;buf[o+3]=255 } }
func cp(_ p: P) -> CGPoint { CGPoint(x: (p.x-X0)/(X1-X0)*Double(S2), y: Double(S2)-(p.y-Z0)/(Z1-Z0)*Double(S2)) }
cx.setFillColor(CGColor(red: 0.6, green: 0.4, blue: 0.35, alpha: 1)); for b in bs { cx.beginPath(); cx.addLines(between: b.rs[0].map(cp)); cx.fillPath() }
for r in wsr where r.cls < 8 || r.cls == 10 { cx.setLineWidth(r.cls < 3 ? 3 : 1); let l = r.n.map { ns[$0].lift }.max()!; cx.setStrokeColor(l > 1.5 ? CGColor(red: 0.9, green: 0, blue: 0.8, alpha: 1) : r.cls == 10 ? CGColor(red: 0, green: 0, blue: 0, alpha: 1) : CGColor(red: 1, green: r.cls < 3 ? 0.7 : 1, blue: r.cls < 3 ? 0.2 : 1, alpha: 1)); cx.beginPath(); cx.addLines(between: r.n.map { cp(ns[$0].p) }); cx.strokePath() }
let de = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(root)/build/map.png") as CFURL, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(de, cx.makeImage()!, nil); CGImageDestinationFinalize(de)
