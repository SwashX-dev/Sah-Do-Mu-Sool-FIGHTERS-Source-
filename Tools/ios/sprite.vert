#version 300 es
precision highp float;
precision highp int;

// Plain, unlit CanvasItem rectangles in the Godot 4.7.2 Web template.
// Use the engine's std140 offsets and per-instance stream layout.
layout(std140) uniform CanvasData {
    mat4 canvas_transform;
    mat4 screen_transform;
    mat4 canvas_normal_transform;
    vec4 canvas_modulation;
    vec2 screen_pixel_size;
    float time;
    bool use_pixel_snap;
};
#ifdef CANVAS_STREAM
// One window of Godot's 2 MiB CanvasItem buffer, reusing the 128-byte
// instance layout. 128 records fit the WebGL 2 minimum block size (16 KiB).
struct Sprite {
    vec4 axes;
    vec4 origin_pixel;
    vec4 modulation;
    vec4 padding;
    vec4 destination;
    vec4 source;
    uvec4 options;
    uvec4 lights;
};
layout(std140) uniform CanvasStream { Sprite sprites[128]; };
#else
layout(location=8) in vec4 axes;
layout(location=9) in vec4 origin_pixel;
layout(location=10) in vec4 modulation;
layout(location=12) in vec4 destination;
layout(location=13) in vec4 source;
layout(location=14) in uvec4 options;
#endif
out vec2 uv;
out vec4 tint;
flat out vec4 clip_uv;

void main() {
    int id = gl_VertexID % 6;
#ifdef CANVAS_STREAM
    int i = gl_VertexID / 6;
    vec4 axes = sprites[i].axes;
    vec4 origin_pixel = sprites[i].origin_pixel;
    vec4 modulation = sprites[i].modulation;
    vec4 destination = sprites[i].destination;
    vec4 source = sprites[i].source;
    uvec4 options = sprites[i].options;
    // Match the original element order 0, 2, 1, 3, 2, 0 exactly.
    vec2 corner = vec2(id == 1 || id == 3 || id == 4, id == 1 || id == 2 || id == 4);
#else
    vec2 corner = vec2(id == 2 || id == 3 || id == 5, id == 1 || id == 2 || id == 5);
#endif
    vec2 extent = abs(source.zw);
    vec2 unit = (options.z & 32u) != 0u ? corner.yx : corner;
    uv = source.xy + extent * unit;
    vec2 local = destination.xy + abs(destination.zw) *
        mix(corner, 1.0 - corner, lessThan(source.zw, vec2(0.0)));
    vec2 world = axes.xy * local.x + axes.zw * local.y + origin_pixel.xy;
    vec2 pixel = (canvas_transform * vec4(world, 0.0, 1.0)).xy;
    if (use_pixel_snap) {
        pixel = floor(pixel + 0.5);
        uv += 1e-5;
    }
    gl_Position = screen_transform * vec4(pixel, 0.0, 1.0);
    tint = modulation * canvas_modulation;
    // CLIP_RECT_UV disallows sampling neighbouring atlas frames.
    clip_uv = (options.z & 16u) != 0u ?
        vec4(source.xy + 0.5 * origin_pixel.zw, source.xy + extent - 0.5 * origin_pixel.zw) :
        vec4(-1e10, -1e10, 1e10, 1e10);
}
