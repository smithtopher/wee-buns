import Foundation
import simd

// Vehicle dynamics and collision response.
// Conventions: yaw is clockwise from north, so perp() is d/dyaw and a positive yawRate turns right.
// Masses are relative (1.0 is a small hatchback) and forces are stored per unit mass.

@inline(__always) func perp(_ r: V2) -> V2 { V2(-r.y, r.x) }
@inline(__always) func cross2(_ a: V2, _ b: V2) -> Float { a.x*b.y - a.y*b.x }

enum Drive { case front, rear, all }
extension CarSpec {
    var drive: Drive { switch mesh { case 0, 1: return .front; case 2, 6: return .all; default: return .rear } }
    var cgH: Float { mesh == 7 ? 0.42 : min(1.25, hgt*0.36) }
    /// Yaw moment of inertia, box approximation.
    var inertia: Float { mass*(len*len+wid*wid)/12 }
}
func maxSteer(_ speed: Float) -> Float { mix(0.62, 0.075, smooth(3, 44, abs(speed))) }

/// A contact between a vehicle and something else. `n` points towards the vehicle.
struct Contact { var p: V2; var n: V2; var pen: Float }

/// Pieces of street furniture flying through the air after being hit.
struct Prop { var m: M4; var kind: Int; var p: V3; var axis: V2; var fall: Float = 0; var rate: Float; var vel: V2; var life: Float = 14 }

extension Vehicle {
    var half: V2 { V2(spec.wid/2, spec.len/2) }
    func velocity(at r: V2) -> V2 { vel + perp(r)*yawRate }
    func impulse(_ j: V2, at r: V2) { vel += j/spec.mass; yawRate += cross2(r, j)/spec.inertia; asleep = false }

    /// Oriented box against a wall segment.
    func contact(wall w: Wall) -> Contact? {
        let f = fwd, r = rightOf(yaw), h = half
        let a = V2(simd_dot(w.a-pos, r), simd_dot(w.a-pos, f)), b = V2(simd_dot(w.b-pos, r), simd_dot(w.b-pos, f)), d = b-a
        var t0: Float = 0, t1: Float = 1
        for k in 0..<2 {
            if abs(d[k]) < 1e-6 { if abs(a[k]) > h[k] { return nil }; continue }
            var u = (-h[k]-a[k])/d[k], v = (h[k]-a[k])/d[k]; if u > v { swap(&u, &v) }
            t0 = max(t0, u); t1 = min(t1, v); if t0 > t1 { return nil }
        }
        let L = simd_length(d); if L < 1e-3 { return nil }
        let mid = a + d*((t0+t1)/2)
        var n = perp(d)/L; let dist = -simd_dot(a, n); if dist < 0 { n = -n }
        var pen = h.x*abs(n.x) + h.y*abs(n.y) - abs(dist)
        // Hitting the end of a wall: push out along the bodywork instead. The margin stops cars
        // snagging on the joints between neighbouring houses while sliding along a terrace.
        if pen > 0.3 {
            let c0 = a+d*t0, c1 = a+d*t1
            let px = mid.x > 0 ? h.x-min(c0.x, c1.x) : h.x+max(c0.x, c1.x), py = mid.y > 0 ? h.y-min(c0.y, c1.y) : h.y+max(c0.y, c1.y)
            if min(px, py) < pen { if px < py { n = V2(mid.x > 0 ? -1 : 1, 0); pen = px } else { n = V2(0, mid.y > 0 ? -1 : 1); pen = py } }
        }
        return Contact(p: pos + r*mid.x + f*mid.y, n: r*n.x + f*n.y, pen: pen)
    }
    /// Oriented box against a post or tree trunk.
    func contact(circle c: V2, radius R: Float) -> Contact? {
        let f = fwd, r = rightOf(yaw), h = half; let q = V2(simd_dot(c-pos, r), simd_dot(c-pos, f)), k = simd_clamp(q, -h, h); let v = k-q, l = simd_length(v)
        if l > R { return nil }
        if l > 1e-4 { let n = v/l; return Contact(p: pos + r*k.x + f*k.y, n: r*n.x + f*n.y, pen: R-l) }
        let ex = h.x-abs(q.x), ey = h.y-abs(q.y)
        let n = ex < ey ? V2(q.x > 0 ? -1 : 1, 0) : V2(0, q.y > 0 ? -1 : 1)
        return Contact(p: c, n: r*n.x + f*n.y, pen: min(ex, ey)+R)
    }
    /// Separating-axis test between two vehicles. The normal points towards self.
    func contact(vehicle o: Vehicle) -> Contact? {
        let ax = [rightOf(yaw), fwd, rightOf(o.yaw), o.fwd], h = half, g = o.half, d = pos-o.pos
        var best = Float.infinity, n = V2(1, 0)
        for a in ax {
            let ra = h.x*abs(simd_dot(ax[0], a)) + h.y*abs(simd_dot(ax[1], a)), rb = g.x*abs(simd_dot(ax[2], a)) + g.y*abs(simd_dot(ax[3], a))
            let s = simd_dot(d, a), pen = ra+rb-abs(s); if pen <= 0 { return nil }
            if pen < best { best = pen; n = s >= 0 ? a : -a }
        }
        var sum = V2.zero, cnt: Float = 0
        func corners(_ v: Vehicle, in t: Vehicle) { let r = rightOf(v.yaw), f = v.fwd, h = v.half, tr = rightOf(t.yaw), tf = t.fwd, th = t.half+0.02
            for (x, y) in [(Float(-1), Float(-1)), (1, -1), (1, 1), (-1, 1)] { let p = v.pos + r*(x*h.x) + f*(y*h.y), q = p-t.pos; if abs(simd_dot(q, tr)) <= th.x && abs(simd_dot(q, tf)) <= th.y { sum += p; cnt += 1 } } }
        corners(self, in: o); corners(o, in: self)
        return Contact(p: cnt > 0 ? sum/cnt : (pos+o.pos)/2, n: n, pen: best)
    }
}

