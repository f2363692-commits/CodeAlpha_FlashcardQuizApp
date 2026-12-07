#include <flutter/runtime_effect.glsl>

precision mediump float;

uniform vec2 uSize;
uniform float uTime;
uniform vec4 uColorA;
uniform vec4 uColorB;
uniform vec4 uBgColor;

out vec4 fragColor;

float sdCircle(vec2 p, float r) {
  return length(p) - r;
}

float smin(float a, float b, float k) {
  float h = clamp(0.5 + 0.5 * (b - a) / max(k, 0.0001), 0.0, 1.0);
  return mix(b, a, h) - k * h * (1.0 - h);
}

void main() {
  vec2 fragCoord = FlutterFragCoord().xy;
  vec2 safeSize = max(uSize, vec2(1.0));
  float minDim = min(safeSize.x, safeSize.y);
  vec2 uv = (fragCoord - 0.5 * safeSize) / minDim;

  float t = uTime * 0.9;
  vec2 c1 = vec2(sin(t * 1.1) * 0.38, cos(t * 0.8) * 0.14);
  vec2 c2 = vec2(cos(t * 0.9 + 1.6) * 0.42, sin(t * 1.2 + 0.7) * 0.16);
  vec2 c3 = vec2(sin(t * 0.7 + 3.1) * 0.25, cos(t * 1.3 + 2.2) * 0.12);

  float d1 = sdCircle(uv - c1, 0.26);
  float d2 = sdCircle(uv - c2, 0.22);
  float d3 = sdCircle(uv - c3, 0.19);

  float d = smin(d1, d2, 0.18);
  d = smin(d, d3, 0.16);

  float fill = 1.0 - smoothstep(-0.08, 0.16, d);
  float rim = exp(-abs(d) * 14.0) * 0.55;

  float blendFactor = clamp(0.5 + 0.5 * sin(uv.x * 2.5 + t), 0.0, 1.0);
  vec4 blobColor = mix(uColorA, uColorB, blendFactor);

  // Subtle single-pass frosted diffusion and top specular sheen.
  vec2 normCoord = fragCoord / safeSize;
  float sheen = clamp((1.0 - normCoord.y) * 0.65 + (1.0 - normCoord.x) * 0.35, 0.0, 1.0);
  vec4 color = uBgColor;
  color = mix(color, blobColor, fill * blobColor.a);
  color.rgb += blobColor.rgb * rim * 0.38;
  color.rgb = mix(color.rgb, vec3(1.0), sheen * 0.035);
  fragColor = vec4(color.rgb, 1.0);
}
