#if canImport(Metal)
/// 화면에 그리는 코드. 패키지에 넣은 채 실행 때 컴파일하므로 따로 준비할 것이 없다.
let dogShaderSource = """
#include <metal_stdlib>
using namespace metal;
struct Frame { float4x4 vp; float4 eye; float4 fur; };          // fur: 겹 수, 무늬 촘촘함, 숨, 털로 칠 가장 짧은 길이
struct Part { float4x4 m; float4 n0, n1, n2; float4 color; };    // color.w: 반짝임
struct Out { float4 pos [[position]]; float3 w; float3 n; float3 c; float3 r; float layer; float fur; };

static float3 light(float3 albedo, float3 n, float3 w, float3 eye, float gloss) {
  float3 L = normalize(float3(.36, .76, .42)), V = normalize(eye - w);
  float up = n.y * .5 + .5, d = saturate(dot(n, L) * .85 + .15);
  float3 sky = float3(.82, .92, 1.), ground = float3(.33, .32, .24);
  float3 c = albedo * (mix(ground, sky, up) * .56 + float3(1., .90, .74) * d * .98);
  float3 h = normalize(L + V); c += gloss * pow(saturate(dot(n, h)), 40.) * 1.2;
  c *= 1.08; float3 hi = .7 + .3 * (1. - exp(-(c - .7) / .3)); return select(c, hi, c > .7);
}
static float hash(float3 p) { p = fract(p * .3183099 + .1); p *= 17.; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }

vertex Out furVertex(uint v [[vertex_id]], uint inst [[instance_id]], const device float3 *pos [[buffer(0)]], const device float3 *nor [[buffer(1)]],
                     const device float4 *col [[buffer(2)]], const device ushort4 *ji [[buffer(3)]], const device float4 *jw [[buffer(4)]],
                     constant Frame &f [[buffer(5)]], constant float4x4 *bone [[buffer(6)]]) {
  float layer = f.fur.x > 0. ? float(inst) / f.fur.x : 0.; float3 p = pos[v], n = nor[v], lay = float3(-.8, -.45, 0.); float fur = col[v].w;
  float3 comb = normalize(lay - n * dot(lay, n) + 1e-4); p += n * fur * layer * .66 + comb * fur * layer * layer * .95;
  float4x4 m = bone[ji[v].x] * jw[v].x + bone[ji[v].y] * jw[v].y + bone[ji[v].z] * jw[v].z + bone[ji[v].w] * jw[v].w;
  Out o; float4 w = m * float4(p, 1.); o.w = w.xyz; o.n = (m * float4(n, 0.)).xyz; o.c = col[v].rgb; o.r = pos[v]; o.layer = layer; o.fur = fur; o.pos = f.vp * w; return o;
}
fragment float4 furFragment(Out i [[stage_in]], constant Frame &f [[buffer(0)]]) {      // 바탕(겹 0)은 불투명, 나머지 겹은 안쪽부터 반투명하게 덧칠한다
  float3 c = i.c; float a = 1., m = f.fur.w;
  if (i.layer > 0.) {
    float3 q = i.r * f.fur.y * float3(.62, 1.3, 1.3); q += .9 * sin(q.yzx * .43 + 1.3 * sin(q.zxy * .29)); float3 fw = fwidth(q); q.y += 1.7 * sin(q.z * .23 + q.x * .17); q.z += 9. * hash(float3(floor(q.y), 3., 7.)); q.x += 9. * hash(float3(floor(q.y), floor(q.z), 5.));   // 줄마다 어긋나게 해서 격자무늬를 없앤다
    float3 cell = floor(q), d = fract(q) - .5; float h = hash(cell); d -= (fract(h * float3(13.7, 37.3, 71.1)) - .5) * .5; float k = (.40 + .66 * h) * (1. - .9 * dot(d, d)) - i.layer, w = min(length(fw), 1.4) * .42 + .10;
    float face = abs(dot(normalize(i.n), normalize(f.eye.xyz - i.w)));
    a = smoothstep(-w, w, k) * mix(1., .62, i.layer) * mix(1., smoothstep(0., .45, face), .75 * i.layer) * smoothstep(m, m * 2., i.fur); if (i.fur < m || a < .02) discard_fragment();
    c *= .66 + .44 * i.layer + .26 * (h - .5) * smoothstep(m, m * 5., i.fur);
  } else c *= mix(1., .70, smoothstep(m, m * 4., i.fur));
  c = mix(float3(dot(c, float3(.3, .59, .11))), c, .84) * .95; float3 n = normalize(i.n), V = normalize(f.eye.xyz - i.w); float rim = pow(1. - saturate(dot(n, V)), 3.);
  return float4((light(c, n, i.w, f.eye.xyz, 0.) + c * float3(1., .92, .78) * rim * .30) * a, a);
}
vertex Out partVertex(uint v [[vertex_id]], const device float3 *pos [[buffer(0)]], const device float3 *nor [[buffer(1)]], constant Frame &f [[buffer(5)]], constant Part &p [[buffer(6)]]) {
  Out o; float4 w = p.m * float4(pos[v], 1.); float3 n = nor[v]; o.w = w.xyz; o.n = p.n0.xyz * n.x + p.n1.xyz * n.y + p.n2.xyz * n.z; o.c = p.color.rgb; o.r = 0.; o.layer = p.color.w; o.fur = 0.; o.pos = f.vp * w; return o;
}
fragment float4 partFragment(Out i [[stage_in]], constant Frame &f [[buffer(0)]]) { return float4(light(i.c, normalize(i.n), i.w, f.eye.xyz, i.layer), 1.); }

struct Ground { float4 pos [[position]]; float2 xz; };
vertex Ground groundVertex(uint v [[vertex_id]], constant Frame &f [[buffer(5)]], constant float4 *blob [[buffer(6)]]) {
  float2 q = float2(v & 1 ? 1. : -1., v & 2 ? 1. : -1.) * blob[6].x; Ground o; o.xz = q; o.pos = f.vp * float4(q.x, 0., q.y, 1.); return o;
}
fragment float4 groundFragment(Ground i [[stage_in]], constant float4 *blob [[buffer(0)]]) {   // 발 네 개와 몸통 아래의 부드러운 그림자
  float keep = 1.;
  for (int k = 0; k < 4; k++) { float2 d = i.xz - blob[k].xy; keep *= 1. - blob[k].w * exp(-dot(d, d) / (blob[k].z * blob[k].z)); }
  float2 a = blob[4].xy, b = blob[5].xy, ab = b - a, d = i.xz - a; float t = saturate(dot(d, ab) / max(dot(ab, ab), 1e-6)); d -= ab * t;
  keep *= 1. - blob[4].w * exp(-dot(d, d) / (blob[4].z * blob[4].z)); return float4(0., 0., 0., 1. - keep);
}
"""
#endif
