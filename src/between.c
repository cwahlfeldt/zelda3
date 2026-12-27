// In-between pictures (key FrameRate = 120). See between.h.
//
// The game moves things by whole pixels, 60 times a second. A 120 Hz screen has room for one more
// picture between two frames, and this file makes it: the frame again, with everything halfway
// between its place in the frame before and its place in this one. So the screen shows, in turn,
// an in-between picture and the frame it leads to, and all that moves takes twice as many steps
// of half the size.
//
//   - The picture is drawn from what the PPU holds for the new frame (ZeldaDrawPpuFrameAgain).
//     Only places change, so there is no blur and no guess about what a pixel is. What does not
//     move, like the frames of an animation, still changes 60 times a second.
//   - Half of an odd step is not a whole pixel. So the ground and each sprite have a flag for half
//     a pixel to the left and one for half a pixel up, and the renderer (the shader) draws them
//     there: a pixel of the game is several pixels of the screen. The ground's flags are one value
//     for the picture, a sprite's are in the tag of its pixels.
//   - The ground moves with the camera. A sprite moves as its own OAM entry did, or, when the entry
//     changed its picture, as its object did. Entries of nobody that is known move with the ground.
//   - The HUD and the text come from the frame as they are.
//
// This only reads the state of the game. It changes the PPU while it draws, and puts it back.
#include "between.h"
#include "zelda_rtl.h"
#include "variables.h"
#include "features.h"
#include "modern.h"
#include "snes/ppu.h"

enum {
  kBetween_MaxStep = 16,  // pixels: a longer step in one frame is a jump, not a movement
  kBetween_MaxPart = 8,   // pixels: the same, for one OAM entry
};

typedef struct ObjPlace {
  bool on;
  uint8 kind;
  int16 x[2], y[2], z[2];  // before and after the object's code
} ObjPlace;

typedef struct ObjEntry {
  bool on;
  uint8 owner, order;  // the object, and the entry's number among the object's entries
  uint8 chr, flags;
  int16 x, y;
} ObjEntry;

// Where everything was in a frame.
typedef struct Pose {
  bool ok;
  int width, height;
  uint8 module;
  int cam[2];     // the world pixel at pixel (0, 0) of the SNES screen
  int origin[2];  // where that pixel is in the frame
  int bg1[2], sky[2];
  int shown[2][2], most[2][2];  // the space shown around the SNES screen: [axis][side], and its limit
  ObjPlace place[kObj_Count];
  ObjEntry entry[128];
} Pose;

static bool g_on;
static Pose g_poses[2], *g_now = &g_poses[0], *g_last = &g_poses[1];
static ObjPlace g_place[kObj_Count];
static uint8 g_owner[128];
static Ppu g_saved_ppu;
static bool g_drawing;
static int g_ground[2];  // the ground's step in the frame

void Between_SetOn(bool on) {
  g_on = on;
  Between_Forget();
}

bool Between_IsOn(void) {
  return g_on;
}

void Between_Forget(void) {
  g_now->ok = g_last->ok = false;
}

void Between_PlaceObject(int owner, int kind, int x, int y, int z) {
  ObjPlace *p = &g_place[owner];
  int first = p->on ? 1 : 0;
  for (int i = first; i < 2; i++)
    p->x[i] = x, p->y[i] = y, p->z[i] = z;
  if (!p->on)
    p->kind = kind;
  p->on = true;
}

void Between_SetOwner(int i, int owner) {
  g_owner[i] = owner;
}

void Between_ClearObjects(void) {
  memset(g_place, 0, sizeof(g_place));
  memset(g_owner, 0, sizeof(g_owner));
}

// The value near |copy| that a 10-bit scroll register stands for.
static int NearScroll(int copy, int reg) {
  return copy + ((int)((uint32)(reg - copy) << 22) >> 22);
}

