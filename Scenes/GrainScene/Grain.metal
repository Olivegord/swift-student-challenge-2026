#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>

using namespace metal;

// ------------------------
// Hash / noise (cheap, stable)
// ------------------------
static inline float hash21(float2 p) {
    float3 p3 = fract(float3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

static inline float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float a = hash21(i);
    float b = hash21(i + float2(1,0));
    float c = hash21(i + float2(0,1));
    float d = hash21(i + float2(1,1));
    float2 u = f*f*(3.0 - 2.0*f);
    return mix(mix(a,b,u.x), mix(c,d,u.x), u.y);
}

static inline float fbm(float2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int k = 0; k < 4; ++k) {
        v += a * valueNoise(p);
        p = p * 2.02 + 17.3;
        a *= 0.5;
    }
    return v;
}

// ------------------------
// SDF mapping helpers
// ------------------------
static inline bool sdf_aspectFitUV(texture2d<float> sdf,
                                   float2 positionPx,
                                   float2 viewSizePx,
                                   thread float2 &uvOut,
                                   thread float2 &drawSizeOut,
                                   thread float2 &originOut)
{
    float texW = float(sdf.get_width());
    float texH = float(sdf.get_height());
    float2 texSize = float2(texW, texH);

    float scale = min(viewSizePx.x / max(texW, 1.0),
                      viewSizePx.y / max(texH, 1.0));

    drawSizeOut = texSize * scale;
    originOut = (viewSizePx - drawSizeOut) * 0.5;
    uvOut = (positionPx - originOut) / max(drawSizeOut, float2(1.0));
    return !(any(uvOut < 0.0) || any(uvOut > 1.0));
}

static inline bool sdf_uvFromPos(float2 positionPx,
                                 float2 drawSizePx,
                                 float2 originPx,
                                 thread float2 &uvOut)
{
    uvOut = (positionPx - originPx) / max(drawSizePx, float2(1.0));
    return !(any(uvOut < 0.0) || any(uvOut > 1.0));
}

static inline float sdf_sample(texture2d<float> sdf, float2 uv) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    return sdf.sample(s, uv).r; // 0..1, contour around 0.5
}

static inline float sdf_alpha(texture2d<float> sdf,
                              float2 uv,
                              float2 drawSizePx,
                              float edgeWidthPx)
{
    float d = sdf_sample(sdf, uv);
    float pxToUv = 1.0 / max(min(drawSizePx.x, drawSizePx.y), 1.0);
    float w = edgeWidthPx * pxToUv;
    return smoothstep(0.5 - w, 0.5 + w, d);
}

// ------------------------
// Black Ink Veins
// - Base: black text from SDF alpha (premultiplied)
// - Veins: lighter cuts inside glyphs using animated fBm ridges
// ------------------------
[[ stitchable ]]
half4 grain(float2 position,
                    half4 inColor,
                    float2 size,
                    float time,
                    texture2d<float> sdf [[texture(0)]])
{
    float2 uvTmp;
    float2 drawSize;
    float2 origin;
    (void)sdf_aspectFitUV(sdf, size * 0.5, size, uvTmp, drawSize, origin);

    float2 uv;
    if (!sdf_uvFromPos(position, drawSize, origin, uv)) {
        return half4(0,0,0,0);
    }

    // Text alpha
    float a = sdf_alpha(sdf, uv, drawSize, 0.9);

    // Only do work inside glyphs
    if (a < 0.001) return half4(0,0,0,0);

    // Keep veins away from the outline:
    // use raw SDF distance from contour as a "near edge" detector
    float d = sdf_sample(sdf, uv);
    float dist = abs(d - 0.5);
    float keepOffEdge = smoothstep(0.010, 0.040, dist); // 0 near edge, 1 deeper inside

    // Animated marbling coordinates in pixel space (stable + readable)
    float2 p = position * 0.015;
    p += float2(0.0, time * 0.12);

    // Domain warp (subtle)
    float w1 = fbm(p * 1.2 + 3.1);
    float w2 = fbm(p * 1.2 + 9.7);
    p += (float2(w1, w2) - 0.5) * 0.35;

    // Ridges: take abs around mid value to get "vein lines"
    float n = fbm(p * 2.0);
    float ridges = 1.0 - abs(n * 2.0 - 1.0); // 0..1, peaks at the ridge center

    // Make thin lines
    float veins = smoothstep(0.82, 0.98, ridges);

    // Veins strength (inside only, away from edges)
    float v = veins * keepOffEdge;

    // Base black ink (premultiplied)
    float3 ink = float3(0.0);

    // Lighten along veins by mixing toward dark gray (NOT white)
    // so it still reads as "black ink texture"
    float3 veinColor = float3(0.18, 0.18, 0.18);
    float3 rgb = mix(ink, veinColor, v * 0.55);

    return half4(half3(rgb) * half(a), half(a));
}
