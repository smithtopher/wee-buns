import Foundation
import simd

struct CarSpec { var name: String; var len: Float, wid: Float, hgt: Float; var wheelR: Float; var axF: Float, axR: Float; var mass: Float; var accel: Float; var top: Float; var grip: Float; var mesh: Int }
/// Original vehicles. Names are invented.
let specs: [CarSpec] = [
    CarSpec(name: "Dander Hatch", len: 3.9, wid: 1.72, hgt: 1.48, wheelR: 0.31, axF: -1.25, axR: 1.22, mass: 1.0, accel: 6.2, top: 42, grip: 9.0, mesh: 0),
    CarSpec(name: "Lagan Saloon", len: 4.6, wid: 1.80, hgt: 1.44, wheelR: 0.33, axF: -1.42, axR: 1.40, mass: 1.25, accel: 7.2, top: 50, grip: 9.2, mesh: 1),
    CarSpec(name: "Mourne 4x4", len: 4.6, wid: 1.92, hgt: 1.78, wheelR: 0.38, axF: -1.40, axR: 1.38, mass: 1.6, accel: 6.4, top: 45, grip: 8.4, mesh: 2),
    CarSpec(name: "Sprocket Van", len: 5.1, wid: 1.95, hgt: 2.15, wheelR: 0.34, axF: -1.65, axR: 1.50, mass: 1.8, accel: 5.0, top: 38, grip: 7.6, mesh: 3),
    CarSpec(name: "Black Cab", len: 4.55, wid: 1.78, hgt: 1.80, wheelR: 0.34, axF: -1.42, axR: 1.35, mass: 1.5, accel: 5.6, top: 40, grip: 8.6, mesh: 4),
    CarSpec(name: "Lough Decker", len: 10.6, wid: 2.5, hgt: 4.25, wheelR: 0.48, axF: -3.3, axR: 2.7, mass: 7, accel: 3.0, top: 24, grip: 6.5, mesh: 5),
    CarSpec(name: "Peeler Interceptor", len: 4.65, wid: 1.84, hgt: 1.50, wheelR: 0.34, axF: -1.42, axR: 1.40, mass: 1.45, accel: 8.6, top: 54, grip: 10, mesh: 6),
    CarSpec(name: "Causeway GT", len: 4.35, wid: 1.90, hgt: 1.22, wheelR: 0.34, axF: -1.30, axR: 1.28, mass: 1.15, accel: 11.5, top: 68, grip: 12, mesh: 7),
    CarSpec(name: "Bakery Van", len: 5.1, wid: 1.95, hgt: 2.15, wheelR: 0.34, axF: -1.65, axR: 1.50, mass: 1.6, accel: 7.0, top: 44, grip: 9.2, mesh: 8),
]
enum Models {
    static let tint = V4(1,1,1,0) // alpha 0 = take instance tint
    static func unitCapsule() -> Mesh { var m = Mesh(); var p: [V2] = []; for k in 0...4 { let a = Float(k)/4 * .pi/2; p.append(V2(sin(a)*0.5, -0.5+0.18*(1-cos(a)))) }; for k in 0...4 { let a = Float(4-k)/4 * .pi/2; p.append(V2(sin(a)*0.44, 0.5-0.18*(1-cos(a)))) }; m.lathe(.zero,p,10,tint,Mat.plain); return m }
    static func unitSphere() -> Mesh { var m = Mesh(); m.lathe(.zero,(0...8).map { let a = Float($0)/8 * .pi; return V2(sin(a)*0.5,-cos(a)*0.5) },12,tint,Mat.plain); return m }
    static func unitBox() -> Mesh { var m = Mesh(); m.box(.zero,V3(0.5,0.5,0.5),tint); return m }
    static func wheel() -> Mesh { var m = Mesh(); let r = rotZ(.pi/2); m.lathe(.zero,[V2(0.66,-0.47),V2(0.80,-0.52),V2(0.93,-0.49),V2(0.99,-0.40),V2(1,0),V2(0.99,0.40),V2(0.93,0.49),V2(0.80,0.52),V2(0.66,0.47)],28,V4(0.06,0.06,0.065,1),Mat.tyre,r)
        let alloy = V4(0.66,0.67,0.69,1), dark = V4(0.10,0.10,0.11,1)
        for s in [Float(-1),1] { m.lathe(.zero,[V2(0.67,s*0.48),V2(0.63,s*0.47),V2(0.60,s*0.30)],28,alloy,Mat.metal,r); m.lathe(.zero,[V2(0.60,s*0.22),V2(0,s*0.20)],20,dark,Mat.metal,r); m.lathe(.zero,[V2(0.17,s*0.30),V2(0.15,s*0.43),V2(0,s*0.45)],14,alloy,Mat.metal,r)
            for k in 0..<10 { let a = Float(k)/10*2 * .pi+Float(k%2)*0.22; let t = rotX(a); m.box(V3(s*0.37,0.38,0),V3(0.05,0.25,0.045),alloy,Mat.metal,t,taper:0.8) } }; return m }
    /// Real trees read as light through leaves, so the crown is a shell of alpha-tested leaf sprays around a branching trunk.
    static func branch(_ m: inout Mesh,_ a: V3,_ b: V3,_ r0: Float,_ r1: Float,_ seg: Int) { let d = b-a, L = simd_length(d), y = d/L, x = simd_normalize(simd_cross(abs(y.x) > 0.9 ? V3(0,0,1) : V3(1,0,0),y)), z = simd_cross(x,y); m.lathe(.zero,[V2(r0,0),V2((r0+r1)*0.5,L*0.5),V2(r1,L)],seg,V4(0.30,0.23,0.17,1),Mat.bark,M4(V4(x,0),V4(y,0),V4(z,0),V4(a,1))) }
    static func leafCard(_ m: inout Mesh,_ c: V3,_ size: Float,_ centre: V3,_ rad: V3,_ r: inout RNG) { let u = simd_normalize(V3(r.r(-1,1),r.r(-0.35,0.35),r.r(-1,1))+V3(0.001,0,0)); var v = simd_cross(u,simd_normalize(V3(r.r(-1,1),r.r(-0.6,0.6),r.r(-1,1))+V3(0,0.01,0.002))); v = simd_normalize(v+V3(0,0.001,0)); let o = (c-centre)/rad, n = simd_normalize(o+V3(0,0.25,0)); let depth = clamp(simd_length(o),0,1); let shade = UInt8(clamp(0.15+0.85*depth*depth*(0.72+0.28*(o.y*0.5+0.5)),0,1)*255); let k = r.r(0.40,0.58); let col = V4(k*r.r(0.92,1.12),k,k*r.r(0.8,1.05),0)
        let k0 = UInt32(m.v.count); for (x,y) in [(Float(-1),Float(-1)),(1,-1),(1,1),(-1,1)] { let p = c+u*(x*size)+v*(y*size); let pn = simd_normalize(n+simd_normalize(p-centre+V3(0,0.01,0))*0.8); m.vert(p,pn,col,V2(x*0.5+0.5,y*0.5+0.5),Mat.leaf,shade) }; m.i += [k0,k0+1,k0+2,k0,k0+2,k0+3] }
    static func tree() -> Mesh { var m = Mesh(); var r = RNG(42); branch(&m,V3(0,-0.2,0),V3(0.05,2.3,0.02),0.21,0.15,10); branch(&m,V3(0.05,2.25,0.02),V3(-0.08,5.6,0.1),0.15,0.05,8)
        for k in 0..<7 { let a = Float(k)*2.4, h = 2.1+Float(k)*0.42; branch(&m,V3(0.04,h,0.02),V3(cos(a)*r.r(1.1,1.7),h+r.r(1.1,1.9),sin(a)*r.r(1.1,1.7)),0.075,0.025,5) }
        let blobs: [(V3,V3)] = [(V3(0,5.0,0),V3(2.0,1.9,2.0)),(V3(1.25,4.2,0.5),V3(1.35,1.1,1.35)),(V3(-1.15,4.35,-0.6),V3(1.4,1.2,1.35)),(V3(0.2,6.5,-0.2),V3(1.35,1.1,1.35)),(V3(-0.35,3.95,1.25),V3(1.3,1.05,1.2)),(V3(0.35,4.4,-1.35),V3(1.2,1.1,1.15))]
        for (c,s) in blobs { for _ in 0..<44 { var d = V3(r.r(-1,1),r.r(-0.85,1),r.r(-1,1)); while simd_length_squared(d) > 1 || simd_length_squared(d) < 0.09 { d = V3(r.r(-1,1),r.r(-0.85,1),r.r(-1,1)) }; let p = c+d*s*1.02; leafCard(&m,p,r.r(0.50,0.78),V3(0,4.7,0),V3(2.7,2.9,2.7),&r) } }; return m }
    static func treeLow() -> Mesh { var m = Mesh(); var r = RNG(9); branch(&m,V3(0,-0.2,0),V3(0,3.6,0),0.2,0.1,5)
        for k in 0..<26 { let y = 1-2*(Float(k)+0.5)/26, q = sqrt(max(0,1-y*y)), a = Float(k)*2.4; leafCard(&m,V3(cos(a)*q*1.7,4.9+y*1.95,sin(a)*q*1.7),1.45,V3(0,4.7,0),V3(2.7,2.9,2.7),&r) }; return m }
    // MARK: people
    static func squash(_ m: inout Mesh,_ f: (V3) -> V3) { for i in m.v.indices { let p = f(V3(m.v[i].x,m.v[i].y,m.v[i].z)); m.v[i].x = p.x; m.v[i].y = p.y; m.v[i].z = p.z } }
    static func torso() -> Mesh { var m = Mesh(); m.lathe(.zero,[V2(0.0,-0.52),V2(0.36,-0.50),V2(0.42,-0.38),V2(0.395,-0.18),V2(0.44,0.05),V2(0.495,0.24),V2(0.485,0.33),V2(0.40,0.41),V2(0.22,0.47),V2(0.13,0.53),V2(0,0.54)],20,tint,Mat.cloth)
        squash(&m) { p in let sq = 1+0.10*abs(p.x)*2; return V3(p.x*sq,p.y,p.z*(p.z < 0 ? 1+0.10*max(0,1-abs(p.y-0.15)*3) : 0.94)) }; return m }
    static func limb() -> Mesh { var m = Mesh(); m.lathe(.zero,[V2(0,-0.5),V2(0.26,-0.485),V2(0.355,-0.42),V2(0.37,-0.30),V2(0.43,-0.05),V2(0.49,0.18),V2(0.50,0.32),V2(0.42,0.43),V2(0.24,0.49),V2(0,0.5)],14,tint,Mat.cloth); return m }
    static func head() -> Mesh { var m = Mesh(); m.lathe(.zero,(0...14).map { let a = Float($0)/14 * .pi; return V2(sin(a)*0.5,-cos(a)*0.5) },22,tint,Mat.skin)
        squash(&m) { p in var q = p; let low = smooth(0.05,-0.45,p.y); q.x *= 1-0.30*low; q.z *= 1-0.16*low; if p.z < 0 { let mid = 1-abs(p.x)*2; q.z -= 0.035*smooth(-0.05,-0.42,p.y)*max(0,mid); let nose = max(0,1-abs(p.x)*9)*max(0,1-abs(p.y+0.06)*6); q.z -= 0.10*nose; let eye = max(0,1-abs(abs(p.x)-0.20)*8)*max(0,1-abs(p.y-0.08)*9); q.z += 0.035*eye; q.z += 0.02*max(0,1-abs(p.y+0.20)*14)*max(0,mid) }; return q }; return m }
    static func shoe() -> Mesh { var m = Mesh(); m.lathe(.zero,(0...8).map { let a = Float($0)/8 * .pi; return V2(sin(a)*0.5,-cos(a)*0.5) },14,tint,0); squash(&m) { p in V3(p.x*(p.z < 0 ? 1.05 : 0.86),max(p.y,-0.30)*(p.z < -0.1 ? 0.72 : 1.1),p.z) }; return m }
    static func lamp() -> Mesh { var m = Mesh(); m.lathe(.zero,[V2(0.11,0),V2(0.09,1),V2(0.055,7.2)],6,tint,Mat.metal); m.box(V3(0,7.2,-0.7),V3(0.04,0.04,0.75),tint,Mat.metal); m.box(V3(0,7.18,-1.5),V3(0.14,0.06,0.34),tint,Mat.metal); m.box(V3(0,7.10,-1.5),V3(0.11,0.03,0.28),V4(1,0.85,0.6,1),Mat.lamp); return m }
    static func signal() -> Mesh { var m = Mesh(); m.lathe(.zero,[V2(0.06,0),V2(0.06,3.4)],6,tint,Mat.metal); m.box(V3(0,2.9,0.10),V3(0.17,0.5,0.12),tint,Mat.plain); m.box(V3(0,2.9,0.02),V3(0.26,0.6,0.01),tint,Mat.plain)
        for (k,c) in [V4(1,0.08,0.05,1),V4(1,0.6,0.05,1),V4(0.05,1,0.4,1)].enumerated() { let y = 3.22-Float(k)*0.32; let b = m.v.count; m.box(V3(0,y,0.235),V3(0.11,0.11,0.02),c,Mat.signal); for q in b..<m.v.count { m.v[q].flag = UInt8(k) } }; return m }
    static func marker() -> Mesh { var m = Mesh(); m.lathe(.zero,[V2(1,0),V2(1,1)],28,tint,Mat.lamp); return m }