void Between_Record(int width, int height, bool world) {
  Ppu *ppu = g_zenv.ppu;
  Pose *p = g_last;
  g_last = g_now, g_now = p;
  // The view's edges are those of the frame that the PPU drew. After this the PPU gets back the
  // shape that it has now.
  int side = ppu->extraLeftRight, shift = ppu->frameShiftX;
  p->ok = ZeldaBeginPpuFrameAgain() && world && ppu->mode == 1 && !ppu->forcedBlank && ppu->brightness != 0 &&
          !(ppu->mosaicEnabled && ppu->mosaicSize > 1);
  p->width = width, p->height = height;
  p->module = main_module_index;
  p->cam[0] = NearScroll(BG2HOFS_copy2, ppu->bgLayer[1].hScroll);
  p->cam[1] = NearScroll(BG2VOFS_copy2, ppu->bgLayer[1].vScroll);
  Zoom_ScreenOrigin(&p->origin[0], &p->origin[1]);
  p->bg1[0] = ppu->bgLayer[0].hScroll, p->bg1[1] = ppu->bgLayer[0].vScroll;
  p->sky[0] = ppu->seamSkyScrollX, p->sky[1] = ppu->seamSkyScrollY;
  p->shown[0][0] = ppu->extraLeftCur, p->most[0][0] = ppu->extraLeftRight + ppu->frameShiftX;
  p->shown[0][1] = ppu->extraRightCur, p->most[0][1] = ppu->extraLeftRight - ppu->frameShiftX;
  p->shown[1][0] = ppu->extraTopCur, p->most[1][0] = ppu->extraTop;
  p->shown[1][1] = ppu->extraBottomCur, p->most[1][1] = ppu->extraBottomMax;
  memcpy(p->place, g_place, sizeof(p->place));
  uint8 count[kObj_Count] = { 0 };
  for (int i = 0; i < 128; i++) {
    ObjEntry *e = &p->entry[i];
    int x = 0, y = 0;
    // Text sprites (objPosMode 3) are part of the text: they stay.
    e->on = PpuGetObjPosition(ppu, i, &x, &y) && !(ppu->objPosOn && ppu->objPosMode[i] == 3);
    e->x = x, e->y = y;
    e->chr = ppu->oam[i * 2 + 1], e->flags = ppu->oam[i * 2 + 1] >> 8;
    e->owner = g_owner[i];
    e->order = count[e->owner]++;
  }
  ppu->extraLeftRight = side, ppu->frameShiftX = shift;
}

static bool IsStep(const int step[2], int most) {
  return step[0] >= -most && step[0] <= most && step[1] >= -most && step[1] <= most;
}

// How far |owner| moved on the SNES screen: its place after its code ran, or before it (a sprite
// can draw itself and then move), in the air or on the ground (its shadow). False when it was
// not there before.
static bool OwnerStep(int owner, int before, bool ground, int step[2]) {
  const ObjPlace *a = &g_last->place[owner], *b = &g_now->place[owner];
  if (owner == kObj_None || !a->on || !b->on || a->kind != b->kind)
    return false;
  int i = before ? 0 : 1;
  step[0] = b->x[i] - a->x[i];
  step[1] = b->y[i] - a->y[i] - (ground ? 0 : b->z[i] - a->z[i]);
  return IsStep(step, kBetween_MaxStep + kBetween_MaxPart);
}

// How far the sprite of OAM entry |i| moved on the SNES screen, as well as it can be known.
static bool EntryStep(int i, int step[2]) {
  const ObjEntry *b = &g_now->entry[i], *a = NULL;
  if (b->owner == kObj_None) {
    a = &g_last->entry[i];
  } else {
    // An object can get other entries in each frame, but it fills them in the same order.
    for (int j = 0; j < 128 && a == NULL; j++)
      if (g_last->entry[j].owner == b->owner && g_last->entry[j].order == b->order)
        a = &g_last->entry[j];
  }
  bool known = a && a->on && a->owner == b->owner;
  int own[2] = { 0, 0 };
  if (known) {
    own[0] = b->x - a->x, own[1] = b->y - a->y;
    known = IsStep(own, kBetween_MaxPart);
  }
  // The same picture as before: its own step. But Link's parts keep their tile numbers when he
  // takes another pose, so they always move with him.
  bool same = known && a->chr == b->chr && a->flags == b->flags;
  if (b->owner == kObj_None ? known : same && b->owner != kObj_Link) {
    step[0] = own[0], step[1] = own[1];
    return true;
  }
  // Another picture, with its parts in other places: the object's step that comes nearest.
  bool found = false;
  int best = 0;
  for (int k = 0; k < 4; k++) {
    int s[2];
    if (!OwnerStep(b->owner, k & 1, k >> 1, s))
      continue;
    int far = known ? abs(s[0] - own[0]) + abs(s[1] - own[1]) : 0;
    if (!found || far < best)
      found = true, best = far, step[0] = s[0], step[1] = s[1];
  }
  return found;
}

