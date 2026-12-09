//
//  SpatialFluidOrb.metal
//  AuraSonic
//
//  Real-time raymarched iridescent fluid-glass orb.
//
//  • Geometry : sphere SDF displaced by 3D FBM (bass), angular touch ripples,
//               treble micro-ripples, smooth-unioned orbiting satellites.
//  • Shading  : Schlick Fresnel rim, thin-film iridescence (view angle + mid),
//               per-channel chromatic refraction into a luminous swirling
//               interior with energy filaments, dual tilt-steered speculars,
//               subsurface glow, treble caustic sparkle, atmospheric corona.
//  • Output   : ACES filmic tonemap → sRGB encode → blue-noise-ish dither →
//               premultiplied alpha for a transparent CAMetalLayer.
//
//  `OrbUniforms` must stay byte-identical to the Swift struct in
//  OrbMetalView.swift (128 bytes, see offsets below).
//

#include <metal_stdlib>
using namespace metal;

// MARK: - Uniforms

struct OrbUniforms {
    float2 resolution;      // offset   0  (drawable size, pixels)
    float  time;            // offset   8  (seconds)
    float  bass;            // offset  12
    float  mid;             // offset  16
    float  treble;          // offset  20
    float  rms;             // offset  24
    float  _pad0;           // offset  28  (aligns `tilt` to 8)
    float2 tilt;            // offset  32  (x = roll, y = pitch, −1…1)
    float2 touchPoint;      // offset  40  (−1…1, y up)
    float  touchRipple;     // offset  48  (0…1 decaying pulse)
    float  resonanceBoost;  // offset  52  (0…1 hold)
    float  reduceMotion;    // offset  56  (0 or 1)
    float  _pad1;           // offset  60  (aligns colors to 16)
    float4 primaryColor;    // offset  64  (linear RGB, a unused)
    float4 secondaryColor;  // offset  80
    float4 accentColor;     // offset  96
    float4 glowColor;       // offset 112
};                          // size   128

static_assert(sizeof(OrbUniforms) == 128, "OrbUniforms layout must match Swift (128 bytes)");

struct OrbVertexOut {
    float4 position [[position]];
    float2 uv;
};

// MARK: - Full-screen triangle

vertex OrbVertexOut orbVertexShader(uint vid [[vertex_id]]) {
    // (0,0) (2,0) (0,2) → covers the viewport with a single triangle.
    float2 grid = float2(float((vid << 1) & 2u), float(vid & 2u));
    OrbVertexOut out;
    out.position = float4(grid * 2.0 - 1.0, 0.0, 1.0);
    out.uv = float2(grid.x, 1.0 - grid.y);
    return out;
}

// MARK: - Noise

static inline float hash13(float3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}

static inline float hash12(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

/// Smooth trilinear value noise in [0, 1].
static inline float valueNoise(float3 x) {
    float3 i = floor(x);
    float3 f = fract(x);
    float3 w = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i);
    float n100 = hash13(i + float3(1, 0, 0));
    float n010 = hash13(i + float3(0, 1, 0));
    float n110 = hash13(i + float3(1, 1, 0));
    float n001 = hash13(i + float3(0, 0, 1));
    float n101 = hash13(i + float3(1, 0, 1));
    float n011 = hash13(i + float3(0, 1, 1));
    float n111 = hash13(i + float3(1, 1, 1));
    float nx00 = mix(n000, n100, w.x);
    float nx10 = mix(n010, n110, w.x);
    float nx01 = mix(n001, n101, w.x);
    float nx11 = mix(n011, n111, w.x);
    return mix(mix(nx00, nx10, w.y), mix(nx01, nx11, w.y), w.z);
}

/// Signed FBM in roughly [−1, 1].
static inline float fbm(float3 p, int octaves) {
    float sum = 0.0;
    float amplitude = 0.5;
    for (int i = 0; i < octaves; ++i) {
        sum += amplitude * (valueNoise(p) * 2.0 - 1.0);
        p = p * 2.03 + float3(1.7, 9.2, 3.1);
        amplitude *= 0.5;
    }
    return sum;
}

// MARK: - Helpers

static inline float smin(float a, float b, float k) {
    float h = saturate(0.5 + 0.5 * (b - a) / k);
    return mix(b, a, h) - k * h * (1.0 - h);
}

static inline float3 rotateY(float3 p, float a) {
    float c = cos(a), s = sin(a);
    return float3(c * p.x + s * p.z, p.y, -s * p.x + c * p.z);
}

static inline float3 rotateX(float3 p, float a) {
    float c = cos(a), s = sin(a);
    return float3(p.x, c * p.y - s * p.z, s * p.y + c * p.z);
}

static inline float3 acesFilm(float3 x) {
    return saturate((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14));
}

