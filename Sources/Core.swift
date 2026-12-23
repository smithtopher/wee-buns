import Foundation
import simd
typealias V2 = SIMD2<Float>
typealias V3 = SIMD3<Float>
typealias V4 = SIMD4<Float>
typealias M4 = simd_float4x4

func dirOf(_ yaw: Float) -> V2 { V2(sin(yaw), -cos(yaw)) }       // yaw 0 = north, clockwise
func rightOf(_ yaw: Float) -> V2 { V2(cos(yaw), sin(yaw)) }
func yawOf(_ d: V2) -> Float { atan2(d.x, -d.y) }
func wrapPi(_ a: Float) -> Float { var x = a; while x > .pi { x -= 2 * .pi }; while x < -.pi { x += 2 * .pi }; return x }
func clamp(_ x: Float, _ a: Float, _ b: Float) -> Float { min(max(x, a), b) }
func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b-a)*t }
func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = clamp((x-a)/(b-a), 0, 1); return t*t*(3-2*t) }
func translate(_ p: V3) -> M4 { var m = matrix_identity_float4x4; m.columns.3 = V4(p, 1); return m }
func scale(_ s: V3) -> M4 { M4(diagonal: V4(s, 1)) }
func rotX(_ a: Float) -> M4 { M4(V4(1,0,0,0), V4(0,cos(a),sin(a),0), V4(0,-sin(a),cos(a),0), V4(0,0,0,1)) }
func rotY(_ a: Float) -> M4 { M4(V4(cos(a),0,-sin(a),0), V4(0,1,0,0), V4(sin(a),0,cos(a),0), V4(0,0,0,1)) }
func rotZ(_ a: Float) -> M4 { M4(V4(cos(a),sin(a),0,0), V4(-sin(a),cos(a),0,0), V4(0,0,1,0), V4(0,0,0,1)) }
func perspective(_ fovy: Float, _ aspect: Float, _ near: Float) -> M4 { let f = 1/tan(fovy/2); return M4(V4(f/aspect,0,0,0), V4(0,f,0,0), V4(0,0,0,-1), V4(0,0,near,0)) }
func lookAt(_ e: V3, _ c: V3, _ up: V3 = V3(0,1,0)) -> M4 {
    let z = simd_normalize(e-c), x = simd_normalize(simd_cross(up, z)), y = simd_cross(z, x)
    return M4(V4(x.x,y.x,z.x,0), V4(x.y,y.y,z.y,0), V4(x.z,y.z,z.z,0), V4(-simd_dot(x,e), -simd_dot(y,e), -simd_dot(z,e), 1))
}
func ortho(_ r: Float, _ n: Float, _ f: Float) -> M4 { M4(V4(1/r,0,0,0), V4(0,1/r,0,0), V4(0,0,-1/(f-n),0), V4(0,0,-n/(f-n),1)) }

struct RNG {
    var s: UInt64
    init(_ seed: Int) { s = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 | 1 }
    mutating func f() -> Float { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Float(s >> 40) / Float(1 << 24) }
    mutating func r(_ a: Float, _ b: Float) -> Float { a + (b-a)*f() }
    mutating func i(_ n: Int) -> Int { n <= 0 ? 0 : min(n-1, Int(f()*Float(n))) }
}

/// Matches the 32-byte vertex the shaders read.
struct Vertex {
    var x: Float, y: Float, z: Float
    var nx: Int8, ny: Int8, nz: Int8, nw: Int8 = 0
    var r: UInt8, g: UInt8, b: UInt8, a: UInt8
    var u: Float, v: Float
    var mat: UInt8, seed: UInt8, lev: UInt8, flag: UInt8
}
struct Instance { var m: M4; var tint: V4; var p: V4 }

enum Mat { static let plain: UInt8 = 0, house: UInt8 = 1, brick: UInt8 = 2, shop: UInt8 = 3, office: UInt8 = 4, apart: UInt8 = 5, stone: UInt8 = 6, industrial: UInt8 = 7, church: UInt8 = 8, slate: UInt8 = 9, flat: UInt8 = 10, road: UInt8 = 11, pavement: UInt8 = 12, path: UInt8 = 13, terrain: UInt8 = 14, far: UInt8 = 15, rail: UInt8 = 16, paint: UInt8 = 17, glass: UInt8 = 18, head: UInt8 = 19, tail: UInt8 = 20, siren: UInt8 = 21, leaf: UInt8 = 22, lamp: UInt8 = 23, metal: UInt8 = 24, signal: UInt8 = 25, shard: UInt8 = 26, concrete: UInt8 = 27, taxi: UInt8 = 28, clock: UInt8 = 29, bark: UInt8 = 30, cloth: UInt8 = 31, skin: UInt8 = 32, hair: UInt8 = 33, tyre: UInt8 = 34, sign: UInt8 = 35, trim: UInt8 = 36 }