extension Game {
    static let physicsRate: Float = 120

    /// Advances every vehicle and resolves collisions in small fixed-size slices.
    func simulate(_ dt: Float) {
        let n = max(1, min(8, Int((dt*Game.physicsRate).rounded(.up)))), h = dt/Float(n)
        for k in 0..<n {
            for v in cars where !v.asleep || v.thr != 0 {
                if v === car || simd_distance_squared(v.pos, pp) < 90*90 { step(v, h) } else if n == 1 { step(v, h) } else if k%2 == 1 { step(v, h*2) } else if k == n-1 { step(v, h) }
            }
            collide()
        }
        for v in cars where !(v.pos.x.isFinite && v.pos.y.isFinite && v.y.isFinite && v.yaw.isFinite && v.vel.x.isFinite && v.vel.y.isFinite && v.yawRate.isFinite) { recover(v) }
    }
    /// Last line of defence: a non-finite vehicle would crash every map lookup.
    func recover(_ v: Vehicle) {
        let n = w.nodes[max(0, w.nearestNode(v.lastGood))]
        v.pos = n.p; v.y = n.y+0.3; v.yaw = 0; v.vel = .zero; v.vy = 0; v.yawRate = 0; v.pitch = 0; v.roll = 0; v.pitchV = 0; v.rollV = 0; v.steer = 0; v.accel = .zero; v.path = []
    }