static inline float3 linearToSRGB(float3 c) {
    c = max(c, 0.0);
    float3 lo = c * 12.92;
    float3 hi = 1.055 * pow(c, float3(1.0 / 2.4)) - 0.055;
    return select(hi, lo, c <= 0.0031308);
}

// MARK: - Scene

struct OrbScene {
    float  time;
    float  motion;          // 1 = full animation, ~0.25 = reduced motion
    float  radius;
    float  dispAmp;
    float  wobbleAmp;
    float  rippleAmp;
    float  trebleAmp;
    float  swirl;
    float3 touchDir;
    float3 sat0;
    float3 sat1;
    float3 sat2;
    float  satSize;
    float  boundRadius;
    float  surfaceSlack;    // max |displacement| — distance beyond which noise is skipped
};

static inline OrbScene makeScene(constant OrbUniforms& u) {
    OrbScene s;
    s.motion = mix(1.0, 0.25, saturate(u.reduceMotion));
    s.time = u.time * mix(1.0, 0.35, saturate(u.reduceMotion));

    float bass = saturate(u.bass);
    float mid = saturate(u.mid);
    float treble = saturate(u.treble);
    float boost = saturate(u.resonanceBoost);

    s.radius = 0.80 + bass * 0.11 * s.motion + boost * 0.07 + saturate(u.rms) * 0.03;
    s.dispAmp = (0.045 + bass * 0.11 + boost * 0.04) * s.motion;
    s.wobbleAmp = (0.035 + bass * 0.07) * s.motion;
    s.rippleAmp = saturate(u.touchRipple) * 0.075 * s.motion;
    s.trebleAmp = treble * 0.014 * s.motion;
    s.swirl = s.time * (0.12 + mid * 0.35);

    float2 tp = clamp(u.touchPoint, -1.0, 1.0);
    s.touchDir = normalize(float3(tp * 0.9, 1.0));

    float orbit = s.radius + 0.46 + 0.05 * sin(s.time * 0.7);
    float t = s.time * s.motion;
    float a0 = t * 0.42;
    float a1 = t * 0.31 + 2.094;
    float a2 = t * 0.53 + 4.188;
    s.sat0 = rotateX(float3(cos(a0) * orbit, 0.0, sin(a0) * orbit), 0.45);
    s.sat1 = rotateX(float3(cos(a1) * orbit, 0.0, sin(a1) * orbit), -0.65);
    s.sat2 = rotateX(float3(cos(a2) * orbit * 0.92, 0.0, sin(a2) * orbit * 0.92), 1.15);
    s.satSize = 0.045 + mid * 0.035 + boost * 0.03;
    s.surfaceSlack = s.dispAmp * 0.9 + s.wobbleAmp + s.rippleAmp + s.trebleAmp + 0.02;
    s.boundRadius = max(s.radius + s.surfaceSlack + 0.08, orbit + s.satSize + 0.12);
    return s;
}

/// Signed distance to the fluid orb. `satDistance` returns the distance to
/// the nearest satellite (for emissive tinting).
static float mapOrb(float3 p, thread const OrbScene& s, thread float& satDistance) {
    float sd = min(min(length(p - s.sat0), length(p - s.sat1)), length(p - s.sat2)) - s.satSize;
    satDistance = sd;

    float base = length(p) - s.radius;
    // Far field: a conservative bound is enough — skip all noise evaluation.
    // Only valid away from satellites too: near one, the smooth-union must see
    // the true orb distance or the satellite surface shifts across this shell
    // (visible as a sliced droplet).
    if (base > s.surfaceSlack + 0.2 && sd > 0.45) {
        return smin(base - s.surfaceSlack, sd, 0.32);
    }

    float3 q = rotateY(p, s.swirl);
    // Low-frequency FBM + smooth standing-wave wobble read as viscous fluid.
    float n = fbm(q * 1.15 + float3(0.0, s.time * 0.28, s.time * 0.17), 3);
    float wobble = sin(p.x * 2.2 + s.time * 0.9) * sin(p.y * 2.0 - s.time * 0.7) * sin(p.z * 2.4 + s.time * 0.8);
    float d = base - n * s.dispAmp - wobble * s.wobbleAmp;

    // Touch ripple: concentric waves travelling away from the touch direction.
    if (s.rippleAmp > 1e-4) {
        float3 dir = p / max(length(p), 1e-4);
        float ang = acos(clamp(dot(dir, s.touchDir), -1.0, 1.0));
        d -= sin(ang * 14.0 - s.time * 9.0) * exp(-ang * 2.1) * s.rippleAmp;
    }

    // Treble micro-ripples (specular "goosebumps").
    if (s.trebleAmp > 1e-4) {
        d -= sin(q.x * 23.0 + s.time * 5.0) * sin(q.y * 27.0 - s.time * 4.1) * sin(q.z * 25.0 + s.time * 3.3) * s.trebleAmp;
    }

    return smin(d, sd, 0.32);
}

