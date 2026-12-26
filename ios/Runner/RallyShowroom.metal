#include <metal_stdlib>
using namespace metal;

static float noise2(float2 p) {
    float3 q = fract(p.xyx * float3(.1031, .1030, .0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

// One pass over the non-AR showroom. No history or extra render targets.
kernel void rallyShowroomFinish(texture2d<half, access::sample> source [[texture(0)]],
                                texture2d<half, access::write> target [[texture(1)]],
                                constant float &time [[buffer(0)]],
                                uint2 gid [[thread_position_in_grid]]) {
    constexpr sampler linearClamp(coord::normalized, address::clamp_to_edge, filter::linear);
    if (gid.x >= target.get_width() || gid.y >= target.get_height()) return;
    float2 size = float2(target.get_width(),target.get_height());
    float2 uv = (float2(gid)+.5)/size;
    if (time < 0) {
        target.write(source.sample(linearClamp,uv),gid);
        return;
    }
    float2 radial = uv-.5;
    float edge = smoothstep(.08,.47,dot(radial,radial));
    float2 shift = radial * edge * 2.2/size;
    half3 rgb = source.sample(linearClamp,uv).rgb;
    rgb.r = source.sample(linearClamp,uv+shift).r;
    rgb.b = source.sample(linearClamp,uv-shift).b;

    // Gather bright neighbours at two radii. Scatter toward the window.
    half3 glow = half3(0);
    half shaft = 0;
    for (int i=0;i<8;i++) {
        float a = float(i)*2.399963;
        float2 delta = float2(cos(a),sin(a))*(i%2==0 ? 2.5 : 6.0)/size;
        half3 tap = source.sample(linearClamp,uv+delta).rgb;
        glow += max(tap-.68h,half3(0));
        half3 ray = source.sample(linearClamp,mix(uv,float2(.28,.11),.04*float(i))).rgb;
        shaft += saturate((ray.r-.69h)*3.h)*ray.g;
    }
    float2 dust = uv*float2(28,16)+float2(sin(time*.523599)*.2,time*.2);
    float2 cell = floor(dust);
    float2 mote = fract(dust)-.2-.6*float2(noise2(cell),noise2(cell+11.0));
    float speck = 1.0-smoothstep(.003,.052,length(mote));
    rgb += glow*.043h + half3(1,.58,.24)*shaft*(.009h+half(speck)*.075h);
    half luma = dot(rgb,half3(.2126,.7152,.0722));
    rgb = mix(half3(luma),rgb,1.08h);
    rgb += half3(-.013,.009,.017)*(1.h-luma) + half3(.041,.009,-.023)*luma;
    rgb *= (1.h-.11h*half(edge));
    float grain = noise2(float2(gid)+floor(time*24.0))-.5;
    target.write(half4(saturate(rgb+half(grain)*.022h),1.h),gid);
}
