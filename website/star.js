/* Mira yıldızı: Three.js sahnesi.
   Kamera, z = 0 düzleminde 1 birim = 1 CSS pikseli olacak şekilde kurulur; böylece site.js yıldızı
   ve yörüngedeki HTML panelleri aynı koordinatlarla yerleştirebilir. */
import {
  WebGLRenderer, Scene, PerspectiveCamera, Mesh, Points, BufferGeometry, BufferAttribute,
  IcosahedronGeometry, PlaneGeometry, ShaderMaterial, Vector3, Vector2,
  CustomBlending, OneFactor, OneMinusSrcAlphaFactor, AddEquation, Group,
} from "./vendor/three.js";

export const CAMERA_DISTANCE = 1600;

const NOISE = /* glsl */ `
  vec3 hash3(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return -1.0 + 2.0 * fract((p.xxy + p.yxx) * p.zyx);
  }
  float noise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return mix(
      mix(mix(dot(hash3(i), f), dot(hash3(i + vec3(1,0,0)), f - vec3(1,0,0)), u.x),
          mix(dot(hash3(i + vec3(0,1,0)), f - vec3(0,1,0)), dot(hash3(i + vec3(1,1,0)), f - vec3(1,1,0)), u.x), u.y),
      mix(mix(dot(hash3(i + vec3(0,0,1)), f - vec3(0,0,1)), dot(hash3(i + vec3(1,0,1)), f - vec3(1,0,1)), u.x),
          mix(dot(hash3(i + vec3(0,1,1)), f - vec3(0,1,1)), dot(hash3(i + vec3(1,1,1)), f - vec3(1,1,1)), u.x), u.y), u.z);
  }
`;

const STAR_VERT = /* glsl */ `
  uniform float uTime, uFlare, uPullAmt, uRelief;
  uniform vec3 uPull;
  varying vec3 vPos, vNormalV, vView;
  ${NOISE}
  void main() {
    vec3 n = normalize(position);
    float breathe = noise(n * 1.3 + uTime * 0.22) * 0.055 + noise(n * 2.6 - uTime * 0.3) * 0.02;
    // Yıldız imlece doğru hafifçe kabarır.
    float pull = pow(max(dot(n, uPull), 0.0), 5.0) * uPullAmt * 0.16;
    float d = 1.0 + breathe * uRelief * (1.0 + uFlare * 1.6) + pull + uFlare * 0.06;
    vPos = n;
    vec4 mv = modelViewMatrix * vec4(n * d, 1.0);
    vNormalV = normalize(normalMatrix * n);
    vView = normalize(-mv.xyz);
    gl_Position = projectionMatrix * mv;
  }
`;

const STAR_FRAG = /* glsl */ `
  precision highp float;
  uniform float uTime, uFlare;
  uniform vec3 uDeep, uMid, uHot, uRim;
  varying vec3 vPos, vNormalV, vView;
  ${NOISE}
  void main() {
    float t = uTime * 0.12;
    vec3 p = vPos * 1.55;
    // Alan bükme: dev konveksiyon hücreleri birbirine karışır.
    vec3 w = vec3(noise(p + t), noise(p + vec3(5.2, 1.3, 2.8) - t), noise(p + vec3(2.1, 7.7, 4.4) + t * 0.7));
    float cells = noise(p * 1.25 + w * 2.1);
    float fine = noise(p * 5.5 + w * 3.0 + t * 2.0);
    float v = 0.5 + cells * 0.95 + fine * 0.13;

    float facing = clamp(dot(normalize(vNormalV), normalize(vView)), 0.0, 1.0);
    // Işık sol üstten gelir gibi: küre hacmi okunur.
    float key = dot(normalize(vNormalV), normalize(vec3(-0.45, 0.6, 0.65))) * 0.5 + 0.5;
    v = v * 0.72 + key * 0.36 - 0.08 + uFlare * 0.28;

    vec3 col = mix(uDeep, uMid, smoothstep(0.18, 0.56, v));
    col = mix(col, uHot, smoothstep(0.52, 0.92, v));
    float rim = pow(1.0 - facing, 2.6);
    col = mix(col, uRim, rim * 0.85);
    col += uHot * uFlare * 0.12;
    gl_FragColor = vec4(col, 1.0);
  }
`;

const GLOW_VERT = /* glsl */ `
  varying vec2 vUv;
  void main() { vUv = position.xy; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }
`;