static inline float mapOnly(float3 p, thread const OrbScene& s) {
    float unused;
    return mapOrb(p, s, unused);
}

/// Tetrahedral normal estimation (4 taps).
static inline float3 orbNormal(float3 p, thread const OrbScene& s) {
    const float h = 0.0018;
    const float2 k = float2(1.0, -1.0);
    return normalize(k.xyy * mapOnly(p + k.xyy * h, s) +
                     k.yyx * mapOnly(p + k.yyx * h, s) +
                     k.yxy * mapOnly(p + k.yxy * h, s) +
                     k.xxx * mapOnly(p + k.xxx * h, s));
}

/// Luminous interior seen through refraction: Beer–Lambert tinted depth, a
/// hot gaussian core and swirling energy filaments, sampled at the midpoint
/// of the refracted path through the glass.
static inline float3 interiorField(float3 hit, float3 dir, float2 tilt, thread const OrbScene& s,
                                   float3 primary, float3 secondary, float3 accent, float energy) {
    float thickness = max(-2.0 * dot(hit, dir), 0.0);       // chord length through a sphere
    float3 q = hit + dir * (thickness * 0.5) + float3(tilt * 0.18, 0.0);
    float core = exp(-dot(q, q) * 8.0);
    float3 sq = rotateY(q, -s.swirl * 1.6) * 2.1 + float3(0.0, s.time * 0.22, 0.0);
    float field = fbm(sq, 2);
    float filaments = pow(1.0 - abs(sin(field * 6.0 + s.time * 0.5)), 14.0);
    float3 absorbance = (1.0 - saturate(primary * 1.1)) * 2.2 + 0.35;
    float3 transmittance = exp(-absorbance * thickness);
    float3 deep = mix(secondary * 0.12, primary * 0.42, saturate(0.5 + field * 1.2));
    float3 emission = mix(primary, accent, core * 0.5) * core * (0.75 + energy * 2.2) + accent * filaments * (0.22 + energy * 0.8);
    return deep * transmittance + emission;
}

// MARK: - Fragment