struct Mesh {
    var v: [Vertex] = []; var i: [UInt32] = []
    mutating func vert(_ p: V3, _ n: V3, _ c: V4, _ uv: V2 = .zero, _ mat: UInt8 = 0, _ seed: UInt8 = 0, _ lev: UInt8 = 0, _ flag: UInt8 = 0) {
        @inline(__always) func b(_ x: Float) -> UInt8 { UInt8(clamp(x,0,1)*255) }
        @inline(__always) func s(_ x: Float) -> Int8 { Int8(clamp(x,-1,1)*127) }
        v.append(Vertex(x: p.x, y: p.y, z: p.z, nx: s(n.x), ny: s(n.y), nz: s(n.z), r: b(c.x), g: b(c.y), b: b(c.z), a: b(c.w), u: uv.x, v: uv.y, mat: mat, seed: seed, lev: lev, flag: flag))
    }
    mutating func quad(_ a: V3, _ b: V3, _ c: V3, _ d: V3, _ col: V4, _ mat: UInt8 = 0, uv: (V2,V2,V2,V2) = (V2(0,0),V2(1,0),V2(1,1),V2(0,1)), seed: UInt8 = 0, lev: UInt8 = 0, flag: UInt8 = 0, n: V3? = nil) {
        var nn = n ?? simd_cross(b-a, d-a); if n == nil { if simd_length_squared(nn) < 1e-10 { nn = simd_cross(c-b, d-b) }; nn = simd_length_squared(nn) < 1e-10 ? V3(0,1,0) : simd_normalize(nn) }
        let k = UInt32(v.count)
        vert(a,nn,col,uv.0,mat,seed,lev,flag); vert(b,nn,col,uv.1,mat,seed,lev,flag); vert(c,nn,col,uv.2,mat,seed,lev,flag); vert(d,nn,col,uv.3,mat,seed,lev,flag)
        i += [k,k+1,k+2,k,k+2,k+3]
    }
    mutating func box(_ c: V3, _ h: V3, _ col: V4, _ mat: UInt8 = 0, _ m: M4 = matrix_identity_float4x4, taper: Float = 1) {
        func p(_ x: Float,_ y: Float,_ z: Float) -> V3 { let t = y > 0 ? taper : 1; let q = m*V4(c+V3(x*h.x*t,y*h.y,z*h.z*t),1); return V3(q.x,q.y,q.z) }
        quad(p(-1,-1,1),p(1,-1,1),p(1,1,1),p(-1,1,1),col,mat); quad(p(1,-1,-1),p(-1,-1,-1),p(-1,1,-1),p(1,1,-1),col,mat)
        quad(p(1,-1,1),p(1,-1,-1),p(1,1,-1),p(1,1,1),col,mat); quad(p(-1,-1,-1),p(-1,-1,1),p(-1,1,1),p(-1,1,-1),col,mat)
        quad(p(-1,1,1),p(1,1,1),p(1,1,-1),p(-1,1,-1),col,mat); quad(p(-1,-1,-1),p(1,-1,-1),p(1,-1,1),p(-1,-1,1),col,mat)
    }
    /// Surface of revolution about +Y. prof = (radius, y)
    mutating func lathe(_ o: V3, _ prof: [V2], _ seg: Int, _ col: V4, _ mat: UInt8 = 0, _ m: M4 = matrix_identity_float4x4) {
        let k = UInt32(v.count), n = prof.count
        for j in 0..<n { let a = prof[max(0,j-1)], b = prof[min(n-1,j+1)]; let t = b-a
            for s in 0...seg { let q = Float(s)/Float(seg)*2 * .pi; var nn = V3(cos(q)*t.y, -t.x, sin(q)*t.y); nn = simd_length_squared(nn) > 1e-12 ? simd_normalize(nn) : V3(0,1,0)
                let p = m*V4(o+V3(cos(q)*prof[j].x, prof[j].y, sin(q)*prof[j].x),1), w = m*V4(nn,0)
                vert(V3(p.x,p.y,p.z), simd_normalize(V3(w.x,w.y,w.z)), col, V2(Float(s)/Float(seg),prof[j].y), mat) } }
        let w = UInt32(seg+1); for j in 0..<UInt32(n-1) { for s in 0..<UInt32(seg) { let a = k+j*w+s; i += [a,a+w,a+1,a+1,a+w,a+w+1] } }
    }
    mutating func append(_ o: Mesh) { let k = UInt32(v.count); v += o.v; i += o.i.map { $0+k } }
}

/// Ear clipping. Returns indices into pts (outer ring, holes bridged).
func triangulate(_ rings: [[V2]]) -> (pts: [V2], idx: [Int]) {
    var p = rings[0]
    for h in rings.dropFirst().sorted(by: { ($0.map(\.x).max() ?? 0) > ($1.map(\.x).max() ?? 0) }) where h.count > 2 {
        var bi = 0, bj = 0, bd = Float.infinity
        for (a,q) in p.enumerated() { for (b,r) in h.enumerated() { let d = simd_length_squared(q-r); if d < bd { bd = d; bi = a; bj = b } } }
        p = Array(p[0...bi]) + Array(h[bj...]) + Array(h[0...bj]) + Array(p[bi...])
    }
    func cr(_ a: V2,_ b: V2,_ c: V2) -> Float { (b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x) }
    var ix = Array(p.indices), out: [Int] = []; var ar: Float = 0
    for k in p.indices { let a = p[k], b = p[(k+1)%p.count]; ar += a.x*b.y-b.x*a.y }
    if ar < 0 { ix.reverse() }
    var guardN = 0, k = 0
    while ix.count > 3 && guardN < ix.count*2 {
        let n = ix.count, a = ix[(k+n-1)%n], b = ix[k%n], c = ix[(k+1)%n]
        var ok = cr(p[a],p[b],p[c]) > 1e-6
        if ok { for q in ix where q != a && q != b && q != c { let t = p[q]; if t == p[a] || t == p[b] || t == p[c] { continue }
            if cr(p[a],p[b],t) >= 0 && cr(p[b],p[c],t) >= 0 && cr(p[c],p[a],t) >= 0 { ok = false; break } } }
        if ok || (guardN > n && abs(cr(p[a],p[b],p[c])) < 1e-3) { out += [a,b,c]; ix.remove(at: k%n); guardN = 0; if k >= ix.count { k = 0 } } else { k = (k+1)%n; guardN += 1 }
    }
    if ix.count == 3 { out += ix }
    return (p, out)
}
