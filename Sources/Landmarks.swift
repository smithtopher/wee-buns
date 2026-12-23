import Foundation
import simd

/// Belfast's best-known buildings, modelled by hand because the map only records their outlines.
/// Each is built in its own frame: x to the right as you face the front, y up, z out towards the viewer, in metres.
struct Kit {
    var m = Mesh(); var t: M4
    init(_ o: V2, _ y: Float, front n: V2) { let f = simd_normalize(n); t = M4(V4(f.y,0,-f.x,0),V4(0,1,0,0),V4(f.x,0,f.y,0),V4(o.x,y,o.y,1)) }
    func p(_ x: Float, _ y: Float, _ z: Float) -> V3 { let q = t*V4(x,y,z,1); return V3(q.x,q.y,q.z) }
    /// Box standing on y, centred on x and z
    mutating func box(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ d: Float, _ c: V4, _ mat: UInt8 = Mat.trim, taper: Float = 1) { m.box(V3(x,y+h/2,z),V3(w/2,h/2,d/2),c,mat,t,taper:taper) }
    /// Wall with windows, from (x0,z0) to (x1,z1), left to right as seen from outside
    mutating func wall(_ x0: Float, _ z0: Float, _ x1: Float, _ z1: Float, _ y0: Float, _ y1: Float, bays: Int, floors: Int, _ c: V4, _ mat: UInt8, seed: UInt8 = 8, front: Bool = false) {
        let u = Float(bays), v = Float(floors)
        m.quad(p(x0,y0,z0),p(x1,y0,z1),p(x1,y1,z1),p(x0,y1,z0),c,mat,uv:(V2(u,0),V2(0,0),V2(0,v),V2(u,v)),seed:seed,lev:UInt8(floors),flag:UInt8(min(63,bays)<<2)|(front ? 2 : 0)) }
    /// Four walls and a flat roof
    mutating func block(_ x: Float, _ z: Float, _ w: Float, _ d: Float, _ y0: Float, _ y1: Float, bay: Float, floors: Int, _ c: V4, _ mat: UInt8, seed: UInt8 = 8) {
        let a = x-w/2, b = x+w/2, f = z+d/2, k = z-d/2, bw = max(1,Int((w/bay).rounded())), bd = max(1,Int((d/bay).rounded()))
        wall(a,f,b,f,y0,y1,bays:bw,floors:floors,c,mat,seed:seed); wall(b,k,a,k,y0,y1,bays:bw,floors:floors,c,mat,seed:seed); wall(b,f,b,k,y0,y1,bays:bd,floors:floors,c,mat,seed:seed); wall(a,k,a,f,y0,y1,bays:bd,floors:floors,c,mat,seed:seed)
        m.quad(p(a,y1,f),p(b,y1,f),p(b,y1,k),p(a,y1,k),V4(0.36,0.36,0.37,1),Mat.flat,n:V3(0,1,0)) }
    /// Projecting band around a block
    mutating func band(_ x: Float, _ z: Float, _ w: Float, _ d: Float, _ y: Float, _ h: Float, _ out: Float, _ c: V4, _ mat: UInt8 = Mat.trim) { box(x,y,z,w+out*2,h,d+out*2,c,mat) }
    /// Pitched roof. The ridge runs along x, or along z when `deep`, with end walls in the given colour.
    mutating func pitched(_ x: Float, _ z: Float, _ w: Float, _ d: Float, _ y: Float, _ h: Float, deep: Bool, _ end: V4, _ endMat: UInt8, slate: V4 = V4(0.27,0.29,0.31,1)) {
        let a = x-w/2, b = x+w/2, f = z+d/2, k = z-d/2
        if deep { for s in [a,b] { m.quad(p(s,y,k),p(s,y,f),p(x,y+h,f),p(x,y+h,k),slate,Mat.slate,uv:(V2(0,0),V2(d,0),V2(d,h),V2(0,h))) }; for s in [f,k] { m.quad(p(a,y,s),p(b,y,s),p(x,y+h,s),p(x,y+h,s),end,endMat,flag:1) } }
        else { for s in [f,k] { m.quad(p(a,y,s),p(b,y,s),p(b,y+h,z),p(a,y+h,z),slate,Mat.slate,uv:(V2(0,0),V2(w,0),V2(w,h),V2(0,h))) }; for s in [a,b] { m.quad(p(s,y,k),p(s,y,f),p(s,y+h,z),p(s,y+h,z),end,endMat,flag:1) } } }
    mutating func spin(_ x: Float, _ y: Float, _ z: Float, _ prof: [V2], _ seg: Int, _ c: V4, _ mat: UInt8 = Mat.trim) { m.lathe(V3(x,y,z),prof,seg,c,mat,t) }
    /// Square spire or pyramid
    mutating func spire(_ x: Float, _ y: Float, _ z: Float, _ r: Float, _ h: Float, _ c: V4, _ mat: UInt8 = Mat.trim) { box(x,y,z,r*2,h,r*2,c,mat,taper:0.02) }
    mutating func pinnacle(_ x: Float, _ y: Float, _ z: Float, _ r: Float, _ h: Float, _ c: V4) { box(x,y,z,r*2,h*0.45,r*2,c); box(x,y+h*0.45,z,r*2.7,h*0.06,r*2.7,c); spire(x,y+h*0.51,z,r,h*0.49,c) }
    mutating func column(_ x: Float, _ y: Float, _ z: Float, _ r: Float, _ h: Float, _ c: V4) { box(x,y,z,r*2.6,h*0.06,r*2.6,c); spin(x,y+h*0.06,z,[V2(r*1.15,0),V2(r,h*0.05),V2(r*0.86,h*0.84),V2(r*1.25,h*0.88)],10,c); box(x,y+h*0.93,z,r*2.7,h*0.07,r*2.7,c) }
    /// Arched window or doorway facing the viewer: glass, moulded surround, mullions. `pointed` gives a Gothic head.
    mutating func arch(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ trim: V4, pointed: Bool = false, mullions: Int = 0, thick: Float = 0.28, glass: V4 = V4(0.05,0.06,0.07,1), mat: UInt8 = Mat.glass) {
        let r = w/2, rise = pointed ? r*1.732 : r, ys = y+h-rise; var o: [V2] = [V2(r,y),V2(r,ys)]
        for k in 1...8 { let a = Float(k)/8; if pointed { let q = a*Float.pi/3; o.append(V2(-r+2*r*cos(q),ys+2*r*sin(q))) } else { let q = a*Float.pi/2; o.append(V2(r*cos(q),ys+r*sin(q))) } }
        let head = o; for q in head.reversed().dropFirst() { o.append(V2(-q.x,q.y)) }
        let c = V2(0,ys)
        for k in 0..<o.count { let a = o[k], b = o[(k+1)%o.count]; m.quad(p(x+c.x,c.y,z+0.03),p(x+a.x,a.y,z+0.03),p(x+b.x,b.y,z+0.03),p(x+b.x,b.y,z+0.03),glass,mat)
            if k == o.count-1 { continue }
            func out(_ v: V2) -> V2 { v.y <= ys ? V2(v.x+(v.x > 0 ? thick : -thick),v.y) : v+simd_normalize(v-c)*thick }
            let A = out(a), B = out(b), f = z+0.22; m.quad(p(x+a.x,a.y,f),p(x+A.x,A.y,f),p(x+B.x,B.y,f),p(x+b.x,b.y,f),trim,Mat.trim)
            m.quad(p(x+a.x,a.y,z),p(x+a.x,a.y,f),p(x+b.x,b.y,f),p(x+b.x,b.y,z),trim*0.8,Mat.trim); m.quad(p(x+A.x,A.y,z),p(x+A.x,A.y,f),p(x+B.x,B.y,f),p(x+B.x,B.y,z),trim*0.9,Mat.trim) }
        box(x,y-0.18,z+0.14,w+thick*2.4,0.18,0.36,trim)
        if mullions > 0 { for k in 1...mullions { let mx = -r+w*Float(k)/Float(mullions+1); let lim: Float = pointed ? sqrt(max(0,4*r*r-(abs(mx)+r)*(abs(mx)+r))) : sqrt(max(0,r*r-mx*mx)); box(x+mx,y,z+0.08,0.11,ys-y+lim,0.12,trim) }; box(x,ys-0.06,z+0.08,w,0.12,0.12,trim) } }
    mutating func clock(_ x: Float, _ y: Float, _ z: Float, _ r: Float) { m.quad(p(x-r,y-r,z),p(x+r,y-r,z),p(x+r,y+r,z),p(x-r,y+r,z),V4(0.9,0.88,0.8,1),Mat.clock,uv:(V2(-1,-1),V2(1,-1),V2(1,1),V2(-1,1))) }
    /// Lettering from the sign sheet. style 0 pale stone, 1 weathered steel, 2 dark board
    mutating func sign(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ row: Int, _ style: UInt8, _ c: V4) { let h = w/8, u0 = Float(row%2)*0.5, v0 = Float(row/2)/32; m.quad(p(x-w/2,y,z),p(x+w/2,y,z),p(x+w/2,y+h,z),p(x-w/2,y+h,z),c,Mat.sign,uv:(V2(u0,v0+0.03125),V2(u0+0.5,v0+0.03125),V2(u0+0.5,v0),V2(u0,v0)),seed:style) }
    /// Walls and roof following a mapped outline, given in map coordinates; `out` grows it evenly on every side
    mutating func extrude(_ ring: [V2], _ y0: Float, _ y1: Float, out: Float = 0, bay: Float = 3, floors: Int = 0, _ c: V4, _ mat: UInt8, seed: UInt8 = 8, roof: V4? = nil) {
        var r = ring; let base = t.columns.3.y; var area: Float = 0; for i in r.indices { let a = r[i], b = r[(i+1)%r.count]; area += a.x*b.y-b.x*a.y }; if area < 0 { r.reverse() }
        func nr(_ i: Int) -> V2 { let d = simd_normalize(r[(i+1)%r.count]-r[(i+r.count)%r.count]); return V2(d.y,-d.x) }
        let g = r.indices.map { i -> V2 in let a = nr(i-1), b = nr(i); return r[i]+(a+b)/max(0.5,1+simd_dot(a,b))*out }
        for i in g.indices { let a = g[i], b = g[(i+1)%g.count], L = simd_distance(a,b), n = nr(i), u = max(1,(L/bay).rounded()), v = Float(floors); m.quad(V3(a.x,base+y0,a.y),V3(b.x,base+y0,b.y),V3(b.x,base+y1,b.y),V3(a.x,base+y1,a.y),c,mat,uv:(V2(0,0),V2(u,0),V2(u,v),V2(0,v)),seed:seed,lev:UInt8(floors),flag:(L < 1.3 ? 1 : 0)|(UInt8(min(63,u))<<2),n:V3(n.x,0,n.y)) }
        let q = triangulate([g]); for (y,ny) in [(y1,Float(1)),(y0,Float(-1))] { let k = UInt32(m.v.count); for z in q.pts { m.vert(V3(z.x,base+y,z.y),V3(0,ny,0),roof ?? c,.zero,roof == nil ? mat : Mat.flat) }; for x in q.idx { m.i.append(k+UInt32(x)) } } }
    /// Runs the same drawing on each of the four sides of a square tower centred on x, z
    mutating func sides(_ x: Float, _ z: Float, _ f: (inout Kit) -> Void) { let keep = t; for k in 0..<4 { t = keep*translate(V3(x,0,z))*rotY(Float(k)*Float.pi/2); f(&self) }; t = keep }
}

