// The model, drawn by the graphics chip.
//
// It is handed the solid ProFrame built from the design — corner by corner,
// colour by colour (lib/app/viewer/studio/studio_mesh.dart) — and lights it
// as a product is photographed: in a studio, under large soft lights. There
// is no picture and no model file here. What is lit is the design; what
// lights it is worked out below.
//
// How the light is real:
//
// - The studio's light is broken into many small lights, and the solid is
//   asked, from where each one stands, what it can see. A point is lit by
//   the ones that see it. So a shadow is soft where the light is wide, the
//   corner of a rebate is darker than its face, and a handle sits on its
//   door — without any of it being painted on.
// - While the model is moving a few dozen of those lights are used. The
//   moment it is still, more are added to the same picture, sixteen times
//   over, and the edges are smoothed with them.
// - The floor's light does not change as you walk round, so it is worked
//   out once for a solid and kept.
//
// Everything is in metres-of-the-model: the solid scaled to a size of one,
// y up, z towards whoever stands in front of the design.
(function () {
  "use strict";

  const LIGHTS = 24; // small lights in one set
  const STILL = 16; // sets in a picture of a still model
  const FLOOR = 512;
  const REACH = 1.75; // how far the lit floor runs, in model sizes

  // ------------------------------------------------------------- the studio

  // The large soft lights, standing round the model: middle, half width,
  // half height, and how bright against a white surface they light.
  // `x` across, `y` up from the middle of the model, `z` out in front.
  const BOXES = [
    { at: [-1.25, 1.15, 1.75], w: 0.62, h: 0.8, power: 5.2 }, // key
    { at: [1.9, 0.35, 1.15], w: 0.16, h: 1.05, power: 4.2 }, // strip, right
    { at: [-1.75, 0.3, 0.75], w: 0.1, h: 1.0, power: 4.6 }, // strip, left
    { at: [0.1, 2.1, 0.2], w: 1.3, h: 0.5, power: 2.6 }, // overhead
    { at: [1.2, 1.0, -1.9], w: 0.55, h: 0.8, power: 3.2 }, // behind
    // Where a pane facing the front mirrors from the view a design is first
    // shown in: a tall light leaning over, whose edge crosses the glass.
    { at: [1.02, 0.15, 1.55], w: 0.2, h: 1.5, power: 4.6, lean: 0.36 },
    { at: [-1.02, 0.15, 1.55], w: 0.2, h: 1.5, power: 4.6, lean: -0.36 },
    { at: [-0.8, 0.5, -1.7], w: 0.2, h: 1.4, power: 4.2, lean: 0.36 },
  ];
  const KEY = 0;

  const norm = (v) => {
    const l = Math.hypot(v[0], v[1], v[2]) || 1;
    return [v[0] / l, v[1] / l, v[2] / l];
  };
  const cross = (a, b) => [
    a[1] * b[2] - a[2] * b[1],
    a[2] * b[0] - a[0] * b[2],
    a[0] * b[1] - a[1] * b[0],
  ];
  const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

  // An even spread of points that is never the same twice: the R2 sequence.
  const spread = (n) => [
    (0.5 + n * 0.7548776662466927) % 1,
    (0.5 + n * 0.5698402909980532) % 1,
  ];

  // The room's light from a direction, not counting the key: a white room,
  // brighter above and in front of the design than behind it.
  const room = (d) => 0.5 + 0.38 * Math.max(0, d[1]) + 0.32 * Math.max(0, d[2]);

  // Set number [set] of the small lights: directions and how strong each is.
  // A third are spread over the key light and the rest over the room.
  function lightSet(set) {
    const dirs = [], power = [];
    const onKey = 9;
    const k = BOXES[KEY], n = norm(k.at);
    const r = norm(cross([0, 1, 0], n)), u = cross(n, r);
    for (let i = 0; i < onKey; i++) {
      const [a, b] = spread(set * onKey + i);
      const x = (a * 2 - 1) * k.w, y = (b * 2 - 1) * k.h;
      dirs.push(norm([0, 1, 2].map((j) => k.at[j] + r[j] * x + u[j] * y)));
      power.push(1.55 / onKey);
    }
    const rest = LIGHTS - onKey;
    for (let i = 0; i < rest; i++) {
      const [a, b] = spread(7919 + set * rest + i);
      const y = -0.12 + 1.12 * a, s = Math.sqrt(Math.max(0, 1 - y * y));
      const t = b * Math.PI * 2;
      const d = norm([Math.cos(t) * s, y, Math.sin(t) * s]);
      dirs.push(d);
      power.push((room(d) * 1.12 * 2) / rest);
    }
    return { dirs, power };
  }
  const FLOORSETS = 48; // sets the floor's light is worked out from
  const SETS = Array.from({ length: FLOORSETS }, (_, i) => lightSet(i));
  const BOUNCE = 0.42; // what the floor gives back

  // Exposed so that a face square to the front comes out as exactly the
  // colour it was given: a photograph of a white door is white.
  const EXPOSURE = (() => {
    let e = 0;
    for (const s of SETS)
      s.dirs.forEach((d, i) => (e += Math.max(0, d[2]) * s.power[i]));
    return 1 / (e / FLOORSETS + BOUNCE * 0.5);
  })();

  // --------------------------------------------------------------- shaders

  const COMMON = `#version 300 es
  precision highp float; precision highp int; precision highp sampler2DArrayShadow;
  vec3 lin(vec3 c){ return mix(c/12.92, pow((c+.055)/1.055, vec3(2.4)), step(.04045,c)); }
  vec3 disp(vec3 c){ return mix(c*12.92, 1.055*pow(max(c,0.),vec3(1./2.4))-.055, step(.0031308,c)); }
  // Highlights roll off; everything under them is left exactly as it is.
  vec3 film(vec3 c){
    float m = max(c.r,max(c.g,c.b));
    if (m <= .8) return c;
    float t = .8 + .2*(1.-exp(-(m-.8)/.2));
    return mix(c*(t/m), vec3(t), clamp((m-1.)*.18,0.,.55));
  }
  float noise(vec2 p){ return fract(52.9829189*fract(dot(p,vec2(.06711056,.00583715)))); }
  `;

  const STUDIO = `
  uniform float uNight;
  uniform vec2 uView;
  // The seamless sweep behind the model, where it is seen at a point of
  // the screen: a soft pool of light on a grey ground.
  vec3 sweep(vec2 uv){
    vec2 p = (uv-vec2(.5,.56))*vec2(max(1.,uView.x/uView.y),max(1.,uView.y/uView.x));
    float d = clamp(length(p*vec2(.92,1.))*1.12,0.,1.);
    float s = d*d*(3.-2.*d);
    float day = mix(.70,.30,s), night = mix(.105,.022,s);
    return vec3(mix(day,night,uNight));
  }`;

  const REFLECT = `
  uniform vec3 uBoxAt[8]; uniform vec3 uBoxX[8]; uniform vec3 uBoxY[8]; uniform vec3 uBoxS[8];
  uniform vec2 uRig;
  vec3 toRig(vec3 v){ return vec3(v.x*uRig.x - v.z*uRig.y, v.y, v.x*uRig.y + v.z*uRig.x); }
  // What is seen from [p] looking along [d]: the room, and any of its lights
  // that way — with its edge as soft as the surface it is seen in is rough.
  vec3 seen(vec3 p, vec3 d, float rough){
    p = toRig(p); d = toRig(d);
    float up = d.y;
    float wall = mix(.30,.62,smoothstep(-.15,.55,up));
    wall = mix(wall,.40,smoothstep(.55,1.,up));
    float floorLight = mix(.44,.34,smoothstep(0.,.8,-up));
    float e = .02 + rough*.6;
    float around = mix(floorLight,wall,smoothstep(-e,e,up));
    around *= mix(1.,.62,smoothstep(.35,.95,d.z)*(1.-rough));
    float l = 0.;
    for (int i=0;i<8;i++){
      vec3 n = normalize(-uBoxAt[i]);
      float f = dot(d,-n);
      if (f <= .02) continue;
      float t = dot(uBoxAt[i]-p,-n)/f;
      if (t <= 0.) continue;
      vec3 q = p + d*t - uBoxAt[i];
      vec2 h = uBoxS[i].xy;
      float soft = .10 + rough*rough*1.9*t*.5 + rough*.25;
      vec2 off = abs(vec2(dot(q,uBoxX[i]),dot(q,uBoxY[i])));
      vec2 in1 = smoothstep(h+soft,max(h-soft,vec2(0.)),off);
      float spreadOut = (h.x*h.y)/((h.x+soft*.55)*(h.y+soft*.55));
      l += in1.x*in1.y*uBoxS[i].z*spreadOut;
    }
    return vec3(around + l);
  }`;

  const MODEL_V = `#version 300 es
  precision highp float;
  layout(location=0) in vec3 aAt; layout(location=1) in vec3 aOut; layout(location=2) in vec3 aCol;
  layout(location=3) in vec4 aIs; layout(location=4) in vec4 aGl;
  uniform mat4 uSee; uniform vec4 uFit; uniform float uMirror;
  out vec3 vAt; out vec3 vOut; flat out vec3 vCol; flat out vec4 vIs; flat out vec4 vGl;
  void main(){
    vec3 p = (aAt-uFit.xyz)*uFit.w;
    vAt = p; vOut = aOut; vCol = aCol; vIs = aIs; vGl = aGl;
    if (uMirror > -9.) p.y = 2.*uMirror - p.y;
    gl_Position = uSee*vec4(p,1.);
  }`;

  const LIGHT = `
  uniform sampler2DArrayShadow uSeen; uniform vec4 uDir[${LIGHTS}]; uniform vec3 uLx[${LIGHTS}]; uniform vec3 uLy[${LIGHTS}];
  uniform float uFloorAt; uniform float uExp;
  // The light arriving at [p], facing [n]; .x all of it, .y how much of the
  // room is open there.
  vec2 arriving(vec3 p, vec3 n){
    float sum=0., open=0., all=0.;
    vec3 q = p + n*.0022;
    for (int i=0;i<${LIGHTS};i++){
      float f = dot(n,uDir[i].xyz);
      if (f <= 0.) continue;
      vec3 c = vec3(dot(q,uLx[i]),dot(q,uLy[i]),-dot(q,uDir[i].xyz))/1.3*.5+.5;
      float v = texture(uSeen,vec4(c.xy,float(i),c.z-.0012-.0012*(1.-f)));
      sum += f*uDir[i].w*v; open += f*v; all += f;
    }
    float o = all>0. ? open/all : 1.;
    float near = clamp((p.y-uFloorAt)*3.,0.,1.);
    sum += ${BOUNCE}*(.5-.5*n.y)*mix(.35,1.,o)*mix(.6,1.,near);
    return vec2(sum*uExp,o);
  }`;

  const MODEL_F = `${COMMON}${STUDIO}${REFLECT}${LIGHT}
  in vec3 vAt; in vec3 vOut; flat in vec3 vCol; flat in vec4 vIs; flat in vec4 vGl;
  uniform vec4 uEye; uniform float uClay; uniform float uMirror; uniform float uFade;
  uniform int uPass; uniform float uFrost; uniform sampler2D uBehind; uniform float uTurn;
  out vec4 o;
  void main(){
    vec3 p = vAt;
    if (uMirror > -9. && p.y < uMirror) discard;
    vec3 v = uEye.w > .5 ? normalize(uEye.xyz-p) : uEye.xyz;
    vec3 n = normalize(vOut);
    if (dot(n,v) < 0. ) n = -n;
    float rough = vIs.x, metal = vIs.y, f0 = vIs.z;
    vec3 base = lin(vCol);
    if (uClay > .5) { base = vec3(.62); rough = .75; metal = 0.; f0 = .03; }
    float nv = clamp(dot(n,v),0.,1.);
    float g = 1.-nv; float g5 = g*g*g*g*g;
    vec3 r = reflect(-v,n);
    float hide = 1.;
    vec3 c;
    if (uPass == 0) {
      vec2 l = arriving(p,n);
      // The brighter a surface mirrors, the more of its colour is what it
      // reflects; a painted metal keeps most of its paint.
      float m = metal*metal;
      vec3 spec = mix(vec3(min(f0,.05)), max(base,vec3(.045))*1.25, m);
      vec3 fr = spec + (max(vec3(1.-rough),spec)-spec)*g5;
      // A paint's sheen is kept low, so a finish is seen as the colour it is.
      vec3 light = seen(p,r,rough)*mix(1.-.55*rough,1.,m);
      float o1 = mix(1.,l.y,.85);
      c = base*(1.-m)*l.x*(1.-fr*.9) + fr*light*o1*mix(1.,uExp*1.05,m);
      float d = fwidth(nv);
      c = film(c);
      if (uMirror > -9.) { hide = exp(-(p.y-uMirror)*uFade); }
      o = vec4(c + (noise(gl_FragCoord.xy)-.5)/400.*sqrt(max(c,vec3(.002))), hide);
      return;
    }
    // Glass. What passes is multiplied into what is behind it, and what it
    // reflects is added: a pane is both at once.
    float faces = max(vGl.z,1.);
    float each = pow(vGl.x,1./faces);
    float fres = f0*.72 + (1.-f0)*g5*.9;
    vec3 through = mix(vec3(1.),pow(base,vec3(.8)),1./faces)*each*(1.-fres*(1./faces));
    float frost = vGl.y;
    if (uPass == 1 && frost > 0. && uFrost > .5) discard;
    if (uPass == 3) {
      if (frost <= 0.) discard;
      {
        // Frosted: what is behind it, spread, and the light it catches.
        vec2 uv = gl_FragCoord.xy/vec2(textureSize(uBehind,0));
        vec3 b = vec3(0.); float a0 = uTurn*6.283+noise(gl_FragCoord.xy)*6.283;
        for (int i=0;i<10;i++){
          float a = a0+float(i)*2.4, s = sqrt((float(i)+.5)/10.)*.055;
          b += textureLod(uBehind,uv+vec2(cos(a),sin(a))*s*vec2(uView.y/uView.x,1.),3.).rgb;
        }
        vec2 l = arriving(p,n);
        vec3 glow = mix(base,vec3(1.),.35)*(.30+.62*l.x);
        float k = 1.-pow(1.-frost*.72,2./faces);
        o = vec4(mix(b/10.*through,glow,k),1.);
        return;
      }
    }
    if (uPass == 1) {
      o = vec4(mix(through,through*mix(base,vec3(1.),.4),frost),1.);
      return;
    }
    vec3 light = seen(p,r,rough*.6);
    c = light*fres*(2./faces)*1.15;
    o = vec4(c/(1.+max(c.r,max(c.g,c.b))*.35), 1.);
    if (uMirror > -9.) o.rgb *= exp(-(p.y-uMirror)*uFade);
  }`;

  const DEPTH_V = `#version 300 es
  precision highp float;
  layout(location=0) in vec3 aAt;
  uniform vec4 uFit; uniform vec3 uX; uniform vec3 uY; uniform vec3 uD;
  void main(){ vec3 p=(aAt-uFit.xyz)*uFit.w; gl_Position=vec4(vec3(dot(p,uX),dot(p,uY),-dot(p,uD))/1.3,1.); }`;
  const DEPTH_F = `#version 300 es
  precision mediump float; void main(){}`;

  const WHOLE_V = `#version 300 es
  precision highp float; out vec2 vUv;
  void main(){ vec2 p=vec2((gl_VertexID<<1)&2,gl_VertexID&2); vUv=p; gl_Position=vec4(p*2.-1.,0.,1.); }`;

  // The floor's light: how much of what an open floor gets reaches here.
  const FLOORLIGHT_F = `${COMMON}${LIGHT}
  in vec2 vUv; uniform vec2 uMid; out vec4 o;
  void main(){
    vec3 p = vec3((vUv.x*2.-1.)*${REACH}+uMid.x,uFloorAt+.001,(vUv.y*2.-1.)*${REACH}+uMid.y);
    float s=0., a=0.;
    for (int i=0;i<${LIGHTS};i++){
      float f=uDir[i].y; if (f<=0.) continue;
      vec3 c=vec3(dot(p,uLx[i]),dot(p,uLy[i]),-dot(p,uDir[i].xyz))/1.3;
      float v = all(lessThan(abs(c.xy),vec2(1.))) ? texture(uSeen,vec4(c.xy*.5+.5,float(i),min(c.z*.5+.5-.0015,1.))) : 1.;
      s+=f*uDir[i].w*v; a+=f*uDir[i].w;
    }
    o=vec4(s/a,0.,0.,1.);
  }`;

  const SWEEP_F = `${COMMON}${STUDIO}
  in vec2 vUv; out vec4 o;
  void main(){ vec3 c=sweep(vUv); o=vec4(c+(noise(gl_FragCoord.xy)-.5)/300.*sqrt(c),1.); }`;

  const FLOOR_V = `#version 300 es
  precision highp float; uniform mat4 uSee; uniform float uFloorAt; uniform vec2 uMid; out vec2 vP;
  void main(){ vec2 c=vec2(gl_VertexID&1,(gl_VertexID>>1)&1)*2.-1.; vP=c*4.+uMid;
    gl_Position=uSee*vec4(vP.x,uFloorAt,vP.y,1.); }`;
  const FLOOR_F = `${COMMON}${STUDIO}
  in vec2 vP; uniform vec2 uMid; uniform sampler2D uFloorLight; uniform sampler2D uMirrored; uniform vec4 uEye;
  uniform float uFloorAt; uniform float uGrid; uniform float uShine; uniform float uUnit; uniform vec2 uCorner; uniform float uTurn; out vec4 o;
  float lines(vec2 p,float every){ vec2 g=p/every, w=fwidth(g); vec2 d=abs(fract(g-.5)-.5)/max(w,1e-6);
    float k=1.-smoothstep(.35,.95,max(w.x,w.y)*2.2); return (1.-clamp(min(d.x,d.y)-.15,0.,1.))*k; }
  void main(){
    vec2 uv = gl_FragCoord.xy/uView;
    vec2 q = (vP-uMid)/${REACH};
    float far = 1.-smoothstep(.55,1.,length(q));
    float l = 0.;
    { float a0=noise(gl_FragCoord.xy)*6.283+uTurn*6.283;
      for (int i=0;i<8;i++){ float a=a0+float(i)*2.4, s=sqrt((float(i)+.5)/8.)*.009;
        l+=texture(uFloorLight,q*.5+.5+vec2(cos(a),sin(a))*s).r; } l/=8.; }
    l = mix(1.,l*l*(1.45-.45*l),far);
    vec3 back = sweep(uv);
    vec3 v = uEye.w>.5 ? normalize(uEye.xyz-vec3(vP.x,uFloorAt,vP.y)) : uEye.xyz;
    vec3 c = back*mix(1.,l,mix(.86,.92,uNight));
    float gr = pow(1.-clamp(v.y,0.,1.),4.);
    float k = uShine*(.10+.34*gr)*far;
    if (k > 0.) {
      vec2 px = 1./vec2(textureSize(uMirrored,0)); vec4 m=vec4(0.); float a0=noise(gl_FragCoord.xy)*6.283+uTurn*6.283;
      for (int i=0;i<6;i++){ float a=a0+float(i)*2.4; float s=sqrt((float(i)+.5)/6.)*2.2;
        m+=textureLod(uMirrored,uv+vec2(cos(a),sin(a)*1.6)*s*px,1.); }
      m/=6.; c = mix(c,m.rgb/max(m.a,.001),clamp(m.a*k,0.,1.));
    }
    if (uGrid > 0.) {
      float a = lines(vP-uCorner,uUnit*100.)*.10 + lines(vP-uCorner,uUnit*1000.)*.24;
      c = mix(c,vec3(mix(.12,.75,uNight)),a*uGrid*far);
    }
    // Laid over the sweep, which it is a piece of: no edge anywhere.
    o = vec4(c+(noise(gl_FragCoord.xy)-.5)/300.*sqrt(c),1.);
  }`;

  const LINE_V = `#version 300 es
  precision highp float;
  layout(location=0) in vec3 aA; layout(location=1) in vec3 aB; layout(location=2) in vec2 aEnd;
  uniform mat4 uSee; uniform vec4 uFit; uniform vec2 uView; uniform float uWide;
  void main(){
    vec4 a=uSee*vec4((aA-uFit.xyz)*uFit.w,1.), b=uSee*vec4((aB-uFit.xyz)*uFit.w,1.);
    vec2 s=(b.xy/b.w-a.xy/a.w)*uView; float l=length(s); vec2 n=l>0.?vec2(-s.y,s.x)/l:vec2(0.);
    vec4 p=aEnd.x<.5?a:b; p.xy+=n*aEnd.y*uWide/uView*p.w; p.z-=.0006*p.w; gl_Position=p; }`;
  const LINE_F = `${COMMON} uniform vec4 uInk; out vec4 o; void main(){ o=vec4(lin(uInk.rgb),uInk.a); }`;

  const COPY_F = `${COMMON} in vec2 vUv; uniform sampler2D uFrom; out vec4 o;
  void main(){ o=vec4(texture(uFrom,vUv).rgb,1.); }`;
  const SHOW_F = `${COMMON} in vec2 vUv; uniform sampler2D uFrom; out vec4 o;
  void main(){ vec3 c=disp(texture(uFrom,vUv).rgb); o=vec4(c+(noise(gl_FragCoord.xy+17.)-.5)/255.,1.); }`;

  // -------------------------------------------------------------- the stage

  class Stage {
    static make() {
      try {
        const own = typeof OffscreenCanvas !== "undefined";
        const canvas = own ? new OffscreenCanvas(4, 4) : document.createElement("canvas");
        // Not where the browser only pretends to have a chip: made up on the
        // processor this is seconds a picture, and the application paints
        // the model itself far sooner.
        const gl = canvas.getContext("webgl2", {
          failIfMajorPerformanceCaveat: true,
          antialias: false, alpha: false, depth: false, stencil: false,
          powerPreference: "high-performance", preserveDrawingBuffer: !own,
        });
        if (!gl) return null;
        const s = new Stage(canvas, gl);
        return gl.isContextLost() || gl.getError() ? null : s;
      } catch (e) {
        console.warn("ProFrame: the graphics chip could not be used", e);
        return null;
      }
    }

    constructor(canvas, gl) {
      this.canvas = canvas;
      this.gl = gl;
      this.lost = false;
      canvas.addEventListener("webglcontextlost", (e) => { e.preventDefault(); this.lost = true; });
      this.deep = !!(gl.getExtension("EXT_color_buffer_float") || gl.getExtension("EXT_color_buffer_half_float"));
      gl.getExtension("OES_texture_float_linear");
      const p = (v, f) => this.program(v, f);
      this.p = {
        depth: p(DEPTH_V, DEPTH_F), model: p(MODEL_V, MODEL_F), floorLight: p(WHOLE_V, FLOORLIGHT_F),
        sweep: p(WHOLE_V, SWEEP_F), floor: p(FLOOR_V, FLOOR_F), line: p(LINE_V, LINE_F),
        copy: p(WHOLE_V, COPY_F), show: p(WHOLE_V, SHOW_F),
      };
      this.samples = Math.min(4, gl.getParameter(gl.MAX_SAMPLES));
      this.empty = gl.createVertexArray();
      const big = gl.getParameter(gl.MAX_TEXTURE_SIZE) >= 8192;
      this.depthSize = big ? 768 : 512;
      this.maps = [this.newMaps(), null];
      this.floorTex = this.texture(FLOOR, FLOOR, this.deep ? gl.RGBA16F : gl.RGBA8);
      this.floorFb = this.frame(this.floorTex);
      this.size = [0, 0];
    }

    program(v, f) {
      const gl = this.gl, p = gl.createProgram();
      for (const [t, s] of [[gl.VERTEX_SHADER, v], [gl.FRAGMENT_SHADER, f]]) {
        const h = gl.createShader(t);
        gl.shaderSource(h, s); gl.compileShader(h);
        if (!gl.getShaderParameter(h, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(h));
        gl.attachShader(p, h);
      }
      gl.linkProgram(p);
      if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
      const u = {};
      const n = gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS);
      for (let i = 0; i < n; i++) {
        const name = gl.getActiveUniform(p, i).name.replace("[0]", "");
        u[name] = gl.getUniformLocation(p, name);
      }
      return { p, u };
    }

    texture(w, h, format, levels = 1) {
      const gl = this.gl, t = gl.createTexture();
      gl.bindTexture(gl.TEXTURE_2D, t);
      gl.texStorage2D(gl.TEXTURE_2D, levels, format, w, h);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, levels > 1 ? gl.LINEAR_MIPMAP_LINEAR : gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
      return t;
    }

    frame(tex) {
      const gl = this.gl, f = gl.createFramebuffer();
      gl.bindFramebuffer(gl.FRAMEBUFFER, f);
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, tex, 0);
      return f;
    }

    newMaps() {
      const gl = this.gl, tex = gl.createTexture(), n = this.depthSize;
      gl.bindTexture(gl.TEXTURE_2D_ARRAY, tex);
      gl.texStorage3D(gl.TEXTURE_2D_ARRAY, 1, gl.DEPTH_COMPONENT16, n, n, LIGHTS);
      const s = (k, v) => gl.texParameteri(gl.TEXTURE_2D_ARRAY, k, v);
      s(gl.TEXTURE_MIN_FILTER, gl.LINEAR); s(gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      s(gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE); s(gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
      s(gl.TEXTURE_COMPARE_MODE, gl.COMPARE_REF_TO_TEXTURE); s(gl.TEXTURE_COMPARE_FUNC, gl.LEQUAL);
      const fbs = [];
      for (let i = 0; i < LIGHTS; i++) {
        const f = gl.createFramebuffer();
        gl.bindFramebuffer(gl.FRAMEBUFFER, f);
        gl.framebufferTextureLayer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, tex, 0, i);
        gl.drawBuffers([gl.NONE]);
        fbs.push(f);
      }
      return { tex, fbs, key: "", set: null };
    }

    setMesh(vertices, solid, glass, edges, bounds, hasFrosted, span) {
      const gl = this.gl;
      const buf = (kind, data, old) => {
        const b = old || gl.createBuffer();
        gl.bindBuffer(kind, b); gl.bufferData(kind, data, gl.DYNAMIC_DRAW);
        return b;
      };
      if (!this.vao) this.vao = gl.createVertexArray();
      gl.bindVertexArray(this.vao);
      this.vb = buf(gl.ARRAY_BUFFER, vertices, this.vb);
      [3, 3, 3, 4, 4].reduce((at, n, i) => {
        gl.enableVertexAttribArray(i);
        gl.vertexAttribPointer(i, n, gl.FLOAT, false, 68, at * 4);
        return at + n;
      }, 0);
      const all = new Uint32Array(solid.length + glass.length);
      all.set(solid); all.set(glass, solid.length);
      this.ib = buf(gl.ELEMENT_ARRAY_BUFFER, all, this.ib);
      this.count = [solid.length, glass.length];

      if (!this.lineVao) {
        this.lineVao = gl.createVertexArray();
        gl.bindVertexArray(this.lineVao);
        buf(gl.ARRAY_BUFFER, new Float32Array([0, -1, 1, -1, 0, 1, 1, 1]));
        gl.enableVertexAttribArray(2);
        gl.vertexAttribPointer(2, 2, gl.FLOAT, false, 0, 0);
      }
      gl.bindVertexArray(this.lineVao);
      this.eb = buf(gl.ARRAY_BUFFER, edges, this.eb);
      for (const [i, at] of [[0, 0], [1, 12]]) {
        gl.enableVertexAttribArray(i);
        gl.vertexAttribPointer(i, 3, gl.FLOAT, false, 24, at);
        gl.vertexAttribDivisor(i, 1);
      }
      this.edges = edges.length / 6;
      gl.bindVertexArray(null);

      const [x0, y0, z0, x1, y1, z1] = bounds;
      const k = 1 / Math.max(span, 1);
      this.fit = [(x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2, k];
      this.floorAt = (y0 - y1) / 2 * k;
      this.corner = [(x0 - x1) / 2 * k, -this.fit[2] * k];
      this.frosted = hasFrosted;
      this.version = (this.version || 0) + 1;
      this.floorSets = 0;
      for (const m of this.maps) if (m) m.key = "";
    }

    // The solid as each small light of a set sees it.
    look(set, rig) {
      const gl = this.gl;
      const key = this.version + "|" + set + "|" + rig.toFixed(3);
      const m = this.maps[0];
      if (m.key === key) return m;
      m.key = key;
      const c = Math.cos(rig), s = Math.sin(rig);
      const S = SETS[set];
      const dir = [], lx = [], ly = [];
      gl.useProgram(this.p.depth.p);
      gl.uniform4fv(this.p.depth.u.uFit, this.fit);
      gl.bindVertexArray(this.vao);
      gl.viewport(0, 0, this.depthSize, this.depthSize);
      gl.disable(gl.BLEND); gl.enable(gl.DEPTH_TEST); gl.depthMask(true); gl.disable(gl.CULL_FACE);
      gl.enable(gl.POLYGON_OFFSET_FILL); gl.polygonOffset(1.1, 2);
      for (let i = 0; i < LIGHTS; i++) {
        const d0 = S.dirs[i];
        const d = [d0[0] * c + d0[2] * s, d0[1], -d0[0] * s + d0[2] * c];
        const x = norm(cross(Math.abs(d[1]) > 0.95 ? [0, 0, 1] : [0, 1, 0], d)), y = cross(d, x);
        dir.push(...d, S.power[i]); lx.push(...x); ly.push(...y);
        gl.bindFramebuffer(gl.FRAMEBUFFER, m.fbs[i]);
        gl.clear(gl.DEPTH_BUFFER_BIT);
        gl.uniform3fv(this.p.depth.u.uX, x); gl.uniform3fv(this.p.depth.u.uY, y); gl.uniform3fv(this.p.depth.u.uD, d);
        gl.drawElements(gl.TRIANGLES, this.count[0], gl.UNSIGNED_INT, 0);
      }
      gl.disable(gl.POLYGON_OFFSET_FILL);
      m.dir = dir; m.lx = lx; m.ly = ly;
      return m;
    }

    lit(u, m) {
      const gl = this.gl;
      gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D_ARRAY, m.tex);
      gl.uniform1i(u.uSeen, 1);
      gl.uniform4fv(u.uDir, m.dir); gl.uniform3fv(u.uLx, m.lx); gl.uniform3fv(u.uLy, m.ly);
      gl.uniform1f(u.uFloorAt, this.floorAt);
      if (u.uExp) gl.uniform1f(u.uExp, EXPOSURE);
    }

    // One more set of lights in the floor's own picture.
    lightFloor(m) {
      const gl = this.gl, { p, u } = this.p.floorLight;
      gl.bindFramebuffer(gl.FRAMEBUFFER, this.floorFb);
      gl.viewport(0, 0, FLOOR, FLOOR);
      gl.useProgram(p); this.lit(u, m);
      gl.uniform2f(u.uMid, 0, 0);
      gl.disable(gl.DEPTH_TEST);
      this.over(this.floorSets);
      gl.bindVertexArray(this.empty); gl.drawArrays(gl.TRIANGLES, 0, 3);
      gl.disable(gl.BLEND);
      this.floorSets++;
    }

    // Averages the next picture in with the [n] already there.
    over(n) {
      const gl = this.gl;
      if (n === 0) { gl.disable(gl.BLEND); return; }
      gl.enable(gl.BLEND); gl.blendColor(0, 0, 0, 1 / (n + 1));
      gl.blendFunc(gl.CONSTANT_ALPHA, gl.ONE_MINUS_CONSTANT_ALPHA);
    }

    sized(w, h) {
      if (this.size[0] === w && this.size[1] === h) return;
      const gl = this.gl;
      for (const x of this.made || []) x();
      this.made = [];
      const keep = (o, f) => { this.made.push(() => gl[f](o)); return o; };
      this.canvas.width = w; this.canvas.height = h;
      const store = (format) => {
        const r = keep(gl.createRenderbuffer(), "deleteRenderbuffer");
        gl.bindRenderbuffer(gl.RENDERBUFFER, r);
        gl.renderbufferStorageMultisample(gl.RENDERBUFFER, this.samples, format, w, h);
        return r;
      };
      const colour = store(gl.SRGB8_ALPHA8), depth = store(gl.DEPTH_COMPONENT24);
      this.main = keep(gl.createFramebuffer(), "deleteFramebuffer");
      gl.bindFramebuffer(gl.FRAMEBUFFER, this.main);
      gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.RENDERBUFFER, colour);
      gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, depth);
      const levels = (a, b) => Math.min(5, 1 + Math.floor(Math.log2(Math.max(a, b))));
      const tex = (a, b, f, l) => keep(this.texture(a, b, f, l), "deleteTexture");
      const fb = (t) => keep(this.frame(t), "deleteFramebuffer");
      this.oneTex = tex(w, h, gl.SRGB8_ALPHA8, levels(w, h)); this.one = fb(this.oneTex);
      this.sumTex = tex(w, h, this.deep ? gl.RGBA16F : gl.SRGB8_ALPHA8); this.sum = fb(this.sumTex);
      const mw = this.mw = Math.max(2, w >> 1), mh = this.mh = Math.max(2, h >> 1);
      this.mirTex = tex(mw, mh, gl.SRGB8_ALPHA8, levels(mw, mh)); this.mir = fb(this.mirTex);
      const md = keep(gl.createRenderbuffer(), "deleteRenderbuffer");
      gl.bindRenderbuffer(gl.RENDERBUFFER, md);
      gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT24, mw, mh);
      gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, md);
      this.size = [w, h];
    }

    // The eye, exactly as `EyeSpace` has it: the same turn, the same
    // distance and the same size on the screen, so what is drawn here and
    // what a tap picks are one picture. [jx], [jy] nudge it by less than a
    // pixel, to smooth the edges of a still picture.
    see(c, w, h, jx, jy) {
      const y = c.yaw * Math.PI / 180, p = c.pitch * Math.PI / 180;
      const cy = Math.cos(y), sy = Math.sin(y), cp = Math.cos(p), sp = Math.sin(p);
      const right = [cy, 0, sy];
      const up = [sy * sp, cp, -cy * sp];
      const to = [-sy * cp, sp, cy * cp];
      const k = this.fit[3];
      const mid = [0, 1, 2].map((i) => (c.centre[i] - this.fit[i]) * k);
      const D = c.eye * k, z = c.zoom, px = c.scale / k;
      const sx = 2 * z * px / w, syy = 2 * z * px / h;
      const persp = c.perspective ? 1 / D : 0;
      const near = Math.max(0.02, D - 3), far = D + 6;
      const A = 2 / (far - near), B = -(far + near) / (far - near);
      const m = new Float32Array(16);
      const row = (r, v, t) => { for (let i = 0; i < 3; i++) m[i * 4 + r] = v[i]; m[12 + r] = t; };
      const W = to.map((v) => -v * persp), wt = 1 + persp * dot(to, mid);
      // Depth: what is on the screen divided by the same w.
      let Z, zt;
      const t0 = -dot(to, mid);
      if (persp) {
        const a = (far + near) / (far - near) , b = -2 * far * near / (far - near);
        // away = D - ez ; w = away / D
        Z = to.map((v) => -v * a / D); zt = ((D - t0) * a + b) / D;
      } else { Z = to.map((v) => -v * A); zt = (D - t0) * A + B; }
      const wt2 = persp ? (D - t0) / D : 1;
      const X = right.map((v, i) => v * sx + W[i] * jx * 2 / w);
      const Y = up.map((v, i) => v * syy + W[i] * jy * 2 / h);
      row(0, X, -dot(right, mid) * sx + wt2 * jx * 2 / w);
      row(1, Y, -dot(up, mid) * syy + wt2 * jy * 2 / h);
      row(2, Z, zt); row(3, W, wt2);
      const eye = c.perspective ? [mid[0] + to[0] * D, mid[1] + to[1] * D, mid[2] + to[2] * D, 1] : [...to, 0];
      return { m, eye };
    }

    studio(u, o, w, h) {
      const gl = this.gl;
      if (u.uNight) gl.uniform1f(u.uNight, o.night ? 1 : 0);
      if (u.uView) gl.uniform2f(u.uView, w, h);
    }

    model(cam, o, m, w, h, mirror, turn) {
      const gl = this.gl, { p, u } = this.p.model;
      gl.useProgram(p); this.studio(u, o, w, h); this.lit(u, m);
      gl.uniformMatrix4fv(u.uSee, false, cam.m); gl.uniform4fv(u.uFit, this.fit);
      gl.uniform4fv(u.uEye, cam.eye);
      gl.uniform1f(u.uMirror, mirror ? this.floorAt : -10); gl.uniform1f(u.uFade, 5);
      gl.uniform1f(u.uClay, o.clay ? 1 : 0); gl.uniform1f(u.uTurn, turn);
      const c = Math.cos(o.rig), s = Math.sin(o.rig);
      gl.uniform2f(u.uRig, c, s);
      if (!this.boxes) {
        const at = [], x = [], y = [], z = [];
        for (const b of BOXES) {
          const n = norm(b.at), r = norm(cross([0, 1, 0], n)), t = cross(n, r);
          const c = Math.cos(b.lean || 0), s = Math.sin(b.lean || 0);
          at.push(...b.at);
          x.push(...r.map((v, i) => v * c + t[i] * s));
          y.push(...t.map((v, i) => v * c - r[i] * s)); z.push(b.w, b.h, b.power);
        }
        this.boxes = [at, x, y, z];
      }
      gl.uniform3fv(u.uBoxAt, this.boxes[0]); gl.uniform3fv(u.uBoxX, this.boxes[1]);
      gl.uniform3fv(u.uBoxY, this.boxes[2]); gl.uniform3fv(u.uBoxS, this.boxes[3]);
      gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, null); gl.uniform1i(u.uBehind, 0);
      gl.bindVertexArray(this.vao);
      gl.enable(gl.DEPTH_TEST); gl.depthFunc(gl.LEQUAL); gl.depthMask(true); gl.disable(gl.BLEND);
      gl.uniform1i(u.uPass, 0);
      gl.drawElements(gl.TRIANGLES, this.count[0], gl.UNSIGNED_INT, 0);
      if (!this.count[1]) return;
      const at = this.count[0] * 4;
      gl.depthMask(false);
      const frost = this.frosted && !mirror;
      const panes = (pass) => {
        gl.uniform1i(u.uPass, pass);
        gl.drawElements(gl.TRIANGLES, this.count[1], gl.UNSIGNED_INT, at);
      };
      gl.uniform1f(u.uFrost, frost ? 1 : 0);
      gl.enable(gl.BLEND); gl.blendFuncSeparate(gl.ZERO, gl.SRC_COLOR, gl.ZERO, gl.ONE);
      panes(1);
      if (frost) {
        // What is behind frosted glass is looked at, not only tinted.
        this.resolve();
        gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, this.oneTex); gl.generateMipmap(gl.TEXTURE_2D);
        gl.bindFramebuffer(gl.FRAMEBUFFER, this.main);
        gl.disable(gl.BLEND); panes(3); gl.enable(gl.BLEND);
      }
      gl.blendFuncSeparate(gl.ONE, gl.ONE, gl.ZERO, gl.ONE);
      panes(2);
      gl.disable(gl.BLEND); gl.depthMask(true);
    }

    resolve() {
      const gl = this.gl, [w, h] = this.size;
      gl.bindFramebuffer(gl.READ_FRAMEBUFFER, this.main); gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, this.one);
      gl.blitFramebuffer(0, 0, w, h, 0, 0, w, h, gl.COLOR_BUFFER_BIT, gl.NEAREST);
    }

    // One picture. [n] is how many of this very view are already in it.
    draw(c, o, w, h, n) {
      const gl = this.gl;
      this.sized(w, h);
      // The lights stay where they are while you walk round the front, and
      // are carried round as you go behind, so neither side is ever dark.
      const y = c.yaw * Math.PI / 180;
      o.rig = -(y - Math.sin(2 * y) / 2);
      if (this.rig === undefined || Math.abs(this.rig - o.rig) > 0.02) { this.rig = o.rig; this.floorSets = 0; }
      o.rig = this.rig;
      for (let i = 0; i < (o.quick ? 2 : 3) && this.floorSets < FLOORSETS; i++)
        this.lightFloor(this.look(this.floorSets, o.rig));
      const m = this.look(n % STILL, o.rig);

      const j = n === 0 ? [0.5, 0.5] : spread(n);
      const cam = this.see(c, w, h, j[0] - 0.5, j[1] - 0.5);
      const above = c.pitch > -1 && !o.noFloor;
      gl.disable(gl.CULL_FACE);
      if (above && !o.grid) {
        gl.bindFramebuffer(gl.FRAMEBUFFER, this.mir); gl.viewport(0, 0, this.mw, this.mh);
        gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
        this.model(cam, o, m, this.mw, this.mh, true, n / STILL);
        gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, this.mirTex); gl.generateMipmap(gl.TEXTURE_2D);
      }

      gl.bindFramebuffer(gl.FRAMEBUFFER, this.main); gl.viewport(0, 0, w, h);
      gl.clear(gl.DEPTH_BUFFER_BIT); gl.disable(gl.DEPTH_TEST); gl.disable(gl.BLEND);
      gl.useProgram(this.p.sweep.p); this.studio(this.p.sweep.u, o, w, h);
      gl.bindVertexArray(this.empty); gl.drawArrays(gl.TRIANGLES, 0, 3);
      if (above) {
        const { p, u } = this.p.floor;
        gl.useProgram(p); this.studio(u, o, w, h);
        gl.uniformMatrix4fv(u.uSee, false, cam.m); gl.uniform1f(u.uFloorAt, this.floorAt);
        gl.uniform2f(u.uMid, 0, 0); gl.uniform4fv(u.uEye, cam.eye);
        gl.uniform1f(u.uGrid, o.grid ? 1 : 0); gl.uniform1f(u.uShine, o.grid ? 0 : 1);
        gl.uniform1f(u.uUnit, this.fit[3]); gl.uniform2fv(u.uCorner, this.corner); gl.uniform1f(u.uTurn, n / STILL);
        gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, this.floorTex); gl.uniform1i(u.uFloorLight, 0);
        gl.activeTexture(gl.TEXTURE2); gl.bindTexture(gl.TEXTURE_2D, this.mirTex); gl.uniform1i(u.uMirrored, 2);
        gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
      }
      this.model(cam, o, m, w, h, false, n / STILL);
      if (o.lines && this.edges) {
        const { p, u } = this.p.line;
        gl.useProgram(p); gl.uniformMatrix4fv(u.uSee, false, cam.m); gl.uniform4fv(u.uFit, this.fit);
        gl.uniform2f(u.uView, w, h); gl.uniform1f(u.uWide, o.lines);
        gl.uniform4fv(u.uInk, o.night ? [0.86, 0.87, 0.88, 0.6] : [0.1, 0.1, 0.11, 0.62]);
        gl.enable(gl.DEPTH_TEST); gl.depthMask(false); gl.enable(gl.BLEND);
        gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
        gl.bindVertexArray(this.lineVao);
        gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, this.edges);
        gl.disable(gl.BLEND); gl.depthMask(true);
      }
      this.resolve();

      gl.disable(gl.DEPTH_TEST); gl.bindVertexArray(this.empty);
      gl.activeTexture(gl.TEXTURE0);
      gl.bindFramebuffer(gl.FRAMEBUFFER, this.sum); gl.viewport(0, 0, w, h);
      gl.bindTexture(gl.TEXTURE_2D, this.oneTex); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAX_LOD, 0);
      gl.useProgram(this.p.copy.p); gl.uniform1i(this.p.copy.u.uFrom, 0);
      this.over(n); gl.drawArrays(gl.TRIANGLES, 0, 3); gl.disable(gl.BLEND);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAX_LOD, 1000);
    }

    show() {
      const gl = this.gl, [w, h] = this.size;
      gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, w, h);
      gl.disable(gl.DEPTH_TEST); gl.disable(gl.BLEND); gl.bindVertexArray(this.empty);
      gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, this.sumTex);
      gl.useProgram(this.p.show.p); gl.uniform1i(this.p.show.u.uFrom, 0);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    }
  }

  window.proframeStudio = { make: () => Stage.make(), still: STILL };
})();
