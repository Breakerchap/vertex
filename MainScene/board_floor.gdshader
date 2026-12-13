shader_type canvas_item;
render_mode unshaded;

uniform vec2 board_size = vec2(1.0);
uniform int floor_seed = 0;
uniform vec3 chapter_tint = vec3(1.0);
varying vec4 vertex_modulate;

void vertex() {
  vertex_modulate = COLOR;
}

// Integer hash: no TIME, global RNG, camera position or floating-point noise.
uint cell_hash(ivec2 cell, uint salt) {
  uint h = uint(floor_seed) ^ (uint(cell.x) * 374761393u) ^ (uint(cell.y) * 668265263u) ^ salt;
  h = (h ^ (h >> 13u)) * 1274126177u;
  return h ^ (h >> 16u);
}

float rect_mask(vec2 p, vec2 lo, vec2 hi, float aa) {
  vec2 d = min(p - lo, hi - p);
  return smoothstep(-aa, aa, min(d.x, d.y));
}

float bolt(vec2 p, vec2 at, float aa) {
  return 1.0 - smoothstep(0.019 - aa, 0.019 + aa, length(p - at));
}

uint digit_bits(uint digit) {
  if (digit == 0u) { return 63u; }
  if (digit == 1u) { return 6u; }
  if (digit == 2u) { return 91u; }
  if (digit == 3u) { return 79u; }
  if (digit == 4u) { return 102u; }
  if (digit == 5u) { return 109u; }
  if (digit == 6u) { return 125u; }
  if (digit == 7u) { return 7u; }
  if (digit == 8u) { return 127u; }
  return 111u;
}

float digit_mask(vec2 p, uint digit, float aa) {
  uint bits = digit_bits(digit);
  float ink = 0.0;
  if ((bits & 1u) != 0u) { ink = max(ink, rect_mask(p, vec2(0.20, 0.03), vec2(0.80, 0.15), aa)); }
  if ((bits & 2u) != 0u) { ink = max(ink, rect_mask(p, vec2(0.76, 0.13), vec2(0.92, 0.46), aa)); }
  if ((bits & 4u) != 0u) { ink = max(ink, rect_mask(p, vec2(0.76, 0.54), vec2(0.92, 0.87), aa)); }
  if ((bits & 8u) != 0u) { ink = max(ink, rect_mask(p, vec2(0.20, 0.85), vec2(0.80, 0.97), aa)); }
  if ((bits & 16u) != 0u) { ink = max(ink, rect_mask(p, vec2(0.08, 0.54), vec2(0.24, 0.87), aa)); }
  if ((bits & 32u) != 0u) { ink = max(ink, rect_mask(p, vec2(0.08, 0.13), vec2(0.24, 0.46), aa)); }
  if ((bits & 64u) != 0u) { ink = max(ink, rect_mask(p, vec2(0.20, 0.44), vec2(0.80, 0.56), aa)); }
  return ink;
}