extension World {
    private func inside(_ p: V2, _ r: [V2]) -> Bool { var c = false, j = r.count-1; for i in r.indices { if (r[i].y > p.y) != (r[j].y > p.y) && p.x < (r[j].x-r[i].x)*(p.y-r[i].y)/(r[j].y-r[i].y)+r[i].x { c.toggle() }; j = i }; return c }
    /// Hides the plain blocks that the hand-built models replace. Their outlines stay as collision walls.
    func bespoke() {
        for p in [V2(1305,-1295),V2(370.5,-485.5),V2(675,-25),V2(485,-575),V2(465,-570),V2(-339,1579)] { for k in buildings.indices where simd_distance(buildings[k].c,p) < 60 && inside(p,buildings[k].rings[0]) { buildings[k].hide = true } }
        for k in buildings.indices { let c = buildings[k].c; if c.x > -46 && c.x < 59 && c.y > -32 && c.y < 47 { buildings[k].hide = true } }
        for k in buildings.indices { let c = buildings[k].c; if c.x > -358 && c.x < -294 && c.y > 158 && c.y < 216 { buildings[k].hide = true } }
        for k in buildings.indices where inside(V2(-330,125),buildings[k].rings[0]) { buildings[k].kind = 1; buildings[k].h = 14; buildings[k].levels = 4; buildings[k].col = V4(0.58,0.29,0.23,1) }
        for k in buildings.indices where inside(V2(-322,1331),buildings[k].rings[0]) { buildings[k].kind = 8; buildings[k].h = 10; buildings[k].levels = 3; buildings[k].roof = 0; buildings[k].col = V4(0.60,0.31,0.24,1) }
        trees.removeAll { simd_distance($0,V2(-300,124)) < 19 || simd_distance($0,V2(370.4,-485.5)) < 8 || simd_distance($0,V2(675.5,-24.5)) < 25 || simd_distance($0,V2(1305,-1294)) < 40 || simd_distance($0,V2(472,-573)) < 30 || simd_distance($0,V2(-339,1579)) < 34 }
        let s = Landmark.titanicSign, g = height(s.0), r = V2(s.1.y,-s.1.x)*7.6; addWall(Wall(a: s.0+r, b: s.0-r, y0: g-1, y1: g+4))
    }
}

