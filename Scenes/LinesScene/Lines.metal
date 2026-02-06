#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// --- Helpers ---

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
    originOut   = (viewSizePx - drawSizeOut) * 0.5;
    uvOut       = (positionPx - originOut) / max(drawSizeOut, float2(1.0));

    return !(any(uvOut < 0.0) || any(uvOut > 1.0));
}

static inline float sdf_alpha(texture2d<float> sdf,
                              float2 uv,
                              float2 drawSizePx,
                              float edgeWidthPx)
{
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    float d = sdf.sample(s, uv).r; // 0..1, edge near 0.5
    float pxToUv = 1.0 / max(min(drawSizePx.x, drawSizePx.y), 1.0);
    float w = edgeWidthPx * pxToUv;
    return smoothstep(0.5 - w, 0.5 + w, d);
}

// Raw SDF -> approximate signed distance in *pixels* (negative outside, positive inside).
// Assumes threshold at 0.5 and uses screen-space gradient magnitude to scale.
static inline float sdf_signedDistancePx(texture2d<float> sdf,
                                        float2 uv,
                                        float2 drawSizePx)
{
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    float d = sdf.sample(s, uv).r;           // 0..1
    float v = d - 0.5;                       // signed-ish in texture value space

    // Convert to pixels: dd/dx in UV, then to px via drawSize
    float2 gradUV = float2(dfdx(d), dfdy(d));
    float gradPerPx = length(gradUV) * max(min(drawSizePx.x, drawSizePx.y), 1.0);

    // avoid blowups
    return v / max(gradPerPx, 1e-4);
}

// Diagonal line mask in [0,1]. `pPx` is in pixels.
static inline float diagonal_line_mask(float2 pPx,
                                       float spacingPx,
                                       float halfWidthPx)
{
    float u = (pPx.x + pPx.y) / max(spacingPx, 1e-3);
    float x = fract(u) - 0.5;

    float du = fwidth(u);
    float wU = max(halfWidthPx / max(spacingPx, 1e-3), 0.0);

    return smoothstep(wU + du, wU, abs(x));
}

// Smooth "S-curve" transition for thickness near the border.
static inline float thickness_curve(float t01)
{
    // cubic smoothstep
    return t01 * t01 * (3.0 - 2.0 * t01);
}

[[ stitchable ]]
half4 lines(float2 position,
            half4 inColor,
            float2 size,
            float time,
            texture2d<float> sdf [[texture(0)]])
{
    float2 uvBase;
    float2 drawSize;
    float2 origin;

    if (!sdf_aspectFitUV(sdf, position, size, uvBase, drawSize, origin)) {
        return inColor;
    }


    // Filled alpha for "white inside"
    float fill = sdf_alpha(sdf, uvBase, drawSize, 1.0);

    // Signed distance to edge in *pixels* (approx)
    float sdPx = sdf_signedDistancePx(sdf, uvBase, drawSize); // + inside, - outside

    // --- Thickness profile (in pixels) ---
    float spacingPx      = 10.0;

    float outsideHalfW   = 0.45;  // far outside
    float borderHalfW    = 1.25;  // at/near the border (peak-ish)
    float insideHalfW    = 2.20;  // deeper inside

    // Define a band around the edge where we do the "curved" transition
    float bandOuterPx = 10.0; // how far outside the curve transition spans
    float bandInnerPx = 16.0; // how far inside the curve transition spans

    // Map sdPx to [0,1] across the band: 0 at -bandOuter, 0.5 at edge, 1 at +bandInner
    float t = (sdPx + bandOuterPx) / max((bandOuterPx + bandInnerPx), 1e-3);
    t = clamp(t, 0.0, 1.0);

    // Curved transition value
    float tc = thickness_curve(t);

    // Piecewise thickness with a "bulge" at the border:
    // - outside -> border
    // - border -> inside
    float halfW_out_to_border = mix(outsideHalfW, borderHalfW, thickness_curve(clamp(t * 2.0, 0.0, 1.0)));
    float halfW_border_to_in  = mix(borderHalfW, insideHalfW, thickness_curve(clamp((t - 0.5) * 2.0, 0.0, 1.0)));
    float halfWidthPx         = (t < 0.5) ? halfW_out_to_border : halfW_border_to_in;

    // --- Animate the stripe offset with time ---
    float2 pLocalPx = position - origin;

    // Phase along diagonal direction (so stripes "slide" along themselves)
    float2 diagDir = normalize(float2(1.0, 1.0));
    float slidePx = time * 6.0; // speed in px/sec
    pLocalPx += diagDir * slidePx;

    // Optional: a subtle wobble so it feels less rigid
    float wobble = sin(time * 1.7) * 60.0;
    pLocalPx += float2(1.0, -1.0) * wobble * 0.15;

    float line = diagonal_line_mask(pLocalPx, spacingPx, halfWidthPx);

    // Base: original outside, white inside
    half3 baseCol = mix(inColor.rgb, half3(1.0), half(fill));

    // Lines: black everywhere; thickness already varies via halfWidthPx
    half3 outCol = mix(baseCol, half3(0.0), half(line));

    return half4(outCol, inColor.a);
}
