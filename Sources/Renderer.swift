import Foundation
import Metal
import QuartzCore
import simd
import ImageIO

struct Light { var pos = V4.zero, dir = V4(0,-1,0,-2), col = V4.zero }
struct Uniforms { var vp = matrix_identity_float4x4, svp0 = matrix_identity_float4x4, svp1 = matrix_identity_float4x4, svp2 = matrix_identity_float4x4, ivp = matrix_identity_float4x4, pvp = matrix_identity_float4x4; var cam = V4.zero, sun = V4.zero, sunCol = V4.zero, zen = V4.zero, hor = V4.zero, par = V4.zero, map = V4.zero, misc = V4.zero, ex = V4.zero
    var l0 = Light(), l1 = Light(), l2 = Light(), l3 = Light(), l4 = Light(), l5 = Light(), l6 = Light(), l7 = Light() }
struct Particle { var pos: V4; var col: V4; var ex: V4 }
enum MeshID: Int, CaseIterable { case capsule, sphere, box, wheel, tree, treeLow, lamp, signal, marker, torso, limb, head, shoe, car0, car1, car2, car3, car4, car5, car6, car7, car8 }

struct Frame { // everything the game hands to the renderer
    var eye = V3.zero, look = V3(0,0,-1); var fov: Float = 1.05; var time: Float = 0; var hour: Float = 12; var rain: Float = 0, wet: Float = 0; var focus = V3.zero
    var inst = [[Instance]](repeating: [], count: MeshID.allCases.count); var parts: [Particle] = []; var lights: [Light] = []
}
final class GPUMesh { let vb: MTLBuffer, ib: MTLBuffer?; let n: Int
    init?(_ d: MTLDevice, _ m: Mesh) { guard !m.v.isEmpty, !m.i.isEmpty else { return nil }; vb = d.makeBuffer(bytes: m.v, length: m.v.count*MemoryLayout<Vertex>.stride, options: .storageModeShared)!; ib = d.makeBuffer(bytes: m.i, length: m.i.count*4, options: .storageModeShared); n = m.i.count } }
final class Chunk { var ground: GPUMesh?, solid: GPUMesh?; var lampIds: [Int] = [], signalIds: [Int] = []; var lamps: MTLBuffer?, signals: MTLBuffer?, trees: MTLBuffer?; var nl = 0, ns = 0, nt = 0; var parked: [ParkedCar] = []; var lo = V3.zero, hi = V3.zero }

final class Renderer {
    let dev: MTLDevice, q: MTLCommandQueue; let w: World, city: City
    let pS: MTLRenderPipelineState, pI: MTLRenderPipelineState, sS: MTLRenderPipelineState, sI: MTLRenderPipelineState, pSky: MTLRenderPipelineState, pWater: MTLRenderPipelineState, pPart: MTLRenderPipelineState, pBright: MTLRenderPipelineState, pBlur: MTLRenderPipelineState, pComp: MTLRenderPipelineState, pFx: MTLRenderPipelineState, pGlow: MTLRenderPipelineState, pG: MTLRenderPipelineState, pTree: MTLRenderPipelineState, sLeaf: MTLRenderPipelineState, pAO: MTLRenderPipelineState, pAOB: MTLRenderPipelineState; let mats: Materials; static let MS = 4; static let cascades: [Float] = [16,62,250]
    let dW: MTLDepthStencilState, dR: MTLDepthStencilState, dN: MTLDepthStencilState, dS: MTLDepthStencilState
    var shadowTex: MTLTexture, maskTex: MTLTexture; var hdrs: [MTLTexture] = [], depths: [MTLTexture] = [], msC: MTLTexture!, msD: MTLTexture!, a0: MTLTexture!, a1: MTLTexture!; var flip = 0, history = false; var prevVP = matrix_identity_float4x4, prevEye = V3.zero; var ldr: MTLTexture!, b0: MTLTexture!, b1: MTLTexture!
    var meshes: [GPUMesh?] = []; var land: GPUMesh?, far: GPUMesh?
    var chunks: [Chunk?]; var building = Set<Int>(); var lodV: MTLBuffer!, lodI: MTLBuffer!; var lodR: [(Int,Int)] = []; var bounds: [(V3,V3)] = []
    var treeAll: [MTLBuffer?]; let lock = NSLock(); let work = DispatchQueue(label: "chunks", qos: .userInitiated, attributes: .concurrent); let gate = DispatchSemaphore(value: 3); let frames = DispatchSemaphore(value: 3)
    var dyn: [MTLBuffer] = []; var fi = 0; var radius: Float = 620; var width = 0, heightPx = 0
    var stats = (draws: 0, tris: 0); var gpuMs = 0.0