enum Landmark {
    static let titanicSign: (V2, V2) = (V2(1300,-1234),simd_normalize(V2(0.30,0.95)))
    static func all(_ w: World) -> Mesh { var m = Mesh(); for k in [titanic(w),albert(w),opera(w),lanyon(w),cityHall(w),waterfront(w),europa(w),customHouse(w),museum(w)] { m.append(k.m) }; return m }

    /// Four ships' bows in folded aluminium around a glass atrium
    static func titanic(_ w: World) -> Kit {
        let o = V2(1305,-1294); var k = Kit(o,w.height(o),front:V2(0,1)); let al = V4(0.80,0.82,0.84,1); let tips = [V2(1281,-1336),V2(1267,-1269),V2(1321,-1252),V2(1348,-1312)]
        let base = w.height(o)
        func P(_ q: V2, _ y: Float) -> V3 { V3(o.x+q.x,base+y,o.y+q.y) }
        for tip in tips { let R = simd_length(tip-o), u = (tip-o)/R, v = V2(-u.y,u.x); let NS = 12, NY = 7
            func at(_ i: Int, _ j: Int, _ sd: Float) -> V3 { let s = Float(i)/Float(NS), f = Float(j)/Float(NY), top: Float = 25+11*s*s
                let reach = R*(0.82+0.26*pow(f,1.4)), hw: Float = 15.5*pow(1-s,0.62)*(0.62+0.38*pow(f,0.8)); return P(u*(R*0.12+(reach-R*0.12)*s)+v*hw*sd,-1+(top+1)*f) }
            for sd in [Float(1),-1] { for i in 0..<NS { for j in 0..<NY { let a = at(i,j,sd), b = at(i+1,j,sd), c = at(i+1,j+1,sd), d = at(i,j+1,sd); let x0 = Float(i)*3.4, x1 = x0+3.4, y0 = Float(j)*4.6, y1 = y0+4.6
                k.m.quad(a,b,c,d,al,Mat.shard,uv:(V2(x0,y0),V2(x1,y0),V2(x1,y1),V2(x0,y1))) } } }
            for i in 0..<NS { k.m.quad(at(i,NY,1),at(i+1,NY,1),at(i+1,NY,-1),at(i,NY,-1),V4(0.50,0.52,0.54,1),Mat.metal) } }
        // glazed atrium between the bows
        let ang = tips.map { atan2($0.y-o.y,$0.x-o.x) }.sorted(); var ring: [V2] = []
        for i in 0..<4 { let a = ang[i], b = i < 3 ? ang[i+1] : ang[0]+2*Float.pi, c = (a+b)/2; ring.append(V2(cos(a),sin(a))*17); ring.append(V2(cos(c-0.22),sin(c-0.22))*25); ring.append(V2(cos(c+0.22),sin(c+0.22))*25) }
        for i in ring.indices { let a = ring[i], b = ring[(i+1)%ring.count], n = Float(max(1,Int(simd_distance(a,b)/2))); let lean: Float = 0.90; k.m.quad(P(a,-1),P(b,-1),P(b*lean,23),P(a*lean,23),V4(0.40,0.50,0.56,1),Mat.office,uv:(V2(0,0),V2(n,0),V2(n,6),V2(0,6)),seed:9,lev:6)
            k.m.quad(P(a*lean,23),P(b*lean,23),P(.zero,24.5),P(.zero,24.5),V4(0.45,0.47,0.49,1),Mat.metal) }
        // the cut-steel name plate on the plaza
        let s = titanicSign; var q = Kit(s.0,w.height(s.0),front:s.1); let rust = V4(0.38,0.26,0.19,1); q.box(0,-0.5,-0.12,15.2,4.1,0.2,rust,Mat.metal); q.sign(0,1.45,0.02,15,62,1,rust); q.sign(0,1.45,-0.26,-15,62,1,rust); k.m.append(q.m); return k }

    /// The Albert Memorial Clock, lean included
    static func albert(_ w: World) -> Kit {
        let o = V2(370.4,-485.5); var k = Kit(o,w.height(o),front:V2(-0.96,0.28)); let st = V4(0.70,0.60,0.45,1), dk = V4(0.60,0.51,0.39,1), pale = V4(0.78,0.70,0.56,1)
        k.t = k.t*M4(V4(1,0,0,0),V4(0.036,1,0,0),V4(0,0,1,0),V4(0,0,0,1)) // 1.2 m out of true at the top
        k.box(0,-1,0,9.4,1.6,9.4,dk,Mat.stone); k.box(0,0.6,0,8.4,0.7,8.4,st,Mat.stone)
        k.box(0,1.3,0,6.0,9.2,6.0,st,Mat.stone); k.band(0,0,6.0,6.0,10.2,0.5,0.35,pale); k.box(0,10.7,0,5.2,10.6,5.2,st,Mat.stone); k.band(0,0,5.2,5.2,15.6,0.35,0.18,pale); k.band(0,0,5.2,5.2,21.0,0.6,0.45,pale)
        k.box(0,21.6,0,5.5,4.6,5.5,st,Mat.stone); k.band(0,0,5.5,5.5,26.2,0.55,0.4,pale); k.box(0,26.75,0,4.3,3.4,4.3,st,Mat.stone); k.band(0,0,4.3,4.3,30.1,0.4,0.3,pale); k.spire(0,30.5,0,2.2,4.4,V4(0.42,0.44,0.44,1)); k.box(0,34.4,0,0.14,1.3,0.14,V4(0.72,0.56,0.2,1),Mat.metal)
        k.sides(0,0) { k in
            k.arch(0,2.0,3.02,2.2,6.6,pale,pointed:true,mullions:1); k.pitched(0,3.2,3.4,0.5,8.8,2.2,deep:true,pale,Mat.trim,slate:pale)
            for x in [Float(-1.15),1.15] { k.arch(x,11.4,2.62,0.95,3.9,pale,pointed:true,thick:0.16); k.arch(x,16.4,2.62,0.95,4.1,pale,pointed:true,thick:0.16) }
            k.spin(0,23.9,2.72,[V2(0,0)],3,pale); k.clock(0,23.9,2.90,1.75)
            for q in 0..<20 { let a0 = Float(q)/20*2*Float.pi, a1 = Float(q+1)/20*2*Float.pi; func r(_ a: Float,_ R: Float,_ z: Float) -> V3 { k.p(cos(a)*R,23.9+sin(a)*R,z) }; let a = r(a0,1.75,3.0), b = r(a1,1.75,3.0), c = r(a1,2.1,3.0), d = r(a0,2.1,3.0); k.m.quad(a,b,c,d,pale,Mat.trim); k.m.quad(d,c,r(a1,2.1,2.7),r(a0,2.1,2.7),pale,Mat.trim) }
            for x in [Float(-0.95),0.95] { k.arch(x,27.0,2.17,1.05,2.8,pale,pointed:true,thick:0.16,glass:V4(0.10,0.09,0.08,1),mat:Mat.plain) }
            // buttress and pinnacles on the corner
            k.box(3.55,0.6,3.55,1.5,8.2,1.5,st,Mat.stone); k.pinnacle(3.55,8.8,3.55,0.5,4.4,pale); k.box(2.75,10.7,2.75,0.9,10.3,0.9,dk,Mat.stone); k.box(2.85,21.6,2.85,0.8,4.6,0.8,pale); k.pinnacle(2.7,26.7,2.7,0.36,4.2,pale) }
        // Prince Albert, in his niche facing High Street
        k.box(0,2.0,3.5,1.7,3.0,1.2,pale); k.spin(0,5.0,3.6,[V2(0.42,0),V2(0.34,0.8),V2(0.28,1.2),V2(0.34,1.6),V2(0.12,1.8),V2(0.15,1.95),V2(0,2.15)],10,V4(0.62,0.56,0.45,1)); return k }