const GLOW_FRAG = /* glsl */ `
  precision highp float;
  uniform float uTime, uFlare, uGlow;
  uniform vec3 uMid, uRim;
  varying vec2 vUv;
  ${NOISE}
  void main() {
    float d = length(vUv) * 3.4;
    vec2 dir = vUv / max(length(vUv), 1e-4);
    float streaks = noise(vec3(dir * 2.4, d * 0.55 - uTime * 0.35)) + 0.5 * noise(vec3(dir * 6.0, d * 0.8 - uTime * 0.6));
    float e = max(d - 0.92, 0.0);
    float halo = exp(-e * (2.3 - uFlare * 0.9)) * (0.62 + streaks * 0.55);
    float a = halo * smoothstep(3.4, 2.0, d) * uGlow * (1.0 + uFlare * 0.7);
    vec3 col = mix(uRim, uMid, smoothstep(1.0, 2.0, d));
    // Alfa renkten düşük: ışık gökyüzünün üstüne yarı yarıya eklenir.
    gl_FragColor = vec4(col * a, a * 0.55);
  }
`;

const DUST_VERT = /* glsl */ `
  attribute vec4 aSeed;
  attribute vec3 aDir;
  uniform float uTime, uBelt, uShell, uTail, uSize, uRadius, uDpr, uDist;
  uniform vec2 uTailVec;
  varying float vAlpha, vMix;
  void main() {
    // Kuşak: yıldızın çevresinde eğik bir halka.
    float rad = 1.42 + aSeed.y * aSeed.y * 1.15;
    float ang = aSeed.x * 6.28318 + uTime * 0.42 / rad;
    vec3 belt = vec3(cos(ang) * rad, (aSeed.z - 0.5) * 0.14, sin(ang) * rad);
    float c = cos(0.36), s = sin(0.36);
    belt = vec3(belt.x, belt.y * c - belt.z * s, belt.y * s + belt.z * c);
    c = cos(-0.42); s = sin(-0.42);
    belt = vec3(belt.x * c - belt.y * s, belt.x * s + belt.y * c, belt.z);

    // Kabuk: hiçbir parçanın çıkamadığı küre.
    float a2 = uTime * 0.16;
    vec3 shell = aDir * (1.5 + 0.03 * sin(uTime * 1.4 + aSeed.x * 40.0));
    shell = vec3(shell.x * cos(a2) + shell.z * sin(a2), shell.y, -shell.x * sin(a2) + shell.z * cos(a2));

    // Kuyruk: yıldızın arkasında kalan iz.
    float along = fract(aSeed.x + uTime * 0.035);
    float spread = 0.45 + along * 1.9;
    vec2 side = vec2(-uTailVec.y, uTailVec.x) / max(length(uTailVec), 1e-4);
    vec2 g = (vec2(aSeed.y, aSeed.z) - 0.5) * vec2(aSeed.w * 2.0);
    vec3 tail = vec3(uTailVec * along + side * (g.x * spread + sin(along * 9.0 + uTime * 0.4 + aSeed.w) * 0.12 * along), g.y * spread);

    float sum = max(uBelt + uShell + uTail, 1e-3);
    vec3 pos = (belt * uBelt + shell * uShell + tail * uTail) / sum;
    vec4 mv = modelViewMatrix * vec4(pos, 1.0);
    gl_Position = projectionMatrix * mv;
    float size = mix(1.1, 3.4, aSeed.w * aSeed.w);
    gl_PointSize = size * uDpr * uSize * (uDist / -mv.z);
    float tailFade = (1.0 - along) * smoothstep(0.0, 0.04, along);
    vAlpha = min(sum, 1.0) * mix(0.9, tailFade, uTail / sum);
    vMix = aSeed.y;
  }
`;

const DUST_FRAG = /* glsl */ `
  precision highp float;
  uniform vec3 uRim, uHot;
  varying float vAlpha, vMix;
  void main() {
    float d = length(gl_PointCoord - 0.5);
    float a = smoothstep(0.5, 0.32, d) * vAlpha;
    if (a < 0.01) discard;
    gl_FragColor = vec4(mix(uRim, uHot, vMix) * a, a);
  }
`;

