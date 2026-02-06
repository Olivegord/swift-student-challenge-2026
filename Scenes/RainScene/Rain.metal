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

static inline float3 hsv2rgb(float3 c)
{
    float4 K = float4(1.0, 2.0/3.0, 1.0/3.0, 3.0);
    float3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
    return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

static inline float ease01(float x)
{
    x = saturate(x);
    return x * x * (3.0 - 2.0 * x);
}

// MARK: - Main

[[ stitchable ]]
half4 rain(float2 position,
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
    float2 duv = pxToUvVec(drawSize);

    float d = sdf.sample(samp, uv).r;
    if (d > 0.5) {
        return half4(0.0, 0.0, 0.0, 1.0);
    }

    float dX1 = sdf.sample(samp, uv + float2( duv.x, 0.0)).r;
    float dX2 = sdf.sample(samp, uv + float2(-duv.x, 0.0)).r;
    float dY1 = sdf.sample(samp, uv + float2(0.0,  duv.y)).r;
    float dY2 = sdf.sample(samp, uv + float2(0.0, -duv.y)).r;

    float2 grad = float2(dX1 - dX2, dY1 - dY2);
    float  gLen = length(grad);

    float gain = 40.0;
    float band = saturate(gLen * gain);
    band = smoothstep(0.05, 1.0, band);

    float3 baseOut = float3(1.0);

    const int maxPx = 76;

    float gFound = 0.0;
    float gTFrom = 1.0;
    float gSrcBand = 0.0;
    float3 gRgb = float3(0.0);

    for (int i = 1; i <= maxPx; ++i) {
        float2 uvSrc = uv + float2(0.0, float(i) * duv.y);

        float dSrc = sdf.sample(samp, uvSrc).r;
        if (dSrc > 0.5) break;

        float sX1 = sdf.sample(samp, uvSrc + float2( duv.x, 0.0)).r;
        float sX2 = sdf.sample(samp, uvSrc + float2(-duv.x, 0.0)).r;
        float sY1 = sdf.sample(samp, uvSrc + float2(0.0,  duv.y)).r;
        float sY2 = sdf.sample(samp, uvSrc + float2(0.0, -duv.y)).r;

        float2 sGrad = float2(sX1 - sX2, sY1 - sY2);
        float  sLen  = length(sGrad);

        float sBand = saturate(sLen * gain);
        sBand = smoothstep(0.05, 1.0, sBand);
        if (sBand < 1e-4) continue;

        float2 sNrm  = sGrad / max(sLen, 1e-6);
        float2 sTanv = normalize(float2(-sNrm.y, sNrm.x));
        float sT = smoothstep(0.0, 1.0, saturate(abs(sTanv.x)));

        float2 srcPx = floor(uvSrc * drawSize);
        float nAnim = noise21(srcPx * 0.17 + float2(time * 0.65, -time * 0.48));

        // ---------- GREEN SOURCE WITH TAPER ----------
        if (gFound < 0.5 && sT >= 0.80) {

            const int maxSidePx = 80;
            int leftPx = 0;
            int rightPx = 0;

            for (int j = 1; j <= maxSidePx; ++j) {
                float2 uvL = uvSrc + float2(-float(j) * duv.x, 0.0);
                if (sdf.sample(samp, uvL).r > 0.5) break;

                float lX1 = sdf.sample(samp, uvL + float2( duv.x, 0.0)).r;
                float lX2 = sdf.sample(samp, uvL + float2(-duv.x, 0.0)).r;
                float lY1 = sdf.sample(samp, uvL + float2(0.0,  duv.y)).r;
                float lY2 = sdf.sample(samp, uvL + float2(0.0, -duv.y)).r;

                float2 lGrad = float2(lX1 - lX2, lY1 - lY2);
                float lLen = length(lGrad);
                float lBand = smoothstep(0.05, 1.0, saturate(lLen * gain));
                if (lBand < 1e-4) break;

                float2 lTanv = normalize(float2(-lGrad.y, lGrad.x));
                if (abs(lTanv.x) < 0.8) break;
                leftPx = j;
            }

            for (int j = 1; j <= maxSidePx; ++j) {
                float2 uvR = uvSrc + float2(float(j) * duv.x, 0.0);
                if (sdf.sample(samp, uvR).r > 0.5) break;

                float rX1 = sdf.sample(samp, uvR + float2( duv.x, 0.0)).r;
                float rX2 = sdf.sample(samp, uvR + float2(-duv.x, 0.0)).r;
                float rY1 = sdf.sample(samp, uvR + float2(0.0,  duv.y)).r;
                float rY2 = sdf.sample(samp, uvR + float2(0.0, -duv.y)).r;

                float2 rGrad = float2(rX1 - rX2, rY1 - rY2);
                float rLen = length(rGrad);
                float rBand = smoothstep(0.05, 1.0, saturate(rLen * gain));
                if (rBand < 1e-4) break;

                float2 rTanv = normalize(float2(-rGrad.y, rGrad.x));
                if (abs(rTanv.x) < 0.8) break;
                rightPx = j;
            }

            float halfWidthPx = max(0.5 * float(leftPx + rightPx), 1.0);
            float distToEndPx = float(min(leftPx, rightPx));
            float x = saturate(distToEndPx / halfWidthPx); // 0 at edge, 1 at center

            // Plateau control: higher = wider "flat" middle before taper
            float p = 0.25; // try 0.55..0.80

            // Remap x so [0..p] becomes [0..1], and clamp above p to 1
            float y = saturate(x / p);      // edge->0, reaches 1 at x==p, stays 1 beyond

            // Nice flame-like shoulder + taper (shapes the falloff near the sides)
            float taper = y * y * (3.0 - 2.0 * y); // smoothstep
            taper = pow(taper, 1.8);              // 1.2=fatter, 2.5=sharper


            float widthScale = clamp(halfWidthPx / 6.0, 0.6, 2.5);
            int hPx = clamp(int((1.0 + nAnim * maxPx) * widthScale * taper), 1, maxPx);

            if (i <= hPx) {
                float2 uvUp = uvSrc - float2(0.0, float(hPx) * duv.y);
                if (sdf.sample(samp, uvUp).r <= 0.5) {
                    gFound = 1.0;
                    gTFrom = float(i) / float(hPx);
                    gSrcBand = sBand;

                    // Normalized flame height: 0 = base, 1 = tip
                    float h = gTFrom;

                    // --- flame palette ---
                    float3 cBlack  = float3(0.0);
                    float3 cBlue   = float3(0.1, 0.3, 1.0);   // hot blue core
                    float3 cOrange = float3(1.0, 0.45, 0.05); // flame orange
                    float3 cYellow = float3(1.0, 0.9, 0.4);   // tip highlight

                    // Blend zones
                    float3 flameCol;
                    if (h < 0.25) {
                        flameCol = mix(cBlack, cBlue, smoothstep(0.0, 0.25, h));
                    } else if (h < 0.65) {
                        flameCol = mix(cBlue, cOrange, smoothstep(0.25, 0.65, h));
                    } else {
                        flameCol = mix(cOrange, cYellow, smoothstep(0.65, 1.0, h));
                    }

                    // Optional brightness shaping (hotter at top)
                    float intensity = pow(h, 0.7);

                    gRgb = flameCol * intensity;

                }
            }
        }
    }

    float gStrength = 0.0;
    if (gFound > 0.5) {
        gStrength = smoothstep(0.0, 1.0, gSrcBand * (1.0 - gTFrom));
        baseOut = mix(baseOut, gRgb, gStrength);
    }

    return half4(half3(baseOut), half(1.0));
}
