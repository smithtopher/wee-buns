let shaderSource = """
#include <metal_stdlib>
using namespace metal;
struct Light { float4 pos; float4 dir; float4 col; };
struct U { float4x4 vp; float4x4 svp[3]; float4x4 ivp; float4x4 pvp; float4 cam; float4 sun; float4 sunCol; float4 zen; float4 hor; float4 par; float4 map; float4 misc; float4 ex; Light lights[8]; };
constant bool CUT [[function_constant(0)]];   // terrain: holes for water, needs discard
constant bool FOLIAGE [[function_constant(1)]]; // alpha-tested leaf cards
enum { T_ASPHALT, T_BRICK, T_CONC, T_SLATE, T_PAVE, T_GRASS, T_STONE, T_BARK, T_STUCCO, T_CRACK, T_BRICK2 };
// ex: tan(half fov) x, y, near plane, previous frame valid
// cam.w time | sun.w night | par: rain, wetness, fog density, light count | misc: lod inner radius, aspect, exposure, shake
struct VIn { packed_float3 p; packed_char4 n; packed_uchar4 c; packed_float2 uv; packed_uchar4 e; };
struct Inst { float4x4 m; float4 tint; float4 p; };
struct VO { float4 pos [[position]]; float3 w; float3 n; float3 col; float2 uv; float4 ip; float4 ob; uint mat [[flat]]; uint3 e [[flat]]; };

static float h21(float2 p){ float3 q=fract(p.xyx*float3(.1031,.1030,.0973)); q+=dot(q,q.yzx+33.33); return fract((q.x+q.y)*q.z); }
static float vn(float2 p){ float2 i=floor(p),f=fract(p); f=f*f*(3-2*f); return mix(mix(h21(i),h21(i+float2(1,0)),f.x),mix(h21(i+float2(0,1)),h21(i+1),f.x),f.y); }
static float fbm(float2 p){ float a=.5,s=0; for(int i=0;i<4;i++){ s+=a*vn(p); p=p*2.03+17.1; a*=.5; } return s; }

vertex VO vs(uint id [[vertex_id]], const device VIn* v [[buffer(0)]], constant U& u [[buffer(1)]]) {
  VIn i=v[id]; VO o; o.w=float3(i.p); o.n=float3(char4(i.n).xyz)/127.0; o.col=float3(uchar4(i.c).xyz)/255.0; o.uv=float2(i.uv); uchar4 e=uchar4(i.e); o.mat=e.x; o.e=uint3(e.y,e.z,e.w); o.ip=0; o.ob=0;
  o.pos=u.vp*float4(o.w,1); float b=e.x==11?.006:e.x==12||e.x==16?.004:e.x==13?.002:0; o.pos.z*=1+b; return o; }
vertex VO vsi(uint id [[vertex_id]], uint ii [[instance_id]], const device VIn* v [[buffer(0)]], constant U& u [[buffer(1)]], const device Inst* q [[buffer(2)]]) {
  VIn i=v[id]; Inst t=q[ii]; VO o; uchar4 c=uchar4(i.c), e=uchar4(i.e); float3 p=float3(i.p);
  float4 w=t.m*float4(p,1); if(e.x==22){ float s=sin(u.cam.w*1.3+w.x*.3+w.z*.2)*.05*(1+u.par.x*2)*max(0.0,p.y-2.0)*.4; w.x+=s; w.z+=s*.6; }
  o.w=w.xyz; float3 n=float3(char4(i.n).xyz)/127.0; o.n=normalize((t.m*float4(n/float3(max(1e-6,length_squared(t.m[0].xyz)),max(1e-6,length_squared(t.m[1].xyz)),max(1e-6,length_squared(t.m[2].xyz))),0)).xyz);
  o.col=c.w<10?t.tint.xyz*(e.x==22?float3(c.xyz)/255.0*2:float3(1)):float3(c.xyz)/255.0; o.uv=float2(i.uv); o.mat=e.x; o.e=uint3(e.y,e.z,e.w); o.ip=t.p; o.ob=float4(float3(c.xyz)/255.0,t.tint.w); o.pos=u.vp*w; return o; }
vertex float4 vss(uint id [[vertex_id]], const device VIn* v [[buffer(0)]], constant U& u [[buffer(1)]], constant uint& k [[buffer(3)]]) { return u.svp[k]*float4(float3(v[id].p),1); }
vertex float4 vssi(uint id [[vertex_id]], uint ii [[instance_id]], const device VIn* v [[buffer(0)]], constant U& u [[buffer(1)]], const device Inst* q [[buffer(2)]], constant uint& k [[buffer(3)]]) { return u.svp[k]*(q[ii].m*float4(float3(v[id].p),1)); }
struct SL { float4 pos [[position]]; float2 uv; float leaf; };
vertex SL vsleaf(uint id [[vertex_id]], uint ii [[instance_id]], const device VIn* v [[buffer(0)]], constant U& u [[buffer(1)]], const device Inst* q [[buffer(2)]], constant uint& k [[buffer(3)]]) { SL o; o.pos=u.svp[k]*(q[ii].m*float4(float3(v[id].p),1)); o.uv=float2(v[id].uv); o.leaf=uchar4(v[id].e).x==22; return o; }
fragment void fsleaf(SL i [[stage_in]], texture2d<float> lt [[texture(4)]]) { constexpr sampler s(filter::linear,mip_filter::linear); if(i.leaf>.5&&lt.sample(s,i.uv).a<.4) discard_fragment(); }

static float3 skyc(float3 d, constant U& u, bool clouds) {
  float y=max(d.y,0.0); float3 c=mix(u.hor.xyz,u.zen.xyz,1-pow(1-y,4.2)); float day=1-u.sun.w;
  float s=max(dot(d,u.sun.xyz),0.0); float3 sc=u.sunCol.xyz*.33; float cl=1-u.par.x*.92;
  c+=sc*cl*(pow(s,1800.0)*60+pow(s,90.0)*.45+pow(s,10.0)*.16+pow(s,2.5)*.05*(1-y)); // disc, corona, haze
  if(clouds && d.y>.01){ float2 q=d.xz/(d.y+.16)*1.25+u.cam.w*.0035; float n=fbm(q)+.16*fbm(q*4.7+3.1)-.07; float cov=mix(.50,.20,u.par.x); float a=smoothstep(cov,cov+.26,n)*smoothstep(.01,.20,d.y);
    float2 to=normalize(u.sun.xz-d.xz*.6+1e-4)*.16; float thick=fbm(q+to)+.5*fbm(q+to*2.4); float lit=exp(-max(0.0,thick-.42)*2.4); float edge=1-smoothstep(cov,cov+.34,n);
    float3 cc=mix(u.zen.xyz*.55+u.hor.xyz*.42,u.hor.xyz*.62+sc*1.05,lit); cc+=sc*edge*pow(s,5.0)*1.3*cl; cc=mix(cc,u.hor.xyz*(.52+.4*lit),u.par.x*.8); c=mix(c,cc,a*.92);
    if(u.sun.w>.5){ float3 g3=d*190; float3 g=floor(g3); float h=h21(g.xy+g.z*17.3); float r=length(fract(g3)-.5); c+=step(.9975,h)*smoothstep(.45,.0,r)*(1-a)*(u.sun.w-.5)*1.6*fract(h*4000)*smoothstep(.02,.25,d.y)*(1-u.par.x); } }
  (void)day; return c; }
// What a shiny surface sees: sky above, a rough city skyline around the horizon, ground below.
static float3 envc(float3 R, constant U& u, float rough) {
  float3 sky=mix(u.hor.xyz,u.zen.xyz,1-pow(1-saturate(R.y),3.0)); float s=saturate(dot(R,u.sun.xyz)); sky+=u.sunCol.xyz*.33*pow(s,mix(60.0,4.0,rough))*mix(.6,.1,rough)*(1-u.par.x);
  float az=atan2(R.x,R.z)*9; float h=.10+.16*h21(float2(floor(az),7))+.05*sin(az*.7); float b=.02+.25*rough; float city=1-smoothstep(h-b,h+b,R.y);
  float3 L=u.hor.xyz*.5+u.sunCol.xyz*.10; float3 cc=L*mix(float3(.20,.17,.15),float3(.30,.28,.26),h21(float2(floor(az),3))); cc+=u.sun.w*float3(1,.62,.3)*.05;
  float3 g=L*float3(.17,.165,.16)+u.sun.w*float3(1,.62,.32)*.035; return mix(mix(sky,cc*1.25,city),g,smoothstep(.02+rough*.2,-.06-rough*.2,R.y)); }
struct SO { float4 pos [[position]]; float2 q; };
vertex SO fsq(uint id [[vertex_id]]) { float2 p=float2((id<<1)&2,id&2); SO o; o.pos=float4(p*2-1,0,1); o.q=p*2-1; return o; }
fragment float4 fsky(SO i [[stage_in]], constant U& u [[buffer(1)]]) { float4 a=u.ivp*float4(i.q,1,1); return float4(skyc(normalize(a.xyz/a.w-u.cam.xyz),u,true),1); }

static float shadow(float3 w, float3 n, constant U& u, depth2d_array<float> sm) {
  constexpr sampler s(filter::linear,compare_func::less_equal); const float R[3]={16,62,250};
  for(int k=0;k<3;k++){ float tx=2*R[k]/2048; float4 p=u.svp[k]*float4(w+n*tx*1.9,1); float e=max(abs(p.x),abs(p.y)); if(e>.97||p.z>1||p.z<0) continue;
    float2 t=p.xy*float2(.5,-.5)+.5; float sp=(k==0?1.35:1.0)/2048; float r=0; for(int x=-1;x<=1;x++) for(int y=-1;y<=1;y++) r+=sm.sample_compare(s,t+float2(x,y)*sp,k,p.z-.00007)*(2-abs(x))*(2-abs(y)); r/=16;
    return k==2?mix(r,1.0,smoothstep(.80,.97,e)):r; }
  return 1; }
static float D_G(float nh,float nl,float nv,float r){ float a=max(r*r,.0025),a2=a*a; float d=nh*nh*(a2-1)+1; float k=a*.5; return a2/(3.1416*d*d)/(4*(nl*(1-k)+k)*(nv*(1-k)+k)); }
static float3 envBRDF(float3 f0,float r,float nv){ float4 c0=float4(-1,-.0275,-.572,.022),c1=float4(1,.0425,1.04,-.04); float4 q=r*c0+c1; float a=min(q.x*q.x,exp2(-9.28*nv))*q.x+q.y; float2 ab=float2(-1.04,1.04)*a+q.zw; return f0*ab.x+ab.y; }
struct Tex { float3 c; float2 n; float r; };
static Tex mat(texture2d_array<float> ct, texture2d_array<float> nt, constant float4* mi, int k, float2 m) { constexpr sampler s(filter::linear,mip_filter::linear,address::repeat,max_anisotropy(8)); float2 t=m/mi[k].w; Tex o; o.c=ct.sample(s,t,k).xyz; float4 n=nt.sample(s,t,k); o.n=n.xy*2-1; o.r=n.z; return o; }
static float3 rel(Tex t, constant float4* mi, int k){ return t.c/max(mi[k].xyz,.01); } // detail relative to the scan's average colour
static float4 ssr(float3 w,float3 R,constant U& u,texture2d<float> pc,depth2d<float> pd,float jit) { if(u.ex.w<.5||R.y<-.2) return 0; constexpr sampler s(filter::linear,address::clamp_to_edge); constexpr sampler sn(filter::nearest,address::clamp_to_edge); float t=.35*(1+jit*.5),st=t;
  for(int k=0;k<26;k++){ float4 c=u.pvp*float4(w+R*t,1); if(c.w<.3) break; float2 q=c.xy/c.w; if(any(abs(q)>1)) break; float2 uv=q*float2(.5,-.5)+.5; float d=pd.sample(sn,uv); float z=u.ex.z/max(d,1e-7); float df=c.w-z; if(df>0&&d>0){ if(df<st*1.6+.35){ float2 e=smoothstep(1.0,.75,abs(q)); return float4(min(pc.sample(s,uv).xyz,12.0),e.x*e.y*smoothstep(26.0,14.0,float(k))); } } st=t*.28; t+=st; }
  return 0; }
static float bx(float x,float a,float b,float w){ return smoothstep(a-w,a+w,x)*(1-smoothstep(b-w,b+w,x)); }
static float rect(float2 p,float2 a,float2 b,float2 w){ return bx(p.x,a.x,b.x,w.x)*bx(p.y,a.y,b.y,w.y); }
static float line(float x,float c,float h,float w){ return 1-smoothstep(h-w,h+w,abs(x-c)); }
static int sig(float t,float g){ float p=fmod(t+g*13,26.0); return p<10?0:p<12.5?1:2; }


// A room behind each window, found by intersecting the view ray with a box. Coordinates are metres within the bay.
static float3 room(float2 p,float3 d,float2 sz,float2 id,float seed,float night,constant U& u,bool office,bool shop,int trade,thread float& lit) {
  if(shop){ p.x+=5; sz.x+=10; } float depth=shop?5.0:office?7.0:3.6; float3 k=(select(float3(0),float3(sz,depth),d>0)-float3(p,0))/(d+select(float3(-1e-5),float3(1e-5),d>0)); float t=min(k.x,min(k.y,k.z)); float3 q=float3(p,0)+d*t; float r=h21(id+seed*.37),r2=h21(id*1.7+seed);
  float3 wall=mix(float3(.55,.50,.43),float3(.42,.47,.50),r2); if(r<.25) wall=float3(.50,.36,.30); float3 c;
  if(t==k.y) { c=d.y>0?float3(.62):float3(.26,.19,.13); if(d.y>0&&(office||shop)){ float2 g=fract(q.xz*float2(.45,.55)); c+=step(abs(g.x-.5),.18)*step(abs(g.y-.5),.32)*(office?2.2:1.8)*lit; } }
  else { c=wall*(t==k.z?.92:.75); if(t==k.z||shop){ float2 g=float2((shop&&t!=k.z?q.z:q.x)/sz.x,q.y/sz.y); if(shop) q.x+=q.z*1.3; if(shop){ float sh=step(.12,fract(q.y*1.6)); float2 gi=float2(q.x*7.5,q.y*1.6); float gh=h21(floor(gi)+seed); float3 it=.5+.5*cos(6.28*(gh+float3(0,.3,.6))); it=mix(float3(dot(it,float3(.33))),it,.38)*(.35+.5*fract(gh*17)); float2 fi=fract(gi); float item=step(.10,fi.x)*step(fi.y,.45+.45*fract(gh*31)); c=mix(float3(.30,.25,.20),mix(float3(.10,.085,.07),it,item),sh*step(g.y,.72));
      if(trade==1){ float x=q.x*9; float ch=h21(float2(floor(x),floor(q.y*.9)+seed)); float3 gc=.5+.5*cos(6.28*(ch+float3(0,.3,.6))); gc=mix(float3(dot(gc,float3(.33))),gc,.45)*(.25+.6*fract(ch*13)); float ry=fract(q.y*.72+.1); float hang=step(.18+.25*fract(ch*7),ry)*step(ry,.86)*step(.10,fract(x)); c=mix(wall*1.15,gc,hang); c=mix(c,float3(.5),line(ry,.885,.012,.004)); }
      if(trade==2){ c=mix(float3(.10,.17,.15),float3(.32,.15,.09),r2)*(.8+.3*step(.04,fract(q.x*1.4))); c=mix(c,float3(.045),rect(float2(fract(q.x*.32),g.y),float2(.2,.50),float2(.8,.74),float2(.004))); c+=rect(float2(fract(q.x*.32),fract(g.y*22)),float2(.27,.3),float2(.70,.6),float2(.01))*step(.53,g.y)*step(g.y,.71)*.35; c=mix(c,float3(.26,.15,.08)*(.8+.3*step(.06,fract(q.x*2.2))),step(g.y,.31)); c+=float3(1,.72,.38)*6*lit*smoothstep(.16,.05,length(float2(fract(q.x*.9)-.5,(g.y-.86)*2.2))); }
      if(trade==3){ float2 l=float2(q.x*4.2,q.y*2.1); float lh=h21(floor(l)+seed); float2 lf=fract(l)-float2(.5,.34); float loaf=smoothstep(.02,-.02,length(lf*float2(1,1.35))-.33-.1*lh); float3 lc=mix(float3(.62,.36,.13),float3(.78,.56,.28),lh); lc=mix(lc,lh<.5?float3(.55,.10,.07):float3(.22,.38,.10),step(.7,r2)); c=mix(float3(.34,.24,.15)*(.5+.5*step(.10,fract(l.y))),lc*(.7+.5*lf.y+.3),loaf*step(g.y,.72)); } } else { float2 a=abs(g-float2(.3+.4*r2,.62)); c=mix(c,float3(.20,.24,.28)*(.6+r),step(a.x,.14)*step(a.y,.11)); c=mix(c,float3(.16,.12,.10),step(g.y,.30)*step(abs(g.x-.5+.3*(r-.5)),.30)); } } }
  float day=.055*(1-.8*night); float fall=1/(1+q.z*q.z*.35); float3 lamp=mix(float3(1,.70,.40),float3(.92,.96,1),office||shop?.75:step(.8,r2)); return c*((u.hor.xyz+u.sunCol.xyz*.08)*day*fall*5.5+lamp*lit*(.75+.35*(1-q.z/depth))); }

fragment float4 fs(VO i [[stage_in]], constant U& u [[buffer(1)]], constant float4* mi [[buffer(4)]], depth2d_array<float> sm [[texture(0)]], texture2d<float> mk [[texture(1)]], texture2d_array<float> ct [[texture(2)]], texture2d_array<float> nt [[texture(3)]], texture2d<float> lt [[texture(4)]], texture2d<float> pc [[texture(5)]], depth2d<float> pd [[texture(6)]], texture2d<float> sg [[texture(7)]]) {
  constexpr sampler ls(filter::linear,address::clamp_to_edge); constexpr sampler lm(filter::linear,mip_filter::linear);
  float3 V=u.cam.xyz-i.w; float dist=length(V); V/=dist; float3 ng=normalize(i.n); uint m=i.mat; if(dot(ng,V)<0&&m!=22) ng=-ng; float3 n=ng;
  float3 a=pow(max(i.col,0.0),1.9); float rough=.85,f0=.04,metal=0,cov=1,coat=0,wetk=0; float3 em=0,glass=0; float gmask=0; float night=u.sun.w,wet=u.par.y; float ao=1,up=0,trans=0; float seed=float(i.e.x);
  float2 gx=i.w.xz; float jit=fract(52.9829189*fract(dot(i.pos.xy,float2(.06711056,.00583715))));
  if(m>=1&&m<=8) { // facades
    float2 uv=i.uv; float nb=float(i.e.z>>2),lv=float(i.e.y); if(m==8&&lv>0){ float tiers=max(1.0,round(lv/3.6)); uv.y*=tiers/lv; lv=tiers; } float2 w=max(fwidth(uv),1e-4),f=fract(uv),id=floor(uv); float fade=smoothstep(.35,1.1,max(w.x,w.y)); bool blank=(i.e.z&1)||uv.y>lv||uv.y<0; bool front=(i.e.z&2);
    float3 T=normalize(cross(float3(0,1,0),i.n)+1e-5); float2 q=float2(dot(i.w,T),i.w.y); bool brick=(m<=3||m==5||m==8)&&i.col.x>i.col.z*1.35;
    float2 dq=float2(length(float2(dfdx(q.x),dfdy(q.x))),length(float2(dfdx(q.y),dfdy(q.y)))),du=float2(length(float2(dfdx(uv.x),dfdy(uv.x))),length(float2(dfdx(uv.y),dfdy(uv.y)))); float2 sc=clamp(dq/max(du,1e-6),float2(.8,1.5),float2(8,6));
    int tk=brick?(fract(seed*.37)<.45?T_BRICK2:T_BRICK):(m==6||m==8)?T_STONE:(m==5||m==7||m==4)?T_CONC:T_STUCCO; if(tk==T_BRICK2&&m==5) tk=T_BRICK; Tex tx=mat(ct,nt,mi,tk,float2(q.x,-q.y));
    float macro=vn(q*float2(.23,.35)+seed)*.55+vn(q*1.3+seed*3)*.25+vn(float2(q.x*2.2,q.y*.22)+seed)*.20; float3 base=a;
    if(brick){ base=mix(mi[tk].xyz,a,.55); base=mix(float3(dot(base,float3(.3,.59,.11))),base,.80)*.92; a=base*mix(float3(1),rel(tx,mi,tk),.95); } else a*=mix(float3(1),rel(tx,mi,tk),(m==6||m==8)?.60:.8)*(m==8?.80:1.0);
    a*=m==6?.86+.24*macro:.72+.50*macro; float2 bn=tx.n*(m==7?.3:1.0)*(brick?1.15:.9); rough=mix(.80,1.0,tx.r);
    a*=1-.30*smoothstep(1.0,.0,q.y-u.misc.w+.2*vn(q*3)); // splash-back grime at street level
    if(m==7){ float c=sin(q.x*21.0); float cf=1-smoothstep(.08,.3,fwidth(q.x)*3); bn.x+=.55*cos(q.x*21.0)*cf; a*=1+.06*c*cf; metal=.25; rough=.55; blank=true; if(front&&uv.y>0&&uv.y<.95&&fmod(id.x+seed,3.0)<1){ float d=rect(f,float2(.12,-1),float2(.88,.86),w); a=mix(a,float3(.16,.19,.22),d); bn=mix(bn,float2(0,.5*cos(q.y*30))*cf,d); } }
    float2 A,B; float open=0; bool redb=brick&&(m==2||m==3||m==8); float3 dress=float3(.44,.39,.31)*(.8+.35*macro);
    float ex=nb>0&&nb<63?min(uv.x,nb-uv.x)*sc.x:9; bool fancy=fract(seed*.29)<.62; // dressed corners and bands on brick, joints on ashlar
    if((redb&&fancy)||m==6){ float hf=(m==6?.42:.30); float alt=step(.5,fract(q.y/(hf*2))); float qn=(1-smoothstep(-.01,.01,ex-mix(.30,.52,alt)))*(1-fade); float band=uv.y>.6?line(fract(uv.y+.5),.5,.075/sc.y,w.y)*(1-fade)*step(uv.y,lv+.3):0; float dq2=max(qn,band); if(m!=6) a=mix(a,dress,dq2); a*=1-.4*qn*line(fract(q.y/hf),.5,.015,fwidth(q.y/hf)); bn=mix(bn,bn*.4,dq2); a*=1-.35*(1-fade)*(uv.y>.6?bx(fract(uv.y+.5),.5-.16/sc.y,.5-.075/sc.y,w.y):0);
      if(m==6&&uv.y<1&&lv>1.5){ float jy=fract(q.y/.62),jx=fract(q.x/1.3+.5*step(.5,fract(q.y/1.24))); float jo=max(line(jy,.5,.035,fwidth(q.y/.62)),line(jx,.5,.016,max(fwidth(q.x/1.3),.001)))*(1-fade)*(1-smoothstep(25.0,70.0,dist)); a*=1-.45*jo; bn.y+=.5*jo*sign(jy-.5); } }
    if(!blank){
      if(m==4){ A=float2(.05,.10); B=float2(.95,.93); } else if(m==5){ A=float2(.16,.16); B=float2(.84,.84); } else if(m==6){ A=float2(.27,.14); B=float2(.73,.84); } else if(m==8){ A=float2(.31,.17); B=float2(.69,.86); } else { A=float2(.27,.27); B=float2(.73,.80); }
      bool shop=(m==3)&&id.y==0&&front,office=m==4; bool gd=(m==1||m==2)&&id.y==0&&front&&(fmod(id.x+seed,2.0)<1); float un=0,ul=0,uw=3; int trade=0,name=0; if(m==3){ float units=max(1.0,round(nb/3)); uw=nb>0?nb/units:3; un=floor(uv.x/uw); ul=1-fract(uv.x/uw); name=int(h21(float2(seed*1.7+3,un*7.3+3))*55.99); trade=name/14; } bool sdoor=shop&&abs(id.x+.5-(un+.5)*uw)<=.51; if(shop){ A=float2(.05,sdoor?.0:.13); B=float2(.95,.70); if(sdoor){ A.x=.24; B.x=.76; } }
      // arched heads: 1 semicircular, 2 Gothic
      int ar=m==8?2:(m==6&&(lv<2.5||id.y==0))?1:(m==2&&redb&&fract(seed*.47)<.38&&id.y>=lv-1.5)?1:0; float hwA=(B.x-A.x)*.5*sc.x,ys=B.y-hwA*(ar==2?1.732:1)/sc.y; if(ys<A.y+.1) ar=0;
      bool door=gd&&m==1; if(door){ A=float2(.30,.0); B=float2(.72,.80); }
      // the frame sits back from the wall face, so shift the lookup along the view ray
      float3 dv=float3(-dot(-V,T),-V.y,max(.05,dot(V,ng))); float rec=(m==4?.07:shop?.16:m==6?.22:.13)*(1-fade); float2 g=f+dv.xy/dv.z*rec/sc; float rf=rect(f,A,B,w); float ringm=0;
      auto head=[&](float2 p,float in){ if(ar==0) return 1.0f; float2 e=float2(abs(p.x-.5)*sc.x,(p.y-ys)*sc.y); if(e.y<0) return 1.0f; float d=ar==1?length(e)-(hwA-in):length(e+float2(hwA,0))-(2*hwA-in); float aa=max(dq.x,dq.y); return 1-smoothstep(-aa,aa,d); };
      if(ar>0){ float o=rect(f,A-float2(.19/sc.x,.0),B+float2(.19,.19)/sc,w)*head(f,-.19); ringm=o*(1-rf*head(f,0)); rf*=head(f,0); } float2 mg=float2(.055,.055)/sc;
      float rin=rect(g,A,B,w)*head(g,0); float jamb=rf*(1-rin); float ri=rect(g,A+mg,B-mg,w)*head(g,.055); if(ar>0){ a=mix(a,m==6?a*1.10:dress,ringm*(1-fade)); bn=mix(bn,float2(0),ringm*.6); }
      if(door){ float3 dc=.5+.5*cos(6.28*(h21(float2(seed,3))+float3(0,.33,.67))); dc=mix(pow(dc*.42,1.4),float3(.02),step(.55,h21(float2(seed,9)))); dc=mix(float3(dot(dc,float3(.3,.59,.11))),dc,.55); float2 p1=float2(.36,.07),p2=float2(.66,.30),p3=float2(.36,.36),p4=float2(.66,.60); float2 e=.012; float pan=rect(g,p1,p2,w)-rect(g,p1+e,p2-e,w)+rect(g,p3,p4,w)-rect(g,p3+e,p4-e,w); dc*=1-.45*pan; float fan=smoothstep(.65-w.y,.65+w.y,g.y); float frame=line(g.y,.64,.018,w.y); dc=mix(dc,float3(.75),frame);
        float knob=smoothstep(.035,.02,length((g-float2(.645,.33))*sc)); a=mix(a,float3(.74,.72,.68),rect(f,A-float2(.045,0),B+float2(.045,.045),w)*(1-fade)); a=mix(a,mix(dc,float3(.70),1-ri),rin); a=mix(a,float3(.7,.55,.25),knob*rin); rough=mix(rough,.35,rin); bn=mix(bn,float2(0),rf); open=fan*ri*(1-frame); }
      else {
        float2 bw=float2(.028,.030)/sc; float bars=0; if(m==1||m==2||(m==3&&!shop)) bars=max(line(g.y,mix(A.y,B.y,.52),bw.y,w.y),(fract(seed*.61)<.4?line(g.x,(A.x+B.x)*.5,bw.x*.5,w.x):0)); if(m==5) bars=line(g.x,.5,bw.x,w.x); if(office) bars=line(g.y,.34,bw.y,w.y); if(m==6) bars=max(line(g.x,.5,bw.x*.8,w.x),line(g.y,.60,bw.y,w.y)); if(shop) bars=sdoor?max(line(g.x,.5,bw.x,w.x),line(g.y,.24,bw.y*3,w.y)*.0+step(g.y,.07)):line(g.x,.5,bw.x*.8,w.x)*step(.5,h21(float2(id.x,seed))); if(m==8) bars=max(line(g.x,.5,.05/sc.x,w.x),max(line(g.y,ys,.045/sc.y,w.y),line(abs(g.x-.5)*sc.x+max(0.0,(g.y-ys)*sc.y)*.8,hwA*.5,.03,dq.x+dq.y)*step(ys,g.y)));
        float avg=(B.x-A.x)*(B.y-A.y); open=mix(ri*(1-bars),avg*.80,fade); float frm=mix(rin*(1-ri*(1-bars)),avg*.20,fade); float3 fc=(m==4||m==5)?float3(.055,.06,.065):float3(.72,.71,.68); if(m==6) fc=float3(.30,.28,.25); if(shop) fc=mix(float3(.05),float3(.45,.42,.38),step(.5,h21(float2(seed,5))));
        if(m<=3&&!shop&&ar==0){ float2 e=float2(.05,.05); float sill=rect(f,float2(A.x-e.x,A.y-.055),float2(B.x+e.x,A.y),w)+rect(f,float2(A.x-.05,B.y),float2(B.x+.05,B.y+.075),w); sill*=(1-fade)*.95; a=mix(a,float3(.46,.42,.36)*(.75+.4*macro),sill); bn=mix(bn,float2(0),sill*.8); a*=1-.35*(1-fade)*rect(f,float2(A.x-.04,A.y-.11),float2(B.x+.04,A.y-.055),w+.012); }
        a=mix(a,fc,saturate(frm)); a=mix(a,base*.62,jamb*(1-fade)); ao*=1-.55*jamb*(1-fade); bn=mix(bn,float2(0),rf); rough=mix(rough,.45,frm);
        if(shop){ float fs=rect(f,float2(-1,.745),float2(2,.935),w); float hh=h21(float2(seed,un)); float3 scol=.5+.5*cos(6.28*(hh+float3(0,.33,.67))); scol=mix(float3(dot(scol,float3(.33))),scol,.55); scol=mix(pow(scol*.34+.02,1.3),float3(.018,.02,.024),step(.62,h21(float2(seed+4,un)))); // painted fascia with the shop's name
          float W=uw*sc.x,ch=min(.80*.19*sc.y,W*.90/8); float2 su=float2((ul-.5)*W/(8*ch)+.5,.5-(f.y-.84)*sc.y/ch); constexpr sampler ss(filter::linear,mip_filter::linear,address::clamp_to_edge); float st=0; if(all(su>.004)&&all(su<.996)) st=sg.sample(ss,(float2(float(name%2),float(name/2))+su)*float2(.5,.03125),level(clamp(log2(max(dq.x,dq.y)*64/ch),0.0,5.0))).x; float ue=min(ul,1-ul)*W; scol*=1-.6*(1-smoothstep(.03,.05,ue)); float3 tcol=mix(float3(.80,.76,.66),float3(.75,.55,.18),step(.6,fract(hh*9)));
          a=mix(a,mix(scol,tcol,st),fs); em+=fs*mix(scol*.25,tcol*.7,st)*night*.8; bn=mix(bn,float2(0),fs); rough=mix(rough,.4,fs); float cor=line(f.y,.945,.016,w.y); a=mix(a,scol*.7+.02,cor); ao*=1-.45*rect(f,float2(-1,.66),float2(2,.745),w+.02); } }
      if(open>.01){ float rh=h21(id+seed*.37); float lit=step(office?.62:shop?.12:.60,h21(id*1.7+seed))*(shop?max(night,.30):office?max(night,.10):night); float3 dr=normalize(dv); dr.z=max(dr.z,.08); float2 pm=saturate(g)*sc; float3 in=fade<.95?room(pm,dr,sc,id,seed,night,u,office,shop,trade,lit):float3(.03); in=mix(in,float3(.035,.038,.04)*(u.hor.xyz*.8+.05)+float3(1,.72,.42)*lit*.45,fade);
        if(!office&&!shop&&!door){ float cur=0; float cw=.10+.13*rh; float cx=(g.x-A.x)/(B.x-A.x); if(rh>.35) cur=step(min(cx,1-cx),cw); float bl=(rh<.35||rh>.86)?step(mix(A.y,B.y,1-.55*h21(id+seed*.9)),g.y):0; float3 cc=mix(float3(.55,.52,.46),float3(.35,.30,.30),h21(id+seed+2)); cc*=.72+.28*sin(cx*90)*(1-fade); in=mix(in,cc*((u.hor.xyz+u.sunCol.xyz*.12)*.20*(1-.8*night)+float3(1,.74,.45)*lit*.55),max(cur,bl)*(1-fade*.6)); }
        if(m==8){ float2 l=float2(g.x*sc.x,g.y*sc.y)*float2(4.2,3.1); float h=h21(floor(l+float2(.5*fmod(floor(l.y),2.0),0))+seed); float3 sgc=pow(.5+.5*cos(6.28*(floor(h*5)/5+float3(0,.33,.67))),1.6); sgc=mix(float3(dot(sgc,float3(.3,.59,.11))),sgc,.62)*float3(.85,.70,.62); float ld=smoothstep(.0,.10,abs(fract(l.y)-.5)*-1+.5); in=mix(float3(.02),sgc,ld*(1-fade)+fade*.3)*(.05*(u.hor.xyz+.1)+step(.45,h21(float2(seed,floor(id.x/4))))*night*float3(1,.78,.5)*.55); }
        gmask=open; glass=in; } }
    n=normalize(ng+(T*bn.x+float3(0,1,0)*bn.y)*(1-smoothstep(40.0,140.0,dist))); ao*=.80+.20*smoothstep(-.1,.4,uv.y); a*=1-.18*wet; rough*=1-.25*wet; }
  else if(m==9) { Tex t=mat(ct,nt,mi,T_SLATE,i.uv); a*=rel(t,mi,T_SLATE)*(.72+.45*vn(i.uv*.55+seed)); rough=mix(t.r,.35,wet*.7); float3 T=normalize(cross(float3(0,1,0),ng)+1e-4),Bt=cross(ng,T); n=normalize(ng+(T*t.n.x+Bt*t.n.y)*.8); float moss=smoothstep(.62,.80,vn(i.uv*.9+seed*2)); a=mix(a,float3(.055,.065,.03),moss*.35); }
  else if(m==10) { Tex t=mat(ct,nt,mi,T_CRACK,gx); a=a*rel(t,mi,T_CRACK)*(.7+.5*vn(gx*.3)); rough=t.r; float pd2=smoothstep(.60,.72,vn(gx*.22+seed)); a*=1-.35*pd2; rough=mix(rough,.12,pd2*wet); n=normalize(ng+float3(t.n.x,0,-t.n.y)*.5); }
  else if(m==11) { // carriageway with UK markings
    float x=i.uv.x,v=i.uv.y,hw=float(i.e.x)*.1; uint cl=i.e.z; float lanes=float(i.e.y&15); bool one=i.e.y&16,side=i.e.y&32; float wx=max(fwidth(x),.004); float2 q=gx;
    Tex t0=mat(ct,nt,mi,T_ASPHALT,q),t1=mat(ct,nt,mi,T_ASPHALT,float2(q.y,-q.x)*.31+3.7),t2=mat(ct,nt,mi,T_CRACK,q+7.3); float3 det=rel(t0,mi,T_ASPHALT)*mix(float3(1),rel(t1,mi,T_ASPHALT),.8); float old=smoothstep(.52,.62,vn(q*.045+11)+.12*(vn(q*.6)-.5)); det=mix(det,rel(t2,mi,T_CRACK),old*.85);
    float tone=mix(.062,.088,vn(q*.06+5)); tone*=.90+.2*vn(q*.6); a=tone*float3(1,.985,.955)*det; if(cl==7) a*=1.3; float lw=2*hw/max(1.0,lanes); float2 nn=mix(t0.n,t2.n,old); rough=mix(.93,.80,t0.r*.4);
    float tr=0; if(cl<=6){ float lx=fract((x+hw)/lw)-.5; tr=exp(-pow((abs(lx)*lw-.78)*2.4,2.0)); a*=1-.16*tr; rough-=.07*tr; a*=1-.14*exp(-pow(lx*lw*2.6,2.0)); } // polished wheel tracks, oil line
    float patch=smoothstep(.70,.705,vn(floor(q*.0)+q*.11+40)); float2 pg=fract(float2(v/23,x/3.1)); float cut=step(.80,h21(floor(float2(v/23,x/3.1))+floor(hw*7)))*step(.12,pg.x)*step(pg.x,.42)*step(.12,pg.y)*step(pg.y,.88); a*=1-.26*cut*(1-patch*.5); // utility trench repairs
    a*=1-.35*smoothstep(hw-.55,hw-.05,abs(x))*(.5+.7*vn(q*1.7)); // gutter dirt
    float far=1-smoothstep(120.0,420.0,dist); float mc=h21(float2(floor(v/31),floor(hw*31))); if(cl<=6&&mc>.45){ float2 d=float2(fract(v/31)*31-15.5,x-lw*(.5-step(.7,mc))); float r=length(d); float in=1-smoothstep(.31,.31+max(wx,.006),r); a=mix(a,float3(.05)*(.7+.6*step(.5,fract((d.x+d.y)*9))*step(.5,fract((d.x-d.y)*9))),in*far); a*=1-.45*far*(smoothstep(.29,.31,r)*(1-smoothstep(.34,.36+wx,r))); rough=mix(rough,.42,in); metal=in*.7; }
    float mk0=i.col.x*far; float mkk=0,yl=0; float dash=step(fract(v/6),.5); if(cl<=6&&hw>2.4){
      if(!one){ if(lanes<=3) mkk+=line(x,0,.055,wx)*(cl<=4?step(fract(v/6),.66):dash); else mkk+=line(x,0,.06,wx)+line(x,.24,.05,wx); }
      if(lanes>1.5){ float p=x+hw; float k=round(p/lw); if(k>.5&&k<lanes-.5&&!(!one&&abs(k*lw-hw)<.4)) mkk+=line(p,k*lw,.05,wx)*step(fract(v/(cl<=1?9:6)),.36); }
      if(cl<=1) mkk+=line(abs(x),hw-.45,.07,wx); else if(cl<=4&&side) yl+=line(abs(x),hw-.25,.045,wx)+line(abs(x),hw-.42,.045,wx); }
    float wear=smoothstep(.18,.55,vn(q*2.1)*.6+vn(q*9.0)*.4+.12)*(1-.35*tr); float gr=saturate(dot(det,float3(.33))); a=mix(a,float3(.60,.595,.57)*mix(.7,1.0,gr),saturate(mkk*mk0)*wear*.92); a=mix(a,float3(.62,.40,.05)*mix(.7,1.0,gr),saturate(yl*mk0)*wear*.92); rough=mix(rough,.62,saturate((mkk+yl)*mk0)*wear);
    n=normalize(ng+float3(nn.x,0,-nn.y)*.65*(1-smoothstep(15.0,60.0,dist))); up=1; wetk=1; }
  else if(m==12) { float x=abs(i.uv.x),hw=float(i.e.x)*.1-2.3; bool plain=i.uv.x==0; float2 q=plain?gx:i.uv.xy; Tex t=mat(ct,nt,mi,T_PAVE,q); float mac=vn(gx*.5)*.6+vn(gx*2.3)*.4; a=float3(.215,.205,.19)*rel(t,mi,T_PAVE)*(.72+.5*mac); float gum=step(.965,h21(floor(gx*3.1)))*smoothstep(.16,.10,length(fract(gx*3.1)-.5)); a=mix(a,float3(.07),gum*.6); a*=1-.25*smoothstep(.62,.8,vn(gx*.9+20)); rough=t.r;
    float w1=max(fwidth(x),.01); float k=bx(x,hw-.1,hw+.17,w1); if(!plain){ float jn=step(fract(i.uv.y/.915),.014); a=mix(a,float3(.30,.295,.28)*(.75+.4*vn(gx*4))*(1-.5*jn*(1-smoothstep(12.0,40.0,dist))),k); a*=1-.5*bx(x,hw-.16,hw-.06,w1); }
    n=normalize(ng+float3(t.n.x,0,-t.n.y)*.7*(1-k)*(1-smoothstep(15.0,50.0,dist))); up=1; wetk=.7; }
  else if(m==13) { Tex t=mat(ct,nt,mi,i.e.z==8?T_PAVE:T_CRACK,gx); a=float3(.17,.155,.135)*rel(t,mi,i.e.z==8?T_PAVE:T_CRACK)*(.75+.5*vn(gx*.7)); rough=t.r; n=normalize(ng+float3(t.n.x,0,-t.n.y)*.6); up=1; wetk=.7; }
  else if(m==14||m==15) { float2 t=(gx-u.map.xy)*u.map.zw; bool in=all(t>0)&&all(t<1); if(CUT){ if(m==15&&all(t>.004)&&all(t<.996)) discard_fragment(); }
    float2 q=gx; float d1=vn(q*.21),d2=vn(q*2.7),d3=vn(q*.043+9); Tex tg=mat(ct,nt,mi,T_GRASS,q),tg2=mat(ct,nt,mi,T_GRASS,float2(q.y,-q.x)*.23+1.3); float3 gd=mix(float3(1),rel(tg,mi,T_GRASS),1-smoothstep(30.0,120.0,dist))*mix(float3(1),rel(tg2,mi,T_GRASS),.6);
    float pvd=0; float3 gr=mix(float3(.040,.068,.016),float3(.078,.092,.028),saturate(d1*.6+d3*.6))*(.8+.35*d2)*gd; float2 nn=tg.n*.9; rough=.92;
    if(in&&m==14){ float4 k=mk.sample(ls,t); if(CUT&&k.x>.5) discard_fragment(); float e=(d2-.5)*.35; Tex tp=mat(ct,nt,mi,T_CRACK,q+2.1),tc=mat(ct,nt,mi,T_CONC,q); float3 yard=float3(.120,.112,.10)*rel(tc,mi,T_CONC)*(.8+.4*d1); float3 hard=float3(.092,.09,.087)*rel(tp,mi,T_CRACK)*(.8+.4*d1); float g0=smoothstep(.45,.62,d1+(d2-.5)*.3); a=mix(yard,gr*1.05,g0); float hk=smoothstep(.45,.55,k.z+e*.2); a=mix(a,hard,hk); pvd=hk; float g1=smoothstep(.40,.60,k.y+e); a=mix(a,gr,g1); a=mix(a,gr*.62,k.w); nn=mix(mix(tp.n,tg.n,g0*(1-hk)),tg.n,g1); }
    else { nn=0; if(i.w.y<.2){ a=float3(.02,.035,.045); rough=.2; } else { float hh=smoothstep(140.0,330.0,i.w.y); a=mix(gr*1.1,mix(float3(.085,.07,.04),float3(.07,.085,.035),d1),hh); float2 c=floor((q+18*vn(q*.02))/140); a*=.7+.5*h21(c)*(1-hh); float hedge=smoothstep(.93,.97,max(abs(fract(q.x/140)-.5),abs(fract(q.y/140)-.5))*2); a*=1-.5*hedge*(1-hh); a*=.8+.3*vn(q*.02); } }
    n=normalize(ng+float3(nn.x,0,-nn.y)*(1-smoothstep(10.0,45.0,dist))); up=1; wetk=.35+pvd*.6; }
  else if(m==16) { float x=abs(i.uv.x); a=float3(.10,.088,.078)*(.5+.9*vn(gx*9))*(.7+.6*h21(floor(gx*16))); float sl=step(fract(i.uv.y/.65),.38)*step(x,1.30); a=mix(a,float3(.17,.16,.145)*(.8+.3*vn(gx*5)),sl); float r=line(x,.75,.040,fwidth(x)); a=mix(a,float3(.5,.47,.44),r); metal=r; rough=mix(.95,.25,r); }
  else if(m==17) { rough=.42; metal=.12; coat=1; float gap=0; if(i.e.y==1){ float z=i.uv.x,y=i.uv.y; float wz=max(fwidth(z),.004),wy=max(fwidth(y),.004); float z0=-float(i.e.x)*.01; float in=step(.30,y)*step(y,float(i.e.z)*.01); gap=(line(z,z0,.004,wz)+line(z,z0+1.08,.004,wz)+line(z,z0+1.98,.004,wz))*in+line(y,.30,.004,wy)*step(z0,z)*step(z,z0+1.98); float hd=bx(z,z0+.84,z0+.99,wz)*bx(y,float(i.e.z)*.01-.12,float(i.e.z)*.01-.085,wy); a=mix(a,a*.35+.03,hd); a*=1-.20*smoothstep(.62,.25,y); rough=mix(rough,.7,.6*smoothstep(.55,.22,y)); coat*=1-.7*smoothstep(.50,.22,y); } a*=1-.75*saturate(gap);
    if(i.e.y==1){ float x=i.ob.x,y=i.uv.y,ly=i.ob.w; float wx=max(fwidth(x),.004),wy=max(fwidth(y),.004); float2 ww=float2(wx,wy); float fr=step(i.ob.y,.62)*step(i.ob.y,i.ob.z),rr=step(i.ob.z,.50)*step(i.ob.z,i.ob.y);
      if(fr>0){ float sk=(x-.72)*.10; float l=rect(float2(x,y-sk),float2(.52,ly-.065),float2(.93,ly+.045),ww*float2(1,1)); float gr=rect(float2(x,y),float2(-1,ly-.075),float2(.44,ly+.015),ww); float lo=rect(float2(x,y),float2(-1,.235),float2(.66,.335),ww); float fog=smoothstep(.055,.045,length(float2((x-.80)*.85,y-.30)));
        float sl=step(.35,fract(y*42)); a=mix(a,float3(.012)*(1+2*sl),max(gr,lo)); rough=mix(rough,.5,max(gr,lo)); a=mix(a,float3(.25),fog); a=mix(a,float3(.30),line(length(float2(x*1.5,(y-ly+.03)*9)),.30,.05,wx*3)*gr);
        float2 c1=float2((x-.64)*.9,y-sk-ly+.01),c2=float2((x-.80)*.9,y-sk-ly+.01); float r1=min(length(c1),length(c2)); float bulb=smoothstep(.042,.032,r1); a=mix(a,mix(float3(.10,.105,.11),float3(.62),bulb),l); rough=mix(rough,.12,l); em+=l*float3(1,.96,.88)*(bulb*(.12+i.ip.y*9)+i.ip.y*.9); em+=fog*i.ip.y*float3(1,.95,.85)*.8; }
      if(rr>0){ float l=rect(float2(x,y),float2(.56,ly-.055),float2(1.2,ly+.055),ww); float rv=rect(float2(x,y),float2(.56,ly-.055),float2(.66,ly+.055),ww); float lo=rect(float2(x,y),float2(-1,.0),float2(.80,.31),ww); a=mix(a,float3(.014),lo); float rib=.7+.3*step(.4,fract(x*26)); a=mix(a,mix(float3(.28,.008,.008)*rib,float3(.45),rv),l); rough=mix(rough,.18,l); em+=l*(1-rv)*float3(1,.025,.012)*(.02+i.ip.y*.7+i.ip.x*4.5)*rib; } } }
  else if(m==18) { a=float3(.012,.014,.016); rough=.04; coat=1; }
  else if(m==19) { float2 g=fract(i.uv*float2(2,1)); em=i.col*(.10+i.ip.y*7)*(.6+.6*smoothstep(.5,.1,length(g-.5))); a=float3(.55); coat=1; rough=.2; }
  else if(m==20) { em=float3(1,.03,.015)*(.03+i.ip.y*.6+i.ip.x*4.5); a=float3(.30,.012,.012); coat=1; rough=.25; }
  else if(m==21) { float b=step(.5,fract(u.cam.w*2.2+float(i.e.z)*.5))*step(.35,fract(u.cam.w*9)); em=i.ip.z*b*(i.e.z?float3(.1,.25,1):float3(.15,.4,1))*9; a=float3(.02,.05,.25); coat=1; rough=.2; }
  else if(m==22) { if(FOLIAGE){ float4 l=lt.sample(lm,i.uv); float al=l.a*(1+.28*lt.calculate_clamped_lod(lm,i.uv)); cov=saturate((al-.42)/max(fwidth(al),1e-3)+.5); if(cov<.05) discard_fragment(); a=a*.62*l.xyz/float3(.13,.21,.05)*.62; } a*=.75+.5*vn(gx*1.1+i.w.y); trans=1; rough=.62; ao=.42+.58*float(i.e.x)/255; }
  else if(m==23) { if(i.ip.w>.5){ float a1=pow(1-saturate(i.uv.y),1.6); return float4(i.col*a1*.9,0)*1.0; } em=i.col*(.10+night*8)*(i.ip.x>8?0:1); }
  else if(m==24) { rough=.42; metal=.65; a*=.92+.12*vn(gx*1.3+i.w.y); if(i.w.y>30){ a*=1-.18*vn(float2(gx.x+gx.y,i.w.y*.12)); metal=.2; } }
  else if(m==25) { int s=sig(u.cam.w,i.ip.x); bool on=((i.e.z==0&&s==2)||(i.e.z==1&&s==1)||(i.e.z==2&&s==0))&&i.ip.x<8; em=on?i.col*7:i.col*.02; a*=.05; rough=.2; }
  else if(m==26) { float2 g=i.uv; float2 c=floor(g*float2(.5,.6)); float2 f=fract(g*float2(.5,.6)); float tri=step(f.x+f.y,1); float r=h21(c+tri*7.3); n=normalize(n+(float3(r,h21(c+3+tri),h21(c+8+tri))-.5)*.34); a*=.88+.20*r; rough=.34; metal=.55; a*=1-.35*line(min(f.x,min(f.y,abs(f.x+f.y-1))),0,.012,fwidth(g.x)+.002); em=night*float3(.3,.5,.8)*r*.16; }
  else if(m==27) { float3 T=normalize(cross(float3(0,1,0),ng)+float3(1e-4,0,0)); float2 q=abs(ng.y)>.7?gx:float2(dot(i.w,T),-i.w.y); Tex t=mat(ct,nt,mi,T_CONC,q); a*=rel(t,mi,T_CONC)*(.62+.45*vn(gx*.7+i.w.y*1.1)); a*=1-.25*smoothstep(.45,.8,vn(float2(q.x*2.5,q.y*.25))); rough=t.r; if(abs(ng.y)<.7) n=normalize(ng+T*t.n.x+float3(0,t.n.y,0)); }
  else if(m==36) { float3 T=normalize(cross(float3(0,1,0),ng)+float3(1e-4,0,0)); float2 q=abs(ng.y)>.7?gx:float2(abs(ng.x)>abs(ng.z)?i.w.z:i.w.x,-i.w.y); Tex t=mat(ct,nt,mi,T_CONC,q*1.7); a*=mix(float3(1),rel(t,mi,T_CONC),.45)*(.86+.22*vn(q*.8+i.w.y*.4)); a*=1-.16*smoothstep(.5,.85,vn(float2(q.x*3.0,q.y*.3))); if(ng.y<-.5) a*=.75; rough=.82; n=normalize(ng+(T*t.n.x+float3(0,t.n.y,0))*.35); }
  else if(m==28) { em=i.col*(.15+i.ip.w*5); }
  else if(m==29) { float2 p=i.uv; float R=length(p),an=atan2(p.x,p.y),aw=max(fwidth(p.x),.004); if(R>1) discard_fragment(); float hr=u.zen.w; float3 fc=float3(.62,.58,.46); float tick=line(fract(an/6.2832*12+.5),.5,.035/max(R,.2),aw*2)*bx(R,.70,.90,aw)+line(fract(an/6.2832*60+.5),.5,.05,aw*9)*bx(R,.86,.92,aw); auto hand=[&](float t,float l,float wd){ float2 d=float2(sin(t),cos(t)); float al=dot(p,d),ac=abs(p.x*d.y-p.y*d.x); return bx(al,-.14,l,aw)*(1-smoothstep(wd-aw,wd+aw,ac*(1+.0*al))); };
    float k=saturate(tick+hand(hr/12*6.2832,.50,.045)+hand(fract(hr)*6.2832,.78,.030)+line(R,.96,.025,aw)); a=mix(fc,float3(.02,.02,.025),k); em=night*fc*float3(1,.85,.55)*(1-k)*1.5; rough=.4; }
  else if(m==35) { constexpr sampler ss(filter::linear,mip_filter::linear); float s=sg.sample(ss,i.uv).x; float3 bg=i.e.x==1?a*(.6+.8*vn(i.w.xy*3+i.w.z*2)):i.e.x==2?float3(.05,.010,.010):float3(.42,.37,.29); a=mix(bg,i.e.x==1?float3(.012):a,s); em=i.e.x==2?a*s*night*1.6:float3(0); rough=i.e.x==1?.8:.5; }
  else if(m==30) { Tex t=mat(ct,nt,mi,T_BARK,float2(i.uv.x*1.0,-i.w.y)); a=float3(.115,.095,.072)*rel(t,mi,T_BARK); rough=.95; float3 T=normalize(cross(float3(0,1,0),ng)+1e-4); n=normalize(ng+T*t.n.x+float3(0,1,0)*t.n.y); ao=mix(.55,1.0,smoothstep(5.0,1.5,i.w.y-u.misc.w)); }
  else if(m==31) { float2 q=i.uv*float2(60,90); a*=.84+.24*vn(q)+.08*vn(i.uv*float2(9,14)); rough=.95; trans=.0; }        // cloth
  else if(m==32) { rough=.50; a*=.95+.1*vn(i.uv*30); }                                                                       // skin
  else if(m==33) { a*=.55+.6*vn(float2(i.uv.x*70,i.uv.y*4)); rough=.55; }                                                    // hair
  else if(m==34) { rough=.92; a=float3(.020,.020,.021); float tr=step(.5,fract(i.uv.x*36)); a*=.8+.3*tr; }                     // tyre
  // weather
  if(up>0&&ng.y>.7&&wet>.01){ a*=1-.42*wet*max(.4,wetk); float pud=smoothstep(.47,.62,vn(gx*.31)*.8+vn(gx*1.1)*.2)*wet*wetk; rough=mix(rough,mix(.25,.04,pud),wet*max(.3,wetk)); n=normalize(mix(n,ng,saturate(pud*1.2)));
    if(u.par.x>.05&&dist<30){ float2 rp=gx*2.6; float2 c=floor(rp); float t=fract(u.cam.w*1.6+h21(c)); float2 dc=fract(rp)-.5-(float2(h21(c+3),h21(c+5))-.5)*.4; float r=length(dc); n.xz+=(dc/max(r,.02))*.20*(1-t)*sin((r-t*.45)*46)*smoothstep(.10,.0,abs(r-t*.45))*u.par.x*pud; n=normalize(n); } }
  // direct light
  float3 S=u.sun.xyz; float ndl=saturate(dot(n,S))*smoothstep(-.02,.10,dot(ng,S)); float sh=(ndl>0||trans>0)&&u.sunCol.w>0?shadow(i.w,ng,u,sm):0; float nv=saturate(dot(n,V))+1e-3; float3 F0=mix(float3(f0),a,metal); float3 dif=a*(1-metal);
  float3 amb=mix(u.hor.xyz*float3(.33,.305,.28)+u.sunCol.xyz*.085*float3(1,.93,.82)+float3(.012,.011,.010),u.zen.xyz*.60+u.hor.xyz*.62+u.sunCol.xyz*.030+float3(.006,.007,.010),n.y*.5+.5);
  if(trans>0){ ndl=mix(ndl,saturate(dot(n,S)*.5+.5),.35*trans); }
  float3 L=amb*ao+u.sunCol.xyz*ndl*sh; float3 H=normalize(S+V); float nh=saturate(dot(n,H)),vh=saturate(dot(V,H)); float3 Fs=F0+(1-F0)*pow(1-vh,5.0); float3 spec=u.sunCol.xyz*ndl*sh*Fs*min(D_G(nh,max(ndl,.001),nv,rough),30.0)*3.1416*(1-gmask);
  if(trans>0){ float t=pow(saturate(dot(-V,S)),3.0); em+=a*float3(1.15,1.25,.5)*u.sunCol.xyz*(.05+.24*t)*sh*ao; }
  if(trans>0) spec*=.12; // leaves self-shadow at grazing angles
  // sodium street lighting, computed from the lamp spacing along each road
  if(night>.02){ float pool=0; if((m==11||m==12)&&i.col.y>.5&&float(i.e.x)<199){ float hw=(m==11?float(i.e.x)*.1:float(i.e.x)*.1-2.3); float v=i.uv.y-16; float k=round(v/32); float sd=fmod(abs(k),2.0)<.5?-1:1; float2 d=float2(v-k*32,i.uv.x-sd*(hw-.8)); pool=exp(-dot(d,d)/90)*2.6; float k2=k+(v>k*32?1:-1); float2 e=float2(v-k2*32,i.uv.x+sd*(hw-.8)); pool+=exp(-dot(e,e)/90)*2.6; pool+=.16; } else if(m<=10||m==27||m==36||m==14||m==13||m==17||m==30||m==22) { float g=i.w.y-(u.misc.w); pool=.55*exp(-max(0.0,g)/7.0)*(m==14?.35:1); } else pool=.42; L+=night*pool*float3(1,.62,.28)*.95; }
  for(int k=0;k<int(u.par.w);k++){ Light q=u.lights[k]; float3 d=q.pos.xyz-i.w; float l=length(d); if(l>q.pos.w) continue; d/=l; float at=1-l/q.pos.w; at*=at; if(q.dir.w>-1){ float c=dot(-d,q.dir.xyz); at*=smoothstep(q.dir.w,q.dir.w+.16,c); } float nl=saturate(dot(n,d)); L+=q.col.xyz*at*(nl*.85+.10)*1.6; float3 h=normalize(d+V); spec+=q.col.xyz*at*nl*min(D_G(saturate(dot(n,h)),max(nl,.001),nv,max(rough,.12)),12.0)*F0*3.1416*(1-gmask); }
  float3 c=dif*L+spec+em;
  // reflections
  float3 R=reflect(-V,n); float3 env=envc(R,u,rough); float occ=mix(ao,1.0,.3);
  if(ng.y>.7&&up>0&&wet>.05){ float gl=saturate((.42-rough)*3.2); if(gl>.02&&dist<140){ float3 Rr=normalize(R+float3(h21(gx*91+1)-.5,0,h21(gx*77+5)-.5)*rough*.22); Rr.y=max(Rr.y,.02); float4 r=ssr(i.w+ng*.05,Rr,u,pc,pd,jit); env=mix(env,r.xyz,r.w*gl)*(1+1.8*gl*wet); } if(night>.02) env+=night*float3(1,.6,.28)*.05*(1-gl); }
  c+=env*envBRDF(F0,rough,nv)*occ*(1-gmask)*(rough>.8?.55:1);
  if(coat>0){ float3 Rc=reflect(-V,ng); float fr=.04+.96*pow(1-saturate(dot(ng,V)),5.0); float3 ec=envc(Rc,u,.03); c=c*(1-fr*coat)+ec*fr*coat*1.1; float nhc=saturate(dot(ng,H)); c+=u.sunCol.xyz*saturate(dot(ng,S))*sh*min(D_G(nhc,max(ndl,.05),nv,.09),60.0)*.04*coat*3.1416; }
  if(gmask>0){ float3 wob=float3(vn(i.w.xz*1.7+i.w.y)-.5,vn(i.w.yx*1.9+i.w.z)-.5,vn(i.w.zy*1.8)-.5)*.022; float3 Rg=reflect(-V,normalize(ng+wob)); float fr=.085+.915*pow(1-saturate(dot(ng,V)),5.0); if(m==4) fr=mix(fr,1.0,.16); float3 e=envc(Rg,u,.02); float3 g=glass*(1-fr)*(m==4?float3(.70,.82,.84):float3(.9))+e*fr; g+=u.sunCol.xyz*sh*pow(saturate(dot(normalize(ng+wob),H)),900.0)*6; c=mix(c,g,gmask); }
  float fg=1-exp(-dist*u.par.z*(1-.45*saturate((i.w.y-20)/250))); float3 fc=skyc(normalize(float3(-V.x,.035,-V.z)),u,false); c=mix(c,fc,fg);
  return float4(min(c,40.0),cov); }

struct WO { float4 pos [[position]]; float3 w; };
vertex WO vwater(uint id [[vertex_id]], constant U& u [[buffer(1)]]) { float2 q=float2((id==1||id==2||id==4)?1:-1,(id==2||id==4||id==5)?1:-1); WO o; float2 c=u.map.xy+.5/u.map.zw; o.w=float3(c.x+q.x*.5/u.map.z,0,c.y+q.y*.5/u.map.w); o.pos=u.vp*float4(o.w,1); return o; }
static float wh(float2 q,float t,float r){ return vn(q*.35+float2(t*.35,t*.22))*.6+vn(q*.9-float2(t*.5,-t*.3))*.3+vn(q*2.6+t*.8)*.12*(1+r*2); }
fragment float4 fwater(WO i [[stage_in]], constant U& u [[buffer(1)]], depth2d_array<float> sm [[texture(0)]], texture2d<float> pc [[texture(5)]], depth2d<float> pd [[texture(6)]]) {
  float3 V=u.cam.xyz-i.w; float d=length(V); V/=d; float t=u.cam.w; float2 p=i.w.xz; float k=1/(1+d*.010); float e=.30; float jit=fract(52.9829189*fract(dot(i.pos.xy,float2(.06711056,.00583715))));
  float rn=u.par.x; float h0=wh(p,t,rn)+.10*vn(p*6.1+t*1.3)*k; float hx=wh(p+float2(e,0),t,rn)+.10*vn((p+float2(e,0))*6.1+t*1.3)*k,hz=wh(p+float2(0,e),t,rn)+.10*vn((p+float2(0,e))*6.1+t*1.3)*k; float3 n=normalize(float3((h0-hx)*k*.55,1,(h0-hz)*k*.55)); float nv=saturate(dot(n,V)); float fr=.02+.98*pow(1-nv,5.0); fr=mix(fr,.45,smoothstep(300.0,2500.0,d)*.4); float3 R=reflect(-V,n); R.y=abs(R.y)+.01; R=normalize(R); float sh=shadow(i.w,float3(0,1,0),u,sm);
  float3 sky=skyc(R,u,true); float4 r=ssr(i.w,R,u,pc,pd,jit); sky=mix(sky,r.xyz,r.w); float3 deep=float3(.018,.030,.026),scat=float3(.030,.042,.030)*saturate(h0*1.2-.2); float3 c=mix((deep+scat)*(u.hor.xyz*.9+u.sunCol.xyz*.35*sh),sky,fr);
  float nh=saturate(dot(n,normalize(u.sun.xyz+V))); c+=u.sunCol.xyz*sh*fr*min(pow(nh,mix(700.0,160.0,saturate(d/600)))*22,14.0); c+=u.sun.w*float3(1,.6,.3)*.02*smoothstep(.55,.8,h0);
  float fg=1-exp(-d*u.par.z); c=mix(c,skyc(normalize(float3(-V.x,.035,-V.z)),u,false),fg); return float4(c,1); }

struct PIn { float4 pos; float4 col; float4 ex; }; // ex: size, kind, yaw, stretch
struct PO { float4 pos [[position]]; float4 col; float2 q; float kind [[flat]]; };
vertex PO vpart(uint id [[vertex_id]], uint ii [[instance_id]], const device PIn* p [[buffer(0)]], constant U& u [[buffer(1)]]) { PIn a=p[ii]; float2 q=float2((id==1||id==2||id==4)?1:-1,(id==2||id==4||id==5)?1:-1); PO o; o.q=q; o.col=a.col; o.kind=a.ex.y; float3 w=a.pos.xyz;
  if(a.ex.y==1||a.ex.y==3){ float s=sin(a.ex.z),c=cos(a.ex.z); float2 l=float2(q.x*a.ex.x,q.y*a.ex.w); w.xz+=float2(l.x*c-l.y*s,l.x*s+l.y*c); } else { float3 f=normalize(u.cam.xyz-w); float3 r=normalize(cross(float3(0,1,0),f)); w+=(r*q.x+cross(f,r)*q.y)*a.ex.x; }
  o.pos=u.vp*float4(w,1); if(a.ex.y==1||a.ex.y==3) o.pos.z*=1.02; return o; }
fragment float4 fpart(PO i [[stage_in]]) { float r=length(i.q); float a; if(i.kind==1){ float2 z=abs(i.q); a=(1-smoothstep(.55,1.0,z.x))*(1-smoothstep(.7,1.0,z.y)); } else if(i.kind==3) a=1-smoothstep(.6,1.0,abs(i.q.x)); else if(i.kind==2) a=pow(saturate(1-r),2.5); else a=saturate(1-r); a*=i.col.w; if(i.kind==2) return float4(i.col.xyz*a,0); return float4(i.col.xyz*a,a); }

fragment float4 fbright(SO i [[stage_in]], texture2d<float> t [[texture(0)]]) { constexpr sampler s(filter::linear,address::clamp_to_edge); float2 uv=i.q*float2(.5,-.5)+.5; float2 p=1/float2(t.get_width(),t.get_height()); float3 c=0; for(int x=0;x<2;x++) for(int y=0;y<2;y++) c+=min(t.sample(s,uv+(float2(x,y)*2-1)*p).xyz,20.0); c*=.25; float l=max(c.x,max(c.y,c.z)); return float4(c*smoothstep(.9,2.2,l),1); }
fragment float4 fblur(SO i [[stage_in]], texture2d<float> t [[texture(0)]], constant float2& d [[buffer(0)]]) { constexpr sampler s(filter::linear,address::clamp_to_edge); float2 uv=i.q*float2(.5,-.5)+.5; float2 p=d/float2(t.get_width(),t.get_height()); float3 c=t.sample(s,uv).xyz*.2; float w[4]={.17,.12,.075,.035}; for(int k=0;k<4;k++){ c+=(t.sample(s,uv+p*(k*1.6+1.2)).xyz+t.sample(s,uv-p*(k*1.6+1.2)).xyz)*w[k]; } return float4(c,1); }
// Ambient occlusion from the depth buffer: normals rebuilt from neighbouring depths, 14 taps on a jittered spiral.
static float3 vpos(float2 uv,depth2d<float> d,constant U& u){ constexpr sampler s(filter::nearest,address::clamp_to_edge); float z=u.ex.z/max(d.sample(s,uv),1e-6); float2 q=uv*float2(2,-2)+float2(-1,1); return float3(q*u.ex.xy*z,-z); }
fragment float4 fao(SO i [[stage_in]], depth2d<float> d [[texture(0)]], constant U& u [[buffer(1)]]) { float2 uv=i.q*float2(.5,-.5)+.5; float2 px=1/float2(d.get_width(),d.get_height()); float3 P=vpos(uv,d,u); if(-P.z>220) return float4(1,220,0,1);
  float3 r=vpos(uv+float2(px.x,0),d,u)-P,l=P-vpos(uv-float2(px.x,0),d,u),b=vpos(uv+float2(0,px.y),d,u)-P,t=P-vpos(uv-float2(0,px.y),d,u); float3 dx=abs(r.z)<abs(l.z)?r:l,dy=abs(b.z)<abs(t.z)?b:t; float3 n=normalize(cross(dy,dx));
  float jit=fract(52.9829189*fract(dot(i.pos.xy,float2(.06711056,.00583715))))*6.283; float rad=mix(.9,2.2,saturate(-P.z/80)); float sr=min(rad/(-P.z*u.ex.y)*.5,.22); float o=0; float asp=px.x/px.y;
  for(int k=0;k<14;k++){ float f=(k+.5)/14; float an=jit+k*2.39996; float2 q=uv+float2(cos(an)*asp,sin(an))*sr*f; float3 v=vpos(q,d,u)-P; float l2=dot(v,v); float c=dot(v,n)/sqrt(l2+1e-4); o+=saturate(c-.10)*saturate(1-l2/(rad*rad)); }
  return float4(saturate(1-o/14*2.5),-P.z,0,1); }
fragment float4 faob(SO i [[stage_in]], texture2d<float> t [[texture(0)]], constant float2& d [[buffer(0)]]) { constexpr sampler s(filter::nearest,address::clamp_to_edge); float2 uv=i.q*float2(.5,-.5)+.5; float2 p=d/float2(t.get_width(),t.get_height()); float2 c=t.sample(s,uv).xy; float a=c.x*.28,w=.28; for(int k=-3;k<=3;k++){ if(k==0) continue; float2 q=t.sample(s,uv+p*k).xy; float g=exp(-k*k*.14)*.28*saturate(1-abs(q.y-c.y)/(.25+c.y*.03)); a+=q.x*g; w+=g; } return float4(a/w,c.y,0,1); }
static float3 aces(float3 c){ c=float3(dot(c,float3(.59719,.35458,.04823)),dot(c,float3(.07600,.90834,.01566)),dot(c,float3(.02840,.13383,.83777))); c=(c*(c+.0245786)-.000090537)/(c*(.983729*c+.4329510)+.238081); return saturate(float3(dot(c,float3(1.60475,-.53108,-.07367)),dot(c,float3(-.10208,1.10813,-.00605)),dot(c,float3(-.00327,-.07276,1.07602)))); }
fragment float4 fcomp(SO i [[stage_in]], texture2d<float> t [[texture(0)]], texture2d<float> b [[texture(1)]], texture2d<float> ao [[texture(2)]], constant U& u [[buffer(1)]]) { constexpr sampler s(filter::linear,address::clamp_to_edge); float2 uv=i.q*float2(.5,-.5)+.5; float3 c=t.sample(s,uv).xyz; float2 o=ao.sample(s,uv).xy; float l=dot(c,float3(.3,.59,.11)); float k=mix(o.x,1.0,smoothstep(60.0,200.0,o.y)); k=mix(k,1.0,smoothstep(.35,2.2,l)*.7); c*=mix(float3(k),float3(1),.0); c=mix(c,b.sample(s,uv).xyz,.045)+max(b.sample(s,uv).xyz-.6,0.0)*.16;
  if(u.par.x>.02){ for(int k=0;k<3;k++){ float z=22+k*20; float2 q=float2(i.q.x*u.misc.y+i.q.y*(.07+.02*k),i.q.y)*float2(z,z*.034); q.y+=u.cam.w*(3.1-k*.5); float2 g=floor(q); float r=h21(g+k*31); float2 f=fract(q); float l=step(.80,r)*smoothstep(.06,.0,abs(f.x-.2-r*.55))*smoothstep(0.0,.4,f.y)*smoothstep(1.0,.5,f.y); c+=l*u.par.x*(.025+u.hor.xyz*.13); } }
  c*=u.misc.z; c=aces(c); float g=dot(c,float3(.3,.59,.11)); c=mix(float3(g),c,1.04); c*=1-.13*dot(i.q,i.q); c=pow(saturate(c),1/2.2); c+=(h21(i.pos.xy+fract(u.cam.w)*61)-.5)*.012; return float4(c,1); }
fragment float4 ffxaa(SO i [[stage_in]], texture2d<float> t [[texture(0)]]) { constexpr sampler s(filter::linear,address::clamp_to_edge); float2 uv=i.q*float2(.5,-.5)+.5; float2 p=1/float2(t.get_width(),t.get_height()); float3 W=float3(.3,.59,.11);
  float3 m=t.sample(s,uv).xyz; float a=dot(t.sample(s,uv+float2(-1,-1)*p).xyz,W),b=dot(t.sample(s,uv+float2(1,-1)*p).xyz,W),c=dot(t.sample(s,uv+float2(-1,1)*p).xyz,W),d=dot(t.sample(s,uv+float2(1,1)*p).xyz,W),e=dot(m,W); float lo=min(e,min(min(a,b),min(c,d))),hi=max(e,max(max(a,b),max(c,d))); if(hi-lo<max(.04,hi*.10)) return float4(m,1);
  float2 r=float2(-((a+b)-(c+d)),(a+c)-(b+d)); float k=1/(min(abs(r.x),abs(r.y))+max((a+b+c+d)*.03125,.0078)); r=clamp(r*k,-8.0,8.0)*p; float3 A=.5*(t.sample(s,uv+r*(-.1667)).xyz+t.sample(s,uv+r*.1667).xyz); float3 B=A*.5+.25*(t.sample(s,uv-r*.5).xyz+t.sample(s,uv+r*.5).xyz); float l=dot(B,W); return float4(l<lo||l>hi?A:B,1); }
"""