    /// Frank Matcham's theatre: red brick and cream bands, onion domes, big arched window over the foyer
    static func opera(_ w: World) -> Kit {
        let o = V2(-302.6,124); var k = Kit(o,w.height(o),front:V2(0.997,-0.06)); let br = V4(0.60,0.28,0.21,1), cr = V4(0.86,0.79,0.65,1), cop = V4(0.36,0.56,0.50,1), red = V4(0.42,0.07,0.07,1)
        k.block(0,-4.5,31,9,-1,15,bay:3.1,floors:4,br,Mat.brick); k.band(0,-4.5,31,9,15,0.6,0.5,cr); for y in [Float(4.4),8.2,11.8] { k.band(0,-4.5,31,9,y,0.4,0.14,cr) }
        // central bay
        k.box(0,-1,0.4,12.5,18.2,2.0,br,Mat.brick); k.box(0,17.2,0.4,13.3,0.6,2.8,cr); k.pitched(0,0.4,13.3,2.4,17.8,4.6,deep:true,br,Mat.brick); for s in [Float(-1),1] { let a = k.p(s*6.9,17.7,1.75), b = k.p(0,22.7,1.75), c = k.p(0,23.3,1.75), d = k.p(s*6.9,18.4,1.75); k.m.quad(a,b,c,d,cr,Mat.trim) }
        k.arch(0,19.0,1.62,2.0,2.0,cr,thick:0.3); k.arch(0,8.8,1.42,7.4,6.9,cr,mullions:4,thick:0.55); for x in [Float(-5.2),5.2] { k.arch(x,9.2,1.42,1.3,4.6,cr) }; for y in [Float(8.0),13.6,16.2] { k.box(0,y,1.42,12.7,0.38,0.3,cr) }
        k.sign(0,6.6,1.95,10.2,60,2,V4(0.95,0.80,0.40,1)); k.box(0,6.5,1.7,11.0,1.5,0.4,red,Mat.plain)
        // foyer doors under a glass and iron canopy
        for j in -2...2 { k.arch(Float(j)*2.35,0.1,1.42,1.6,4.3,cr,thick:0.2) }; k.box(0,5.1,3.2,15,0.28,4.2,V4(0.16,0.22,0.20,1),Mat.metal); for x in [Float(-7),-2.4,2.4,7] { k.spin(x,0,5.0,[V2(0.13,0),V2(0.09,0.5),V2(0.09,5.1)],8,V4(0.16,0.22,0.20,1),Mat.metal) }
        // domed towers
        for s in [Float(-1),1] { let x = s*12.9
            k.box(x,-1,0.2,5.0,20.6,5.0,br,Mat.brick); for j in 0..<9 { k.band(x,0.2,5.0,5.0,2.2+Float(j)*1.9,0.42,0.10,cr) }; k.band(x,0.2,5.0,5.0,19.4,0.7,0.5,cr)
            k.sides(x,0.2) { k in for y in [Float(5.2),12.9] { k.arch(0,y,2.62,1.5,3.8,cr,mullions:1) }; k.pinnacle(2.35,20.1,2.35,0.3,2.8,cr); k.arch(0,20.5,1.72,1.1,2.4,cr,thick:0.16) }
            k.box(x,20.1,0.2,3.4,3.3,3.4,br,Mat.brick); k.band(x,0.2,3.4,3.4,23.3,0.35,0.3,cr)
            k.spin(x,23.6,0.2,[V2(1.7,0),V2(2.15,0.7),V2(2.3,1.4),V2(2.0,2.3),V2(1.2,3.2),V2(0.5,3.9),V2(0.18,4.6),V2(0.06,5.8),V2(0,6.4)],20,cop,Mat.metal) }
        // stepped gables on the wings and the fly tower behind
        for x in [Float(-8.4),8.4] { k.box(x,15.6,-0.4,3.6,1.5,0.8,br,Mat.brick); k.box(x,17.1,-0.4,2.2,1.2,0.8,br,Mat.brick); k.box(x,18.3,-0.4,2.7,0.3,1.1,cr); k.arch(x,12.2,0.02,1.6,2.4,cr) }
        k.block(0,-36,22,16,13,25,bay:30,floors:1,br,Mat.brick,seed:3); k.band(0,-36,22,16,25,0.4,0.2,cr); k.pitched(0,-18,24,19,14,5,deep:true,br,Mat.brick); return k }

