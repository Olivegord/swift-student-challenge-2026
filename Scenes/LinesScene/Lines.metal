#include <metal_stdlib>
using namespace metal;

// MARK: - Core Structs

struct Uniforms {
    float time;
    float padding;
    float2 resolution;
    int frame;
};

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

// MARK: - Noise & Helpers

float3 random3(float3 c) {
    float j = 4096.0 * sin(dot(c, float3(17.0, 59.4, 15.0)));
    float3 r;
    r.z = fract(512.0 * j);
    j *= 0.125;
    r.x = fract(512.0 * j);
    j *= 0.125;
    r.y = fract(512.0 * j);
    return r - 0.5;
}

constant float F3 = 0.3333333;
constant float G3 = 0.1666667;

float simplex3d(float3 p) {
    float3 s = floor(p + dot(p, float3(F3)));
    float3 x = p - s + dot(s, float3(G3));
    float3 e = step(float3(0.0), x - x.yzx);
    float3 i1 = e * (1.0 - e.zxy);
    float3 i2 = 1.0 - e.zxy * (1.0 - e);
    float3 x1 = x - i1 + G3;
    float3 x2 = x - i2 + 2.0 * G3;
    float3 x3 = x - 1.0 + 3.0 * G3;
    float4 w, d;
    w.x = dot(x, x);
    w.y = dot(x1, x1);
    w.z = dot(x2, x2);
    w.w = dot(x3, x3);
    w = max(0.6 - w, 0.0);
    d.x = dot(random3(s), x);
    d.y = dot(random3(s + i1), x1);
    d.z = dot(random3(s + i2), x2);
    d.w = dot(random3(s + 1.0), x3);
    w *= w;
    w *= w;
    d *= w;
    return dot(d, float4(52.0));
}

float2 pen(float t, float2 resolution) {
    t *= 0.05;
    return 0.5 * resolution * float2(simplex3d(float3(t, 0, 0)) + 1.0, simplex3d(float3(0, t, 0)) + 1.0);
}

float4 sampleTexture(texture2d<float> tex, sampler smp, float2 p, float2 resolution) {
    return tex.sample(smp, p / resolution);
}

#define dt 0.15
#define K 0.2
#define nu 0.5
#define kappa 0.1

// MARK: - Vertex Shader
vertex VertexOut vertex_passthrough(uint vertexID [[vertex_id]]) {
    float4 positions[4] = {
        float4(-1.0, -1.0, 0.0, 1.0),
        float4( 1.0, -1.0, 0.0, 1.0),
        float4(-1.0,  1.0, 0.0, 1.0),
        float4( 1.0,  1.0, 0.0, 1.0)
    };
    VertexOut out;
    out.position = positions[vertexID];
    out.uv = positions[vertexID].xy * 0.5 + 0.5;
    return out;
}

// MARK: - Pass 1: Fluid Physics
fragment float4 fluid_simulation(VertexOut in [[stage_in]],
                                 texture2d<float> iChannel0 [[texture(0)]],
                                 constant Uniforms &uniforms [[buffer(0)]])
{
    float2 p = in.position.xy;
    float2 res = uniforms.resolution;
    
    constexpr sampler s(coord::normalized, address::clamp_to_zero, filter::linear);

    // Initial State: (0,0,1,0) prevents math explosion but creates blue tint
    if (uniforms.frame < 10) {
        return float4(0, 0, 1, 0);
    }
    
    float4 c = sampleTexture(iChannel0, s, p, res);
    float4 n = sampleTexture(iChannel0, s, p + float2(0, 1), res);
    float4 e = sampleTexture(iChannel0, s, p + float2(1, 0), res);
    float4 st = sampleTexture(iChannel0, s, p - float2(0, 1), res);
    float4 w = sampleTexture(iChannel0, s, p - float2(1, 0), res);
    
    float4 laplacian = (n + e + st + w - 4.0 * c);
    float4 dx = (e - w) / 2.0;
    float4 dy = (n - st) / 2.0;
    float div = dx.x + dy.y;
    
    c.z -= dt * (dx.z * c.x + dy.z * c.y + div * c.z);
    
    float2 advectedPos = p - dt * c.xy;
    c.xyw = sampleTexture(iChannel0, s, advectedPos, res).xyw;
    c.xyw += dt * float3(nu, nu, kappa) * laplacian.xyw;
    c.xy -= K * float2(dx.z, dy.z);
    
    float2 m = pen(uniforms.time, res);
    float2 m_prev = pen(uniforms.time - 0.1, res);
    float distSq = dot(p - m, p - m);
    
    // Inject Ink: The 5.0 multiplier makes the ink bright and strong
    c.w += dt * exp(-distSq / 50.0) * 5.0;
    c.xy += dt * exp(-distSq / 50.0) * (m - m_prev);
    
    c.w -= dt * 0.00000005; // Dissipation
    
    c = clamp(c, float4(-5, -5, 0.5, 0), float4(5, 5, 3, 5));
    
    return c;
}

// MARK: - Pass 2: Display Visualization
// MARK: - Pass 2: Display Visualization
// MARK: - Pass 2: Display Visualization
fragment float4 fluid_display(VertexOut in [[stage_in]],
                              texture2d<float> iChannel0 [[texture(0)]])
{
    constexpr sampler s(filter::linear);
    float4 c = iChannel0.sample(s, in.uv);
    
    // 1. Get flow direction (-PI to PI)
    float angle = atan2(c.y, c.x);
    
    // 2. THE RAINBOW FIX
    // We use 0.0, 2.1, and 4.2.
    // This represents 0 degrees (Red), 120 degrees (Green), and 240 degrees (Blue).
    // This GUARANTEES a full spectrum rainbow.
    float3 color = 0.5 + 0.5 * cos(angle + float3(0.0, 2.1, 4.2));
    
    // 3. THE BRIGHTNESS FIX
    // The original code divided ink by 5.0 (c.w / 5.0).
    // This makes it too dark. We perform a "smoothstep" to make
    // the ink pop as soon as it exists, without needing to wait for it to build up.
    float inkIntensity = smoothstep(0.0, 2.0, c.w);
    
    // Apply the ink to the color
    color *= inkIntensity;
    
    // 4. Add the pressure/density white highlights (optional, adds detail)
    color += clamp(c.z - 1.0, 0.0, 1.0) * 0.5;
    
    return float4(color, 1.0);
}
