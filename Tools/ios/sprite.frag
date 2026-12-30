#version 300 es
precision highp float;
uniform highp sampler2D color_texture;
in vec2 uv;
in vec4 tint;
flat in vec4 clip_uv;
layout(location=0) out vec4 frag_color;
void main() {
    frag_color = tint * texture(color_texture, clamp(uv, clip_uv.xy, clip_uv.zw));
}
