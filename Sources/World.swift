import Foundation
import simd

struct Building { var kind = 0, roof = 0, levels = 0; var seed: UInt8 = 0; var col = V4(1,1,1,1); var h: Float = 0, minH: Float = 0, roofH: Float = 0, ridge: Float = 0; var rings: [[V2]] = []; var skip: [[Bool]] = []; var c = V2.zero; var area: Float = 0; var hide = false }
struct RoadNode { var p: V2; var y: Float; var lift: Float; var flag: UInt8 }
struct Road { var cls: Int, lanes: Int; var one: Bool, bridge: Bool, side: Bool; var width: Float, speed: Float; var name: String; var n: [Int32]; var cum: [Float] = [] }
struct Place { var name: String; var kind: Int; var p: V2 }
struct Edge { var to: Int32; var road: Int32; var len: Float; var fwd: Bool }
struct Seg { var road: Int32; var i: Int32 }
struct Wall { var a: V2, b: V2; var y0: Float, y1: Float; var low = false }   // low: blocks bodies, not sight lines

final class World {
    var x0: Float = 0, z0: Float = 0, cell: Float = 10; var gw = 0, gh = 0; var hg: [Float] = []
    var f0: Float = 0, fc: Float = 0; var fn = 0; var fh: [Float] = []
    var M = 0; var mask: [UInt8] = []
    var x1: Float { x0+Float(gw-1)*cell }; var z1: Float { z0+Float(gh-1)*cell }
    var buildings: [Building] = [], nodes: [RoadNode] = [], roads: [Road] = [], quays: [[V2]] = [], trees: [V2] = [], places: [Place] = []
    var adj: [[Edge]] = []        // drivable
    var walk: [[Edge]] = []       // walkable
    static let CS: Float = 250
    let cw: Int, chh: Int
    var chunkB: [[Int32]], chunkR: [[Seg]], chunkT: [[Int32]]
    // fine grids for queries
    let qs: Float = 25; var qw = 0, qh = 0
    var qRoad: [[Seg]] = [], qWall: [[Wall]] = [], qTree: [[Int32]] = []
    var poles: [Pole] = [], qPole: [[Int]] = [], chunkPole: [[Int]] = []; let poleLock = NSLock(); var onKnock: ((Int) -> Void)?
    var landmarks: [(name: String, p: V2)] = []

    static func project(_ lat: Double, _ lon: Double) -> V2 { V2(Float((lon+5.9301)*64635), Float(-(lat-54.5965)*111317)) }

