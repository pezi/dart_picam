#version 460 core

// Transition between two photos: a soft, slightly wavy edge wipes across the
// screen in the direction of the swipe. The old photo drifts away and zooms
// in a little, the new one settles from a slight zoom, and the edge glows.

#include <flutter/runtime_effect.glsl>

precision mediump float;

uniform vec2 uSize;       // size of the painted area in pixels
uniform float uProgress;  // 0.0 = old photo, 1.0 = new photo
uniform float uDirection; // 1.0 = new photo enters from the right, -1.0 = left
uniform vec2 uFromSize;   // size of the old photo in pixels
uniform vec2 uToSize;     // size of the new photo in pixels
uniform sampler2D uFrom;
uniform sampler2D uTo;

out vec4 fragColor;

// Texture coordinate for a photo that covers the area (like BoxFit.cover),
// magnified by zoom and moved sideways by shift.
vec2 cover(vec2 uv, vec2 imageSize, float zoom, float shift) {
  float area = uSize.x / uSize.y;
  float image = imageSize.x / imageSize.y;
  vec2 scale = area > image ? vec2(1.0, image / area) : vec2(area / image, 1.0);
  vec2 p = (uv - 0.5) / zoom;
  p.x += shift;
  return p * scale + 0.5;
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  float p = clamp(uProgress, 0.0, 1.0);

  // 0.0 at the side where the new photo enters
  float x = uDirection > 0.0 ? 1.0 - uv.x : uv.x;
  float soft = 0.11;
  float wave = 0.035 * sin(uv.y * 7.0 + p * 5.0) + 0.015 * sin(uv.y * 23.0 - p * 9.0);
  float edge = p * (1.0 + 2.0 * soft + 0.1) - soft - 0.05;
  // 1.0 = old photo, 0.0 = new photo
  float m = smoothstep(edge - soft, edge + soft, x + wave);

  vec4 from = texture(uFrom, cover(uv, uFromSize, 1.06 + 0.08 * p, uDirection * 0.02 * p));
  vec4 to = texture(uTo, cover(uv, uToSize, 1.14 - 0.14 * p, -uDirection * 0.02 * (1.0 - p)));

  vec3 colour = mix(to.rgb, from.rgb, m);
  // light along the edge, strongest in the middle of the transition
  float glow = 1.0 - abs(m - 0.5) * 2.0;
  colour += glow * glow * 0.22 * sin(p * 3.14159) * vec3(1.0, 0.95, 0.85);
  fragColor = vec4(colour, 1.0);
}