    func step(_ v: Vehicle, _ dt: Float) {
        let s = v.spec
        if v.asleep { if v.thr != 0 || simd_length_squared(v.vel) > 0.05 { v.asleep = false } else { return } }
        v.lastGood = v.pos
        let f = v.fwd, r = rightOf(v.yaw), a = -s.axF, b = s.axR, L = a+b, G: Float = 9.81
        let dead = v.hp <= 0, thr = dead || v.wet ? 0 : v.thr
        let hold = v.hold || dead || v.driver == .none

        // Suspension: one spring and damper per wheel, all acting on the sprung body.
        let track = s.wid*0.42, wn2: Float = s.mesh == 7 ? 190 : s.mesh == 5 ? 80 : 115, damp = 2*0.42*sqrt(wn2), rest = G/wn2
        var load = V2.zero, lift: Float = 0, tp: Float = 0, tr: Float = 0, ground: Float = 0, low = Float.infinity
        for k in 0..<4 {
            let z = k < 2 ? a : -b, x = k%2 == 0 ? -track : track
            let g = w.surface(v.pos + f*z + r*x, v.y+0.3).y
            let yb = v.y + x*v.roll + z*v.pitch, vb = v.vy + x*v.rollV + z*v.pitchV
            let c = g-yb; ground += g/4; low = min(low, c)
            let share = (k < 2 ? b : a)/L/2        // static weight split
            let F = c < -rest-0.10 ? 0 : max(0, min(4*G, wn2*(clamp(c, -rest, 0.22)+rest) - damp*vb))*share
            v.wheelY[k] += (clamp(c, -0.12, 0.13)-v.wheelY[k])*min(1, 30*dt)
            load[k < 2 ? 0 : 1] += F; lift += F; tp += F*z; tr += F*x
        }
        let air = lift < 0.4
        v.airborne = air
        let ip = s.len*s.len/12 + 0.15, ir = s.wid*s.wid/12 + 0.25
        let sprung = s.mesh == 5 ? Float(0.45) : 0.8        // anti-roll bars take part of the body roll
        v.vy += (lift-G)*dt
        v.pitchV += (tp + v.accel.y*s.cgH*sprung)/ip*dt; v.rollV += (tr + v.accel.x*s.cgH*sprung)/ir*dt
        if air { v.pitchV *= 1-0.6*dt; v.rollV *= 1-1.5*dt }
        v.y += v.vy*dt; v.pitch = clamp(v.pitch+v.pitchV*dt, -0.9, 0.9); v.roll = clamp(v.roll+v.rollV*dt, -0.7, 0.7)
        if v.y < ground-0.16 { // bump stops
            if v.vy < -5.5 { hit(v, -v.vy*0.8) }
            v.y = max(v.y, ground-0.16); v.vy = max(v.vy, 0)
        }

        // Tyres: slip angle per axle, limited by a friction circle.
        let vx = simd_dot(v.vel, f), vl = simd_dot(v.vel, r), av = abs(vx)
        let here = w.surface(v.pos, v.y), off = here.road < 0 && !here.water && w.maskAt(v.pos, 1) > 0.5
        let mu = s.grip/G*(off ? 0.72 : 1)*(1-0.22*wet)
        var fx = V2.zero, brake: Float = 0
        v.braking = false
        if thr > 0 {
            if vx < -0.5 { brake = 11*thr; v.braking = true }
            else { let e = thr*s.accel*max(0, 1-pow(max(0, vx)/s.top, 1.6))*(off ? 0.75 : 1); switch s.drive { case .front: fx.x = e; case .rear: fx.y = e; case .all: fx = V2(e*0.45, e*0.55) } }
        } else if thr < 0 {
            if vx > 0.6 { brake = -thr*13; v.braking = true } else { let e = vx < -9 ? 0 : thr*s.accel*0.55; switch s.drive { case .front: fx.x = e; case .rear: fx.y = e; case .all: fx = V2(e/2, e/2) } }
        }
        if hold { brake = max(brake, 14); v.braking = true }
        if v.braking { fx -= V2(0.62, 0.38)*brake*(vx > 0 ? 1 : -1) }
        if v.hand { fx.y = vx == 0 ? 0 : -(vx > 0 ? 1 : -1)*load.y*mu*0.75; v.braking = true }
        fx.y -= (0.35 + av*(off ? 0.12 : 0.012) + vx*vx*0.0004 + (thr == 0 ? 0.9 : 0))*(vx > 0 ? 1 : -1)*(av < 0.05 ? 0 : 1)

        var delta = v.steer*maxSteer(vx)
        if v === car && av > 6 && vx > 0 { delta = clamp(delta + clamp(atan2(vl, av), -0.5, 0.5)*0.55, -0.7, 0.7) }   // a little help catching slides
        var cap = load*mu; cap.x *= 0.93        // the front lets go first: safe understeer at the limit
        if thr > 0 && !v.hand && s.drive != .front { fx.y = min(fx.y, cap.y*mix(0.95, 0.6, min(1, abs(v.steer)*2))) }        // traction control
        func lateral(_ slip: Float, _ i: Int, _ stiff: Float) -> Float {
            let lim = cap[i]; if lim < 1e-3 { return 0 }
            let used = clamp(abs(fx[i])/lim, 0, 0.92); return -lim*sin(1.45*atan(stiff*slip))*sqrt(1-used*used)
        }
        fx = simd_clamp(fx, -cap, cap)
        let fast = smooth(1.2, 5, av), sgn: Float = vx < 0 ? -1 : 1
        let sf = atan2(vl+v.yawRate*a, max(av, 1)) - delta*sgn, sr = atan2(vl-v.yawRate*b, max(av, 1))
        let Ff = lateral(sf, 0, 9), Fr = lateral(sr, 1, 11)*(v.hand && av > 3 ? 0.55 : 1)
        // At walking pace slip angles are meaningless, so blend to a rolling (kinematic) solution.
        var ax = fx.x*cos(delta) + fx.y - Ff*sin(delta)*sgn*fast, ay = (Ff*cos(delta)+Fr)*fast
        var nx = vx+ax*dt
        if v.braking && thr <= 0 && nx*vx <= 0 { nx = 0 } else if thr == 0 && nx*vx < 0 { nx = 0 }
        var nl = vl+ay*dt, w1 = v.yawRate + (Ff*cos(delta)*a - Fr*b)/(s.inertia/s.mass*1.15)*dt*fast
        if !air {
            let grip = min(1, lift/G)*(1-fast), k = min(1, 14*dt)*grip, yr = nx*tan(delta)/L
            w1 += (yr-w1)*k; nl += (yr*b-nl)*k
            // Gravity along the slope; the brakes hold a stationary car.
            let slope = clamp((w.surface(v.pos+f*a, v.y+0.3).y-w.surface(v.pos-f*b, v.y+0.3).y)/L, -0.3, 0.3)
            if !(abs(nx) < 0.05 && (hold || thr == 0)) { nx -= G*slope*dt*(hold ? 0 : 0.8) }
        }
        ax = (nx-vx)/dt; ay = (nl-vl)/dt + 0
        v.accel += (V2(clamp(ay*fast, -14, 14), clamp(ax, -14, 14))-v.accel)*min(1, 12*dt)
        v.vel = f*nx + r*nl; v.yawRate = clamp(w1, -5, 5)
        if air { v.accel *= 0.9 }
        let slide = abs(vl-v.yawRate*b)
        v.skid = air || av+slide < 2 ? 0 : max(slide*min(1, abs(sr)*4)-0.7, v.hand && av > 4 ? 1.5 : 0, brake > 12.5 && av > 14 && !hold ? 1 : 0, 0)

        v.yaw = wrapPi(v.yaw+v.yawRate*dt); v.pos += v.vel*dt; v.spin += nx*dt/s.wheelR; if !v.hand { v.spinR += nx*dt/s.wheelR }

        hitWorld(v)
        if !w.inBounds(v.pos, 12) { v.pos = simd_clamp(v.pos, V2(w.x0+12, w.z0+12), V2(w.x1-12, w.z1-12)); v.vel *= 0.3; if v === car { say("That road leads out of Belfast. Nothing out there but Lisburn.") } }
        if v.y < 0.2 && w.isWater(v.pos) && !v.wet { v.wet = true; v.hp = 0; events.append("splash"); for _ in 0..<26 { puffs.append(Puff(p:V3(v.pos.x,0.2,v.pos.y),v:V3(rng.r(-4,4),rng.r(3,9),rng.r(-4,4)),t:0,life:1.2,size:0.7,c:V4(0.7,0.8,0.85,0.5),kind:0)) } }
        if v.wet { v.vel *= max(0, 1-1.5*dt); v.vy *= max(0, 1-2.5*dt) }
        if v.driver == .none && !air && simd_length_squared(v.vel) < 0.02 && abs(v.yawRate) < 0.05 && abs(v.vy) < 0.05 { v.vel = .zero; v.yawRate = 0; v.asleep = true }
    }