    init(path: String) {
        let d = try! Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
        var o = 8
        func rd<T>(_ t: T.Type) -> T { let v = d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: T.self) }; o += MemoryLayout<T>.size; return v }
        func f() -> Float { rd(Float.self) }; func i() -> Int { Int(rd(Int32.self)) }; func b() -> Int { Int(rd(UInt8.self)) }
        func s() -> String { let n = b(); let r = String(decoding: d[o..<o+n], as: UTF8.self); o += n; return r }
        x0 = f(); z0 = f(); cell = f(); gw = i(); gh = i(); hg = (0..<gw*gh).map { _ in f() }
        f0 = f(); fc = f(); fn = i(); fh = (0..<fn*fn).map { _ in f() }
        M = i(); mask = [UInt8](d[o..<o+M*M*4]); o += M*M*4
        let nb = i(); buildings.reserveCapacity(nb)
        for _ in 0..<nb { var q = Building(); q.kind = b(); q.roof = b(); q.levels = b(); q.seed = UInt8(b()); q.col = V4(Float(b()),Float(b()),Float(b()),255)/255; let nr = b(); q.h = f(); q.minH = f(); q.roofH = f(); q.ridge = f()
            for _ in 0..<nr { let n = Int(rd(UInt16.self)); var r: [V2] = [], k: [Bool] = []; r.reserveCapacity(n); for _ in 0..<n { r.append(V2(f(),f())); k.append(b() == 1) }; q.rings.append(r); q.skip.append(k) }
            q.c = q.rings[0].reduce(.zero,+)/Float(q.rings[0].count); var a: Float = 0; let r = q.rings[0]; for k in r.indices { let e = r[(k+1)%r.count]-q.c, g = r[k]-q.c; a += g.x*e.y-e.x*g.y }; q.area = abs(a)/2
            buildings.append(q) }
        let nn = i(); nodes.reserveCapacity(nn); for _ in 0..<nn { nodes.append(RoadNode(p: V2(f(),f()), y: f(), lift: f(), flag: UInt8(b()))) }
        let nw = i(); for _ in 0..<nw { let c = b(), l = b(), g = b(); let w = f(), sp = f(); let nm = s(); let n = i(); let ids = (0..<n).map { _ in rd(Int32.self) }
            var r = Road(cls: c, lanes: l, one: g&1 != 0, bridge: g&2 != 0, side: g&4 != 0, width: w, speed: sp, name: nm, n: ids); var L: Float = 0; r.cum = [0]; for k in 1..<n { L += simd_distance(nodes[Int(ids[k-1])].p, nodes[Int(ids[k])].p); r.cum.append(L) }; roads.append(r) }
        let nq = i(); for _ in 0..<nq { let n = i(); quays.append((0..<n).map { _ in V2(f(),f()) }) }
        let nt = i(); trees = (0..<nt).map { _ in V2(f(),f()) }
        let np = i(); for _ in 0..<np { places.append(Place(name: s(), kind: b(), p: V2(f(),f()))) }
        cw = Int((Float(gw-1)*cell)/World.CS)+1; chh = Int((Float(gh-1)*cell)/World.CS)+1
        chunkB = Array(repeating: [], count: cw*chh); chunkR = Array(repeating: [], count: cw*chh); chunkT = Array(repeating: [], count: cw*chh)
        qw = Int((Float(gw-1)*cell)/qs)+1; qh = Int((Float(gh-1)*cell)/qs)+1
        qRoad = Array(repeating: [], count: qw*qh); qWall = Array(repeating: [], count: qw*qh); qTree = Array(repeating: [], count: qw*qh)
        qPole = Array(repeating: [], count: qw*qh); chunkPole = Array(repeating: [], count: cw*chh)
        adj = Array(repeating: [], count: nn); walk = adj
        for (k,q) in buildings.enumerated() { chunkB[chunk(q.c)].append(Int32(k)); let g = height(q.c)
            if q.minH < 2.2 { for r in q.rings { for e in r.indices { addWall(Wall(a: r[e], b: r[(e+1)%r.count], y0: g+q.minH-3, y1: g+q.h)) } } } }
        for (k,r) in roads.enumerated() { for e in 0..<r.n.count-1 { let a = Int(r.n[e]), c = Int(r.n[e+1]), pa = nodes[a].p, pc = nodes[c].p; let sg = Seg(road: Int32(k), i: Int32(e))
            chunkR[chunk((pa+pc)/2)].append(sg); eachCell(pa, pc, r.width/2+2.5) { qRoad[$0].append(sg) }
            let L = simd_distance(pa,pc)
            if r.cls <= 7 { adj[a].append(Edge(to: Int32(c), road: Int32(k), len: L, fwd: true)); if !r.one { adj[c].append(Edge(to: Int32(a), road: Int32(k), len: L, fwd: false)) } }
            if r.cls >= 2 && r.cls <= 9 && r.cls != 7 && (r.side || r.cls >= 8) { walk[a].append(Edge(to: Int32(c), road: Int32(k), len: L, fwd: true)); walk[c].append(Edge(to: Int32(a), road: Int32(k), len: L, fwd: false)) } } }
        groundTurrets(); bespoke()
        for (k,t) in trees.enumerated() { chunkT[chunk(t)].append(Int32(k)); qTree[qc(t)].append(Int32(k)) }
    }
    /// Some mapped turrets start in mid-air because the building below is only a rough outline. Extend those down to
    /// whatever is beneath them, but leave anything above a road alone: that is an archway or a footbridge.
    private func groundTurrets() {
        func inside(_ p: V2, _ r: [V2]) -> Bool { var c = false, j = r.count-1; for i in r.indices { if (r[i].y > p.y) != (r[j].y > p.y) && p.x < (r[j].x-r[i].x)*(p.y-r[i].y)/(r[j].y-r[i].y)+r[i].x { c.toggle() }; j = i }; return c }
        for k in buildings.indices.filter({ buildings[$0].minH > 2.2 && buildings[$0].area < 150 }).sorted(by: { buildings[$0].minH < buildings[$1].minH }) {
            let b = buildings[k], cx = chunk(b.c)%cw, cy = chunk(b.c)/cw; var top: Float = 0
            for j in max(0,cy-1)...min(chh-1,cy+1) { for i in max(0,cx-1)...min(cw-1,cx+1) { for o in chunkB[j*cw+i] where Int(o) != k { let q = buildings[Int(o)]; if q.minH < b.minH && q.h+q.roofH > top && inside(b.c,q.rings[0]) { top = q.h+q.roofH } } } }
            if top >= b.minH-1.5 || surface(b.c,height(b.c)).road >= 0 { continue }
            let old = b.minH; buildings[k].minH = max(0,top-0.5); buildings[k].levels = max(b.levels,min(30,Int(Float(max(1,b.levels))*(b.h-buildings[k].minH)/max(1,b.h-old))))
            if buildings[k].minH < 2.2 { let g = height(b.c); for r in b.rings { for e in r.indices { addWall(Wall(a: r[e], b: r[(e+1)%r.count], y0: g-3, y1: g+b.h)) } } } }
    }
    func addWall(_ w: Wall) { eachCell(w.a, w.b, 0.5) { qWall[$0].append(w) } }
    func chunk(_ p: V2) -> Int { min(max(Int((p.x-x0)/World.CS),0),cw-1) + min(max(Int((p.y-z0)/World.CS),0),chh-1)*cw }
    @inline(__always) func qc(_ p: V2) -> Int { min(max(Int((p.x-x0)/qs),0),qw-1) + min(max(Int((p.y-z0)/qs),0),qh-1)*qw }
    func eachCell(_ a: V2, _ b: V2, _ r: Float, _ f: (Int) -> Void) {
        let lo = simd_min(a,b)-r, hi = simd_max(a,b)+r
        let i0 = max(0,Int((lo.x-x0)/qs)), i1 = min(qw-1,Int((hi.x-x0)/qs)), j0 = max(0,Int((lo.y-z0)/qs)), j1 = min(qh-1,Int((hi.y-z0)/qs))
        if i0 > i1 || j0 > j1 { return }
        for j in j0...j1 { for i in i0...i1 { f(j*qw+i) } }
    }
    @inline(__always) func height(_ p: V2) -> Float {
        let fx = clamp((p.x-x0)/cell,0,Float(gw)-1.001), fz = clamp((p.y-z0)/cell,0,Float(gh)-1.001); let i = Int(fx), j = Int(fz), a = fx-Float(i), b = fz-Float(j)
        let h00 = hg[j*gw+i], h10 = hg[j*gw+i+1], h01 = hg[(j+1)*gw+i], h11 = hg[(j+1)*gw+i+1]
        return a > b ? h00+(h10-h00)*a+(h11-h10)*b : h00+(h11-h01)*a+(h01-h00)*b     // same triangles as the mesh
    }
    func maskAt(_ p: V2, _ c: Int) -> Float {
        let fx = (p.x-x0)/(x1-x0)*Float(M)-0.5, fz = (p.y-z0)/(z1-z0)*Float(M)-0.5; if fx < 0 || fz < 0 || fx >= Float(M-1) || fz >= Float(M-1) { return 0 }
        let i = Int(fx), j = Int(fz), a = fx-Float(i), b = fz-Float(j); func g(_ x: Int,_ y: Int) -> Float { Float(mask[(y*M+x)*4+c]) }
        return ((g(i,j)*(1-a)+g(i+1,j)*a)*(1-b)+(g(i,j+1)*(1-a)+g(i+1,j+1)*a)*b)/255
    }
    func isWater(_ p: V2) -> Bool { maskAt(p,0) > 0.5 }
    func inBounds(_ p: V2, _ m: Float = 30) -> Bool { p.x > x0+m && p.x < x1-m && p.y > z0+m && p.y < z1-m }
    struct Hit { var y: Float; var road: Int32 = -1; var water = false }
    /// Surface height under a point, honouring bridges: picks the highest deck not above `from`.
    func surface(_ p: V2, _ from: Float) -> Hit {
        let wet = isWater(p); var h = Hit(y: wet ? -3 : height(p), water: wet); let g = wet ? -3 : h.y; var bestCls = 99
        for s in qRoad[qc(p)] { let r = roads[Int(s.road)]; let a = nodes[Int(r.n[Int(s.i)])], b = nodes[Int(r.n[Int(s.i)+1])]
            let d = b.p-a.p, L = simd_length_squared(d); if L < 1e-4 { continue }; let tr = simd_dot(p-a.p,d)/L; let t = clamp(tr,0,1); let q = a.p+d*t
            let hw = r.width/2 + (r.side ? 2.4 : 0.3); if simd_distance_squared(p,q) > hw*hw { continue }
            let lift = mix(a.lift,b.lift,t); if wet && !r.bridge && lift < 0.8 { continue }
            let y = lift > 0.5 || wet ? mix(a.y,b.y,t)+0.14 : g+0.14
            if y > from+1.1 { continue }
            if y > h.y+0.02 || (abs(y-h.y) < 0.05 && r.cls < bestCls) { h.y = max(y,h.y); h.road = s.road; h.water = false; bestCls = r.cls } }
        return h
    }
    func nearestNode(_ p: V2, maxCls: Int = 6, dirTo: V2? = nil) -> Int {
        var best = -1, bd = Float.infinity; var R = 1; if !(p.x.isFinite && p.y.isFinite) { return -1 }; let ci = min(max(Int((p.x-x0)/qs),0),qw-1), cj = min(max(Int((p.y-z0)/qs),0),qh-1)
        while R < 60 { for j in max(0,cj-R)...max(0,min(qh-1,cj+R)) { for i in max(0,ci-R)...max(0,min(qw-1,ci+R)) { if i >= qw || j >= qh { continue }; for s in qRoad[j*qw+i] where roads[Int(s.road)].cls <= maxCls { let n = Int(roads[Int(s.road)].n[Int(s.i)]); let d = simd_distance_squared(nodes[n].p,p); if d < bd && !adj[n].isEmpty { bd = d; best = n } } } }
            if best >= 0 && bd < Float(R*R)*qs*qs { return best }; R += R < 4 ? 1 : 6 }
        return best
    }
    func streetName(_ p: V2) -> String { var best = "", bd: Float = 45*45
        eachCell(p,p,25) { for s in qRoad[$0] { let r = roads[Int(s.road)]; if r.name.isEmpty || r.cls >= 9 { continue }; let a = nodes[Int(r.n[Int(s.i)])].p, d = nodes[Int(r.n[Int(s.i)+1])].p-a; let t = clamp(simd_dot(p-a,d)/max(simd_length_squared(d),1e-4),0,1); let q = simd_distance_squared(p,a+d*t); if q < bd { bd = q; best = r.name } } }
        return best }
    func district(_ p: V2) -> String { places.filter { $0.kind == 0 }.min { simd_distance_squared($0.p,p) < simd_distance_squared($1.p,p) }?.name ?? "Belfast" }

    private var rG: [Float] = [], rFrom: [Int32] = [], rSeen: [Int32] = [], rDone: [Int32] = [], rStamp: Int32 = 0
    /// A* over the road graph. Main thread only: it reuses its scratch arrays.
    func route(_ a: Int, _ b: Int, maxVisit: Int = 60000, avoid: Int = -1) -> [Int] {
        if a < 0 || b < 0 { return [] }
        if rG.count != nodes.count { rG = Array(repeating: 0, count: nodes.count); rFrom = Array(repeating: -1, count: nodes.count); rSeen = Array(repeating: 0, count: nodes.count); rDone = rSeen }; rStamp += 1; let stamp = rStamp; rG[a] = 0; rFrom[a] = -1; rSeen[a] = stamp; var heap: [(Float,Int32)] = [(0,Int32(a))]; let goal = nodes[b].p
        func push(_ e: (Float,Int32)) { heap.append(e); var i = heap.count-1; while i > 0 { let p = (i-1)/2; if heap[p].0 <= heap[i].0 { break }; heap.swapAt(p,i); i = p } }
        func pop() -> (Float,Int32) { let t = heap[0]; let l = heap.removeLast(); if !heap.isEmpty { heap[0] = l; var i = 0; while true { var c = i*2+1; if c >= heap.count { break }; if c+1 < heap.count && heap[c+1].0 < heap[c].0 { c += 1 }; if heap[i].0 <= heap[c].0 { break }; heap.swapAt(i,c); i = c } }; return t }
        var n = 0
        while !heap.isEmpty { let (_,c) = pop(); if c == Int32(b) { var p = [b]; var k = Int(rFrom[Int(c)]); while k >= 0 { p.append(k); k = Int(rFrom[k]) }; return p.reversed() }
            if rDone[Int(c)] == stamp { continue }; rDone[Int(c)] = stamp; n += 1; if n > maxVisit { break }; let gc = rG[Int(c)]
            for e in adj[Int(c)] { if c == Int32(a) && Int(e.to) == avoid && adj[a].count > 1 { continue }; let r = roads[Int(e.road)]; let v = gc + e.len*(r.cls >= 7 ? 2.2 : r.cls >= 5 ? 1.25 : 1); let t = Int(e.to); if rDone[t] != stamp && (rSeen[t] != stamp || v < rG[t]) { rSeen[t] = stamp; rG[t] = v; rFrom[t] = c; push((v+simd_distance(nodes[Int(e.to)].p,goal)*0.98,e.to)) } } }
        return []
    }
    /// Push a circle out of walls and tree trunks. Returns the accumulated correction.
    func pushOut(_ p: V2, _ r: Float, _ y: Float) -> V2 {
        var q = p; var seen = 0
        for _ in 0..<4 { let lo = q; eachCell(q,q,r) { for w in qWall[$0] where y+0.5 > w.y0 && y+0.3 < w.y1 { let d = w.b-w.a; let t = clamp(simd_dot(q-w.a,d)/max(simd_length_squared(d),1e-5),0,1); let c = w.a+d*t; let v = q-c, l2 = simd_length_squared(v); if l2 < r*r { let l = sqrt(l2); q += l > 1e-3 ? v/l*(r-l) : simd_normalize(V2(-d.y,d.x))*r; seen += 1 } }
                for t in qTree[$0] { let v = q-trees[Int(t)], l = simd_length(v), R = r+0.28; if l < R && l > 1e-3 && abs(y-height(trees[Int(t)])) < 3 { q += v/l*(R-l) } }
                for i in qPole[$0] where !poles[i].down && abs(y-poles[i].y) < 2 { let v = q-poles[i].p, l = simd_length(v), R = r+0.08; if l < R && l > 1e-3 { q += v/l*(R-l) } } }
            if simd_distance_squared(lo,q) < 1e-6 { break } }
        return q-p
    }
    /// First wall hit by a ray, as a fraction 0...1 (used by the camera and line of sight).
    func rayHit(_ a: V3, _ b: V3) -> Float {
        var best: Float = 1; let p = V2(a.x,a.z), d = V2(b.x-a.x,b.z-a.z)
        eachCell(p, p+d, 0) { for w in qWall[$0] where !w.low { let e = w.b-w.a; let den = d.x*e.y-d.y*e.x; if abs(den) < 1e-6 { continue }; let s = w.a-p; let t = (s.x*e.y-s.y*e.x)/den, u = (s.x*d.y-s.y*d.x)/den; if t > 0 && t < best && u >= 0 && u <= 1 { let y = a.y+(b.y-a.y)*t; if y > w.y0 && y < w.y1+0.5 { best = t } } } }
        return best
    }
}
