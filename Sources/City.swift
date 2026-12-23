import Foundation
import simd

struct ParkedCar { var p: V2; var yaw: Float; var type: Int; var col: V4; var id: Int }
struct ChunkData { var ground = Mesh(), solid = Mesh(); var lamps: [Instance] = [], signals: [Instance] = [], trees: [Instance] = []; var lampIds: [Int] = [], signalIds: [Int] = []; var parked: [ParkedCar] = []; var lo = V3(0,0,0), hi = V3(0,0,0) }

let carPaints: [V4] = [V4(0.75,0.76,0.78,1),V4(0.08,0.08,0.09,1),V4(0.85,0.86,0.86,1),V4(0.35,0.37,0.40,1),V4(0.10,0.19,0.42,1),V4(0.55,0.07,0.08,1),V4(0.16,0.30,0.22,1),V4(0.42,0.55,0.66,1),V4(0.78,0.42,0.12,1),V4(0.48,0.42,0.36,1)]

final class City {
    let w: World; var quayBy: [Int:[(V2,V2)]] = [:]
    init(_ w: World) { self.w = w; for q in w.quays { for i in 0..<q.count-1 { let m = (q[i]+q[i+1])/2; if w.inBounds(m,2) { quayBy[w.chunk(m),default:[]].append((q[i],q[i+1])) } } } }

