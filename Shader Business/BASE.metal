#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static inline bool sdf_aspectFitUV(texture2d<float> sdf,
                                   float2 positionPx,
                                   float2 viewSizePx,
                                   thread float2 &uvOut,
                                   thread float2 &drawSizeOut,
                                   thread float2 &originOut) {
    float texW = float(sdf.get_width());
    float texH = float(sdf.get_height());
    float2 texSize = float2(texW, texH);
    float scale = min(viewSizePx.x / max(texW, 1.0), viewSizePx.y / max(texH, 1.0));
    drawSizeOut = texSize * scale;
    originOut = (viewSizePx - drawSizeOut) * 0.5;
    uvOut = (positionPx - originOut) / max(drawSizeOut, float2(1.0));
    return !(any(uvOut < 0.0) || any(uvOut > 1.0));
}

static inline float sdf_alpha(texture2d<float> sdf,
                              float2 uv,
                              float2 drawSizePx,
                              float edgeWidthPx) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    float d = sdf.sample(s, uv).r;
    float pxToUv = 1.0 / max(min(drawSizePx.x, drawSizePx.y), 1.0);
    float w = edgeWidthPx * pxToUv;
    return smoothstep(0.5 - w, 0.5 + w, d);
}



[[ stitchable ]]
half4 base(float2 position,
            half4 inColor,
            float2 size,
            float time,
            texture2d<float> sdf [[texture(0)]])
{
    float2 uvBase;
    float2 drawSize;
    float2 origin;
    
    if (!sdf_aspectFitUV(sdf, position, size, uvBase, drawSize, origin)) {
        return half4(0.0, 0.0, 0.0, 0.0);
    }
    


    // 5. Sample & Combine (single mask)
    float mask = sdf_alpha(sdf, uvBase, drawSize, 1.0);   // 1 inside, 0 outside

    half3 color = half3(1.0 - mask);                            // white shape

    return half4(color, mask);
    
}