void fragment() {
  vec2 grid = min(UV * board_size, board_size - vec2(0.00001));
  ivec2 cell = ivec2(floor(grid));
  vec2 uv = fract(grid);
  // Reproduce the original tile, including its existing border.
  vec4 base = texture(TEXTURE, uv);
  vec3 colour = base.rgb * chapter_tint;
  uint hash = cell_hash(cell, 0u);
  // Keep roughly one third of the previously decorated tiles.
  uint variant = hash % 300u;
  float pixel = max(max(fwidth(grid.x), fwidth(grid.y)), 0.0001);
  float aa = min(pixel * 0.5, 0.02);
  float detail_fade = smoothstep(14.0, 36.0, 1.0 / pixel);
  float shade = 0.0;

  // Most cells remain plain. The shallow markings borrow the original flat
  // tile's visual language, never using particle or building artwork.
  if (variant >= 272u && variant < 284u) {
    float panel = rect_mask(uv, vec2(0.13), vec2(0.87), aa);
    float inside = rect_mask(uv, vec2(0.15), vec2(0.85), aa);
    shade -= 0.065 * (panel - inside) + 0.018 * inside;
  } else if (variant >= 284u && variant < 292u) {
    float bolts = bolt(uv, vec2(0.14, 0.14), aa)
      + bolt(uv, vec2(0.86, 0.14), aa)
      + bolt(uv, vec2(0.14, 0.86), aa)
      + bolt(uv, vec2(0.86, 0.86), aa);
    shade -= 0.10 * bolts;
  } else if (variant >= 292u && variant < 297u) {
    // Independently choose one of the four corners using the stable cell hash.
    uint corner = cell_hash(cell, 0x94d3u) & 3u;
    vec2 vent_uv = uv;
    if ((corner & 1u) != 0u) { vent_uv.x = 1.0 - vent_uv.x; }
    if ((corner & 2u) != 0u) { vent_uv.y = 1.0 - vent_uv.y; }
    float grille = rect_mask(vent_uv, vec2(0.64, 0.59), vec2(0.89, 0.87), aa);
    shade -= 0.045 * grille;
    for (int i = 0; i < 4; i++) {
      float y = 0.63 + float(i) * 0.055;
      shade -= 0.09 * rect_mask(vent_uv, vec2(0.68, y), vec2(0.85, y + 0.018), aa);
    }
  } else if (variant >= 297u) {
    // Two small stencilled digits, derived from the cell's stable hash.
    uint code = (hash >> 8u) % 100u;
    float digit_aa = min(aa / 0.075, 0.10);
    float left = digit_mask((uv - vec2(0.70, 0.10)) / vec2(0.075, 0.14), code / 10u, digit_aa);
    float right = digit_mask((uv - vec2(0.79, 0.10)) / vec2(0.075, 0.14), code % 10u, digit_aa);
    shade -= 0.11 * max(left, right) * smoothstep(36.0, 65.0, 1.0 / pixel);
  }

  // Rare four-cell service channels aligned across adjacent tiles. They run
  // near the tile edge, not the centre where real rails and particles travel.
  // Each group shares a hash; end caps are clipped at the board edge.
  ivec2 horizontal = ivec2(cell.x / 4, cell.y);
  ivec2 vertical = ivec2(cell.x, cell.y / 4);
  if (cell_hash(horizontal, 0x6812u) % 300u < 3u) {
    float start = cell.x % 4 == 0 ? 0.10 : 0.0;
    float end = cell.x % 4 == 3 || cell.x == int(board_size.x) - 1 ? 0.90 : 1.0;
    float strip = rect_mask(uv, vec2(start, 0.78), vec2(end, 0.82), aa);
    float highlight = rect_mask(uv, vec2(start, 0.82), vec2(end, 0.84), aa);
    shade -= 0.075 * strip;
    shade += 0.025 * highlight;
  }
  if (cell_hash(vertical, 0xa157u) % 300u < 3u) {
    float start = cell.y % 4 == 0 ? 0.10 : 0.0;
    float end = cell.y % 4 == 3 || cell.y == int(board_size.y) - 1 ? 0.90 : 1.0;
    float strip = rect_mask(uv, vec2(0.78, start), vec2(0.82, end), aa);
    float highlight = rect_mask(uv, vec2(0.82, start), vec2(0.84, end), aa);
    shade -= 0.075 * strip;
    shade += 0.025 * highlight;
  }

  // Leave the dark grid edges alone, with just a touch of tonal variation
  // within each tile. Fine detail fades when the board is zoomed far out.
  float interior = rect_mask(uv, vec2(0.027), vec2(0.995), aa);
  float tone = (float((hash >> 16u) % 9u) - 4.0) * 0.003;
  colour *= 1.0 + interior * (tone + shade * detail_fade);
  COLOR = vec4(clamp(colour, vec3(0.0), vec3(1.0)), base.a) * vertex_modulate;
}