    func chunk(_ k: Int) -> ChunkData {
        var c = ChunkData(); terrain(k, &c.ground); roads(k, &c); for b in w.chunkB[k] { building(w.buildings[Int(b)], &c.solid) }
        for (a,b) in quayBy[k] ?? [] { let ya = w.height(a)+0.02, yb = w.height(b)+0.02; let L = simd_distance(a,b)
            c.solid.quad(V3(a.x,-4,a.y),V3(b.x,-4,b.y),V3(b.x,yb,b.y),V3(a.x,ya,a.y),V4(0.42,0.41,0.38,1),Mat.concrete,uv:(V2(0,0),V2(L,0),V2(L,4),V2(0,4)))
            let d = L > 0.01 ? (b-a)/L : V2(1,0), n = V2(-d.y,d.x)*0.45 // coping stones
            c.solid.quad(V3(a.x-n.x,ya+0.16,a.y-n.y),V3(b.x-n.x,yb+0.16,b.y-n.y),V3(b.x+n.x,yb+0.16,b.y+n.y),V3(a.x+n.x,ya+0.16,a.y+n.y),V4(0.55,0.54,0.51,1),Mat.concrete,n:V3(0,1,0)) }
        w.poleLock.lock(); let ps = w.chunkPole[k].map { ($0,w.poles[$0]) }; w.poleLock.unlock()
        for (i,p) in ps { let m = p.down ? scale(.zero) : p.m; if p.kind == 0 { c.lampIds.append(i); c.lamps.append(Instance(m:m,tint:p.tint,p:p.param)) } else { c.signalIds.append(i); c.signals.append(Instance(m:m,tint:p.tint,p:p.param)) } }
        for t in w.chunkT[k] { let p = w.trees[Int(t)]; var r = RNG(Int(t)+7); let s = r.r(0.75,1.35); c.trees.append(Instance(m: translate(V3(p.x,w.height(p)-0.1,p.y))*rotY(r.r(0,6.28))*scale(V3(s,s*r.r(0.9,1.2),s)), tint: V4(r.r(0.33,0.46),r.r(0.44,0.54),r.r(0.20,0.27),1), p: V4(r.f(),0,0,0))) }
        var lo = V3(repeating: .infinity), hi = -lo
        for m in [c.ground,c.solid] { for v in m.v { let p = V3(v.x,v.y,v.z); lo = simd_min(lo,p); hi = simd_max(hi,p) } }
        c.lo = lo; c.hi = hi+V3(0,8,0); return c
    }
    // MARK: ground
    func terrain(_ k: Int, _ m: inout Mesh, step: Int = 1) {
        let ci = k%w.cw, cj = k/w.cw, n = Int(World.CS/w.cell); let i1 = min((ci+1)*n, w.gw-1), j1 = min((cj+1)*n, w.gh-1); let i0 = ci*n, j0 = cj*n; if i0 >= i1 || j0 >= j1 { return }
        var xs = Array(stride(from: i0, to: i1, by: step)); xs.append(i1); var zs = Array(stride(from: j0, to: j1, by: step)); zs.append(j1)
        let base = UInt32(m.v.count)
        for j in zs { for i in xs { let h = w.hg[j*w.gw+i]; let hx = w.hg[j*w.gw+min(i+1,w.gw-1)]-w.hg[j*w.gw+max(i-1,0)], hz = w.hg[min(j+1,w.gh-1)*w.gw+i]-w.hg[max(j-1,0)*w.gw+i]
            m.vert(V3(w.x0+Float(i)*w.cell, h, w.z0+Float(j)*w.cell), simd_normalize(V3(-hx,2*w.cell,-hz)), V4(0.5,0.5,0.45,1), .zero, Mat.terrain) } }
        let W = UInt32(xs.count); for j in 0..<UInt32(zs.count-1) { for i in 0..<W-1 { let a = base+j*W+i; m.i += [a,a+W+1,a+1,a,a+W,a+W+1] } }
    }
    func roadAt(_ p: V2, except: Int32, margin: Float, maxCls: Int = 7) -> Bool { for s in w.qRoad[w.qc(p)] where s.road != except { let r = w.roads[Int(s.road)]; if r.cls > maxCls { continue }; let a = w.nodes[Int(r.n[Int(s.i)])].p, d = w.nodes[Int(r.n[Int(s.i)+1])].p-a; let t = clamp(simd_dot(p-a,d)/max(simd_length_squared(d),1e-4),0,1); if simd_distance(p,a+d*t) < r.width/2+margin { return true } }; return false }
    func nodeDir(_ r: Road, _ i: Int) -> V2 { let a = w.nodes[Int(r.n[max(0,i-1)])].p, b = w.nodes[Int(r.n[min(r.n.count-1,i+1)])].p; let d = b-a, l = simd_length(d); return l > 1e-4 ? d/l : V2(1,0) }
    func roads(_ k: Int, _ c: inout ChunkData) {
        var pave = Mesh(), top = Mesh(), rail = Mesh()
        for s in w.chunkR[k] { let r = w.roads[Int(s.road)], i = Int(s.i); let na = w.nodes[Int(r.n[i])], nb = w.nodes[Int(r.n[i+1])]
            let sg = nb.p-na.p, L = simd_length(sg); if L < 0.02 { continue }; let dir = sg/L
            func left(_ j: Int) -> V2 { let d = nodeDir(r,j); let n = V2(d.y,-d.x); let nn = V2(dir.y,-dir.x); return n/max(0.5,simd_dot(n,nn)) }
            let la = left(i), lb = left(i+1)
            func Y(_ n: RoadNode, _ p: V2, _ o: Float) -> Float { (n.lift > 0.5 || w.isWater(n.p) ? n.y : w.height(p)+n.lift) + o }
            let hw = r.width/2
            func ribbon(_ m: inout Mesh, _ h: Float, _ o: Float, _ mat: UInt8, _ col0: V4, _ col1: V4) {
                let a = na.p+la*h, b = na.p-la*h, c2 = nb.p-lb*h, d = nb.p+lb*h
                m.quad(V3(a.x,Y(na,a,o),a.y),V3(b.x,Y(na,b,o),b.y),V3(c2.x,Y(nb,c2,o),c2.y),V3(d.x,Y(nb,d,o),d.y),col0,mat,uv:(V2(-h,r.cum[i]),V2(h,r.cum[i]),V2(h,r.cum[i+1]),V2(-h,r.cum[i+1])),seed:UInt8(min(255,h*10)),lev:UInt8(r.lanes|(r.one ? 16:0)|(r.side ? 32:0)),flag:UInt8(r.cls),n:V3(0,1,0))
                let q = m.v.count; let e = UInt8(col1.x*255); m.v[q-1].r = e; m.v[q-2].r = e }
            func junction(_ n: Int32) -> Bool { w.adj[Int(n)].contains { $0.road != s.road && w.roads[Int($0.road)].cls <= 6 } }
            let ja: Float = junction(r.n[i]) ? 0 : 1, jb: Float = junction(r.n[i+1]) ? 0 : 1
            let lit: Float = r.cls <= 6 ? 1 : 0
            switch r.cls {
            case 10: ribbon(&rail, 1.9, 0.12, Mat.rail, V4(1,0,0,1), V4(1,0,0,1))
            case 8, 9: ribbon(&pave, hw, 0.07, Mat.path, V4(1,lit,0,1), V4(1,lit,0,1))
            default:
                if r.side { ribbon(&pave, hw+2.3, 0.10, Mat.pavement, V4(1,1,0,1), V4(1,1,0,1)) }
                ribbon(&top, hw, 0.14, Mat.road, V4(ja,lit,0,1), V4(jb,lit,0,1))
                for (n,e) in [(na,ja),(nb,jb)] where e == 0 { // fill junction corners
                    func disc(_ m: inout Mesh, _ R: Float, _ o: Float, _ mt: UInt8) { let k = UInt32(m.v.count); m.vert(V3(n.p.x,Y(n,n.p,o),n.p.y),V3(0,1,0),V4(0,lit,0,1),V2(0,0),mt,200,1,UInt8(r.cls)); for q in 0...10 { let a = Float(q)/10*2 * .pi; let p = n.p+V2(cos(a),sin(a))*R; m.vert(V3(p.x,Y(n,p,o),p.y),V3(0,1,0),V4(0,lit,0,1),V2(0,0),mt,200,1,UInt8(r.cls)); if q > 0 { m.i += [k,k+UInt32(q),k+UInt32(q)+1] } } }
                    if r.side { disc(&pave, hw+2.3, 0.10, Mat.pavement) }; disc(&top, hw, 0.14, Mat.road) } }
            // decks, parapets and piers
            let lift = max(na.lift,nb.lift)
            if lift > 0.7 && r.cls != 9 || (r.bridge && r.cls == 9) { let h = hw+(r.side ? 2.3 : 0.25); let conc = V4(0.60,0.59,0.56,1)
                for sd in [Float(1),-1] { let a = na.p+la*h*sd, b = nb.p+lb*h*sd; let ya = Y(na,a,0.1), yb = Y(nb,b,0.1)
                    let ba = r.bridge ? ya-1.1 : w.height(a)-0.5, bb = r.bridge ? yb-1.1 : w.height(b)-0.5
                    c.solid.quad(V3(a.x,ba,a.y),V3(b.x,bb,b.y),V3(b.x,yb,b.y),V3(a.x,ya,a.y),conc,Mat.concrete,uv:(V2(0,0),V2(L,0),V2(L,2),V2(0,2)))
                    let mid = (a+b)/2+(sd*V2(dir.y,-dir.x))*0.4
                    if lift > 1 && !roadAt(mid, except: s.road, margin: 0.2) && !roadAt(a, except: s.road, margin: 0) && !roadAt(b, except: s.road, margin: 0) {
                        let hgt: Float = 0.95; c.solid.quad(V3(a.x,ya,a.y),V3(b.x,yb,b.y),V3(b.x,yb+hgt,b.y),V3(a.x,ya+hgt,a.y),conc,Mat.concrete,uv:(V2(0,0),V2(L,0),V2(L,1),V2(0,1))); let t = V2(dir.y,-dir.x)*sd*0.25
                        c.solid.quad(V3(a.x+t.x,ya+hgt,a.y+t.y),V3(b.x+t.x,yb+hgt,b.y+t.y),V3(b.x,yb+hgt,b.y),V3(a.x,ya+hgt,a.y),conc*1.1,Mat.concrete,n:V3(0,1,0)) } }
                if r.bridge { let a = na.p+la*h, b = na.p-la*h, e = nb.p-lb*h, d = nb.p+lb*h; c.solid.quad(V3(a.x,Y(na,a,-1),a.y),V3(d.x,Y(nb,d,-1),d.y),V3(e.x,Y(nb,e,-1),e.y),V3(b.x,Y(na,b,-1),b.y),conc*0.8,Mat.concrete,n:V3(0,-1,0))
                    if i%2 == 1 && (lift > 4 || w.isWater(na.p)) && !roadAt(na.p, except: s.road, margin: 1.5) { let g: Float = w.isWater(na.p) ? -4 : w.height(na.p)-0.5; let t = Y(na,na.p,-1); if t-g > 2 { let m = translate(V3(na.p.x,0,na.p.y))*rotY(-yawOf(dir)); c.solid.box(V3(0,(t+g)/2,0),V3(max(0.4,hw*0.7),(t-g)/2,0.7),conc*0.92,Mat.concrete,m) } } } }
            // street furniture and parked cars
            if r.cls <= 6 {
                if r.cls >= 5 && r.width >= 5 && lift < 0.3 { var rg = RNG(Int(s.road)*131+i); var v: Float = 4
                    while v < L-4 { for sd in [Float(1),-1] { if r.one && sd < 0 { continue }; if rg.f() < 0.42 { let p = na.p+dir*(v+rg.r(-0.5,0.5))+V2(dir.y,-dir.x)*sd*(hw+0.15); if !roadAt(p, except: s.road, margin: 4) && !w.isWater(p) { c.parked.append(ParkedCar(p: p, yaw: yawOf(dir*sd), type: [0,0,0,1,1,2,2,3,4][rg.i(9)], col: carPaints[rg.i(10)], id: Int(s.road)*100000+i*100+Int(v)*2+(sd > 0 ? 1:0))) } } }; v += 6.4 } } }
        }
        c.ground.append(pave); c.ground.append(rail); c.ground.append(top)
    }
    /// Works out street furniture and bridge parapets for the whole map, so both physics and rendering agree on them.
    func statics() {
        let n = w.cw*w.chh; var walls = [[Wall]](repeating: [], count: n), poles = [[Pole]](repeating: [], count: n); let lk = NSLock()
        DispatchQueue.concurrentPerform(iterations: n) { [self] k in var ws: [Wall] = [], ps: [Pole] = []
            for s in w.chunkR[k] { let r = w.roads[Int(s.road)], i = Int(s.i), na = w.nodes[Int(r.n[i])], nb = w.nodes[Int(r.n[i+1])]; let sg = nb.p-na.p, L = simd_length(sg); if L < 0.02 { continue }; let dir = sg/L, hw = r.width/2
                func left(_ j: Int) -> V2 { let d = nodeDir(r,j), n = V2(d.y,-d.x); return n/max(0.5,simd_dot(n,V2(dir.y,-dir.x))) }
                func Y(_ n: RoadNode, _ p: V2, _ o: Float) -> Float { (n.lift > 0.5 || w.isWater(n.p) ? n.y : w.height(p)+n.lift) + o }
                if max(na.lift,nb.lift) > 1 { let h = hw+(r.side ? 2.3 : 0.25), la = left(i), lb = left(i+1)
                    for sd in [Float(1),-1] { let a = na.p+la*h*sd, b = nb.p+lb*h*sd, mid = (a+b)/2+(sd*V2(dir.y,-dir.x))*0.4
                        if !roadAt(mid, except: s.road, margin: 0.2) && !roadAt(a, except: s.road, margin: 0) && !roadAt(b, except: s.road, margin: 0) { let ya = Y(na,a,0.1), yb = Y(nb,b,0.1); ws.append(Wall(a: a, b: b, y0: min(ya,yb)-0.6, y1: max(ya,yb)+0.95, low: true)) } } }
                if r.cls > 6 { continue }
                var v = (ceil((r.cum[i]-16)/32))*32+16
                while v < r.cum[i+1] { let t = (v-r.cum[i])/L, sd: Float = Int(v/32)%2 == 0 ? 1 : -1, n = V2(dir.y,-dir.x)*sd, p = na.p+sg*t+n*(hw+(r.side ? 0.5 : 0.7))
                    if !roadAt(p, except: s.road, margin: 0.3) && !(w.isWater(p) && !r.bridge) { let y = mix(Y(na,p,0.1),Y(nb,p,0.1),t); ps.append(Pole(p: p, y: y, kind: 0, chunk: k, m: translate(V3(p.x,y,p.y))*rotY(-yawOf(-n)), tint: V4(0.3,0.32,0.33,1), param: .zero)) }
                    v += 32 }
                for (n,end) in [(na,false),(nb,true)] where n.flag&1 != 0 && (end || !r.one) { let td = end ? dir : -dir, p = n.p+V2(td.y,-td.x)*(hw+0.6)-td*1.0; if roadAt(p, except: s.road, margin: 0) { continue }
                    let y = Y(n,p,0.1); ps.append(Pole(p: p, y: y, kind: 1, chunk: k, m: translate(V3(p.x,y,p.y))*rotY(-yawOf(td)), tint: V4(0.12,0.12,0.13,1), param: V4(Float(signalGroup(td)),0,0,0))) } }
            for b in w.chunkB[k] { for y in bays(w.buildings[Int(b)]) { let g = w.height(y.p), a = y.p-y.d*0.98, q = y.p+y.d*0.98, u = y.p-y.d*0.58+y.n*0.62, v = y.p+y.d*0.58+y.n*0.62; for (s,e) in [(a,u),(u,v),(v,q)] { ws.append(Wall(a: s, b: e, y0: g-1, y1: g+2.6)) } } }
            lk.lock(); walls[k] = ws; poles[k] = ps; lk.unlock() }
        for q in walls { for x in q { w.addWall(x) } }; for q in poles { for x in q { w.addPole(x) } }
    }
    // MARK: buildings
    func frontage(_ m: V2, _ n: V2) -> Bool { for d in [Float(4),9,14] { let p = m+n*d; for s in w.qRoad[w.qc(p)] { let r = w.roads[Int(s.road)]; if r.cls == 7 || r.cls > 8 { continue }; let a = w.nodes[Int(r.n[Int(s.i)])].p, e = w.nodes[Int(r.n[Int(s.i)+1])].p-a; let t = clamp(simd_dot(p-a,e)/max(simd_length_squared(e),1e-4),0,1); if simd_distance(p,a+e*t) < r.width/2+3 { return true } } }; return false }
    /// Terraces with matching brick get matching bay windows, on the street side only and never over the pavement.
    func bays(_ b: Building) -> [(p: V2, d: V2, n: V2, lh: Float)] {
        if b.kind != 0 || b.levels < 2 || b.minH > 0.05 || b.hide || Int(b.col.x*255)%3 == 0 { return [] }; var o: [(p: V2, d: V2, n: V2, lh: Float)] = []; let r = b.rings[0]
        for e in r.indices where !b.skip[0][e] { let a = r[e], q = r[(e+1)%r.count], L = simd_distance(a,q); if L < 4 || L > 9 { continue }; let d = (q-a)/L, n = V2(d.y,-d.x), k = max(1,(L/2.4).rounded()); if k < 2 { continue }
            let i: Float = Int(b.seed)%2 == 0 ? 1 : 0, p = a+(q-a)*((i+0.5)/k); if frontage(p,n) && !roadAt(p+n*1.2,except:-1,margin:2.4,maxCls:9) { o.append((p,d,n,b.h/Float(b.levels))) } }
        return o }
    /// Untagged churches are only outlines on the map, so give the bigger ones a tower or a bellcote at the gable end.
    func steeple(_ b: Building, _ m: inout Mesh) {
        if b.kind != 8 || b.roof != 1 || b.minH > 0.05 || b.area < 200 || b.h > 12 || simd_distance(b.c,V2(113,-712)) < 70 { return }; let g = w.height(b.c), ax = V2(cos(b.ridge),sin(b.ridge)), r = b.rings[0]; let s = r.map { simd_dot($0-b.c,ax) }, lo = s.min()!, hi = s.max()!
        let t = r.map { simd_dot($0-b.c,V2(-ax.y,ax.x)) }, mid = (t.min()!+t.max()!)/2, sd: Float = frontage(b.c+ax*hi,ax) || !frontage(b.c+ax*lo,-ax) ? 1 : -1, end = b.c+ax*(sd > 0 ? hi : lo)+V2(-ax.y,ax.x)*mid
        var k = Kit(end-ax*sd*2.4,g,front:ax*sd); let tr = V4(0.70,0.65,0.55,1), ridge = b.h+b.roofH
        if b.seed%3 == 0 { k.box(0,ridge-1,1.6,2.0,3.4,1.0,b.col,Mat.church); k.pitched(0,1.6,2.4,1.4,ridge+2.4,1.3,deep:true,tr,Mat.trim); k.arch(0,ridge+0.2,2.12,0.9,1.9,tr,pointed:true,thick:0.14) }
        else { let T = ridge+4.5; k.box(0,-2,0,5.2,T+2,5.2,b.col,Mat.church); for y in [b.h*0.62,ridge-0.4,T-0.4] { k.band(0,0,5.2,5.2,y,0.4,0.18,tr) }; k.sides(0,0) { k in k.arch(0,T-4.0,2.62,1.7,3.2,tr,pointed:true,mullions:1,thick:0.2,glass:V4(0.10,0.09,0.08,1),mat:Mat.plain); k.box(2.6,-1,2.6,0.9,T-1.5,0.9,b.col,Mat.church); k.pinnacle(2.45,T,2.45,0.32,2.8,tr) }; k.arch(0,0.1,2.62,2.0,3.8,tr,pointed:true,thick:0.35,glass:V4(0.16,0.09,0.06,1),mat:Mat.plain)
            if b.seed%3 == 1 { k.spin(0,T,0,[V2(2.35,0),V2(1.2,6),V2(0,12)],8,V4(0.27,0.29,0.31,1),Mat.slate) } else { for q in 0..<4 { for s in [Float(2.45),-2.45] { let c = -1.95+Float(q)*1.3; k.box(c,T,s,0.7,0.9,0.3,tr); k.box(s,T,c,0.3,0.9,0.7,tr) } } } }
        m.append(k.m) }
    func building(_ b: Building, _ m: inout Mesh) {
        if b.hide { return }; steeple(b,&m)
        let g = w.height(b.c); let top = g+b.h, bot = b.minH > 0.05 ? g+b.minH : g-3; let r0 = b.rings[0]
        let ax = V2(cos(b.ridge),sin(b.ridge)), nx = V2(-ax.y,ax.x)
        var ds = r0.map { simd_dot($0,nx) }; var c = (ds.min()!+ds.max()!)/2, hw = max(0.3,(ds.max()!-ds.min()!)/2)
        if b.kind == 0 { var bl: Float = 4; for e in r0.indices where b.skip[0][e] { let a = r0[e], q = r0[(e+1)%r0.count], l = simd_distance(a,q); if l > bl && abs(simd_dot((q-a)/l,nx)) > 0.9 { bl = l; let da = simd_dot(a,nx), db = simd_dot(q,nx); c = (da+db)/2; hw = min(l/2,5.5) } } }
        let sh = b.kind == 0 ? min(b.roofH,hw*0.8) : b.roofH
        func H(_ p: V2) -> Float { let d = simd_dot(p,nx)-c; switch b.roof { case 1: return abs(d) <= hw ? top+sh*(1-abs(d)/hw) : top-0.10*(abs(d)-hw); case 5: return top+sh*clamp((d+hw)/(2*hw),0,1); default: return top+(b.kind == 7 || b.minH >= 1 || b.roof != 0 || b.h <= 5.5 || b.area <= 50 || ![1,2,4,5].contains(b.kind) ? 0 : 0.75) } }
        let mats: [UInt8] = [Mat.house,Mat.brick,Mat.shop,Mat.office,Mat.apart,Mat.stone,Mat.industrial,Mat.plain,Mat.church]; let bw: [Float] = [2.4,2.8,3.4,1.7,3.1,2.8,5,3,3.6]; let mt = mats[b.kind]
        let lh = max(1.5,(b.h-b.minH)/Float(b.levels)); let par: Float = b.roof == 0 && [1,2,4,5].contains(b.kind) && b.minH < 1 && b.h > 5.5 && b.area > 50 ? 0.75 : 0
        // mouldings that follow an outline, mitred at the corners and flush where a neighbour adjoins
        func strip(_ ri: Int, _ e: Int, _ out: Float, _ y0: Float, _ y1: Float, _ col: V4, _ mat: UInt8 = Mat.trim, slope: Float = 0) { let r = b.rings[ri], N = r.count; func nr(_ i: Int) -> V2? { let j = (i+N)%N, d = r[(j+1)%N]-r[j], l = simd_length(d); return l < 0.02 || b.skip[ri][j] ? nil : V2(d.y,-d.x)/l }
            guard let n1 = nr(e) else { return }; func corner(_ p: V2, _ o: V2?) -> V2 { guard let o = o else { return p+n1*out }; return p+(o+n1)/max(0.5,1+simd_dot(o,n1))*out }
            let a = r[e], q = r[(e+1)%N], A = corner(a,nr(e-1)), Q = corner(q,nr(e+1)), n = V3(n1.x,0,n1.y)
            m.quad(V3(A.x,y0,A.y),V3(Q.x,y0,Q.y),V3(Q.x,y1,Q.y),V3(A.x,y1,A.y),col,mat,n:n); m.quad(V3(A.x,y1,A.y),V3(Q.x,y1,Q.y),V3(q.x,y1+slope,q.y),V3(a.x,y1+slope,a.y),slope > 0 ? V4(0.26,0.27,0.29,1) : col,slope > 0 ? Mat.slate : mat,n:slope > 0 ? nil : V3(0,1,0)); m.quad(V3(a.x,y0,a.y),V3(q.x,y0,q.y),V3(Q.x,y0,Q.y),V3(A.x,y0,A.y),col*0.8,mat,n:V3(0,-1,0)) }
        let red = b.col.x > b.col.z*1.35, trim: V4 = red ? (b.seed%3 == 0 ? b.col*V4(0.60,0.68,0.72,1) : V4(0.70,0.65,0.55,1)) : simd_min(b.col*V4(1.08,1.08,1.08,1),V4(0.92,0.91,0.88,1))
        for (ri,r) in b.rings.enumerated() { for e in r.indices { let a = r[e], q = r[(e+1)%r.count], L = simd_distance(a,q); if L < 0.02 { continue }; let d = (q-a)/L; let n2 = V2(d.y,-d.x), n = V3(n2.x,0,n2.y); let sk = b.skip[ri][e]
            var cuts: [Float] = [0]; if b.roof == 1 { let da = simd_dot(a,nx)-c, dd = simd_dot(q-a,nx); if abs(dd) > 0.01 { cuts += [-hw,0,hw].map { ($0-da)/dd }.filter { $0 > 0.01 && $0 < 0.99 }.sorted() } }; cuts.append(1)
            let bays = max(1,(L/(bw[b.kind]*(b.kind == 5 ? clamp(lh/3.6,1,1.5) : 1))).rounded()); let small = L < 1.3; let fr = !small && !sk && b.minH < 1 && frontage((a+q)/2,n2)
            for k in 0..<cuts.count-1 { let t0 = cuts[k], t1 = cuts[k+1], p0 = a+(q-a)*t0, p1 = a+(q-a)*t1; let y0 = H(p0), y1 = H(p1); let lo0 = sk ? min(top-0.05,y0) : bot; if sk && y0 <= top && y1 <= top { continue }
                m.quad(V3(p0.x,lo0,p0.y),V3(p1.x,sk ? min(top-0.05,y1) : bot,p1.y),V3(p1.x,y1,p1.y),V3(p0.x,y0,p0.y),b.col,mt,uv:(V2(t0*bays,(lo0-g-b.minH)/lh),V2(t1*bays,((sk ? min(top,y1) : bot)-g-b.minH)/lh),V2(t1*bays,(y1-g-b.minH)/lh),V2(t0*bays,(y0-g-b.minH)/lh)),seed:b.seed,lev:UInt8(b.levels),flag:(small || sk ? 1 : 0)|(fr ? 2 : 0)|(UInt8(min(63,bays))<<2),n:n) }
            if sk || L < 0.3 { continue }
            if par > 0 { let big = b.kind == 5 || b.seed%2 == 0; strip(ri,e,b.kind == 4 ? 0.10 : big ? 0.42 : 0.24,top-0.30,top+0.06,trim); if big && b.kind != 4 { strip(ri,e,0.20,top-0.55,top-0.30,trim) }; strip(ri,e,0.07,top+par-0.02,top+par+0.10,trim); m.quad(V3(a.x,top+par+0.10,a.y),V3(q.x,top+par+0.10,q.y),V3(q.x-n.x*0.3,top+par+0.10,q.y-n.z*0.3),V3(a.x-n.x*0.3,top+par+0.10,a.y-n.z*0.3),trim,Mat.trim,n:V3(0,1,0))
                m.quad(V3(a.x-n.x*0.3,top,a.y-n.z*0.3),V3(q.x-n.x*0.3,top,q.y-n.z*0.3),V3(q.x-n.x*0.3,top+par+0.10,q.y-n.z*0.3),V3(a.x-n.x*0.3,top+par+0.10,a.y-n.z*0.3),V4(0.45,0.44,0.42,1),Mat.trim,n:-n) }
            else if b.kind == 3 && b.minH < 1 && b.h > 8 { strip(ri,e,0.14,top-0.5,top+0.15,V4(0.30,0.32,0.34,1),Mat.metal); strip(ri,e,0.10,g+lh-0.25,g+lh+0.1,V4(0.30,0.32,0.34,1),Mat.metal) }
            else if b.roof == 2 || b.roof == 3 || (b.roof == 1 && abs(simd_dot(d,nx)) < 0.2 && abs(abs(simd_dot((a+q)/2,nx)-c)-hw) < 0.6) { if b.area > 24 && b.h > 2.2 { strip(ri,e,0.30,top-0.24,top-0.06,b.kind == 0 ? V4(0.80,0.79,0.76,1) : V4(0.22,0.22,0.23,1),Mat.plain,slope:0.13) } } } }
        for y in bays(b) { let o: Float = 0.62, h = min(2.55,y.lh*0.93), W: Float = 0.98, i: Float = 0.58; let q = [y.p-y.d*W,y.p-y.d*i+y.n*o,y.p+y.d*i+y.n*o,y.p+y.d*W], wh = V4(0.82,0.81,0.77,1)
            for k in 0..<3 { let a = q[k], e = q[k+1], n = V3(simd_normalize(e-a).y,0,-simd_normalize(e-a).x); func F(_ y0: Float,_ y1: Float,_ c: V4,_ mt: UInt8,_ z: Float,_ s: Float) { let u = a+(e-a)*s+V2(n.x,n.z)*z, v = e-(e-a)*s+V2(n.x,n.z)*z; m.quad(V3(u.x,g+y0,u.y),V3(v.x,g+y0,v.y),V3(v.x,g+y1,v.y),V3(u.x,g+y1,u.y),c,mt,n:n) }
                F(-2,0.72,b.col,Mat.house,0,0); F(0.72,h,wh,Mat.plain,0,0); F(0.86,h-0.62,V4(0.05,0.06,0.07,1),Mat.glass,0.015,k == 1 ? 0.07 : 0.13); F(h-0.54,h-0.16,V4(0.05,0.06,0.07,1),Mat.glass,0.015,k == 1 ? 0.07 : 0.13); if k == 1 { let c2 = (a+e)/2; let u = c2-y.d*0.035+y.n*0.02, v = c2+y.d*0.035+y.n*0.02; m.quad(V3(u.x,g+0.8,u.y),V3(v.x,g+0.8,v.y),V3(v.x,g+h-0.1,v.y),V3(u.x,g+h-0.1,u.y),wh,Mat.plain,n:n) }
                let u = a+V2(n.x,n.z)*0.12, v = e+V2(n.x,n.z)*0.12, r = a+(e-a)*0.0-y.n*(k == 0 ? 0 : o), s = e-y.n*(k == 2 ? 0 : o); m.quad(V3(u.x,g+h,u.y),V3(v.x,g+h,v.y),V3(s.x,g+h+0.5,s.y),V3(r.x,g+h+0.5,r.y),V4(0.26,0.27,0.29,1),Mat.slate) } }
        // roof
        let slate = b.roof == 0 ? V4(0.36,0.36,0.37,1) : (b.kind == 0 ? [V4(0.25,0.26,0.29,1),V4(0.29,0.29,0.31,1),V4(0.36,0.25,0.21,1),V4(0.22,0.23,0.25,1)][Int(b.seed)%17 == 3 ? 2 : Int(b.seed)%2] : V4(0.27,0.29,0.31,1)); let rm = b.roof == 0 ? Mat.flat : Mat.slate
        func cap(_ rs: [[V2]], _ h: (V2) -> Float) { let t = triangulate(rs); if t.idx.isEmpty { return }; let k = UInt32(m.v.count); let p = t.pts[t.idx[0]], q = t.pts[t.idx[1]], s = t.pts[t.idx[2]]; let A = V3(p.x,h(p),p.y); var n = simd_cross(V3(q.x,h(q),q.y)-A,V3(s.x,h(s),s.y)-A); let l = simd_length(n); n = l > 1e-6 ? n/l : V3(0,1,0); if n.y < 0 { n = -n }
            for z in t.pts { m.vert(V3(z.x,h(z),z.y),n,slate,V2(simd_dot(z,ax),simd_dot(z,nx)),rm,b.seed) }; for x in t.idx { m.i.append(k+UInt32(x)) } }
        func clip(_ p: [V2], _ lim: Float, _ s: Float) -> [V2] { var o: [V2] = []; for i in p.indices { let a = p[i], q = p[(i+1)%p.count]; let da = (simd_dot(a,nx)-c-lim)*s, dq = (simd_dot(q,nx)-c-lim)*s; if da >= 0 { o.append(a) }; if (da > 0 && dq < 0) || (da < 0 && dq > 0) { o.append(a+(q-a)*(da/(da-dq))) } }; return o }
        switch b.roof {
        case 1: for (lo,hi) in [(-Float.infinity,-hw),(-hw,Float(0)),(0,hw),(hw,Float.infinity)] { var p = r0; if lo.isFinite { p = clip(p,lo,1) }; if hi.isFinite && p.count > 2 { p = clip(p,hi,-1) }; if p.count > 2 { cap([p]) { H($0)+0.05 } } }
            if b.kind == 0 && b.area > 28 { var bl: Float = 0, mid = b.c; for e in r0.indices { let a = r0[e], q = r0[(e+1)%r0.count], l = simd_distance(a,q); if l > 3 && abs(simd_dot((q-a)/l,nx)) > 0.9 && l > bl { bl = l; let da = simd_dot(a,nx)-c, dq = simd_dot(q,nx)-c; if da*dq < 0 { mid = a+(q-a)*(da/(da-dq)) } } }
                if bl > 0 { let cc = mid+simd_normalize(b.c-mid+V2(0.001,0))*0.35; let mm = translate(V3(cc.x,H(mid),cc.y))*rotY(-atan2(nx.y,nx.x)); m.box(V3(0,0.35,0),V3(0.55,0.8,0.28),b.col*V4(0.9,0.9,0.9,1),Mat.brick == 0 ? 0 : 0,mm); for x in [Float(-0.28),0.28] { m.box(V3(x,1.32,0),V3(0.11,0.18,0.11),V4(0.68,0.42,0.28,1),0,mm) } } }
        case 2: ds = r0.map { simd_dot($0,ax) }; let s0 = ds.min()!, s1 = ds.max()!; let ins = min(hw,(s1-s0)/2)
            func T(_ p: V2) -> V2 { let s = clamp(simd_dot(p,ax),s0+ins,s1-ins); return ax*s+nx*c }
            for e in r0.indices { let a = r0[e], q = r0[(e+1)%r0.count], u = T(a), v = T(q); m.quad(V3(a.x,top,a.y),V3(q.x,top,q.y),V3(v.x,top+sh,v.y),V3(u.x,top+sh,u.y),slate,Mat.slate,uv:(V2(0,0),V2(simd_distance(a,q),0),V2(simd_distance(a,q),4),V2(0,4))) }
        case 3: for e in r0.indices { let a = r0[e], q = r0[(e+1)%r0.count]; m.quad(V3(a.x,top,a.y),V3(q.x,top,q.y),V3(b.c.x,top+sh,b.c.y),V3(b.c.x,top+sh,b.c.y),slate,Mat.slate) }
        case 4: let cop = V4(0.42,0.62,0.54,1); for j in 0..<7 { let a0 = Float(j)/7 * .pi/2, a1 = Float(j+1)/7 * .pi/2; for e in r0.indices { let a = r0[e]-b.c, q = r0[(e+1)%r0.count]-b.c; func P(_ v: V2,_ t: Float) -> V3 { V3(b.c.x+v.x*cos(t),top+sh*sin(t),b.c.y+v.y*cos(t)) }; m.quad(P(a,a0),P(q,a0),P(q,a1),P(a,a1),cop,Mat.metal) } }
        case 5: cap([r0], H)
        default: cap(b.rings) { _ in top }; if b.minH > 1 { cap(b.rings) { _ in bot } }
            if b.area > 250 && b.kind != 7 { var r = RNG(Int(b.seed)+Int(b.area)); for _ in 0..<min(5,Int(b.area/250)) { let e = r0[r.i(r0.count)]; let p = b.c+(e-b.c)*r.r(0,0.55); m.box(V3(p.x,top+0.8,p.y),V3(r.r(0.8,2),0.8,r.r(0.8,2)),V4(0.55,0.56,0.57,1),Mat.concrete) } } }
    }
    /// Cheap massing for everything beyond the detailed radius.
    func lod(_ k: Int, _ m: inout Mesh) {
        for i in w.chunkB[k] { let b = w.buildings[Int(i)]; if b.hide { continue }; steeple(b,&m); if b.area < 30 || b.h < 2.6 { continue }; let g = w.height(b.c), pit = b.roof == 1 || b.roof == 2, top = g+b.h+(pit ? b.roofH*0.45 : b.roof > 0 ? b.roofH*0.3 : 0), bot = b.minH > 0.1 ? g+b.minH : g-3
            let mats: [UInt8] = [Mat.house,Mat.brick,Mat.shop,Mat.office,Mat.apart,Mat.stone,Mat.industrial,Mat.plain,Mat.church]; let r = b.rings[0]; let lh = max(1.5,(b.h-b.minH)/Float(b.levels))
            for e in r.indices where !b.skip[0][e] { let a = r[e], q = r[(e+1)%r.count], L = simd_distance(a,q); if L < 1.5 { continue }; let bays = max(1,(L/2.6).rounded()), d = (q-a)/L
                m.quad(V3(a.x,bot,a.y),V3(q.x,bot,q.y),V3(q.x,top,q.y),V3(a.x,top,a.y),b.col,mats[b.kind],uv:(V2(0,(bot-g)/lh),V2(bays,(bot-g)/lh),V2(bays,(top-g)/lh),V2(0,(top-g)/lh)),seed:b.seed,lev:UInt8(b.levels),flag:(L < 1.6 ? 1 : 0)|(UInt8(min(63,bays))<<2),n:V3(d.y,0,-d.x)) }
            let t = triangulate([r]); let kk = UInt32(m.v.count); let col = pit ? V4(0.26,0.27,0.29,1) : V4(0.36,0.36,0.37,1); for z in t.pts { m.vert(V3(z.x,top,z.y),V3(0,1,0),col,.zero,Mat.flat) }; for x in t.idx { m.i.append(kk+UInt32(x)) } }
    }
    func farTerrain() -> Mesh { var m = Mesh(); let n = w.fn; for j in 0..<n { for i in 0..<n { let h = w.fh[j*n+i]; let hx = w.fh[j*n+min(i+1,n-1)]-w.fh[j*n+max(i-1,0)], hz = w.fh[min(j+1,n-1)*n+i]-w.fh[max(j-1,0)*n+i]; let sea = h < 0.6
            m.vert(V3(w.f0+Float(i)*w.fc, sea ? -0.3 : h+1.5, w.f0+Float(j)*w.fc), simd_normalize(V3(-hx,2*w.fc,-hz)), V4(0.4,0.45,0.3,1), .zero, Mat.far) } }
        for j in 0..<UInt32(n-1) { for i in 0..<UInt32(n-1) { let a = j*UInt32(n)+i; m.i += [a,a+UInt32(n),a+1,a+1,a+UInt32(n),a+UInt32(n)+1] } }; return m }