    /// Queen's University's Tudor Gothic front: central tower, crenellated wings and gabled ends
    static func lanyon(_ w: World) -> Kit {
        let o = V2(-336.5,1331.8); var k = Kit(o,w.height(o),front:V2(-0.988,-0.155)); let br = V4(0.62,0.31,0.24,1), st = V4(0.80,0.72,0.57,1), sl = V4(0.29,0.29,0.33,1)
        func battlements(_ k: inout Kit, _ x: Float, _ z: Float, _ w: Float, _ d: Float, _ y: Float) { k.band(x,z,w,d,y,0.35,0.18,st); let n = max(2,Int(w/1.5)); for j in 0..<n where j%2 == 0 { let q = x-w/2+(Float(j)+0.5)*w/Float(n); for s in [z+d/2-0.15,z-d/2+0.15] { k.box(q,y+0.35,s,w/Float(n),0.85,0.36,st) } }; let e = max(2,Int(d/1.5)); for j in 0..<e where j%2 == 0 { let q = z-d/2+(Float(j)+0.5)*d/Float(e); for s in [x+w/2-0.15,x-w/2+0.15] { k.box(s,y+0.35,q,0.36,0.85,d/Float(e),st) } } }
        // wings
        for s in [Float(-1),1] { let c = s*20.5
            k.box(c,-1,-5.5,29,11,9,br,Mat.brick); k.pitched(c,-5.5,29,9.4,10,5.2,deep:false,br,Mat.brick,slate:sl); k.box(c,9.6,-0.95,29.2,0.5,0.5,st); k.box(c,5.2,-0.95,29.2,0.3,0.35,st); k.box(c,-0.5,-0.9,29.2,1.2,0.5,st)
            for j in 0..<7 { let x = c+(Float(j)-3)*4.1; k.arch(x,1.2,-0.98,1.9,3.4,st,pointed:true,mullions:1,thick:0.2); k.arch(x,6.1,-0.98,1.9,3.0,st,pointed:true,mullions:1,thick:0.2); k.box(x+2.05,-0.5,-0.75,0.7,9.0,0.8,br,Mat.brick); k.pinnacle(x+2.05,8.5,-0.75,0.26,3.6,st)
                if j%2 == 1 { k.pitched(x,-2.0,2.4,3.4,10.4,2.6,deep:true,br,Mat.brick,slate:sl); k.box(x,15.0,-5.5,0.9,2.6,1.8,br,Mat.brick); k.box(x,17.6,-5.5,1.1,0.25,2.0,st) } }
            // gabled end pavilion
            let e = s*39; k.box(e,-1,-4.2,9.5,13.5,12,br,Mat.brick); k.pitched(e,-4.2,9.5,12.2,12.5,6.6,deep:true,br,Mat.brick,slate:sl); k.arch(e,2.0,1.82,3.8,8.2,st,pointed:true,mullions:3,thick:0.32); k.arch(e,13.6,1.92,1.3,2.8,st,pointed:true,thick:0.2); for t in [Float(-1),1] { k.box(e+t*4.75,-1,1.7,1.3,13.4,1.3,br,Mat.brick); k.pinnacle(e+t*4.75,12.4,1.7,0.5,5.6,st); let a = k.p(e+t*4.9,12.4,1.98), b = k.p(e,19.1,1.98), c2 = k.p(e,19.7,1.98), d = k.p(e+t*4.9,13.1,1.98); k.m.quad(a,b,c2,d,st,Mat.trim) } }
        // entrance tower
        k.box(0,-1,-3,9.6,25,9.6,br,Mat.brick); for y in [Float(8.4),16.2] { k.band(0,-3,9.6,9.6,y,0.45,0.2,st) }; battlements(&k,0,-3,9.8,9.8,24)
        k.arch(0,0,1.84,3.4,5.6,st,pointed:true,thick:0.7,glass:V4(0.17,0.10,0.06,1),mat:Mat.plain); k.arch(0,9.4,1.84,4.6,6.4,st,pointed:true,mullions:4,thick:0.45)
        k.sides(0,-3) { k in for x in [Float(-1.7),1.7] { k.arch(x,17.6,4.84,1.7,4.8,st,pointed:true,mullions:1,thick:0.25) }
            k.spin(4.9,-1,4.9,[V2(1.25,0),V2(1.25,26.5)],8,br,Mat.brick); for y in [Float(8.4),16.2,23.4,26.2] { k.spin(4.9,y,4.9,[V2(1.25,0),V2(1.48,0.08),V2(1.48,0.42),V2(1.25,0.5)],8,st) }; k.spin(4.9,26.7,4.9,[V2(1.0,0),V2(1.0,2.2),V2(1.3,2.4),V2(0.75,3.6),V2(0.25,6.2),V2(0,7.4)],8,st) }
        // the slimmer towers either side
        for s in [Float(-1),1] { k.box(s*7.7,-1,-2.2,4.0,15.5,6.4,br,Mat.brick); battlements(&k,s*7.7,-2.2,4.0,6.4,14.5); k.arch(s*7.7,1.6,1.02,1.9,4.4,st,pointed:true,mullions:1,thick:0.22); k.arch(s*7.7,8.6,1.02,1.9,4.4,st,pointed:true,mullions:1,thick:0.22) }
        return k }