    /// Bodywork against buildings, parapets, trees and street furniture.
    func hitWorld(_ v: Vehicle) {
        let R = simd_length(v.half)+0.3; var worst: Float = 0
        for pass in 0..<2 { var any = false
            w.eachCell(v.pos, v.pos, R) { cell in
                for q in w.qWall[cell] where v.y+0.5 > q.y0 && v.y+0.3 < q.y1 { if let c = v.contact(wall: q) { worst = max(worst, resolve(v, c, 0.32)); any = true } }
                for t in w.qTree[cell] { let p = w.trees[Int(t)]; if simd_distance_squared(p, v.pos) < (R+0.3)*(R+0.3), abs(v.y-w.height(p)) < 3, let c = v.contact(circle: p, radius: 0.27) { worst = max(worst, resolve(v, c, 0.4)); any = true } }
                for i in w.qPole[cell] where !w.poles[i].down { let p = w.poles[i]; if simd_distance_squared(p.p, v.pos) > (R+0.2)*(R+0.2) || abs(v.y-p.y) > 2 { continue }
                    guard let c = v.contact(circle: p.p, radius: 0.09) else { continue }
                    let vn = -simd_dot(v.velocity(at: c.p-v.pos), c.n)
                    if vn*sqrt(v.spec.mass) > 6 { snap(i, v, c, vn) } else { worst = max(worst, resolve(v, c, 0.3)); any = true } }
            }
            if !any { break }; _ = pass }
        if worst > 2.5 { hit(v, worst) }
    }
    /// Single-body impulse with Coulomb friction. Returns the closing speed.
    @discardableResult func resolve(_ v: Vehicle, _ c: Contact, _ mu: Float) -> Float {
        v.pos += c.n*max(0, c.pen-0.004)
        let r = c.p-v.pos, u = v.velocity(at: r), vn = simd_dot(u, c.n); if vn >= 0 { return 0 }
        let im = 1/v.spec.mass, ii = 1/v.spec.inertia, rn = cross2(r, c.n), e: Float = vn < -2 ? 0.16 : 0
        let j = -(1+e)*vn/(im+rn*rn*ii); let t = perp(c.n), rt = cross2(r, t), jt = clamp(-simd_dot(u, t)/(im+rt*rt*ii), -mu*j, mu*j)
        v.impulse(c.n*j+t*jt, at: r); return -vn
    }
    /// A lamp post or signal shears off at the base.
    func snap(_ i: Int, _ v: Vehicle, _ c: Contact, _ vn: Float) {
        w.knockDown(i); let p = w.poles[i], r = c.p-v.pos
        v.impulse(c.n*min(vn, 2.2)*min(1, v.spec.mass), at: r); hit(v, min(8, vn*0.45)); v.touched = true
        let d = simd_length(v.vel) > 0.1 ? simd_normalize(v.vel) : -c.n
        props.append(Prop(m: p.m, kind: p.kind, p: V3(p.p.x, p.y, p.p.y), axis: d, rate: 1+vn*0.10, vel: d*min(9, vn*0.45)))
        if v === car { addHeat(0.15) }
        if simd_distance(v.pos, pp) < 80 { for _ in 0..<10 { puffs.append(Puff(p:V3(p.p.x,p.y+0.3,p.p.y),v:V3(rng.r(-2,2),rng.r(1,4),rng.r(-2,2)),t:0,life:0.6,size:0.05,c:V4(3,2.2,0.9,1),kind:2)) } }
    }
    func updateProps(_ dt: Float) {
        for k in props.indices.reversed() { props[k].life -= dt; if props[k].life <= 0 { props.remove(at: k); continue }
            let p = V2(props[k].p.x, props[k].p.z); let n = p+props[k].vel*dt; let g = w.surface(n, props[k].p.y+0.5).y
            props[k].p = V3(n.x, g, n.y); props[k].vel *= max(0, 1-2.2*dt)
            if props[k].fall < 1.52 { props[k].rate += 2.1*sin(max(0.15, props[k].fall))*dt; props[k].fall += props[k].rate*dt; if props[k].fall >= 1.52 { props[k].fall = 1.52; if simd_distance(n, pp) < 60 { events.append("bump") } } } }
    }

