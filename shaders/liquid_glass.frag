#version 460 core

#include <flutter/runtime_effect.glsl>

// La lente del liquid glass: dentro una capsula (un rettangolo con gli angoli
// tondi), vicino al bordo lo sfondo viene preso più in fuori, come attraverso
// il bordo tondo di una goccia. Al centro resta com'è; la piega cresce di colpo
// negli ultimi punti, e lì la luce si concentra e schiarisce appena il bordo,
// tutto intorno. Alla fine ravviva i colori, che il velo sopra spegnerebbe.

uniform vec2 uSize;       // dimensione della texture: la mette il motore
uniform vec4 uRect;       // la capsula sullo schermo: x, y, larghezza, altezza (pixel)
uniform float uRadius;    // raggio degli angoli (pixel)
uniform float uThickness; // larghezza della fascia che piega lo sfondo (pixel)
uniform float uStrength;  // quanto lo sposta al massimo sul bordo (pixel)
uniform sampler2D uTexture;

// Quanto ravvivare i colori (1 = come sono).
const float kSaturation = 1.8;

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
  // Fuori dalla forma niente: lì resta lo sfondo com'è. Il telefono sfoca solo
  // un margine intorno alla forma, quello che serve alla lente per prendere lo
  // sfondo appena fuori dal bordo.
  if (d > 0.5) {
    fragColor = vec4(0.0);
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
  // I colori si separano appena sul bordo, come in un prisma. Dove lo sfondo
  // spostato non c'è (un genitore ritaglia il margine, come la barra del
  // titolo sopra e sotto la capsula) arriva trasparente: lì si completa con lo
  // sfondo proprio sotto il pixel, senza piega.
  vec4 here = sampleAt(frag);
  vec4 sr = sampleAt(frag + shift * 1.08);
  vec4 sg = sampleAt(frag + shift);
  vec4 sb = sampleAt(frag + shift * 0.92);
  float r = sr.r + (1.0 - sr.a) * here.r;
  vec4 g = sg + (1.0 - sg.a) * here;
  float b = sb.b + (1.0 - sb.a) * here.b;
  // La luce che il bordo raccoglie: uguale tutto intorno, non da un lato.
  vec3 c = mix(vec3(r, g.g, b), vec3(g.a), 0.22 * bend);
  // I colori più vivi: ognuno si allontana dal suo grigio, con i pesi della
  // luminosità, così non schiarisce né scurisce. Si fa qui e non con un filtro
  // a parte perché un filtro in più è un passaggio in più su tutto lo sfondo, a
  // ogni fotogramma: sul telefono costava 2 ms per vetro. I colori arrivano
  // moltiplicati per la trasparenza; il calcolo è lineare, quindi vale lo
  // stesso e non serve dividere.
  float grey = dot(c, vec3(0.2126, 0.7152, 0.0722));
  c = clamp(mix(vec3(grey), c, kSaturation), vec3(0.0), vec3(g.a));
  // Il bordo della forma, sfumato su un pixel come quello del velo sopra.
  fragColor = vec4(c, g.a) * clamp(0.5 - d, 0.0, 1.0);
}