// Half a step back, in whole pixels, and whether it is half a pixel less than that.
static int HalfBack(int step, bool *half) {
  *half = step & 1;
  return -(step >> 1);
}

void Between_ObjectOffset(int owner, int *x, int *y) {
  int step[2], half[2] = { g_ground[0] & 1, g_ground[1] & 1 };
  *x = *y = 0;
  if (!g_drawing)
    return;
  if (!OwnerStep(owner, 0, false, step))
    step[0] = -g_ground[0], step[1] = -g_ground[1];
  // The marks are drawn on the ground, so its half pixel moves them too.
  *x = (half[0] - step[0]) >> 1, *y = (half[1] - step[1]) >> 1;
}

// How much of the space on side |s| of axis |a| shows when the ground is |move| pixels from its
// place in the frame. An edge of the world stays where it is in the world, and the edge of the view
// is no edge of the world.
static int ShownSpace(int a, int s, int move) {
  int most = g_now->most[a][s], shown = g_now->shown[a][s];
  int cam = g_now->cam[a] - g_last->cam[a];
  if (shown < most)
    shown += s ? -move : move;
  else if (g_last->shown[a][s] < g_last->most[a][s] && cam >= -kBetween_MaxStep && cam <= kBetween_MaxStep)
    shown = g_last->shown[a][s] + (s ? -cam - move : cam + move);
  return IntMax(IntMin(shown, most), 0);
}

// The scroll step of another layer: its own, or the ground's when it jumped.
static int LayerStep(int now, int last, int a) {
  int step = NearScroll(0, now - last) - (g_now->origin[a] - g_last->origin[a]);
  return step >= -kBetween_MaxStep && step <= kBetween_MaxStep ? step : g_ground[a];
}