    init(device: MTLDevice, world: World, progress: ((Float) -> Void)? = nil) throws {
        dev = device; q = device.makeCommandQueue()!; w = world; city = City(world); city.statics()
        mats = Materials(device, q); let lib = try device.makeLibrary(source: shaderSource, options: nil)
        func pipe(_ v: String, _ f: String?, _ fmt: MTLPixelFormat, depth: MTLPixelFormat = .invalid, blend: Bool = false, ms: Int = 1, cut: Bool = false, foliage: Bool = false) throws -> MTLRenderPipelineState { let d = MTLRenderPipelineDescriptor(); d.vertexFunction = lib.makeFunction(name: v); if let f = f { let k = MTLFunctionConstantValues(); var c = cut, l = foliage; k.setConstantValue(&c, type: .bool, index: 0); k.setConstantValue(&l, type: .bool, index: 1); d.fragmentFunction = try lib.makeFunction(name: f, constantValues: k) }; d.rasterSampleCount = ms; d.isAlphaToCoverageEnabled = foliage; if fmt != .invalid { d.colorAttachments[0].pixelFormat = fmt }; d.depthAttachmentPixelFormat = depth
            if blend { let c = d.colorAttachments[0]!; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha }; return try device.makeRenderPipelineState(descriptor: d) }
        let H = MTLPixelFormat.rgba16Float, D = MTLPixelFormat.depth32Float
        let M = Renderer.MS; pS = try pipe("vs","fs",H,depth:D,ms:M); pG = try pipe("vs","fs",H,depth:D,ms:M,cut:true); pI = try pipe("vsi","fs",H,depth:D,ms:M); pTree = try pipe("vsi","fs",H,depth:D,ms:M,foliage:true); pGlow = try pipe("vsi","fs",H,depth:D,blend:true,ms:M); sLeaf = try pipe("vsleaf","fsleaf",.invalid,depth:D); pAO = try pipe("fsq","fao",.rg16Float); pAOB = try pipe("fsq","faob",.rg16Float); sS = try pipe("vss",nil,.invalid,depth:D); sI = try pipe("vssi",nil,.invalid,depth:D); pSky = try pipe("fsq","fsky",H,depth:D,ms:M); pWater = try pipe("vwater","fwater",H,depth:D,ms:M); pPart = try pipe("vpart","fpart",H,depth:D,blend:true,ms:M)
        pBright = try pipe("fsq","fbright",H); pBlur = try pipe("fsq","fblur",H); pComp = try pipe("fsq","fcomp",.bgra8Unorm); pFx = try pipe("fsq","ffxaa",.bgra8Unorm)
        func ds(_ c: MTLCompareFunction, _ wr: Bool) -> MTLDepthStencilState { let d = MTLDepthStencilDescriptor(); d.depthCompareFunction = c; d.isDepthWriteEnabled = wr; return device.makeDepthStencilState(descriptor: d)! }
        dW = ds(.greaterEqual,true); dR = ds(.greaterEqual,false); dN = ds(.always,false); dS = ds(.less,true)
        let sd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: D, width: 2048, height: 2048, mipmapped: false); sd.textureType = .type2DArray; sd.arrayLength = 3; sd.usage = [.renderTarget,.shaderRead]; sd.storageMode = .private; shadowTex = device.makeTexture(descriptor: sd)!
        let md = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: world.M, height: world.M, mipmapped: false); md.storageMode = .managed; maskTex = device.makeTexture(descriptor: md)!; maskTex.replace(region: MTLRegionMake2D(0,0,world.M,world.M), mipmapLevel: 0, withBytes: world.mask, bytesPerRow: world.M*4)
        meshes = ([Models.unitCapsule(),Models.unitSphere(),Models.unitBox(),Models.wheel(),Models.tree(),Models.treeLow(),Models.lamp(),Models.signal(),Models.marker(),Models.torso(),Models.limb(),Models.head(),Models.shoe()]+(0..<specs.count).map { Models.car($0) }).map { GPUMesh(device,$0) }
        land = GPUMesh(device, city.landmarks()); far = GPUMesh(device, city.farTerrain())
        let nc = world.cw*world.chh; chunks = Array(repeating: nil, count: nc); treeAll = Array(repeating: nil, count: nc)
        // low-detail city, built in parallel
        var lods = [Mesh](repeating: Mesh(), count: nc); let lk = NSLock(); var doneN = 0; let c = city
        DispatchQueue.concurrentPerform(iterations: nc) { k in var m = Mesh(); c.terrain(k,&m,step:5); c.lod(k,&m); lk.lock(); lods[k] = m; doneN += 1; let d = doneN; lk.unlock(); if d%40 == 0 { progress?(Float(d)/Float(nc)) } }
        let tv = lods.reduce(0) { $0+$1.v.count }, ti = lods.reduce(0) { $0+$1.i.count }
        lodV = device.makeBuffer(length: tv*MemoryLayout<Vertex>.stride, options: .storageModeShared)!; lodI = device.makeBuffer(length: ti*4, options: .storageModeShared)!
        var ov = 0, oi = 0; let ip = lodI.contents().assumingMemoryBound(to: UInt32.self)
        for (k,m) in lods.enumerated() { m.v.withUnsafeBytes { if let b = $0.baseAddress { memcpy(lodV.contents()+ov*MemoryLayout<Vertex>.stride, b, $0.count) } }; for (z,x) in m.i.enumerated() { ip[oi+z] = x+UInt32(ov) }; lodR.append((oi,m.i.count)); ov += m.v.count; oi += m.i.count
            var lo = V3(repeating: 1e9), hi = V3(repeating: -1e9); for v in m.v { let p = V3(v.x,v.y,v.z); lo = simd_min(lo,p); hi = simd_max(hi,p) }; bounds.append((lo,hi+V3(0,6,0)))
            let t = world.chunkT[k].map { i -> Instance in let p = world.trees[Int(i)]; return Instance(m: translate(V3(p.x,world.height(p),p.y)), tint: V4(0.38,0.48,0.23,1), p: .zero) }; if !t.isEmpty { treeAll[k] = device.makeBuffer(bytes: t, length: t.count*MemoryLayout<Instance>.stride, options: .storageModeShared) } }
        w.onKnock = { [weak self] i in guard let self = self else { return }; self.lock.lock(); defer { self.lock.unlock() }; let p = self.w.poles[i]; guard let c = self.chunks[p.chunk] else { return }; let ids = p.kind == 0 ? c.lampIds : c.signalIds; if let k = ids.firstIndex(of: i), let b = p.kind == 0 ? c.lamps : c.signals { b.contents().assumingMemoryBound(to: Instance.self)[k].m = scale(.zero) } }
        for _ in 0..<3 { dyn.append(device.makeBuffer(length: 3_000_000, options: .storageModeShared)!) }
    }
    func resize(_ W: Int, _ H: Int) { if W == width && H == heightPx { return }; width = W; heightPx = H
        func t(_ f: MTLPixelFormat,_ a: Int,_ b: Int,ms: Int = 1) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: max(1,a), height: max(1,b), mipmapped: false); d.usage = ms > 1 ? .renderTarget : [.renderTarget,.shaderRead]; d.storageMode = ms > 1 && dev.supportsFamily(.apple1) ? .memoryless : .private; if ms > 1 { d.textureType = .type2DMultisample; d.sampleCount = ms }; return dev.makeTexture(descriptor: d)! }
        hdrs = [t(.rgba16Float,W,H),t(.rgba16Float,W,H)]; depths = [t(.depth32Float,W,H),t(.depth32Float,W,H)]; msC = t(.rgba16Float,W,H,ms:Renderer.MS); msD = t(.depth32Float,W,H,ms:Renderer.MS); a0 = t(.rg16Float,W/2,H/2); a1 = t(.rg16Float,W/2,H/2); history = false; ldr = t(.bgra8Unorm,W,H); b0 = t(.rgba16Float,W/4,H/4); b1 = t(.rgba16Float,W/4,H/4) }

    // MARK: streaming
    func upload(_ k: Int) { let d = city.chunk(k); let c = Chunk(); c.ground = GPUMesh(dev,d.ground); c.solid = GPUMesh(dev,d.solid); c.parked = d.parked; c.lo = d.lo; c.hi = d.hi
        func b(_ a: [Instance]) -> MTLBuffer? { a.isEmpty ? nil : dev.makeBuffer(bytes: a, length: a.count*MemoryLayout<Instance>.stride, options: .storageModeShared) }
        c.lamps = b(d.lamps); c.nl = d.lamps.count; c.signals = b(d.signals); c.lampIds = d.lampIds; c.signalIds = d.signalIds; c.ns = d.signals.count; c.trees = b(d.trees); c.nt = d.trees.count
        lock.lock(); chunks[k] = c; building.remove(k); lock.unlock() }
    func chunkDist(_ k: Int, _ p: V2) -> Float { let a = V2(w.x0+Float(k%w.cw)*World.CS, w.z0+Float(k/w.cw)*World.CS); let c = simd_clamp(p,a,a+World.CS); return simd_distance(c,p) }
    func stream(_ p: V2, sync: Bool = false) {
        var need: [(Float,Int)] = []; lock.lock()
        for k in chunks.indices { let d = chunkDist(k,p); if d < radius { if chunks[k] == nil && !building.contains(k) { need.append((d,k)) } } else if d > radius+140 && chunks[k] != nil { chunks[k] = nil } }
        need.sort { $0.0 < $1.0 }; if !sync { need = Array(need.prefix(max(0,4-building.count))) }; for n in need { building.insert(n.1) }; lock.unlock()
        if sync { DispatchQueue.concurrentPerform(iterations: need.count) { upload(need[$0].1) } } else { for n in need { work.async { [self] in gate.wait(); upload(n.1); gate.signal() } } }
    }
    func parkedNear(_ p: V2, _ r: Float) -> [ParkedCar] { lock.lock(); defer { lock.unlock() }; var o: [ParkedCar] = []; for k in chunks.indices { if let c = chunks[k], chunkDist(k,p) < r { o += c.parked } }; return o }

    // MARK: sky & light by time of day
    static func sky(_ hour: Float, _ rain: Float) -> (sun: V3, night: Float, col: V3, zen: V3, hor: V3) {
        let t = (hour-12)/24*2 * .pi; let el: Float = 0.66*cos(t)+0.10; let dir = simd_normalize(V3(-sin(t)*0.95, el, 0.55)); let day = smooth(-0.10,0.22,dir.y); let gold = smooth(-0.12,0.04,dir.y)*(1-smooth(0.08,0.38,dir.y))
        var col = simd_mix(V3(4.6,4.15,3.55),V3(4.6,2.15,0.80),V3(repeating: gold))*smooth(-0.02,0.12,dir.y); var zen = simd_mix(V3(0.010,0.016,0.038),V3(0.20,0.37,0.71),V3(repeating: day)); var hor = simd_mix(V3(0.035,0.040,0.065),V3(0.72,0.82,0.94),V3(repeating: day)); hor = simd_mix(hor,V3(1.05,0.62,0.40),V3(repeating: gold*0.75))
        let grey = V3(0.50,0.54,0.58)*(0.05+0.95*day); zen = simd_mix(zen,grey*0.75,V3(repeating: rain*0.9)); hor = simd_mix(hor,grey*1.05,V3(repeating: rain*0.9)); col *= 1-rain*0.86
        var night = 1-smooth(-0.04,0.16,dir.y); night = max(night, rain*0.25*(1-day)); var s = dir
        if dir.y < 0 { s = simd_normalize(V3(0.35,0.7,-0.45)); col = V3(0.10,0.13,0.21)*smooth(0,0.12,-dir.y)*(1-rain*0.8) }; return (s,night,col,zen,hor) }
    func planes(_ m: M4) -> [V4] { let t = m.transpose; return [t.columns.3+t.columns.0,t.columns.3-t.columns.0,t.columns.3+t.columns.1,t.columns.3-t.columns.1] }
    @inline(__always) func vis(_ pl: [V4], _ lo: V3, _ hi: V3) -> Bool { for p in pl { let v = V3(p.x > 0 ? hi.x : lo.x, p.y > 0 ? hi.y : lo.y, p.z > 0 ? hi.z : lo.z); if p.x*v.x+p.y*v.y+p.z*v.z+p.w < 0 { return false } }; return true }

    func render(_ f: Frame, to target: MTLTexture, drawable: CAMetalDrawable? = nil, wait: Bool = false) {
        frames.wait(); fi = (fi+1)%3; let buf = dyn[fi]; let base = buf.contents(); var off = 0
        func put<T>(_ a: [T]) -> Int { let n = a.count*MemoryLayout<T>.stride; if off+n > buf.length { return -1 }; let o = off; a.withUnsafeBytes { if let b = $0.baseAddress { memcpy(base+o,b,n) } }; off = (off+n+255) & ~255; return o }
        var u = Uniforms(); let S = Renderer.sky(f.hour,f.rain); let asp = Float(width)/Float(heightPx); let proj = perspective(f.fov,asp,0.25); let view = lookAt(f.eye,f.eye+f.look)
        u.vp = proj*view; u.ivp = u.vp.inverse; u.cam = V4(f.eye,f.time); u.sun = V4(S.sun,S.night); let casts: Float = simd_length(S.col) > 0.02 ? 1 : 0; u.sunCol = V4(S.col,casts); u.zen = V4(S.zen,f.hour); u.hor = V4(S.hor,0)
        u.par = V4(f.rain,f.wet,mix(0.00022,0.00085,f.rain),Float(min(8,f.lights.count))); u.map = V4(w.x0,w.z0,1/(w.x1-w.x0),1/(w.z1-w.z0)); u.misc = V4(radius,asp,mix(0.74,2.5,S.night)*mix(1,1.35,f.rain*(1-S.night)),w.height(V2(f.focus.x,f.focus.z)))
        // shadow cascades, each snapped to its own texels so edges don't crawl
        let fl = simd_normalize(V3(f.look.x,0,f.look.z)+V3(1e-4,0,0)); let sv0 = lookAt(S.sun*400,.zero); var svp: [M4] = []
        for (k,R) in Renderer.cascades.enumerated() { let c0 = (k == 0 ? f.focus*0.5+f.eye*0.5 : k == 1 ? f.focus : f.eye)+fl*R*(k == 0 ? 0.55 : 0.72); var ls = sv0*V4(c0,1); let tx = 2*R/2048; ls.x = (ls.x/tx).rounded()*tx; ls.y = (ls.y/tx).rounded()*tx; svp.append(ortho(R,1,800)*translate(V3(-ls.x,-ls.y,-ls.z-400))*sv0) }
        u.svp0 = svp[0]; u.svp1 = svp[1]; u.svp2 = svp[2]; let th = tan(f.fov/2); if simd_distance(prevEye,f.eye) > 12 { history = false }; u.pvp = prevVP; u.ex = V4(th*asp,th,0.25,history ? 1 : 0); prevVP = u.vp; prevEye = f.eye
        flip = 1-flip; let hdr = hdrs[flip], depth = depths[flip], pastC = hdrs[1-flip], pastD = depths[1-flip]; history = true
        withUnsafeMutableBytes(of: &u.l0) { p in for (i,l) in f.lights.prefix(8).enumerated() { memcpy(p.baseAddress!+i*MemoryLayout<Light>.stride,[l],MemoryLayout<Light>.stride) } }
        let uo = put([u]); var io: [(MeshID,Int,Int)] = []; for m in MeshID.allCases where !f.inst[m.rawValue].isEmpty { let o = put(f.inst[m.rawValue]); if o >= 0 { io.append((m,o,f.inst[m.rawValue].count)) } }; let po = f.parts.isEmpty ? -1 : put(f.parts)
        lock.lock(); let cs = chunks; lock.unlock(); let pl = planes(u.vp); var draws = 0, tris = 0; let eye2 = V2(f.eye.x,f.eye.z)
        let cb = q.makeCommandBuffer()!
        func draw(_ e: MTLRenderCommandEncoder,_ m: GPUMesh?,_ n: Int = 1) { guard let m = m, n > 0 else { return }; e.setVertexBuffer(m.vb,offset:0,index:0); e.drawIndexedPrimitives(type:.triangle,indexCount:m.n,indexType:.uint32,indexBuffer:m.ib!,indexBufferOffset:0,instanceCount:n); draws += 1; tris += m.n/3*n }
        if casts > 0 { for k in 0..<3 { let sp = planes(svp[k]); let d = MTLRenderPassDescriptor(); d.depthAttachment.texture = shadowTex; d.depthAttachment.slice = k; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 1; d.depthAttachment.storeAction = .store
            let e = cb.makeRenderCommandEncoder(descriptor: d)!; e.setDepthStencilState(dS); e.setDepthClipMode(.clamp); e.setDepthBias(1.2,slopeScale:1.6,clamp:0.002); e.setVertexBuffer(buf,offset:uo,index:1); var kk = UInt32(k); e.setVertexBytes(&kk,length:4,index:3); e.setRenderPipelineState(sS); for c in cs { if let c = c, vis(sp,c.lo,c.hi) { draw(e,c.solid) } }; draw(e,land)
            e.setRenderPipelineState(sLeaf); e.setFragmentTexture(mats.leaf,index:4); for c in cs { if let c = c, vis(sp,c.lo,c.hi), let t = c.trees { e.setVertexBuffer(t,offset:0,index:2); draw(e,meshes[(k < 2 ? MeshID.tree : .treeLow).rawValue],c.nt) } }
            e.setRenderPipelineState(sI); if k < 2 { for c in cs { if let c = c, vis(sp,c.lo,c.hi) { if let t = c.lamps { e.setVertexBuffer(t,offset:0,index:2); draw(e,meshes[MeshID.lamp.rawValue],c.nl) }; if let t = c.signals { e.setVertexBuffer(t,offset:0,index:2); draw(e,meshes[MeshID.signal.rawValue],c.ns) } } }
                for (m,o,n) in io where m != .marker { e.setVertexBuffer(buf,offset:o,index:2); draw(e,meshes[m.rawValue],n) } }; e.endEncoding() } }
        do { let d = MTLRenderPassDescriptor(); d.colorAttachments[0].texture = msC; d.colorAttachments[0].resolveTexture = hdr; d.colorAttachments[0].loadAction = .dontCare; d.colorAttachments[0].storeAction = .multisampleResolve; d.depthAttachment.texture = msD; d.depthAttachment.resolveTexture = depth; d.depthAttachment.depthResolveFilter = .sample0; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 0; d.depthAttachment.storeAction = .multisampleResolve
            let e = cb.makeRenderCommandEncoder(descriptor: d)!; e.setVertexBuffer(buf,offset:uo,index:1); e.setFragmentBuffer(buf,offset:uo,index:1); e.setFragmentTexture(shadowTex,index:0); e.setFragmentTexture(maskTex,index:1); e.setFragmentTexture(mats.colour,index:2); e.setFragmentTexture(mats.normal,index:3); e.setFragmentTexture(mats.leaf,index:4); e.setFragmentTexture(pastC,index:5); e.setFragmentTexture(pastD,index:6); e.setFragmentTexture(mats.signs,index:7); e.setFragmentBytes(mats.info,length:mats.info.count*16,index:4); e.setDepthStencilState(dW)
            var order: [(Float,Int)] = []; for k in cs.indices { let b = cs[k].map { ($0.lo,$0.hi) } ?? bounds[k]; if vis(pl,b.0,b.1) { order.append((chunkDist(k,eye2),k)) } }; order.sort { $0.0 < $1.0 }
            e.setRenderPipelineState(pI); for (m,o,n) in io where m != .marker { e.setVertexBuffer(buf,offset:o,index:2); draw(e,meshes[m.rawValue],n) }
            e.setRenderPipelineState(pS); for (_,k) in order { if let c = cs[k] { draw(e,c.solid) } }; draw(e,land); e.setRenderPipelineState(pG); for (_,k) in order { if let c = cs[k] { draw(e,c.ground) } }
            e.setVertexBuffer(lodV,offset:0,index:0); for (dd,k) in order where cs[k] == nil && dd < 4200 && lodR[k].1 > 0 { e.drawIndexedPrimitives(type:.triangle,indexCount:lodR[k].1,indexType:.uint32,indexBuffer:lodI,indexBufferOffset:lodR[k].0*4); draws += 1; tris += lodR[k].1/3 }
            draw(e,far); e.setRenderPipelineState(pI)
            for (dd,k) in order where dd < 330 { if let c = cs[k] { if let t = c.lamps { e.setVertexBuffer(t,offset:0,index:2); draw(e,meshes[MeshID.lamp.rawValue],c.nl) }; if let t = c.signals { e.setVertexBuffer(t,offset:0,index:2); draw(e,meshes[MeshID.signal.rawValue],c.ns) } } }
            e.setRenderPipelineState(pTree); for (dd,k) in order { if let c = cs[k] { if let t = c.trees { e.setVertexBuffer(t,offset:0,index:2); draw(e,meshes[(dd < 90 ? MeshID.tree : .treeLow).rawValue],c.nt) } } else if dd < 1600, let t = treeAll[k] { e.setVertexBuffer(t,offset:0,index:2); draw(e,meshes[MeshID.treeLow.rawValue],w.chunkT[k].count) } }
            e.setRenderPipelineState(pWater); e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6); e.setDepthStencilState(dR); e.setRenderPipelineState(pSky); e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
            if let m = io.first(where: { $0.0 == .marker }) { e.setRenderPipelineState(pGlow); e.setVertexBuffer(buf,offset:m.1,index:2); draw(e,meshes[MeshID.marker.rawValue],m.2) }
            if po >= 0 { e.setRenderPipelineState(pPart); e.setVertexBuffer(buf,offset:po,index:0); e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6,instanceCount:f.parts.count) }
            e.endEncoding() }
        func post(_ p: MTLRenderPipelineState,_ dst: MTLTexture,_ src: [MTLTexture],_ dir: V2? = nil) { let d = MTLRenderPassDescriptor(); d.colorAttachments[0].texture = dst; d.colorAttachments[0].loadAction = .dontCare; d.colorAttachments[0].storeAction = .store; let e = cb.makeRenderCommandEncoder(descriptor:d)!; e.setRenderPipelineState(p); for (i,t) in src.enumerated() { e.setFragmentTexture(t,index:i) }; e.setFragmentBuffer(buf,offset:uo,index:1); if var v = dir { e.setFragmentBytes(&v,length:8,index:0) }; e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3); e.endEncoding() }
        post(pAO,a0,[depth]); post(pAOB,a1,[a0],V2(1,0)); post(pAOB,a0,[a1],V2(0,1)); post(pBright,b0,[hdr]); post(pBlur,b1,[b0],V2(1,0)); post(pBlur,b0,[b1],V2(0,1)); post(pBlur,b1,[b0],V2(2.4,0)); post(pBlur,b0,[b1],V2(0,2.4)); post(pComp,ldr,[hdr,b0,a0]); post(pFx,target,[ldr])
        if let d = drawable { cb.present(d) }; let sem = frames; cb.addCompletedHandler { [weak self] b in self?.gpuMs = (b.gpuEndTime-b.gpuStartTime)*1000; sem.signal() }; cb.commit(); stats = (draws,tris); if wait { cb.waitUntilCompleted() }
    }
    func snapshot(_ f: Frame, _ W: Int, _ H: Int) -> CGImage { resize(W,H); let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:W,height:H,mipmapped:false); d.usage = [.renderTarget,.shaderRead]; d.storageMode = .managed; let t = dev.makeTexture(descriptor:d)!; render(f,to:t,wait:true)
        let cb = q.makeCommandBuffer()!; let b = cb.makeBlitCommandEncoder()!; b.synchronize(resource:t); b.endEncoding(); cb.commit(); cb.waitUntilCompleted(); var px = [UInt8](repeating:0,count:W*H*4); t.getBytes(&px,bytesPerRow:W*4,from:MTLRegionMake2D(0,0,W,H),mipmapLevel:0)
        let c = CGContext(data:&px,width:W,height:H,bitsPerComponent:8,bytesPerRow:W*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipFirst.rawValue|CGBitmapInfo.byteOrder32Little.rawValue)!; return c.makeImage()! }
}
func writePNG(_ i: CGImage, _ path: String) { let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath:path) as CFURL,"public.png" as CFString,1,nil)!; CGImageDestinationAddImage(d,i,nil); CGImageDestinationFinalize(d) }
