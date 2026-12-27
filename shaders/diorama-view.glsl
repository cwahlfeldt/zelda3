// Diorama, pass 2 of 2 (diorama.glslp): the tilt, the blur, and the HUD on top.
//
//   Tilt: the world leans back like a tabletop, so the far (top) edge is a little narrower. The
//   far edge fills the picture, and the near edge loses a little at the sides (6% of the width).
//   Blur: the far and the near edge are out of focus, as in a photo of a small model.
//
// The HUD, the text and the menus are BG3 of the frame, and what the game draws over the
// finished frame. They get no tilt and no blur. A frame with no world in it (a map, a menu, the title) stays flat too.
//
// The numbers are: default, minimum, maximum, step. A default of 0 turns that part off.
#pragma parameter TILT "Tilt" 0.03 0.0 0.05 0.002
#pragma parameter BLUR "Blur at the edges, in game pixels" 1.6 0.0 4.0 0.1

uniform highp vec2 TextureSize;  // the frame, in game pixels

#ifdef VERTEX

in vec2 VertexCoord;
in vec2 TexCoord;
out highp vec2 uv;

void main() {
  gl_Position = vec4(VertexCoord * 2.0 - 1.0, 0.0, 1.0);
  uv = TexCoord;
}

#else

precision highp float;
precision highp int;
uniform highp sampler2D Texture;       // the world with its light, from pass 1
uniform highp sampler2D OrigTexture;   // the frame
uniform highp sampler2D WorldTexture;  // the frame without its HUD
uniform int HasWorld;
uniform int IsBetween;      // an in-between picture (key FrameRate, src/between.c)
uniform vec2 GroundShift;   // its ground belongs so far to the left and up, in game pixels
uniform float TILT;
uniform float BLUR;
uniform float SHADOW;       // of pass 1
in highp vec2 uv;  // 0,0 is the top left corner
out vec4 FragColor;

ivec2 Inside(ivec2 p) {
  return clamp(p, ivec2(0), ivec2(TextureSize) - 1);
}

vec4 WorldPixel(ivec2 p) {
  return vec4(texelFetch(Texture, Inside(p), 0).rgb, 1.0);
}

// A pixel of the HUD, or nothing.
vec4 HudPixel(ivec2 p) {
  p = Inside(p);
  vec4 frame = texelFetch(OrigTexture, p, 0);
  // The lower 4 bits of the alpha are the layer (see diorama-light.glsl): 2 is BG3.
  bool hud = HasWorld == 0 || (int(frame.a * 255.0 + 0.5) & 15) == 2 ||
             frame.rgb != texelFetch(WorldTexture, p, 0).rgb;
  return hud ? vec4(frame.rgb, 1.0) : vec4(0.0);
}

// Sharp pixels: the weights that blend two neighbors only across the one screen pixel where
// they meet. |corner| gets the top left one of the four pixels around |at|.
vec2 Blend(vec2 at, out ivec2 corner) {
  vec2 size = clamp(fwidth(at), 1e-4, 1.0);
  vec2 c = floor(at - 0.5);
  corner = ivec2(c);
  return clamp((at - c - 1.0) / size + 0.5, 0.0, 1.0);
}

// How much of the screen pixel a game pixel covers. |from| is the way from its middle, |size| the
// size of the screen pixel. As the weights of Blend.
float Cover(vec2 from, vec2 size) {
  vec2 c = clamp((0.5 - abs(from)) / size + 0.5, 0.0, 1.0);
  return c.x * c.y;
}

// The flags of pass 1 as a shift.
vec2 Half(int mark) {
  return vec2(float(mark >> 6 & 1), float(mark >> 5 & 1)) * 0.5;
}

// The world of an in-between picture. The ground has one shift, and each sprite has its own: 0 or
// half a pixel. The shadow of a character moves with it over the ground. |shift| gets the shift of
// what is here.
vec3 BetweenColor(vec2 at, out vec2 shift) {
  vec2 size = clamp(fwidth(at), 1e-4, 0.5);
  ivec2 first = ivec2(floor(at - 0.5 * size));
  vec4 ground = vec4(0.0), sprite = vec4(0.0), any = vec4(0.0);
  float shade = 0.0;
  shift = GroundShift;
  for (int i = 0; i < 4; i++) {
    ivec2 p = first + ivec2(i & 1, i >> 1);
    vec4 c = texelFetch(Texture, Inside(p), 0);
    int mark = int(c.a * 255.0 + 0.5);
    vec2 from = at - vec2(p) - 0.5;
    float with_ground = Cover(from + GroundShift, size), own = Cover(from + Half(mark), size);
    any += vec4(c.rgb, 1.0) * with_ground;
    if (mark >= 128) {
      sprite += vec4(c.rgb, 1.0) * own;
      if (own > 0.5)
        shift = Half(mark);
    } else {
      float dark = SHADOW * float(mark & 31) / 31.0;
      ground += vec4(c.rgb / (1.0 - dark), 1.0) * with_ground;
      shade += dark * own;
    }
  }
  sprite /= max(sprite.a, 1.0);
  // Where a sprite hides the ground that would show beside it, the sprite goes on.
  vec3 below = ground.a > 0.01 ? ground.rgb / ground.a * (1.0 - min(shade, SHADOW)) : any.rgb / max(any.a, 0.01);
  return mix(below, sprite.rgb / max(sprite.a, 0.01), sprite.a);
}

void main() {
  // The tabletop: x and y are -1 to 1, with y = 1 at the far edge. The far edge and the
  // height of the picture stay as they are, so nothing black shows beside the table.
  vec2 s = vec2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
  vec2 q = vec2(s.x * (1.0 - TILT), s.y - TILT) / (1.0 - TILT * s.y);
  vec2 at = vec2(q.x + 1.0, 1.0 - q.y) * 0.5 * TextureSize;

  ivec2 p;
  vec2 b = Blend(at, p), shift = vec2(0.0);
  vec3 color = IsBetween != 0 ? BetweenColor(at, shift) :
               mix(mix(WorldPixel(p), WorldPixel(p + ivec2(1, 0)), b.x),
                   mix(WorldPixel(p + ivec2(0, 1)), WorldPixel(p + 1), b.x), b.y).rgb;

  // The middle of the picture, where Link is, stays in focus.
  float radius = BLUR * TextureSize.y / 224.0 * smoothstep(0.5, 1.0, abs(s.y));
  if (radius > 0.0) {
    vec3 sum = color;
    for (int i = 0; i < 16; i++) {
      float angle = float(i) * 2.39996, r = radius * sqrt((float(i) + 0.5) / 16.0);
      sum += texture(Texture, (at + shift + r * vec2(cos(angle), sin(angle))) / TextureSize).rgb;
    }
    color = mix(color, sum / 17.0, min(radius * 2.0, 1.0));
  }

  b = Blend(uv * TextureSize, p);
  vec4 hud = mix(mix(HudPixel(p), HudPixel(p + ivec2(1, 0)), b.x),
                 mix(HudPixel(p + ivec2(0, 1)), HudPixel(p + 1), b.x), b.y);
  FragColor = vec4(color * (1.0 - hud.a) + hud.rgb, 1.0);
}

#endif
