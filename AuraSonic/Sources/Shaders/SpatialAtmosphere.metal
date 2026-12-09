//
//  SpatialAtmosphere.metal
//  AuraSonic
//
//  SwiftUI `[[ stitchable ]]` shaders.
//
//  nebulaAtmosphere — `.colorEffect(ShaderLibrary.nebulaAtmosphere(...))`
//      Deep obsidian gradient + domain-warped FBM nebula tinted by the preset
//      palette, an energy-reactive glow behind the orb, gyro-parallax star
//      dust, vignette and dithering (no dark-mode banding).
//
//  specularGlassRim — `.layerEffect(ShaderLibrary.specularGlassRim(...),
//                                   maxSampleOffset: CGSize(width: 4, height: 4))`
//      Gyro-reactive Fresnel edge sheen, a slow sweeping specular band and
//      subtle chromatic refraction along a card's rounded border.
//
//  Swift argument order (after the implicit position / color|layer):
//      nebulaAtmosphere(.float2(size), .float(time), .float(energy),
//                       .float2(tilt), .color(primary), .color(secondary),
//                       .color(bgTop), .color(bgBottom))
//      specularGlassRim(.float2(size), .float2(tilt), .float(time),
//                       .color(tint), .float(intensity))
//

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// MARK: - 2D noise helpers (internal linkage)

static inline float atmosHash(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

static inline float atmosNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 w = f * f * (3.0 - 2.0 * f);
    float a = atmosHash(i);
    float b = atmosHash(i + float2(1.0, 0.0));
    float c = atmosHash(i + float2(0.0, 1.0));
    float d = atmosHash(i + float2(1.0, 1.0));
    return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
}

static inline float atmosFbm(float2 p) {
    float sum = 0.0;
    float amplitude = 0.5;
    const float2x2 rot = float2x2(float2(0.8, 0.6), float2(-0.6, 0.8));
    for (int i = 0; i < 5; ++i) {
        sum += amplitude * atmosNoise(p);
        p = rot * p * 2.02 + float2(3.1, 1.7);
        amplitude *= 0.5;
    }
    return sum;
}

// MARK: - Nebula atmosphere