bool Between_Draw(const uint8 *frame, const uint8 *world, uint8 *mid_frame, uint8 *mid_world,
                  size_t pitch, float shift[2]) {
  if (!g_now->ok || !g_last->ok || g_now->module != g_last->module ||
      g_now->width != g_last->width || g_now->height != g_last->height)
    return false;
  int move[2], bg1[2], sky[2], origin[2];
  for (int a = 0; a < 2; a++) {
    origin[a] = g_now->origin[a] - g_last->origin[a];
    g_ground[a] = (g_now->cam[a] - g_last->cam[a]) - origin[a];
  }
  if (!IsStep(g_ground, kBetween_MaxStep))
    return false;
  bool moves = g_ground[0] || g_ground[1];
  for (int a = 0; a < 2; a++) {
    // The ground goes back by half its step, rounded away from the frame before. The shift is the rest.
    int half = g_ground[a] & 1;
    move[a] = -g_ground[a] >> 1;
    shift[a] = half * 0.5f;
    // The other layers have the ground's shift, so they round to it.
    bg1[a] = LayerStep(g_now->bg1[a], g_last->bg1[a], a);
    moves |= bg1[a] != 0;
    bg1[a] = (-bg1[a] - half) >> 1;
    sky[a] = (-LayerStep(g_now->sky[a], g_last->sky[a], a) - half) >> 1;
  }

  // Where the sprites go, as the pixels to add and the halves to take off.
  int add[128][2];
  uint8 halves[128];
  for (int i = 0; i < 128; i++) {
    int step[2];
    add[i][0] = add[i][1] = halves[i] = 0;
    if (!g_now->entry[i].on)
      continue;
    if (EntryStep(i, step))
      step[0] += origin[0], step[1] += origin[1];
    else
      step[0] = -g_ground[0], step[1] = -g_ground[1];
    bool half_x, half_y;
    add[i][0] = HalfBack(step[0], &half_x);
    add[i][1] = HalfBack(step[1], &half_y);
    halves[i] = half_x * kPpuHalfX | half_y * kPpuHalfY;
    moves |= step[0] || step[1];
  }
  Ppu *ppu = g_zenv.ppu;
  int horse[2] = { 0, 0 };
  bool horse_moves = ppu->actorCount != 0;
  if (horse_moves) {
    if (OwnerStep(kObj_Horse, 0, false, horse))
      horse[0] += origin[0], horse[1] += origin[1];
    else
      horse[0] = -g_ground[0], horse[1] = -g_ground[1];
    moves |= horse[0] || horse[1];
  }
  if (!moves)
    return false;

  g_saved_ppu = *ppu;
  ZeldaBeginPpuFrameAgain();
  ppu->bgLayer[0].hScroll += bg1[0], ppu->bgLayer[0].vScroll += bg1[1];
  ppu->bgLayer[1].hScroll += move[0], ppu->bgLayer[1].vScroll += move[1];
  ppu->seamScrollX += move[0], ppu->seamScrollY += move[1];
  ppu->seamSkyScrollX += sky[0], ppu->seamSkyScrollY += sky[1];
  Zoom_MoveOutside(move[0], move[1]);
  ppu->extraLeftCur = ShownSpace(0, 0, move[0]), ppu->extraRightCur = ShownSpace(0, 1, move[0]);
  ppu->extraTopCur = ShownSpace(1, 0, move[1]), ppu->extraBottomCur = ShownSpace(1, 1, move[1]);
  for (int i = 0; i < 128; i++) {
    const ObjEntry *e = &g_now->entry[i];
    if (!e->on)
      continue;
    int x = e->x + add[i][0], y = e->y + add[i][1], high = (i & 7) * 2;
    ppu->objPosMode[i] = 1, ppu->objPosX[i] = x, ppu->objPosY[i] = y;
    ppu->oam[i * 2] = (x & 0xff) | (y & 0xff) << 8;
    ppu->oam[0x100 + (i >> 3)] = (ppu->oam[0x100 + (i >> 3)] & ~(1 << high)) | (x >> 8 & 1) << high;
  }
  memcpy(ppu->objHalf, halves, sizeof(ppu->objHalf));
  for (int i = 0; i < ppu->actorCount; i++) {
    bool half_x, half_y;
    ppu->actors[i].x += HalfBack(horse[0], &half_x);
    ppu->actors[i].y += HalfBack(horse[1], &half_y);
    ppu->actorHalf[i] = half_x * kPpuHalfX | half_y * kPpuHalfY;
  }
  ppu->worldOnly = true;
  g_drawing = true;
  ZeldaDrawPpuFrameAgain(mid_world, pitch);
  ModernOverlay_DrawMarks(mid_world, (int)pitch, g_now->width, g_now->height);
  g_drawing = false;
  Zoom_MoveOutside(-move[0], -move[1]);
  *ppu = g_saved_ppu;

  // The HUD, the text and what the overlay drew: BG3, and where the frame is not the world.
  for (int y = 0; y < g_now->height; y++) {
    const uint32 *f = (const uint32 *)(frame + y * pitch), *w = (const uint32 *)(world + y * pitch);
    const uint32 *m = (const uint32 *)(mid_world + y * pitch);
    uint32 *dst = (uint32 *)(mid_frame + y * pitch);
    for (int x = 0; x < g_now->width; x++) {
      bool hud = (f[x] >> 24 & 0xf) == 2 || ((f[x] ^ w[x]) & 0xffffff) != 0;
      dst[x] = hud ? (f[x] & 0xffffff) | 2u << 24 : m[x];
    }
  }
  return true;
}