    static func car(_ k: Int) -> Mesh { let s = specs[k]; var m = Mesh(); let L = s.len/2, W = s.wid/2, H = s.hgt; let dark = V4(0.05,0.055,0.06,1), glass = V4(0.10,0.13,0.15,1)
        let bot: Float = s.mesh == 5 ? 0.32 : 0.20; let boxy = [3,5,8].contains(k), van = k == 3 || k == 8
        // stations front(-z) to back: z, belt height, roof height, belt half width, roof half width
        typealias T = (z: Float, b: Float, r: Float, w: Float, rw: Float)
        let st: [T]
        switch k {
        case 0: st = [(-L,0.55,0.55,0.70,0.68),(-L+0.14,0.72,0.72,0.92,0.86),(-0.95,0.90,0.92,1,0.86),(-0.30,0.92,1.40,1,0.74),(0.45,0.94,H,1,0.75),(1.35,0.96,1.42,1,0.73),(L-0.10,0.96,1.02,0.95,0.80),(L,0.60,0.60,0.86,0.80)]
        case 1: st = [(-L,0.54,0.54,0.72,0.70),(-L+0.16,0.70,0.70,0.92,0.88),(-1.10,0.88,0.90,1,0.86),(-0.35,0.90,1.38,1,0.73),(0.35,0.92,H,1,0.74),(1.05,0.94,1.38,1,0.72),(1.72,0.96,0.99,0.98,0.84),(L-0.08,0.94,0.96,0.93,0.86),(L,0.60,0.60,0.86,0.84)]
        case 2: st = [(-L,0.70,0.70,0.80,0.78),(-L+0.14,0.98,0.98,0.95,0.90),(-1.05,1.10,1.12,1,0.88),(-0.45,1.12,1.68,1,0.79),(0.4,1.13,H,1,0.80),(1.75,1.14,1.74,1,0.79),(L-0.12,1.12,1.20,0.97,0.86),(L,0.70,0.70,0.90,0.86)]
        case 3,8: st = [(-L,0.70,0.70,0.82,0.80),(-L+0.15,1.0,1.0,0.95,0.90),(-1.75,1.14,1.16,1,0.90),(-1.05,1.18,2.02,1,0.86),(-0.55,1.18,H,1,0.90),(L-0.10,1.18,H,1,0.90),(L,1.15,2.08,0.98,0.88)]
        case 4: st = [(-L,0.62,0.62,0.74,0.70),(-L+0.15,0.90,0.90,0.92,0.80),(-1.05,1.05,1.07,1,0.84),(-0.60,1.07,1.66,1,0.80),(0.1,1.08,H,1,0.83),(1.45,1.08,1.76,1,0.82),(L-0.14,1.05,1.20,0.96,0.84),(L,0.65,0.65,0.86,0.82)]
        case 5: st = [(-L,1.1,3.9,0.95,0.90),(-L+0.25,1.1,H,1,0.95),(L-0.2,1.1,H,1,0.95),(L,1.1,4.1,0.97,0.93)]
        case 7: st = [(-L,0.42,0.42,0.72,0.70),(-L+0.30,0.62,0.62,0.95,0.90),(-0.95,0.76,0.78,1,0.86),(-0.10,0.80,1.17,1,0.68),(0.35,0.82,H,1,0.68),(1.35,0.88,0.96,1,0.74),(L-0.12,0.88,0.90,0.96,0.88),(L,0.55,0.55,0.90,0.86)]
        default: st = [(-L,0.55,0.55,0.72,0.70),(-L+0.16,0.74,0.74,0.93,0.88),(-1.05,0.92,0.94,1,0.86),(-0.35,0.94,1.43,1,0.74),(0.45,0.95,H,1,0.75),(1.40,0.97,1.42,1,0.73),(L-0.12,0.97,1.05,0.96,0.82),(L,0.60,0.60,0.88,0.84)] }
        func P(_ t: T, _ s: Float, _ lv: Int) -> V3 { lv == 0 ? V3(s*t.w*W*0.94,bot,t.z) : lv == 1 ? V3(s*t.w*W,(bot+t.b)*0.52,t.z) : lv == 2 ? V3(s*t.w*W*0.97,t.b,t.z) : V3(s*t.rw*W,t.r,t.z) }
        if k != 5 { loft(&m,st,k,bot) } else {
        for i in 0..<st.count-1 { let a = st[i], b = st[i+1]; let cabin = a.r-a.b > 0.25 || b.r-b.b > 0.25
            for s in [Float(-1),1] { m.quad(P(a,s,0),P(b,s,0),P(b,s,1),P(a,s,1),tint,Mat.paint); m.quad(P(a,s,1),P(b,s,1),P(b,s,2),P(a,s,2),tint,Mat.paint)
                m.quad(P(a,s,2),P(b,s,2),P(b,s,3),P(a,s,3),tint,Mat.paint)
                if cabin { // inset side glazing
                    func lerp(_ x: V3,_ y: V3,_ t: Float) -> V3 { x+(y-x)*t }; if k == 5 { for (lo,hi) in [(Float(0.04),Float(0.34)),(0.58,0.86)] { let n = 6; for q in 0..<n where i == 1 { let u0 = Float(q)/Float(n)+0.01, u1 = Float(q+1)/Float(n)-0.01; let A = lerp(P(a,s,2),P(b,s,2),u0), B = lerp(P(a,s,2),P(b,s,2),u1), C = lerp(P(a,s,3),P(b,s,3),u1), D = lerp(P(a,s,3),P(b,s,3),u0); let o = V3(s*0.015,0,0); m.quad(lerp(A,D,lo)+o,lerp(B,C,lo)+o,lerp(B,C,hi)+o,lerp(A,D,hi)+o,glass,Mat.glass) } } }
                    else if !((k == 3 || k == 8) && i >= 4) { let u0: Float = 0.05, u1: Float = 0.95; let A = lerp(P(a,s,2),P(b,s,2),u0), B = lerp(P(a,s,2),P(b,s,2),u1), C = lerp(P(a,s,3),P(b,s,3),u1), D = lerp(P(a,s,3),P(b,s,3),u0); let o = V3(s*0.012,0.004,0); m.quad(lerp(A,D,0.06)+o,lerp(B,C,0.06)+o,lerp(B,C,0.86)+o,lerp(A,D,0.86)+o,glass,Mat.glass) } } }
            let rise = b.r-a.r, dz = b.z-a.z; let screen = cabin && !boxy && abs(rise) > 0.3 || (k == 3 || k == 8) && i == 2
            m.quad(P(a,-1,3),P(a,1,3),P(b,1,3),P(b,-1,3),tint,Mat.paint)
            if screen && dz > 0.05 { let o = V3(0,0.012,rise > 0 ? -0.012 : 0.012); func q(_ t: T,_ s: Float,_ e: Float,_ o2: T) -> V3 { let x = P(t,s*0.92,3), y = P(o2,s*0.92,3); return x+(y-x)*e }; m.quad(q(a,-1,0.05,b)+o,q(a,1,0.05,b)+o,q(b,1,0.08,a)+o,q(b,-1,0.08,a)+o,glass,Mat.glass) } }
        for (t,f) in [(st[0],Float(-1)),(st[st.count-1],1)] { m.quad(P(t,-1,0),P(t,1,0),P(t,1,2),P(t,-1,2),tint,Mat.paint); m.quad(P(t,-1,2),P(t,1,2),P(t,1,3),P(t,-1,3),tint,Mat.paint); let o = f*0.012
            if k == 5 { m.quad(V3(-W*0.85,1.3,t.z+o),V3(W*0.85,1.3,t.z+o),V3(W*0.82,2.35,t.z+o),V3(-W*0.82,2.35,t.z+o),glass,Mat.glass); m.quad(V3(-W*0.82,2.9,t.z+o),V3(W*0.82,2.9,t.z+o),V3(W*0.8,3.7,t.z+o),V3(-W*0.8,3.7,t.z+o),glass,Mat.glass); if f < 0 { m.box(V3(0,2.62,t.z),V3(0.8,0.16,0.02),V4(1,0.6,0.1,1),Mat.lamp) } }
            if (k == 3 || k == 8) && f > 0 { for s in [Float(-1),1] { m.quad(V3(s*0.08,1.25,t.z+o),V3(s*0.72,1.25,t.z+o),V3(s*0.70,1.85,t.z+o),V3(s*0.08,1.85,t.z+o),glass,Mat.glass) } } }
        }
        if k == 3 || k == 8 { for q in [Float(-1),1] { m.quad(V3(q*0.08,1.25,L+0.014),V3(q*0.70,1.25,L+0.014),V3(q*0.66,1.82,L+0.014),V3(q*0.08,1.82,L+0.014),glass,Mat.glass) } }
        // underside, bumpers, lights, plates, mirrors
        m.box(V3(0,bot-0.02,0),V3(W*0.9,0.05,L*0.93),dark); let ly = min(st[1].b,k == 5 ? 0.9 : 1.0)-0.10, fw = st[0].w*W
        if k == 5 { m.box(V3(0,bot+0.12,-L+0.02),V3(fw*0.98,0.11,0.07),dark); m.box(V3(0,bot+0.12,L-0.02),V3(st[st.count-1].w*W*0.98,0.11,0.07),dark);         m.box(V3(0,bot+0.32,-L-0.005),V3(fw*0.5,0.06,0.02),dark) }
        for s in [Float(-1),1] { let bw = st[st.count-1].w*W; if k == 5 { m.box(V3(s*fw*0.80,ly-0.04,-L+0.06),V3(0.17,0.075,0.09),V4(1,0.97,0.88,1),Mat.head) }; if k == 5 || van { m.box(V3(s*bw*0.82,ly,L-0.03),V3(0.15,k == 3 || k == 8 ? 0.2 : 0.085,0.05),V4(0.75,0.03,0.03,1),Mat.tail) }; if k != 5 { m.box(V3(s*(W+0.09),st[3].b+0.06,st[2].z+0.35),V3(0.10,0.07,0.06),tint,Mat.paint) } }
        m.box(V3(0,bot+0.19,k == 5 ? -L-0.06 : -L-0.008),V3(0.26,0.055,0.01),V4(0.92,0.92,0.90,1)); m.box(V3(0,bot+(k == 5 || van ? 0.28 : 0.42),k == 5 ? L+0.055 : L+0.008),V3(0.26,0.055,0.01),V4(0.93,0.78,0.12,1))
        for z in [s.axF,s.axR] { for sd in [Float(-1),1] { let r = s.wheelR+0.055; let q = UInt32(m.v.count); let c = V3(sd*(W+0.006),s.wheelR,z); m.vert(c,V3(sd,0,0),dark); for j in 0...14 { let a = Float(j)/14*2 * .pi; m.vert(c+V3(0,max(sin(a)*r,-s.wheelR+bot-0.02),cos(a)*r),V3(sd,0,0),dark); if j > 0 { m.i += [q,q+UInt32(j),q+UInt32(j)+1] } } } }
        if k == 4 { m.box(V3(0,H+0.08,-0.15),V3(0.30,0.09,0.10),V4(1,0.72,0.2,1),Mat.taxi) }
        if k == 6 { m.box(V3(0,H+0.03,0.1),V3(0.55,0.03,0.12),dark); for s in [Float(-1),1] { let b = m.v.count; m.box(V3(s*0.30,H+0.10,0.1),V3(0.24,0.055,0.11),V4(0.1,0.3,1,1),Mat.siren); for q in b..<m.v.count { m.v[q].flag = s > 0 ? 1 : 0 } }
            for s in [Float(-1),1] { for j in 0..<8 { for v in 0..<2 { let z = -1.75+Float(j)*0.44; let c = (j+v)%2 == 0 ? V4(0.95,0.55,0.10,1) : V4(0.10,0.34,0.36,1); let x = s*(W+0.013); let y = 0.50+Float(v)*0.16; if abs(z+0.22-s0(s,z)) < 0 { continue }; m.quad(V3(x,y,z),V3(x,y,z+0.44),V3(x,y+0.16,z+0.44),V3(x,y+0.16,z),c,Mat.plain,n:V3(s,0,0)) } } } }
        if k == 8 { for s in [Float(-1),1] { let x = s*(W*0.96+0.05); m.quad(V3(x,0.62,-0.6),V3(x,0.62,L-0.2),V3(x,0.78,L-0.2),V3(x,0.78,-0.6),V4(0.85,0.30,0.22,1),0,n:V3(s,0,0)) }
            m.lathe(V3(0,H+0.02,0.6),[V2(0.62,0),V2(0.70,0.18),V2(0.60,0.42),V2(0.30,0.55),V2(0,0.58)],14,V4(0.80,0.54,0.27,1)) ; m.lathe(V3(0,H+0.44,0.6),[V2(0.34,0),V2(0.2,0.17),V2(0,0.2)],12,V4(0.96,0.90,0.80,1)) }   // giant soda-bread roll on the roof
        return m }
    /// Height of the lamp clusters, shared with the shader through the tint alpha.
    static let lampY: [Float] = [0.66,0.64,0.88,0.86,0.80,0.9,0.67,0.56,0.86]
    static func s0(_ s: Float, _ z: Float) -> Float { 99 }
    /// Skins the car stations with a smooth surface: rounded shoulders, curved glass, tumblehome and proper pillars.
    static func loft(_ m: inout Mesh,_ st: [(z: Float, b: Float, r: Float, w: Float, rw: Float)],_ k: Int,_ bot: Float) {
        let s = specs[k], W = s.wid/2, L = s.len/2, van = k == 3 || k == 8; typealias P5 = SIMD8<Float>
        var zs: [Float] = [], q: [P5] = []; func pack(_ i: Int) -> P5 { P5(st[i].z,st[i].b,st[i].r,st[i].w,st[i].rw,0,0,0) }
        for i in 0..<st.count-1 { let a = pack(i), b = pack(i+1); let n = max(2,Int(((b[0]-a[0])/0.085).rounded(.up))); for j in 0..<n { q.append(a+(b-a)*(Float(j)/Float(n))) } }; q.append(pack(st.count-1))
        for _ in 0..<(van ? 2 : 5) { let o = q; for i in 1..<q.count-1 { let t = (o[i][0]-o[i-1][0])/max(1e-4,o[i+1][0]-o[i-1][0]); var a = o[i-1]+(o[i+1]-o[i-1])*t; a[0] = o[i][0]; q[i] = o[i]*0.45+a*0.55 } }; zs = q.map { $0[0] }
        // half section from sill to roof centre: (x, y) per row
        let rows = 17
        func row(_ c: P5,_ j: Int) -> V2 { let b = c[1], r = max(c[2],c[1]), w = c[3]*W, rw = min(c[4]*W,w*0.99); let gh = r-b; let e = min(0.07,gh*0.3+0.012)
            switch j { case 0: return V2(w*0.86,bot); case 1: return V2(w*0.955,bot+0.03); case 2: return V2(w*0.985,bot+0.12); case 3: return V2(w,mix(bot,b,0.42)); case 4: return V2(w*0.997,mix(bot,b,0.66)); case 5: return V2(w*0.985,mix(bot,b,0.84)); case 6: return V2(w*0.972,b-0.035); case 7: return V2(w*0.945,b)
            case 8,9,10,11: let t: Float = Float(j-7)/4*0.94, x0: Float = w*0.935, bow: Float = 0.012*sin(t*Float.pi)*min(Float(1),gh*2); return V2(mix(x0,rw,t)+bow,b+(gh-e)*t)
            case 12: return V2(rw*0.965,r-e*0.45); case 13: return V2(rw*0.90,r-e*0.10); case 14: return V2(rw*0.66,r+0.012); case 15: return V2(rw*0.34,r+0.022); default: return V2(0,r+0.026) } }
        let C = q.count, R = rows*2-1; var pts = [V3](repeating: .zero, count: C*R), nrm = pts
        for i in 0..<C { let bul = Float(1) - 0.0*Float(i); for j in 0..<rows { let v = row(q[i],j); // ends curve in plan so bumpers aren't flat
                let nose = max(0,1-(zs[i]+L)/0.55), tail = max(0,1-(L-zs[i])/0.40); let c3: Float = pow(v.x/W,3), kn: Float = van ? 0.096 : 0.16, kt: Float = van ? 0.02 : 0.10; let dz: Float = c3*(nose*nose*kn-tail*tail*kt); pts[i*R+j] = V3(-v.x*bul,v.y,zs[i]+dz); pts[i*R+(R-1-j)] = V3(v.x*bul,v.y,zs[i]+dz) } }
        for i in 0..<C-1 { for j in 0..<R-1 { let a = pts[i*R+j], b = pts[(i+1)*R+j], c = pts[(i+1)*R+j+1], d = pts[i*R+j+1]; let n = simd_cross(d-b,c-a); let o = simd_dot(n,(a+c)/2-V3(0,s.hgt*0.45,(a.z+c.z)/2)) < 0 ? -n : n; for x in [i*R+j,(i+1)*R+j,(i+1)*R+j+1,i*R+j+1] { nrm[x] += o } } }
        for i in nrm.indices { nrm[i] = simd_length_squared(nrm[i]) > 1e-14 ? simd_normalize(nrm[i]) : V3(0,1,0) }
        let door: Float = van ? -0.95 : k == 7 ? -0.62 : -0.74; let glassC = V4(0.02,0.022,0.025,1), trim = V4(0.12,0.12,0.13,1)
        for i in 0..<C-1 { let z = (zs[i]+zs[i+1])/2, gh = min(q[i][2]-q[i][1],q[i+1][2]-q[i+1][1]), slope = abs(q[i+1][2]-q[i][2])/max(1e-3,zs[i+1]-zs[i]), mid = (q[i][2]+q[i+1][2])/2
            for j in 0..<R-1 { let h = j < rows-1 ? j : R-2-j; var mt = Mat.paint, col = tint
                if h >= 8 && h <= 10 && gh > 0.20 && !(van && z > -0.30) { mt = Mat.glass; col = glassC; let pillar = van ? [Float]() : k == 7 ? [0.42] : [0.36,1.30]; if pillar.contains(where: { abs($0-z) < 0.05 }) { mt = Mat.plain; col = trim } } else if h == 7 && gh > 0.20 && !(van && z > -0.30) { mt = Mat.plain; col = trim }
                if h >= 13 && slope > 0.30 && mid > q[i][1]+0.07 && mid < s.hgt-0.045 && !(van && z > 0) { mt = Mat.glass; col = glassC }
                if h <= 1 { mt = Mat.plain; col = trim }
                let k0 = UInt32(m.v.count); for x in [i*R+j,(i+1)*R+j,(i+1)*R+j+1,i*R+j+1] { m.vert(pts[x],nrm[x],mt == Mat.paint ? V4(abs(pts[x].x)/W,min(1,pts[x].z+L),min(1,L-pts[x].z),0) : col,V2(pts[x].z,pts[x].y),mt,UInt8(clamp(-door*100,0,255)),1,UInt8(clamp((q[i][1]-0.05)*100,0,255))) }; m.i += [k0,k0+1,k0+2,k0,k0+2,k0+3] } }
        for (i,f) in [(0,Float(-1)),(C-1,Float(1))] { let c = V3(0,(q[i][1]+bot)/2,zs[i]); func cp(_ p: V3) -> V4 { V4(abs(p.x)/W,f < 0 ? 0 : 1,f < 0 ? 1 : 0,0) }; let k0 = UInt32(m.v.count); m.vert(c,V3(0,0,f),cp(c),V2(9,c.y),Mat.paint,255,1,90); for j in 0..<R { m.vert(pts[i*R+j],simd_normalize(V3(nrm[i*R+j].x,nrm[i*R+j].y,f*2)),cp(pts[i*R+j]),V2(9,pts[i*R+j].y),Mat.paint,255,1,90) }; for j in 0..<UInt32(R) { m.i += [k0,k0+1+j,k0+1+(j+1)%UInt32(R)] } } }
}