    /// Portland stone, copper domes, a columned front and the big drum in the middle
    static func cityHall(_ w: World) -> Kit {
        let o = V2(3,7.5); var k = Kit(o,w.height(V2(2,-20)),front:V2(-0.046,-0.999)); let st = V4(0.86,0.84,0.78,1), tr = V4(0.92,0.90,0.85,1), cop = V4(0.33,0.60,0.52,1), sl = V4(0.34,0.38,0.38,1)
        func range(_ k: inout Kit, _ x: Float, _ z: Float, _ W: Float, _ D: Float) { k.block(x,z,W,D,-1,17,bay:4.4,floors:2,st,Mat.stone,seed:5); k.band(x,z,W,D,6.9,0.55,0.25,tr); k.band(x,z,W,D,15.6,0.9,0.6,tr); k.band(x,z,W-0.4,D-0.4,17,0.35,0,tr); k.band(x,z,W,D,18.1,0.3,0.05,tr)
            for s in [Float(-1),1] { for j in 0..<Int(W/0.85) { k.box(x-W/2+(Float(j)+0.5)*0.85,17.35,z+s*(D/2-0.2),0.34,0.8,0.34,tr) }; for j in 0..<Int(D/0.85) { k.box(x+s*(W/2-0.2),17.35,z-D/2+(Float(j)+0.5)*0.85,0.34,0.8,0.34,tr) } } }
        range(&k,0,27,84,15); range(&k,0,-28,84,15); range(&k,-38,0,13,42); range(&k,38,0,13,42); k.block(0,0,22,42,-1,16,bay:4.4,floors:2,st,Mat.stone,seed:5)
        k.pitched(0,27,80,12,17.2,4.4,deep:false,st,Mat.stone,slate:sl); k.pitched(0,-28,80,12,17.2,4.4,deep:false,st,Mat.stone,slate:sl); for x in [Float(-38),38] { k.pitched(x,0,10,42,17.2,4,deep:true,st,Mat.stone,slate:sl) }
        // giant columns along the north front, paired between the windows
        for j in 0..<9 { let x: Float = 11+Float(j)*2.9; if x > 35.5 { break }; for s in [Float(-1),1] { k.column(s*x,7.5,35.0,0.42,8.1,tr) } }; for s in [Float(-1),1] { k.box(s*23,6.9,35.0,26,0.6,1.5,tr); k.box(s*23,15.6,35.0,26,0.95,1.6,tr) }
        // corner towers with copper cupolas
        for x in [Float(-43),43] { for z in [Float(31),-31] { k.box(x,-1,z,9.2,20,9.2,st,Mat.stone); k.band(x,z,9.2,9.2,6.9,0.55,0.25,tr); k.band(x,z,9.2,9.2,18.2,0.9,0.65,tr); k.box(x,19.1,z,7.0,6.2,7.0,st,Mat.stone); k.band(x,z,7.0,7.0,25.2,0.7,0.6,tr)
            k.sides(x,z) { k in k.arch(0,1.4,4.62,2.2,4.4,tr,mullions:1); k.arch(0,9.0,4.62,2.4,6.6,tr,mullions:1); k.arch(0,20.0,3.52,1.9,4.3,tr,glass:V4(0.10,0.10,0.10,1),mat:Mat.plain); for q in [Float(-2.4),2.4] { k.column(q,19.2,3.85,0.36,6.0,tr) }; for q in [Float(-3.4),3.4] { k.column(q,7.5,4.95,0.45,10.7,tr) }; k.spin(3.7,25.9,3.7,[V2(0.35,0),V2(0.5,0.5),V2(0.25,1.0),V2(0.3,1.3),V2(0,1.9)],8,tr) }
            k.spin(x,25.9,z,[V2(3.1,0),V2(3.1,1.2),V2(3.0,2.2),V2(2.6,3.6),V2(1.8,4.9),V2(0.9,5.6),V2(0.75,5.8)],20,cop,Mat.metal); k.spin(x,31.6,z,[V2(0.8,0),V2(0.7,1.8),V2(0.95,1.9),V2(0.6,2.7),V2(0.1,3.3),V2(0.05,4.8),V2(0,4.9)],12,tr) } }
        // entrance block, pediment and carriage porch
        k.box(0,-1,32,20,20.6,10,st,Mat.stone); k.band(0,32,20,10,6.9,0.6,0.3,tr); k.band(0,32,20,10,18.4,1.2,0.7,tr); k.pitched(0,32.6,21.4,10.4,19.6,4.8,deep:true,tr,Mat.trim,slate:sl)
        for x in [Float(-6.4),0,6.4] { k.arch(x,9.0,37.02,2.9,7.4,tr,mullions:1,thick:0.4); k.arch(x,0.2,37.02,2.7,5.7,tr,thick:0.4) }; for x in [Float(-8.7),-4.1,-2.5,2.5,4.1,8.7] { k.column(x,7.6,37.8,0.55,10.7,tr) }; k.box(0,18.4,37.6,19.6,1.2,1.8,tr)
        k.box(0,6.0,41.4,11.6,1.1,8.0,tr); k.box(0,7.1,41.4,10.6,0.7,7.2,tr); for x in [Float(-5.0),-3.6,3.6,5.0] { for z in [Float(44.6),39.4] { k.column(x,0,z,0.42,6.0,tr) } }
        // main dome over its ring of columns
        k.box(0,15,17.5,19,9.5,19,st,Mat.stone); k.band(0,17.5,19,19,24.2,0.8,0.6,tr); for x in [Float(-8.4),8.4] { for z in [Float(9.1),25.9] { k.spin(x,25,z,[V2(1.1,0),V2(1.1,2.2),V2(1.35,2.4),V2(0.9,3.4),V2(0,4.2)],12,tr) } }
        k.spin(0,25,17.5,[V2(6.9,0),V2(6.9,10)],32,st,Mat.stone); k.spin(0,25,17.5,[V2(8.9,0),V2(8.9,0.7),V2(6.9,0.7)],32,tr); k.spin(0,33.4,17.5,[V2(6.9,0),V2(8.8,0.1),V2(9.1,0.9),V2(8.7,1.3),V2(7.6,1.4),V2(7.6,2.6)],32,tr)
        for j in 0..<16 { let a = (Float(j)+0.5)/16*2*Float.pi; k.column(sin(a)*8.1,25.7,17.5+cos(a)*8.1,0.44,7.8,tr) }
        let keep = k.t; for j in 0..<16 { k.t = keep*translate(V3(0,0,17.5))*rotY(Float(j)/16*2*Float.pi); k.arch(0,27.0,6.86,1.3,5.2,tr,thick:0.2); k.box(0,36.0,7.45,0.32,0.01,0.3,cop,Mat.metal) }; k.t = keep
        k.spin(0,36,17.5,[V2(7.7,0),V2(7.6,1.4),V2(7.1,3.2),V2(6.2,5.0),V2(4.9,6.6),V2(3.3,7.8),V2(1.9,8.4)],40,cop,Mat.metal)
        for j in 0..<16 { let a = Float(j)/16*2*Float.pi; var last = V2(7.8,36); for q in [V2(7.7,37.4),V2(7.2,39.2),V2(6.3,41.0),V2(5.0,42.6),V2(3.4,43.8)] { let s = V3(sin(a),0,cos(a)), r = V3(cos(a),0,-sin(a))*0.12, z = V3(0,0,17.5); func at(_ v: V2) -> V3 { s*(v.x+0.12)+V3(0,v.y+0.05,0)+z }; let A = at(last), B = at(q); func W(_ v: V3) -> V3 { k.p(v.x,v.y,v.z) }; k.m.quad(W(A-r),W(A+r),W(B+r),W(B-r),cop*0.85,Mat.metal); last = q } }
        k.spin(0,44.3,17.5,[V2(2.3,0),V2(2.3,0.5),V2(1.5,0.6),V2(1.4,4.0),V2(1.9,4.2),V2(1.9,4.6),V2(1.3,5.2),V2(0.5,6.4),V2(0.12,7.0),V2(0.06,9.0),V2(0,9.1)],16,tr); return k }

