#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;


static inline bool sdf_aspectFitUV(texture2d<float> sdf,
                                   float2 positionPx,
                                   float2 viewSizePx,
                                   thread float2 &uvOut) {
    float texW = float(sdf.get_width());
    float texH = float(sdf.get_height());
    float2 texSize = float2(texW, texH);
    float scale = min(viewSizePx.x / max(texW, 1.0), viewSizePx.y / max(texH, 1.0));
    float2 drawSize = texSize * scale;
    float2 origin = (viewSizePx - drawSize) * 0.5; // centered rect
    uvOut = (positionPx - origin) / max(drawSize, float2(1.0));
    // inside if uv in [0,1]
    return !(any(uvOut < 0.0) || any(uvOut > 1.0));
}

static inline float sdf_alpha(texture2d<float> sdf,
                              float2 uv,
                              float2 viewSizePx,
                              float edgeWidthPx) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    float d = sdf.sample(s, uv).r;              // 0..1, edge ≈ 0.5
    float pxToUv = 1.0 / max(min(viewSizePx.x, viewSizePx.y), 1.0);
    float w = edgeWidthPx * pxToUv;             // convert pixels → uv units
    return smoothstep(0.5 - w, 0.5 + w, d);
}


[[ stitchable ]]
half4 textDemo(float2 position,
            half4 inColor,
            float2 size,
            texture2d<float> sdf [[texture(0)]])
{

    // Compute aspect-fit uv; early return with transparent if outside
    float2 uv;
    if (!sdf_aspectFitUV(sdf, position, size, uv)) {
        return half4(0.0, 0.0, 0.0, 0.0);
    }

    // Edge width in pixels driven by amount (0..1 → ~0.6..2.4 px)
    float edgePx = mix(0.6, 2.4, 1.0);
    //CHANGE THIS IT IS UNNECESSARY

    // Get AA alpha from SDF
    float alpha = sdf_alpha(sdf, uv, size, edgePx);

    // Black text, transparent background
    return half4(0.0, 0.0, 0.0, alpha);
}
