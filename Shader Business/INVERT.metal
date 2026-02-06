#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// --- HSL helpers (assume RGB in 0..1, non-premultiplied) ---
static inline float3 rgb2hsl(float3 c)
{
    float r = c.r, g = c.g, b = c.b;
    float maxc = max(r, max(g, b));
    float minc = min(r, min(g, b));
    float h = 0.0f;
    float s = 0.0f;
    float l = 0.5f * (maxc + minc);

    float d = maxc - minc;
    if (d > 1e-10f) {
        s = d / (1.0f - fabs(2.0f * l - 1.0f));

        if (maxc == r) {
            h = (g - b) / d + (g < b ? 6.0f : 0.0f);
        } else if (maxc == g) {
            h = (b - r) / d + 2.0f;
        } else { // maxc == b
            h = (r - g) / d + 4.0f;
        }
        h /= 6.0f; // to [0,1)
    }

    return float3(h, s, l);
}

static inline float hue2rgb(float p, float q, float t)
{
    if (t < 0.0f) t += 1.0f;
    if (t > 1.0f) t -= 1.0f;
    if (t < 1.0f/6.0f) return p + (q - p) * 6.0f * t;
    if (t < 1.0f/2.0f) return q;
    if (t < 2.0f/3.0f) return p + (q - p) * (2.0f/3.0f - t) * 6.0f;
    return p;
}

static inline float3 hsl2rgb(float3 hsl)
{
    float h = hsl.x, s = hsl.y, l = hsl.z;

    float r, g, b;
    if (s <= 1e-10f) {
        r = g = b = l; // gray
    } else {
        float q = (l < 0.5f) ? (l * (1.0f + s)) : (l + s - l * s);
        float p = 2.0f * l - q;
        r = hue2rgb(p, q, h + 1.0f/3.0f);
        g = hue2rgb(p, q, h);
        b = hue2rgb(p, q, h - 1.0f/3.0f);
    }

    return float3(r, g, b);
}

[[ stitchable ]]
half4 invert(float2 position,
             half4 inColor,
             float2 size,
             float time)
{
    // SwiftUI commonly supplies premultiplied alpha: un-premultiply first
    float a = float(inColor.a);
    float3 rgb = (a > 1e-6f) ? (float3(inColor.rgb) / a) : float3(0.0f);
    rgb = clamp(rgb, 0.0f, 1.0f);

    // RGB -> HSL, invert Lightness, back to RGB
    float3 hsl = rgb2hsl(rgb);
    hsl.z = 1.0f - hsl.z;          // invert lightness (better than HSV V)
    float3 outRgb = hsl2rgb(hsl);
    outRgb = clamp(outRgb, 0.0f, 1.0f);

    // Re-premultiply alpha
    outRgb *= a;

    return half4(half3(outRgb), inColor.a);
}
