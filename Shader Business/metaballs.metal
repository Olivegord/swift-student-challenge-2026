#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// MARK: - Helpers

static inline bool sdf_aspectFitUV(texture2d<float, access::sample> sdf,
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
    originOut   = (viewSizePx - drawSizeOut) * 0.5;
    uvOut       = (positionPx - originOut) / max(drawSizeOut, float2(1.0));

    return !(any(uvOut < 0.0) || any(uvOut > 1.0));
}

static inline float2 pxToUvVec(float2 drawSizePx)
{
    return 1.0 / max(drawSizePx, float2(1.0));
}

static inline float hash21(float2 p)
{
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 34.345);
    return fract(p.x * p.y);
}

static inline float noise21(float2 p)
{
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);

    float a = hash21(i + float2(0.0, 0.0));
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));

    float ab = mix(a, b, f.x);
    float cd = mix(c, d, f.x);
    return mix(ab, cd, f.y);
}

static inline float fbm(float2 p)
{
    float s = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; ++i) {
        s += a * noise21(p);
        p *= 2.02;
        a *= 0.5;
    }
    return s;
}

// Convert SDF sample (0..1, contour at 0.5) to approx signed distance in pixels.
// Negative = inside the glyph.
static inline float sdf_signedPx(float d)
{
    float w = max(fwidth(d), 1e-4);   // sdf-value change per pixel
    return (d - 0.5) / w;             // pixels
}

// MARK: - Main

[[ stitchable ]]
half4 metablot(float2 position,
               half4 inColor,
               float2 size,
               float time,
               texture2d<float, access::sample> sdf [[texture(0)]])
{
    float2 uv;
    float2 drawSize;
    float2 origin;
    if (!sdf_aspectFitUV(sdf, position, size, uv, drawSize, origin)) {
        return half4(0.0);
    }

    constexpr sampler samp(address::clamp_to_edge, filter::linear);

    // --- Domain distortion (warp the SDF sampling coordinates) ---
    // Work in pixel space so it scales nicely.
    float2 p = uv * drawSize;                 // pixels
    float2 duv = pxToUvVec(drawSize);

    // Two layered flow fields for "blobby" motion
    float t1 = time * 0.55;
    float t2 = time * 0.35;

    float2 n1 = float2(
        fbm(p * 0.020 + float2( 7.1,  3.4) + float2(t1, -t1)),
        fbm(p * 0.020 + float2(13.7,  9.2) + float2(-t1, t1))
    );

    float2 n2 = float2(
        fbm(p * 0.045 + float2(21.3, 17.6) + float2(t2,  t2)),
        fbm(p * 0.045 + float2( 2.9, 28.1) + float2(-t2, -t2))
    );

    // Distortion strength in pixels -> convert to UV
    float warpPx = 6.0;                       // <--- main knob (try 2..12)
    float2 warp = (n1 + (n2 - 0.5)) * warpPx; // roughly [-warpPx..warpPx]
    float2 uvW = uv + warp * duv;

    // Sample warped SDF
    float d = sdf.sample(samp, uvW).r;

    // Signed distance in pixels (approx)
    float sd = sdf_signedPx(d);

    // --- Distance manipulation near the contour (the “metaball” blobby-ness) ---
    // Make the contour inflate/deflate with animated noise, strongest near the boundary.
    float edgeBand = 1.0 - smoothstep(0.0, 18.0, abs(sd));   // 1 near edge, 0 far

    // Animated scalar noise (continuous)
    float f = fbm(p * 0.030 + float2(time * 0.9, -time * 0.6));
    float g = sin((p.x + p.y) * 0.018 + time * 2.0) * 0.5 + 0.5;

    // How much we push/pull the distance (in pixels)
    float blobAmpPx = 10.0;                                   // <--- main knob (try 4..18)
    float push = (f * 0.7 + g * 0.3 - 0.5) * blobAmpPx;

    // Pull negative distance outward / inward -> changes silhouette into blobs
    sd -= push * edgeBand;

    // Optional: “surface tension” smoothing (rounds small jaggies)
    // This softens the field a bit so it feels more liquid.
    float tension = 0.35;                                     // 0..1
    sd = mix(sd, sign(sd) * pow(abs(sd), 1.0 + tension), 0.35);

    // --- Render from modified signed distance ---
    // Anti-aliased edge width ~1px
    float aa = 1.0;

    // Alpha: 1 inside, 0 outside
    float a = 1.0 - smoothstep(-aa, aa, sd);

    // Output: black blobs on transparent (matches your earlier setup)
    float3 col = float3(0.0);
    return half4(half3(col), half(a));
}