[[ stitchable ]] half4 nebulaAtmosphere(float2 position,
                                        half4 color,
                                        float2 size,
                                        float time,
                                        float energy,
                                        float2 tilt,
                                        half4 primary,
                                        half4 secondary,
                                        half4 bgTop,
                                        half4 bgBottom) {
    float2 safeSize = max(size, float2(1.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float e = saturate(energy);
    float2 t2 = clamp(tilt, -1.0, 1.0);

    // Centered, aspect-correct coordinates with gentle gyro parallax.
    float2 p = float2((uv.x - 0.5) * aspect, uv.y - 0.5);
    float2 parallax = float2(t2.x, -t2.y) * 0.035;

    // Obsidian base gradient.
    float3 base = mix(float3(bgTop.rgb), float3(bgBottom.rgb), smoothstep(0.0, 1.0, uv.y));

    // Domain-warped FBM nebula (two warp passes, slow drift).
    float t = time * 0.025;
    float2 np = (p + parallax) * 1.5;
    float2 q = float2(atmosFbm(np + float2(0.0, t)), atmosFbm(np + float2(5.2, 1.3) - t));
    float2 r = float2(atmosFbm(np + 3.6 * q + float2(1.7, 9.2) + t * 1.4),
                      atmosFbm(np + 3.6 * q + float2(8.3, 2.8) - t * 1.1));
    float n = atmosFbm(np + 2.8 * r);
    float3 nebulaColor = mix(float3(secondary.rgb), float3(primary.rgb), saturate(n * n * 2.4));
    nebulaColor = mix(nebulaColor, float3(primary.rgb) * 1.2, saturate(length(r) - 0.6) * 0.5);
    float density = smoothstep(0.28, 0.95, n) * (0.16 + e * 0.30);

    // Energy-reactive bloom behind the orb (upper-center).
    float2 orbCenter = float2(0.0, -0.08) + parallax * 2.0;
    float bloom = exp(-length(p - orbCenter) * 2.8) * (0.08 + e * 0.26);

    // Star dust with twinkle; nearer layer moves more with tilt.
    float3 stars = float3(0.0);
    for (int layer = 0; layer < 2; ++layer) {
        float cellSize = layer == 0 ? 34.0 : 21.0;
        float depth = layer == 0 ? 10.0 : 4.0;
        float2 sp = position + float2(t2.x, -t2.y) * depth;
        float2 cell = floor(sp / cellSize);
        float h = atmosHash(cell + float(layer) * 17.0);
        if (h > 0.93) {
            float2 starPos = (cell + float2(atmosHash(cell + 3.1), atmosHash(cell + 7.7))) * cellSize;
            float dist = length(sp - starPos);
            float twinkle = 0.55 + 0.45 * sin(time * (1.2 + h * 3.0) + h * 40.0);
            float brightness = smoothstep(1.6, 0.0, dist) * twinkle * (layer == 0 ? 0.55 : 0.3);
            stars += mix(float3(1.0), float3(primary.rgb), 0.35) * brightness;
        }
    }

    float3 col = base + nebulaColor * density + float3(primary.rgb) * bloom + stars;

    // Vignette toward the void.
    float vignette = 1.0 - 0.45 * smoothstep(0.35, 1.05, length(p * float2(0.85, 1.0)));
    col *= vignette;

    // Temporal dither (±0.5 LSB) eliminates banding in deep gradients.
    col += (atmosHash(position + fract(time * 13.37) * 117.0) - 0.5) / 255.0;

    half alpha = color.a;
    return half4(half3(max(col, 0.0)) * alpha, alpha);
}

// MARK: - Specular glass rim

[[ stitchable ]] half4 specularGlassRim(float2 position,
                                        SwiftUI::Layer layer,
                                        float2 size,
                                        float2 tilt,
                                        float time,
                                        half4 tint,
                                        float intensity) {
    float2 safeSize = max(size, float2(1.0));
    float2 halfSize = safeSize * 0.5;
    float2 pc = position - halfSize;
    float2 t2 = clamp(tilt, -1.0, 1.0);
    float k = saturate(intensity);

    // Rounded-rect SDF (radius ≈ 14% of the short side): negative inside.
    float radius = min(safeSize.x, safeSize.y) * 0.14;
    float2 qd = abs(pc) - (halfSize - radius);
    float sd = length(max(qd, 0.0)) + min(max(qd.x, qd.y), 0.0) - radius;
    float inside = -sd;

    float rimBand = 1.0 - smoothstep(0.0, 16.0, inside);   // soft glow band
    float rimLine = 1.0 - smoothstep(0.0, 1.6, inside);    // crisp hairline
    float insideMask = step(0.0, inside);

    // Approximate outward surface normal of the card edge.
    float2 nrm = normalize(pc / halfSize + float2(1e-4));

    // Gyro-steered virtual light: Fresnel-like facing term.
    float2 lightDir = normalize(float2(-0.55 + t2.x * 0.9, -0.85 + t2.y * 0.9));
    float facing = saturate(dot(nrm, lightDir) * 0.5 + 0.5);
    float fresnel = pow(facing, 3.0);
    float counter = pow(saturate(dot(nrm, -lightDir) * 0.5 + 0.5), 6.0) * 0.35;

    // Slow diagonal specular sweep, angle nudged by tilt.
    float2 uv = position / safeSize - 0.5;
    float2 sweepDir = normalize(float2(1.0, 0.55) + t2 * 0.6);
    float bandPos = dot(uv, sweepDir);
    float sweepCenter = fract(time * 0.07) * 2.6 - 1.3;
    float sweep = exp(-pow((bandPos - sweepCenter) * 6.0, 2.0));

    // Chromatic refraction: split R/B along the normal near the border.
    float2 offset = nrm * rimBand * 2.2 * k;
    half4 base = layer.sample(position);
    half red = layer.sample(position - offset).r;
    half blue = layer.sample(position + offset).b;
    half3 refracted = half3(red, base.g, blue);

    float sheen = (rimBand * (fresnel * 0.5 + counter) + rimLine * (0.35 + fresnel * 0.65) + sweep * rimBand * 0.18 + sweep * 0.035) * k * insideMask;
    half3 lit = refracted + tint.rgb * half(sheen) * base.a;
    return half4(min(lit, half3(base.a)), base.a);
}
