#version 460 core

#include <flutter/runtime_effect.glsl>

// La lente del liquid glass: dentro una capsula (un rettangolo con gli angoli
// tondi), vicino al bordo lo sfondo viene preso più in fuori, come attraverso
// il bordo tondo di una goccia. Al centro resta com'è; la piega cresce di colpo
// negli ultimi punti, e lì la luce si concentra e schiarisce appena il bordo,
// tutto intorno.

uniform vec2 uSize;       // dimensione della texture: la mette il motore
uniform vec4 uRect;       // la capsula sullo schermo: x, y, larghezza, altezza (pixel)
uniform float uRadius;    // raggio degli angoli (pixel)
uniform float uThickness; // larghezza della fascia che piega lo sfondo (pixel)
uniform float uStrength;  // quanto lo sposta al massimo sul bordo (pixel)
uniform sampler2D uTexture;

out vec4 fragColor;

// Distanza con segno dal bordo di un rettangolo con angoli tondi: negativa dentro.
float box(vec2 p, vec2 hs, float r) {
  vec2 q = abs(p) - hs + vec2(r);
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

vec4 sampleAt(vec2 px) {
  return texture(uTexture, clamp(px / uSize, vec2(0.0), vec2(1.0)));
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 hs = uRect.zw * 0.5; // metà dei lati
  vec2 p = frag - (uRect.xy + hs);
  float d = box(p, hs, uRadius);
  if (d > 0.0) {
    fragColor = sampleAt(frag);
    return;
  }
  // La direzione verso il bordo più vicino.
  vec2 e = vec2(1.0, 0.0);
  vec2 n = vec2(box(p + e.xy, hs, uRadius) - box(p - e.xy, hs, uRadius),
                box(p + e.yx, hs, uRadius) - box(p - e.yx, hs, uRadius));
  n = n / max(length(n), 1e-4);
  // 0 dove inizia la fascia, 1 sul bordo. La piega segue la pendenza di un
  // bordo tondo (un quarto di cerchio): quasi niente all'inizio, tanta alla
  // fine.
  float t = clamp(1.0 + d / uThickness, 0.0, 1.0);
  float bend = 1.0 - sqrt(1.0 - t * t);
  vec2 shift = n * uStrength * bend;
  // I colori si separano appena sul bordo, come in un prisma.
  float r = sampleAt(frag + shift * 1.08).r;
  vec4 g = sampleAt(frag + shift);
  float b = sampleAt(frag + shift * 0.92).b;
  // La luce che il bordo raccoglie: uguale tutto intorno, non da un lato.
  vec3 c = mix(vec3(r, g.g, b), vec3(g.a), 0.22 * bend);
  fragColor = vec4(c, g.a);
}
