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

inline float3 linear_to_srgb(float3 x)
{
    // simple power approx; good enough for shader work
    return pow(clamp(x, 0.0f, 1.0f), float3(1.0f/2.2f));
}

inline float3 srgb_to_linear(float3 x)
{
    return pow(clamp(x, 0.0f, 1.0f), float3(2.2f));
}

inline float3 rgb2hsl_srgb(float3 c)
{
    float maxc = max(c.r, max(c.g, c.b));
    float minc = min(c.r, min(c.g, c.b));
    float l = (maxc + minc) * 0.5f;

    float h = 0.0f;
    float s = 0.0f;
    float d = maxc - minc;

    const float eps = 1e-6f;
    if (d > eps) {
        s = (l > 0.5f) ? d / (2.0f - maxc - minc)
                       : d / (maxc + minc);

        // use >= to make ties deterministic
        if (maxc >= c.r && maxc >= c.g && maxc >= c.b) { // red max
            h = (c.g - c.b) / d + ((c.g < c.b) ? 6.0f : 0.0f);
        } else if (maxc >= c.g && maxc >= c.b) { // green max
            h = (c.b - c.r) / d + 2.0f;
        } else { // blue max
            h = (c.r - c.g) / d + 4.0f;
        }
        h *= (1.0f / 6.0f);
    }

    return float3(h, s, l);
}

inline float hue2rgb(float p, float q, float t)
{
    if (t < 0.0f) t += 1.0f;
    if (t > 1.0f) t -= 1.0f;
    if (t < 1.0f/6.0f) return p + (q - p) * 6.0f * t;
    if (t < 1.0f/2.0f) return q;
    if (t < 2.0f/3.0f) return p + (q - p) * (2.0f/3.0f - t) * 6.0f;
    return p;
}

inline float3 hsl2rgb_srgb(float3 hsl)
{
    float h = hsl.x;
    float s = hsl.y;
    float l = hsl.z;

    const float eps = 1e-6f;
    if (s <= eps) return float3(l);

    float q = (l < 0.5f) ? l * (1.0f + s)
                         : l + s - l * s;
    float p = 2.0f * l - q;

    return float3(
        hue2rgb(p, q, h + 1.0f/3.0f),
        hue2rgb(p, q, h),
        hue2rgb(p, q, h - 1.0f/3.0f)
    );
}

inline float bell(float d, float center, float width)
{
    float x = (d - center) / max(width, 1e-5f);
    return exp(-x * x); // peak at center, fades to 0 at both ends
}



// MARK: - Main Shader

[[ stitchable ]]
half4 dust(float2 position,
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
    
    // 2. SDF alpha for the text shape (keeps your existing UV mapping)
    const float edgeWidthPx = 1.5;
    float alphaShape = sdf_alpha(sdf, uvBase, drawSize, edgeWidthPx);

    // If you want to completely skip work outside the text, uncomment:
    // if (alphaShape <= 0.0) return half4(0.0);

    // 3. Build a "camera" ray from UVs (Shadertoy-ish mapping)
    // uv in [-1, 1], aspect-corrected using the draw rect
    float2 uv = (uvBase - 0.5f) * 2.0f;
    float aspect = (drawSize.y > 0.0f) ? (drawSize.x / drawSize.y) : 1.0f;
    uv.x *= aspect;

    // Ray direction (roughly analogous to normalize(FC.rgb*2 - r.xyy) in the original snippet)
    float3 rd = normalize(float3(uv.x, -uv.y, 1.0f));

    // 4. Volumetric accumulation along the ray ("dust")
    float4 o = float4(0.0f);
    float z = 0.25f;

    float t = time * 0.35f;

    // Small, stable number of steps; you can raise later
    for (uint i = 0; i <34; ++i) {
        // point along the ray at depth z
        float3 p = z * rd;

        // match original warps
        p.x += t;
        p.xy *= 0.4f;

        // field / step size (ported from the one-liner)
        float3 q = sin(p + sin(p * 7.0f) * 0.25f);
        float3 qzyx = float3(q.z, q.y, q.x);
        float d = dot(cos(p / 0.6f), qzyx) * 0.4f + p.y / 0.4f + 2.9f;

        // avoid blowups
        float zSafe = max(z, 1e-3f);

        // color-ish density contribution
        float pyTerm = p.y / (0.95f + 0.09f * zSafe);
        float4 bands = (cos(pyTerm + float4(6,5,4,0)) + 1.0f);

        // accumulate (scaled similarly to the original)
        float4 contrib = bands * (d * zSafe) * (1.0f / 10.0f);


        o += contrib;


        // advance depth
        z += d;
    }

    // 5. Tone-map / compress (ported tanh(o*o))
    o = tanh( o * o);

    // 5. Tone-map / compress

    float3 col = o.rgb;

    // do HSL in sRGB space
    float3 srgb = linear_to_srgb(col);
    float3 hsl  = rgb2hsl_srgb(srgb);

    // (optional) invert lightness:

    srgb = hsl2rgb_srgb(hsl);
    col  = srgb_to_linear(srgb);
    
    col = o.rgb;



    

    // Output premultiplied alpha
    float a =  float(inColor.a);
    return half4(half3(col ), half(a));
}