fragment float4 orbFragmentShader(OrbVertexOut in [[stage_in]],
                                  constant OrbUniforms& u [[buffer(0)]]) {
    float2 res = max(u.resolution, float2(1.0));
    float2 frag = in.position.xy;
    float2 p = (2.0 * frag - res) / min(res.x, res.y);
    p.y = -p.y;

    OrbScene s = makeScene(u);

    float3 primary = u.primaryColor.rgb;
    float3 secondary = u.secondaryColor.rgb;
    float3 accent = u.accentColor.rgb;
    float3 glow = u.glowColor.rgb;
    float energy = saturate(u.rms * 1.6 + u.resonanceBoost * 0.6);
    float2 tilt = clamp(u.tilt, -1.0, 1.0);

    // Camera — tilt adds a gentle parallax orbit.
    float3 ro = float3(tilt.x * 0.18, tilt.y * 0.14, 3.4);
    float3 target = float3(0.0);
    float3 fw = normalize(target - ro);
    float3 rt = normalize(cross(fw, float3(0.0, 1.0, 0.0)));
    float3 up = cross(rt, fw);
    float3 rd = normalize(p.x * rt + p.y * up + 2.0 * fw);

    // --- Analytic atmosphere (corona + satellite glow) ----------------------
    float b = dot(ro, rd);
    float3 closest = ro - b * rd;
    float rayCenterDist = length(closest);
    // Seamless angular coordinate (unit direction instead of atan2, whose
    // ±π branch cut produced a visible seam on the −X axis).
    float2 coronaDir = closest.xy / max(length(closest.xy), 1e-4);
    float coronaNoise = valueNoise(float3(coronaDir * 2.5 + float2(rayCenterDist * 1.5, 0.0), s.time * 0.15));
    float corona = exp(-max(rayCenterDist - s.radius, 0.0) * 3.0) * (0.22 + energy * 0.55) * (0.75 + 0.5 * coronaNoise);
    float3 haloColor = glow * corona;

    float satGlow = 0.0;
    for (int i = 0; i < 3; ++i) {
        float3 sp = (i == 0) ? s.sat0 : ((i == 1) ? s.sat1 : s.sat2);
        float ts = max(dot(sp - ro, rd), 0.0);
        float dist = length(ro + rd * ts - sp);
        satGlow += 0.0035 / (dist * dist + 0.0025);
    }
    haloColor += accent * min(satGlow, 2.0) * (0.35 + u.mid * 0.6);
    float haloAlpha = saturate(corona * 0.9 + min(satGlow, 2.0) * 0.12);

    // --- Bounding sphere ------------------------------------------------------
    float c = dot(ro, ro) - s.boundRadius * s.boundRadius;
    float disc = b * b - c;
    float3 color = haloColor;
    float alpha = haloAlpha;

    if (disc > 0.0) {
        float sq = sqrt(disc);
        float t = max(-b - sq, 0.0);
        float tMax = -b + sq;
        bool hit = false;
        float satDist = 1.0;
        float3 pos = ro;

        for (int i = 0; i < 72; ++i) {
            pos = ro + rd * t;
            float d = mapOrb(pos, s, satDist);
            if (d < 0.0012 * t) { hit = true; break; }
            t += d * 0.72;
            if (t > tMax) break;
        }

        if (hit) {
            float3 n = orbNormal(pos, s);
            float3 v = -rd;
            float ndv = saturate(dot(n, v));
            float fresnel = 0.04 + 0.96 * pow(1.0 - ndv, 5.0);
            float rim = pow(1.0 - ndv, 2.6);

            // Thin-film iridescence: optical path shifts with angle, mids and flow.
            float filmNoise = valueNoise(rotateY(pos, s.swirl) * 3.0 + s.time * 0.1);
            float film = (1.0 - ndv) * 1.7 + saturate(u.mid) * 0.9 + n.y * 0.25 + s.time * 0.035 + filmNoise * 0.6;
            float3 iridescence = 0.5 + 0.5 * cos(6.28318 * (film + float3(0.0, 0.33, 0.67)));
            iridescence = mix(iridescence, iridescence * (primary + accent) * 1.2, 0.5);

            // Chromatic refraction: per-channel IOR → per-channel interior sample.
            float3 rR = refract(rd, n, 1.0 / 1.40);
            float3 rG = refract(rd, n, 1.0 / 1.45);
            float3 rB = refract(rd, n, 1.0 / 1.50);
            float3 interior;
            interior.r = interiorField(pos, rR, tilt, s, primary, secondary, accent, energy).r;
            interior.g = interiorField(pos, rG, tilt, s, primary, secondary, accent, energy).g;
            interior.b = interiorField(pos, rB, tilt, s, primary, secondary, accent, energy).b;

            // Dual tilt-steered speculars.
            float3 keyLight = normalize(float3(-0.55 + tilt.x * 0.9, 0.62 + tilt.y * 0.7, 0.75));
            float3 fillLight = normalize(float3(0.72 - tilt.x * 0.6, -0.38 - tilt.y * 0.5, 0.45));
            float nhKey = saturate(dot(n, normalize(keyLight + v)));
            float specKey = pow(nhKey, 160.0) * 2.6 + pow(nhKey, 14.0) * 0.10; // sharp glint + soft softbox sheen
            float specFill = pow(saturate(dot(n, normalize(fillLight + v))), 48.0) * 0.5;

            // Treble caustic shimmer: product of two differently-rotated noise
            // lattices hides grid alignment; smoothstep gives round glints.
            float g1 = valueNoise(rotateY(pos, 0.7) * 26.0 + float3(s.time * 2.0));
            float g2 = valueNoise(rotateX(pos, 1.1) * 33.0 - float3(s.time * 1.5));
            float sparkle = smoothstep(0.64, 0.9, g1 * g2 * 1.25) * saturate(u.treble) * 1.6 * (0.2 + rim + nhKey * 0.6);

            // Subsurface: light bleeding through the thin edge facing away from the key.
            float sss = pow(saturate(dot(v, -normalize(keyLight + n * 0.55))), 3.0) * (0.35 + energy * 0.8);

            // Satellite emissive tint where blobs merge.
            float satEmission = exp(-max(satDist, 0.0) * 18.0) * (0.6 + u.mid);

            float3 surface = interior * (1.0 - fresnel) * 0.95
                           + iridescence * (fresnel * 1.35 + rim * 0.35)
                           + glow * rim * (0.35 + energy * 1.1)
                           + float3(1.0, 0.98, 0.95) * specKey
                           + accent * specFill
                           + accent * sparkle
                           + primary * sss
                           + accent * satEmission * 0.8;
            surface *= 1.0 + saturate(u.resonanceBoost) * 0.45;

            float orbAlpha = saturate(0.9 + fresnel * 0.1);
            color = surface * orbAlpha + haloColor * (1.0 - orbAlpha);
            alpha = saturate(orbAlpha + haloAlpha * (1.0 - orbAlpha));
        }
    }

    // --- Output: filmic tonemap, sRGB encode, dither, premultiply ------------
    float3 rgb = alpha > 1e-4 ? color / alpha : float3(0.0); // un-premultiply for tonemap
    rgb = linearToSRGB(acesFilm(rgb * 1.05));
    float dither = (hash12(frag + fract(u.time * 7.13) * 91.7) - 0.5) / 255.0;
    rgb = saturate(rgb + dither);
    alpha = saturate(alpha + dither * 0.5);
    return float4(rgb * alpha, alpha);
}