/* Parlama dalgası: yıldızdan kopup genişleyen toz kabuğu. */
const WAVE_VERT = /* glsl */ `
  attribute vec3 aDir;
  uniform float uAge, uDpr;
  varying float vAlpha;
  void main() {
    float r = 1.0 + (1.0 - pow(1.0 - uAge, 2.4)) * 2.6;
    vec4 mv = modelViewMatrix * vec4(aDir * r, 1.0);
    gl_Position = projectionMatrix * mv;
    gl_PointSize = mix(3.6, 1.2, uAge) * uDpr;
    float edge = 1.0 - abs(normalize(normalMatrix * aDir).z);
    vAlpha = (1.0 - uAge) * (0.15 + 0.85 * edge * edge);
  }
`;

/* Sabit tohumlu rastgelelik: tozlar her açılışta (ve filmin her karesinde) aynı yerdedir. */
function seeded(a) {
  return () => {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export function createStar(canvas, { distance = CAMERA_DISTANCE, relief = 1, ...options } = {}) {
  const random = seeded(332);
  const renderer = new WebGLRenderer({ canvas, alpha: true, antialias: true, powerPreference: "high-performance", ...options });
  renderer.setClearColor(0x000000, 0);
  const scene = new Scene();
  const camera = new PerspectiveCamera(40, 1, 10, 6000);
  camera.position.z = distance;

  const premultiplied = {
    transparent: true, depthWrite: false,
    blending: CustomBlending, blendEquation: AddEquation, blendSrc: OneFactor, blendDst: OneMinusSrcAlphaFactor,
  };

  function makeStar(detail) {
    const u = {
      uTime: { value: 0 }, uFlare: { value: 0 }, uGlow: { value: 1 }, uRelief: { value: relief },
      uDeep: { value: new Vector3() }, uMid: { value: new Vector3() },
      uHot: { value: new Vector3() }, uRim: { value: new Vector3() },
      uPull: { value: new Vector3(0, 0, 1) }, uPullAmt: { value: 0 },
    };
    const group = new Group();
    const body = new Mesh(new IcosahedronGeometry(1, detail), new ShaderMaterial({ uniforms: u, vertexShader: STAR_VERT, fragmentShader: STAR_FRAG }));
    const glow = new Mesh(new PlaneGeometry(2, 2), new ShaderMaterial({ uniforms: u, vertexShader: GLOW_VERT, fragmentShader: GLOW_FRAG, ...premultiplied }));
    glow.scale.setScalar(3.4);
    glow.position.z = -0.35;
    glow.renderOrder = -1;
    group.add(glow, body);
    scene.add(group);
    return { group, body, u };
  }

  const A = makeStar(56);
  const B = makeStar(28);

  const COUNT = 5200;
  const seeds = new Float32Array(COUNT * 4);
  const dirs = new Float32Array(COUNT * 3);
  for (let i = 0; i < COUNT; i++) {
    for (let k = 0; k < 4; k++) seeds[i * 4 + k] = random();
    const y = 1 - (2 * (i + 0.5)) / COUNT, r = Math.sqrt(1 - y * y), a = i * 2.399963;
    dirs.set([Math.cos(a) * r, y, Math.sin(a) * r], i * 3);
  }
  const dustGeo = new BufferGeometry();
  dustGeo.setAttribute("position", new BufferAttribute(dirs, 3));
  dustGeo.setAttribute("aDir", new BufferAttribute(dirs, 3));
  dustGeo.setAttribute("aSeed", new BufferAttribute(seeds, 4));
  const dustU = {
    uTime: A.u.uTime, uRim: A.u.uRim, uHot: A.u.uHot, uDpr: { value: 1 }, uDist: { value: distance },
    uBelt: { value: 1 }, uShell: { value: 0 }, uTail: { value: 0 }, uSize: { value: 1 }, uRadius: { value: 1 },
    uTailVec: { value: new Vector2(-6, -3) },
  };
  const dust = new Points(dustGeo, new ShaderMaterial({ uniforms: dustU, vertexShader: DUST_VERT, fragmentShader: DUST_FRAG, ...premultiplied }));
  dust.frustumCulled = false;
  scene.add(dust);

  const waves = [0, 1, 2].map(() => {
    const u = { uAge: { value: 1 }, uDpr: dustU.uDpr, uRim: A.u.uRim, uHot: A.u.uHot };
    const p = new Points(dustGeo, new ShaderMaterial({
      uniforms: u, vertexShader: WAVE_VERT, ...premultiplied,
      fragmentShader: DUST_FRAG.replace("varying float vAlpha, vMix;", "varying float vAlpha;").replace("vMix", "0.3"),
    }));
    p.frustumCulled = false;
    p.visible = false;
    scene.add(p);
    return { p, u };
  });
  let nextWave = 0;

  let W = 0, H = 0, dpr = 1;
  function resize(w, h, ratio) {
    W = w; H = h; dpr = ratio;
    renderer.setPixelRatio(ratio);
    renderer.setSize(w, h, false);
    camera.aspect = w / h;
    camera.fov = (2 * Math.atan(h / 2 / distance) * 180) / Math.PI;
    camera.updateProjectionMatrix();
    dustU.uDpr.value = ratio;
  }

  const place = (g, x, y, r) => { g.position.set(x - W / 2, H / 2 - y, 0); g.scale.setScalar(Math.max(r, 0.001)); };
  let flare = 0, time = 0;

  return {
    resize,
    get dpr() { return dpr; },
    flare(power = 1) {
      flare = Math.min(1.2, flare + power);
      if (power < 0.5) return;
      const wv = waves[nextWave++ % waves.length];
      wv.u.uAge.value = 0;
      wv.p.visible = true;
    },
    /* Tanıtım filmi için: her şey verilen andan hesaplanır, önceki kareye bağlı değildir.
       waves: parlama dalgalarının yaşları (0 ile 1 arası). */
    renderAt(s, at, flareNow = 0, ages = []) {
      time = at;
      flare = flareNow;
      waves.forEach((wv, i) => {
        wv.p.visible = ages[i] !== undefined;
        if (wv.p.visible) wv.u.uAge.value = ages[i];
      });
      this.render({ px: 0, py: 0, mx: -1e5, my: -1e5, pointer: false, ...s }, 0);
      renderer.getContext().finish();
    },
    render(s, dt) {
      time += dt;
      // Sakin nabız: gerçek Mira gibi hızlı parlar, yavaş söner.
      const ph = (time % 7) / 7;
      const pulse = Math.exp(-ph * 4) * (1 - Math.exp(-ph * 40)) * 0.35;
      flare *= Math.exp(-dt * 2.2);
      A.u.uTime.value = time;
      B.u.uTime.value = time * 1.4 + 20;
      A.u.uFlare.value = flare + pulse;
      B.u.uFlare.value = flare * 0.6;

      place(A.group, s.x, s.y, s.r * (1 + pulse * 0.05));
      place(B.group, s.x2, s.y2, s.r2);
      B.group.visible = s.r2 > 1;
      A.body.rotation.set(s.py * 0.35, time * 0.05 + s.px * 0.5, 0.2);
      B.body.rotation.y = -time * 0.09;

      for (const k of ["Deep", "Mid", "Hot", "Rim"]) {
        A.u["u" + k].value.fromArray(s.a[k]);
        B.u["u" + k].value.fromArray(s.b[k]);
      }
      A.u.uGlow.value = s.glow;
      B.u.uGlow.value = s.glow * 0.9;

      // İmleç yönü (yıldızın kendi eksenine çevrilir)
      const dx = (s.mx - s.x) / s.r, dy = -(s.my - s.y) / s.r, dist = Math.hypot(dx, dy);
      const near = Math.max(0, 1 - Math.max(0, dist - 0.6) / 1.5);
      A.u.uPullAmt.value += (near * (s.pointer ? 1 : 0) - A.u.uPullAmt.value) * Math.min(1, dt * 5);
      const pull = new Vector3(dx, dy, Math.max(0.35, 1 - dist * 0.6)).normalize();
      pull.applyQuaternion(A.body.quaternion.clone().invert());
      A.u.uPull.value.lerp(pull, Math.min(1, dt * 6)).normalize();

      place(dust, s.x, s.y, s.r);
      dustU.uBelt.value = s.belt;
      dustU.uShell.value = s.shell;
      dustU.uTail.value = s.tail;
      dustU.uSize.value = s.dust;
      dustU.uTailVec.value.set(s.tx / s.r, -s.ty / s.r);
      dust.visible = s.belt + s.shell + s.tail > 0.01;

      for (const wv of waves) {
        if (!wv.p.visible) continue;
        wv.u.uAge.value += dt / 1.7;
        if (wv.u.uAge.value >= 1) { wv.p.visible = false; continue; }
        place(wv.p, s.x, s.y, s.r);
      }
      renderer.render(scene, camera);
    },
  };
}