    /// Vehicle against vehicle, with the impulse applied at the contact point so glancing blows spin both cars.
    func collide() {
        for i in 0..<cars.count { let a = cars[i]
            for j in (i+1)..<max(i+1, cars.count) { let b = cars[j]; if a.asleep && b.asleep { continue }
                let reach = simd_length(a.half)+simd_length(b.half); if simd_distance_squared(a.pos, b.pos) > reach*reach || abs(a.y-b.y) > 1.6 { continue }
                guard let c = a.contact(vehicle: b) else { continue }
                let ma = a.spec.mass, mb = b.spec.mass, push = max(0, c.pen-0.005); a.pos += c.n*push*mb/(ma+mb); b.pos -= c.n*push*ma/(ma+mb)
                let ra = c.p-a.pos, rb = c.p-b.pos, u = a.velocity(at: ra)-b.velocity(at: rb), vn = simd_dot(u, c.n); if vn >= 0 { continue }
                let ka = 1/ma+1/mb, ia = 1/a.spec.inertia, ib = 1/b.spec.inertia; let an = cross2(ra, c.n), bn = cross2(rb, c.n)
                let J = -(1+(vn < -2 ? Float(0.18) : 0))*vn/(ka+an*an*ia+bn*bn*ib); let t = perp(c.n), at = cross2(ra, t), bt = cross2(rb, t)
                let Jt = clamp(-simd_dot(u, t)/(ka+at*at*ia+bt*bt*ib), -0.35*J, 0.35*J); let q = c.n*J+t*Jt
                a.impulse(q, at: ra); b.impulse(-q, at: rb)
                if vn < -2.5 { let rel = -vn*2/(ma+mb)          // the lighter car comes off worse
                    hit(a, rel*mb*0.8); hit(b, rel*ma*0.8)
                    for (p, o) in [(a, b), (b, a)] where p === car { if o.driver == .police { addHeat(0.35) } else if o.driver == .traffic && vn < -7 { addHeat(0.25); o.horn = 1 } } }
            } }
    }

