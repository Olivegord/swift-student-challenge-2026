#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// MARK: - Helper Functions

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

// MARK: - Turbulence Logic
// Ported from @XorDev "Turbulent Dark"

static float2 get_turbulence(float2 p, float time) {
    // Configuration
    float TURB_NUM = 12.0; // Reduced from 10 to 8 for UI performance
    float TURB_AMP = 1.1;
    float TURB_SPEED = 0.2;
    float TURB_FREQ = 4.0;
    float TURB_EXP = 1.414;
        
    
    float freq = TURB_FREQ;
    
    // Metal matrix constructor (column-major)
    // GLSL: mat2(0.6, -0.8, 0.8, 0.6)
    float2x2 rot = float2x2(float2(0.6, -0.8), float2(0.8, 0.6));
    
    for (float i = 0.0; i < TURB_NUM; i++) {
        // GLSL: (p * rot).y
        // Metal: (p * rot).y works the same (vector * matrix)
        float2 rotatedP = p * rot;
        float phase = freq * rotatedP.y + TURB_SPEED * time + i;
        
        // Add perpendicular sine wave offset
        // rot[0] is the first column vector
        p += TURB_AMP * rot[0] * sin(phase) / freq;
        
        // Rotate and scale for next octave
        rot = rot * float2x2(float2(0.6, -0.8), float2(0.8, 0.6));
        freq *= TURB_EXP;
    }
    
    return p;
}

// MARK: - Main Shader

[[ stitchable ]]
half4 automata(float2 position,
               half4 inColor,
               float2 size,
               float time,
               texture2d<float> sdf [[texture(0)]])
{
    // 1. Setup Base UVs
    float2 uvBase;
    float2 drawSize;
    float2 origin;
    
    if (!sdf_aspectFitUV(sdf, position, size, uvBase, drawSize, origin)) {
        return half4(0.0, 0.0, 0.0, 0.0);
    }
    
    // 2. Circle Logic
    // Moves the "clarity lens" around
    float2 offset = float2(sin(time*0.8), cos(time*1.2+cos(time*.2))) * 40.0;
    float2 centerPx = float2(size.x * 0.5, size.y * 0.5) + offset;
    float radiusPx = 0.24 * min(size.x, size.y);
    float featherPx = 27.0;
    float dPx = length(position - centerPx);
    
    // 0.0 = Outside (Distorted), 1.0 = Inside (Clear/Black)
    float circleAlpha = smoothstep(radiusPx, radiusPx - featherPx, dPx);
    float chaos = 1.0 - circleAlpha;

    // 3. Generate Turbulence
    // We convert UVs to a centered coordinate system (-1 to 1) for the noise function
    // Multiplying by 3.0 zooms out the noise pattern so it isn't too high frequency
    float2 noiseCoord = (uvBase - 0.5) * 3.0;
    
    // Get the distorted coordinate from the loop
    float2 turbulentCoord = get_turbulence(noiseCoord, time);
    
    // Calculate the difference vector (how much did the noise move the pixel?)
    float2 distortionVector = turbulentCoord - noiseCoord;
    
    // 4. Color Shift AFTER Turbulence
        // Instead of shifting the whole image left/right, we scale the turbulence
        // vector differently for each channel. This acts like a prism:
        // colors separate more where the fluid is moving faster.
        
        float strength = 0.15 * chaos; // Base distortion strength
        
        // R is distorted 8% MORE than Green
        // B is distorted 8% LESS than Green
        // We keep a tiny static offset (0.005) just so they don't look too flat when still.
        float2 waveR = distortionVector * (strength * 1.08) - float2(0.005, 0.0) * chaos;
        float2 waveG = distortionVector * (strength * 1.00);
        float2 waveB = distortionVector * (strength * 0.92) + float2(0.005, 0.0) * chaos;

        // Apply calculated waves to UVs
        float2 uvR = uvBase + waveR;
        float2 uvG = uvBase + waveG;
        float2 uvB = uvBase + waveB;
        
        // 5. Sample & Combine
        float maskR = sdf_alpha(sdf, uvR, drawSize, 1.0);
        float maskG = sdf_alpha(sdf, uvG, drawSize, 1.0);
        float maskB = sdf_alpha(sdf, uvB, drawSize, 1.0);
        
        // Subtractive Mix (Cyan/Magenta/Yellow logic)
        half3 color = half3(1.0 - maskR, 1.0 - maskG, 1.0 - maskB);
        float alphaShape = max(maskR, max(maskG, maskB));
        
        return half4(color, alphaShape);
    
  
  
}