    /// The bent white slab of the Europa Hotel over its stone podium on Great Victoria Street
    static func europa(_ w: World) -> Kit {
        let o = V2(-297.5,187); var k = Kit(o,w.height(o),front:V2(0.985,-0.17)); let wh = V4(0.84,0.82,0.77,1), st = V4(0.80,0.74,0.62,1), tr = V4(0.90,0.87,0.80,1), gl = V4(0.30,0.36,0.40,1)
        let tower = [V2(-300.5,207.2),V2(-313.4,211.8),V2(-314.3,209.1),V2(-316.6,209.8),V2(-321.4,194.0),V2(-323.1,193.9),V2(-323.8,183.5),V2(-322.0,183.0),V2(-318.9,168.9),V2(-316.6,169.4),V2(-316.2,167.1),V2(-304.2,169.5),V2(-307.5,187.1)]
        let wing = [V2(-323.8,183.5),V2(-323.1,193.9),V2(-322.6,200.8),V2(-339.8,202.1),V2(-339.7,203.5),V2(-352.5,204.5),V2(-354.2,177.8),V2(-342.0,176.9),V2(-341.9,178.3),V2(-324.3,177.0)]
        let podium = [V2(-302.3,161.2),V2(-303.0,169.4),V2(-299.1,170.3),V2(-300.9,182.2),V2(-300.0,190.6),V2(-295.7,204.4),V2(-298.5,205.9),V2(-297.4,212.2),V2(-339.0,214.3),V2(-351.7,215.0),V2(-355.1,163.4),V2(-342.8,162.8)]
        k.extrude(podium,-2,9.6,bay:4.2,floors:2,st,Mat.stone,seed:4,roof:V4(0.36,0.36,0.37,1)); k.extrude(podium,4.5,4.9,out:0.18,tr,Mat.trim); k.extrude(podium,9.3,10.1,out:0.55,tr,Mat.trim,roof:V4(0.38,0.38,0.38,1))
        let lh: Float = 37.0/11
        k.extrude(tower,10,47,bay:1.8,floors:11,gl,Mat.office,seed:7,roof:V4(0.36,0.36,0.37,1)); for j in 0...11 { let y = 10+Float(j)*lh; k.extrude(tower,y-0.55,y+(j == 11 ? 1.0 : 0.85),out:0.38,wh,Mat.trim,roof:j == 11 ? V4(0.38,0.38,0.38,1) : nil) }
        // slim ribs between the bedroom windows
        for i in tower.indices { let a = tower[i], b = tower[(i+1)%tower.count], L = simd_distance(a,b); if L < 8 { continue }; let d = (b-a)/L, n = Int(L/3.6); var q = Kit((a+b)/2,k.t.columns.3.y,front:V2(-d.y,d.x)); for j in 0...n { q.box((Float(j)/Float(n)-0.5)*(L-0.5),10,0,0.5,37,0.7,wh,Mat.trim) }; k.m.append(q.m) }
        k.extrude(wing,10,42,bay:3.2,floors:10,V4(0.70,0.70,0.68,1),Mat.apart,seed:5,roof:V4(0.36,0.36,0.37,1)); k.extrude(wing,41.6,42.8,out:0.2,wh,Mat.trim,roof:V4(0.38,0.38,0.38,1))
        k.extrude([V2(-311.8,183.0),V2(-311.8,194.0),V2(-321.5,194.0),V2(-321.5,183.0)],47,51.5,V4(0.62,0.61,0.58,1),Mat.trim)
        // name in lights on the roof line, both ways along the street
        for (a,b,W) in [(V2(-300.5,207.2),V2(-307.5,187.1),Float(18)),(V2(-307.5,187.1),V2(-304.2,169.5),Float(15))] { let d = simd_normalize(b-a), f = V2(d.y,-d.x), s: Float = f.x > 0 ? 1 : -1; var q = Kit((a+b)/2,k.t.columns.3.y,front:f*s); q.box(0,48.2,0.1,W,2.8,0.3,V4(0.05,0.05,0.06,1),Mat.plain); q.sign(0,48.5,0.27,W,56,2,V4(0.95,0.93,0.86,1)); k.m.append(q.m) }
        // columned entrance with a balcony above
        for j in 0..<7 { k.column((Float(j)-3)*3.4,0,2.1,0.38,5.4,tr) }; k.box(0,5.4,0.6,23.4,0.8,4.4,tr); k.box(0,6.2,2.6,23.4,0.12,0.2,tr); for j in 0..<30 { k.box((Float(j)-14.5)*0.78,6.2,2.6,0.16,0.9,0.16,tr) }; k.box(0,7.1,2.6,23.4,0.16,0.34,tr)
        for x in [Float(-9),-3,3,9] { k.spin(x,7.2,2.6,[V2(0.05,0),V2(0.04,5.2),V2(0,5.3)],6,tr,Mat.metal); k.m.quad(k.p(x,10.6,2.6),k.p(x+2.4,10.5,2.8),k.p(x+2.4,12.1,2.8),k.p(x,12.2,2.6),x.magnitude < 5 ? V4(0.10,0.24,0.50,1) : V4(0.62,0.14,0.13,1),Mat.plain) }
        return k }

    /// Charles Lanyon's sandstone palazzo: wings around a court facing the square, a pediment towards the river
    static func customHouse(_ w: World) -> Kit {
        let o = V2(454.7,-568.9); var k = Kit(o,w.height(o),front:V2(-0.975,0.223)); let st = V4(0.70,0.60,0.45,1), tr = V4(0.78,0.69,0.54,1), sl = V4(0.31,0.32,0.34,1)
        func range(_ k: inout Kit, _ x: Float, _ z: Float, _ W: Float, _ D: Float) { k.block(x,z,W,D,-2,14.5,bay:3.7,floors:2,st,Mat.stone,seed:5); k.band(x,z,W,D,5.9,0.6,0.28,tr); k.band(x,z,W,D,13.4,0.35,0.25,tr); k.band(x,z,W,D,14.3,0.7,0.75,tr); k.band(x,z,W-0.3,D-0.3,15.0,0.5,0,tr) }
        range(&k,-23.7,-18.5,15.2,37); range(&k,23.9,-18.5,14.8,37); range(&k,0.2,-29.2,33,15.4)
        for (x,W) in [(Float(-23.7),Float(14)),(23.9,13.6)] { k.pitched(x,-18.5,W,35.6,15.4,3.4,deep:true,st,Mat.stone,slate:sl) }; k.pitched(0.2,-29.2,34,14,15.4,3.4,deep:false,st,Mat.stone,slate:sl)
        for x in [Float(-28),-19.5,19.8,28.2] { for z in [Float(-8),-27] { k.box(x,15.2,z,1.3,4.4,2.2,st,Mat.stone); k.box(x,19.6,z,1.7,0.35,2.6,tr) } }
        // the famous steps, where speakers held forth to the square
        k.box(0.2,-1,-13.5,32.4,3.6,16,st,Mat.stone); for j in 0..<13 { k.box(0.2,-1,-5.6+Float(j)*0.42,15,3.6-Float(j)*0.2,0.84,tr) }; for s in [Float(-1),1] { k.box(0.2+s*8,-1,-3.2,1.1,4.4,5.6,st,Mat.stone); k.spin(0.2+s*8,3.4,-1.2,[V2(0.1,0),V2(0.06,2.2),V2(0.28,2.4),V2(0.34,2.9),V2(0,3.3)],8,V4(0.12,0.14,0.13,1),Mat.metal) }
        for x in [Float(-10),-5,0.2,5.4,10.4] { k.arch(x,2.8,-21.45,2.0,2.9,tr,thick:0.3) }
        // river front, facing the other way
        var r = k; r.m = Mesh(); r.t = k.t*translate(V3(0.2,0,-37))*rotY(Float.pi)
        r.box(0,-2,1.7,15,17.2,3.6,st,Mat.stone); r.band(0,1.7,15,3.6,5.9,0.6,0.28,tr); r.band(0,1.7,15,3.6,14.3,0.9,0.8,tr); r.pitched(0,1.9,16.6,5.4,15.2,4.2,deep:true,tr,Mat.trim,slate:sl)
        for x in [Float(-5.2),-1.75,1.75,5.2] { r.column(x,6.5,3.95,0.46,7.8,tr) }; for x in [Float(-3.5),0,3.5] { r.arch(x,7.0,3.52,1.8,5.4,tr,mullions:1,thick:0.28); r.arch(x,0.2,3.52,1.9,4.4,tr,thick:0.35) }
        for s in [Float(-1),1] { let a = r.p(s*8.5,15.3,4.75), b = r.p(0,19.6,4.75), c = r.p(0,20.2,4.75), d = r.p(s*8.5,15.9,4.75); r.m.quad(a,b,c,d,st,Mat.trim) }
        // Britannia between Neptune and Mercury, in relief
        for (x,h) in [(Float(0),Float(2.9)),(-2.1,2.0),(2.1,2.0),(-4.1,1.2),(4.1,1.2)] { r.spin(x,15.4,4.65,[V2(0.42*h/2.2,0),V2(0.34*h/2.2,h*0.4),V2(0.36*h/2.2,h*0.68),V2(0.12,h*0.76),V2(0.19,h*0.88),V2(0,h)],8,V4(0.62,0.54,0.41,1)) }; for (x,q) in [(Float(-3.1),Float(0.5)),(3.1,-0.5),(1.0,0.2)] { r.box(x+q,15.4,4.7,0.5,1.0,0.4,V4(0.62,0.54,0.41,1),taper:0.5) }
        k.m.append(r.m); return k }

