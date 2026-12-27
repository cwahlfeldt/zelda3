// In-between pictures (key FrameRate): what moves is also drawn half a step before its place in
// the frame, so a 120 Hz screen gets a new picture each time. The game still runs 60 steps a
// second. See src/between.c.
#ifndef ZELDA3_BETWEEN_H_
#define ZELDA3_BETWEEN_H_

#include "types.h"

// The objects that draw sprites, for Between_PlaceObject and Between_SetOwner.
enum {
  kObj_None,
  kObj_Sprite = 1,                  // + the sprite slot, 16 of them
  kObj_Ancilla = kObj_Sprite + 16,  // + the ancilla slot, 10
  kObj_Garnish = kObj_Ancilla + 10, // + the garnish slot, 30
  kObj_Link = kObj_Garnish + 30,
  kObj_Horse,
  kObj_Count,
};

void Between_SetOn(bool on);
bool Between_IsOn(void);

// While the game runs a step: the position of an object on the SNES screen, |z| pixels above
// the ground, as it stands before its code runs and again after it. |kind| tells it from
// another object in the same slot.
void Between_PlaceObject(int owner, int kind, int x, int y, int z);
// OAM entry |i| belongs to |owner|.
void Between_SetOwner(int i, int owner);
// The game cleared the OAM.
void Between_ClearObjects(void);

// After each frame that is drawn: remembers where all of it is. |world| is whether the frame has
// a world picture (Ppu.worldOffset).
void Between_Record(int width, int height, bool world);
// After that: draws the picture halfway from the frame before to this one. False when the two do
// not go together (another room, a map, a fade through a window) or when nothing moved.
// |frame| and |world| are this frame; the picture goes to |mid_frame| and |mid_world|, which
// have the same size. Its ground belongs |shift| pixels further left and up than it is drawn (0
// or a half), and the tags of its sprites hold their own halves (kPpuHalfX in snes/ppu.h).
bool Between_Draw(const uint8 *frame, const uint8 *world, uint8 *mid_frame, uint8 *mid_world,
                  size_t pitch, float shift[2]);
// While Between_Draw draws: how far the marks around an object move from their place in the
// frame. 0 at all other times.
void Between_ObjectOffset(int owner, int *x, int *y);
// The next frame does not follow the last one (a snapshot was loaded).
void Between_Forget(void);

#endif  // ZELDA3_BETWEEN_H_