    // MARK: hand-built landmarks
    func landmarks() -> Mesh { var m = Landmark.all(w)
        // Twin shipyard gantry cranes at Queen's Island, on their mapped positions, spanning the building dock
        let g1 = World.project(54.6095948,-5.8979423), g2 = World.project(54.6047293,-5.9050154); let ax = simd_normalize(g1-g2)
        for (p,h) in [(g1,Float(106)),(g2,Float(96))] { let y = w.height(p); let t = translate(V3(p.x,y,p.y))*rotY(-yawOf(ax)); let yel = V4(0.93,0.72,0.10,1); let hs: Float = 70
            m.box(V3(0,h-5,0),V3(hs+12,5,4.2),yel,Mat.metal,t); m.box(V3(0,h+0.4,0),V3(hs+12,0.4,4.6),yel*0.85,Mat.metal,t); m.box(V3(14,h+3,0),V3(6,2.5,4),V4(0.85,0.85,0.82,1),Mat.metal,t)
            for sx in [Float(-1),1] { for sz in [Float(-1),1] { // splayed legs
                let a = V3(sx*hs,h-9,sz*3), b = V3(sx*(hs+(sx > 0 ? 6 : 0)),1.5,sz*15); beam(&m,a,b,sx > 0 ? 1.3 : 2.4,yel,t)
                let f = t*V4(b,1); let c = V2(f.x,f.z); for q in 0..<4 { let u = V2([-3,3,3,-3][q],[-3,-3,3,3][q]), v = V2([3,3,-3,-3][q],[-3,3,3,-3][q]); w.addWall(Wall(a: c+u, b: c+v, y0: y-2, y1: y+h)) } }
                m.box(V3(sx*hs,1.6,0),V3(2.6,1.6,19),yel*0.8,Mat.metal,t); beam(&m,V3(sx*hs,h*0.45,-9),V3(sx*hs,h*0.45,9),0.9,yel,t) }
            w.landmarks.append((h > 100 ? "Shipyard Crane North" : "Shipyard Crane South", p)) }
        return m }
    func beam(_ m: inout Mesh, _ a: V3, _ b: V3, _ r: Float, _ c: V4, _ t: M4) { let d = b-a, L = simd_length(d), z = d/L; let x = simd_normalize(simd_cross(abs(z.y) > 0.95 ? V3(1,0,0) : V3(0,1,0),z)), y = simd_cross(z,x); let r4 = M4(V4(x,0),V4(y,0),V4(z,0),V4((a+b)/2,1)); m.box(.zero,V3(r,r,L/2),c,Mat.metal,t*r4) }
}
func signalGroup(_ d: V2) -> Int { abs(d.x) > abs(d.y) ? 1 : 0 }
/// 0 green, 1 amber, 2 red
func signalState(_ t: Float, _ g: Int) -> Int { let p = fmod(t+Float(g)*13, 26); return p < 10 ? 0 : p < 12.5 ? 1 : 2 }