    /// Half 1920s classical, half 1970s concrete: the Ulster Museum in Botanic Gardens
    static func museum(_ w: World) -> Kit {
        let o = V2(-339,1579); var k = Kit(o,w.height(o),front:V2(-0.245,-0.97)); let st = V4(0.84,0.81,0.73,1), tr = V4(0.90,0.87,0.80,1), cn = V4(0.66,0.64,0.59,1), dk = V4(0.50,0.49,0.46,1), gl = V4(0.32,0.40,0.44,1)
        // classical half, towards Stranmillis Road
        k.block(20,0,36,46,-2,15.5,bay:4.5,floors:2,st,Mat.stone,seed:4); k.band(20,0,36,46,5.4,0.6,0.35,tr); k.band(20,0,36,46,13.7,1.1,0.75,tr); k.band(20,0,35.4,45.4,14.8,1.2,0,tr); k.band(20,0,36,46,16.0,0.3,0.1,tr); k.box(20,16.3,0,34.6,0.06,44.6,V4(0.36,0.36,0.37,1),Mat.flat)
        for j in 0..<8 { k.column(4.4+Float(j)*4.45,6.0,23.9,0.55,7.7,tr) }; k.box(20,13.6,23.9,36,1.2,2.0,tr); k.box(20,5.3,23.9,36,0.7,2.2,tr)
        for j in 0..<8 { let p = k.p(38.9,0,-20+Float(j)*5.7); var q = Kit(V2(p.x,p.z),k.t.columns.3.y,front:V2(k.t.columns.0.x,k.t.columns.0.z)); q.column(0,6.0,0,0.5,7.7,tr); k.m.append(q.m) }; k.box(38.8,13.6,0,1.9,1.2,46,tr); k.box(38.8,5.3,0,2.0,0.7,46,tr)
        // concrete half: a glazed core with heavy boxes slung out at different heights
        k.block(-18,0,38,42,-2,19,bay:2.2,floors:5,gl,Mat.office,seed:6)
        for (x,z,W,D,y,h) in [(Float(-8),Float(13.5),Float(17),Float(20),Float(4.6),Float(5.4)),(-26,12.5,16,21,8.4,6.2),(-12,14.5,13,19,13.2,5.6),(-30,-2,17,17,3.6,4.2),(-29.5,-13,18,20,11.2,7.4),(-9,-14,20,19,5.0,8.2),(-28,4,14,14,17.0,5.0),(-10,-6,18,20,17.6,4.4)] {
            k.box(x,y,z,W,h,D,cn,Mat.concrete); k.box(x,y-0.02,z,W-1.2,0.3,D-1.2,dk,Mat.concrete); k.box(x,y+h,z,W+0.16,0.28,D+0.16,dk,Mat.concrete)
            k.box(x+W*0.22,y+0.8,z+D/2,W*0.10,h-1.6,0.12,V4(0.05,0.06,0.07,1),Mat.glass); k.box(x-W*0.24,y+h*0.62,z+D/2,W*0.36,h*0.2,0.12,V4(0.05,0.06,0.07,1),Mat.glass); k.box(x-W/2,y+h*0.62,z,0.12,h*0.2,D*0.5,V4(0.05,0.06,0.07,1),Mat.glass)
            for q in 1..<max(2,Int(h/1.3)) { k.box(x,y+Float(q)*1.3,z,W+0.03,0.05,D+0.03,dk,Mat.concrete) } }
        for (x,z) in [(Float(-1),Float(22)),(-16,22),(-33,22),(-36,-3),(-36,-21)] { k.box(x,-2,z,1.3,11,1.3,cn,Mat.concrete) }
        // entrance hall and name
        k.box(-6,-0.2,25,14,0.35,7,tr); k.box(-6,3.9,25.5,13,0.6,6.5,cn,Mat.concrete); k.wall(-12,24.2,0,24.2,0,3.9,bays:6,floors:1,gl,Mat.office); k.sign(-6,4.75,23.56,10.5,57,0,V4(0.10,0.10,0.10,1)); return k }

    /// Low copper dome on a glass and stone drum beside the river
    static func waterfront(_ w: World) -> Kit {
        let o = V2(675.5,-24.5); var k = Kit(o,w.height(o),front:V2(0.1,1)); let br = V4(0.70,0.62,0.50,1), cop = V4(0.36,0.58,0.52,1), tr = V4(0.86,0.85,0.81,1); let N = 40
        for (r,y0,y1,fl,mat,c) in [(Float(22),Float(-1),Float(8.5),2,Mat.office,V4(0.36,0.46,0.52,1)),(Float(20.5),Float(9.3),Float(15),1,Mat.stone,br)] { for j in 0..<N { let a = Float(j)/Float(N)*2*Float.pi, b = Float(j+1)/Float(N)*2*Float.pi; k.wall(sin(a)*r,cos(a)*r,sin(b)*r,cos(b)*r,y0,y1,bays:2,floors:fl,c,mat,seed:6) } }
        k.spin(0,8.5,0,[V2(22,0),V2(23.4,0.1),V2(23.4,0.7),V2(20.5,0.9)],N,tr); k.spin(0,15,0,[V2(20.5,0),V2(22.6,0.2),V2(22.6,0.9),V2(20,1.2)],N,tr); for j in 0..<20 { let a = Float(j)/20*2*Float.pi; k.spin(sin(a)*22.7,-1,cos(a)*22.7,[V2(0.32,0),V2(0.32,9.6)],10,tr) }
        k.spin(0,16.2,0,[V2(20,0),V2(18.4,1.8),V2(15.6,3.6),V2(11.5,5.3),V2(6.5,6.4),V2(3,6.8),V2(3,8.0),V2(1.5,8.8),V2(0,9.0)],N,cop,Mat.metal); return k }
}