    /// Keeps people from walking through each other.
    func crowd() {
        for i in peds.indices where peds[i].st != .down { let a = peds[i]
            for j in (i+1)..<max(i+1, peds.count) where peds[j].st != .down { let b = peds[j]; let d = a.pos-b.pos, l2 = simd_length_squared(d); if l2 > 0.36 || l2 < 1e-6 || abs(a.y-b.y) > 1.5 { continue }; let l = sqrt(l2), q = d/l*(0.6-l)*0.25; a.pos += q; b.pos -= q }
            if car == nil && down <= 0 { let d = a.pos-pos, l2 = simd_length_squared(d); if l2 < 0.4 && l2 > 1e-6 && abs(a.y-y) < 1.5 { let l = sqrt(l2), q = d/l*(0.632-l); a.pos += q*0.7; pos -= q*0.3 } } }
    }
}

struct Pole { var p: V2; var y: Float; var kind: Int; var chunk: Int; var m: M4; var tint: V4; var param: V4; var down = false }

extension World {
    /// Moves a circle in steps no longer than its radius, so nothing tunnels through a wall at a low frame rate.
    func slide(_ p: V2, _ d: V2, _ r: Float, _ y: Float) -> V2 {
        let n = max(1, min(64, Int((simd_length(d)/(r*0.7)).rounded(.up)))); var q = p
        for _ in 0..<n { q += d/Float(n); q += pushOut(q, r, y) }; return q
    }
    func addPole(_ p: Pole) { poles.append(p); qPole[qc(p.p)].append(poles.count-1); chunkPole[chunk(p.p)].append(poles.count-1) }
    func knockDown(_ i: Int) { poleLock.lock(); poles[i].down = true; poleLock.unlock(); onKnock?(i) }
}
