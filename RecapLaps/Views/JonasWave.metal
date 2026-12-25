#include <metal_stdlib>
using namespace metal;

/// The ribbons of `JonasWave`. `WaveShape` (JonasWave.swift) works out the curves once a frame; this only shades them.
/// `curves` holds six runs of heights in points, evenly spaced across `size.x`: bright edge then soft edge, front
/// ribbon first. The answer is premultiplied and clear wherever there's no ribbon or glow.

static float runValue(device const float *run, int k, float f) {
    return mix(run[k], run[k + 1], f);
}

/// How steep the run is at `k + f`, in points per point, smooth from one sample to the next.
static float runSlope(device const float *run, int k, float f, int last, float dx) {
    float before = (run[min(k + 1, last)] - run[max(k - 1, 0)]) / (dx * float(min(k + 1, last) - max(k - 1, 0)));
    float after = (run[min(k + 2, last)] - run[k]) / (dx * float(min(k + 2, last) - k));
    return mix(before, after, f);
}

static float bell(float x) { return exp(-0.5f * x * x); }

[[ stitchable ]] half4 jonasRibbons(float2 position, half4 color, float2 size, device const float *curves, int count,
                                    float dark, half4 edge, half4 rose) {
    int last = count / 6 - 1;
    float x = position.x, y = position.y;
    if (last < 2 || size.x <= 0.0f || x < 0.0f || x > size.x || color.a <= 0.0h) { return half4(0.0h); }

    float dx = size.x / float(last);
    int k = clamp(int(x / dx), 0, last - 1);
    float f = clamp(x / dx - float(k), 0.0f, 1.0f);
    // Drawn for 360 points across. Smaller waves keep their shading; the fine lines never get thinner than they read.
    float scale = size.x / 360.0f;
    float fine = max(scale, 0.8f);
    float3 edgeColor = float3(edge.rgb), roseColor = float3(rose.rgb);
    bool isDark = dark > 0.5f;

    float3 rgb = float3(0.0f);
    float alpha = 0.0f, glow = 0.0f;
    for (int ribbon = 2; ribbon >= 0; ribbon--) {
        device const float *bright = curves + ribbon * 2 * (last + 1);
        device const float *soft = bright + last + 1;
        float b = runValue(bright, k, f), s = runValue(soft, k, f);
        float slopeB = runSlope(bright, k, f, last, dx), slopeS = runSlope(soft, k, f, last, dx);
        float leanB = 1.0f / sqrt(1.0f + slopeB * slopeB), leanS = 1.0f / sqrt(1.0f + slopeS * slopeS);
        // Distances straight out from each edge, so steep parts are no thicker than flat ones.
        float toBright = abs(y - b) * leanB, toSoft = abs(y - s) * leanS;
        float low = min(b, s), high = max(b, s);
        float inside = clamp((y - low) * (b < s ? leanB : leanS) / 0.45f + 0.5f, 0.0f, 1.0f)
                     * clamp((high - y) * (b < s ? leanS : leanB) / 0.45f + 0.5f, 0.0f, 1.0f);
        float strength = ribbon == 0 ? 1.0f : (ribbon == 1 ? 0.95f : 0.72f);

        float body = isDark
            ? 0.10f + 0.62f * exp(-toBright / (15.0f * scale)) + 0.16f * exp(-toSoft / (7.0f * scale))
            : 0.16f + 0.50f * exp(-toBright / (15.0f * scale)) + 0.14f * exp(-toSoft / (7.0f * scale));
        float shoulder = bell(toBright / (1.7f * fine)) * 0.42f * strength;
        float softLine = bell(toSoft / (0.45f * fine)) * 0.26f * strength;
        float line = bell(toBright / (0.55f * fine)) * (ribbon == 0 ? 0.92f : (ribbon == 1 ? 0.78f : 0.5f));
        float3 lineColor = (ribbon == 2 && isDark) ? mix(roseColor, edgeColor, 0.35f) : edgeColor;

        // Each layer goes over what's there.
        float roseCover = 1.0f - (1.0f - inside * body * strength) * (1.0f - shoulder) * (1.0f - softLine);
        rgb = mix(rgb, roseColor, roseCover);
        alpha = mix(alpha, 1.0f, roseCover);
        rgb = mix(rgb, lineColor, line);
        alpha = mix(alpha, 1.0f, line);
        glow += (0.20f * bell(toBright / (5.0f * scale)) + 0.105f * bell(toBright / (15.0f * scale))) * strength;
    }
    if (isDark) {
        // The glow lightens what it falls on, and is gone before the edges of the box.
        float room = min(min(x, size.x - x), min(y, size.y - y)) / (14.0f * scale);
        glow = clamp(glow * 0.62f * clamp(room, 0.0f, 1.0f), 0.0f, 1.0f);
        rgb = rgb + glow * roseColor * (1.0f - rgb);
        alpha = alpha + glow * (1.0f - alpha);
    }
    alpha = clamp(alpha, 0.0f, 1.0f);
    return half4(half3(clamp(rgb, float3(0.0f), float3(alpha))), half(alpha));
}
