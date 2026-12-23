#ifndef CMULTITOUCH_H
#define CMULTITOUCH_H

#include <stdbool.h>
#include <stdint.h>

// One finger as Apple's private MultitouchSupport framework reports it. Apple
// doesn't document this, so a macOS update can change it. The field order
// follows public community research.
typedef struct { float x, y; } PadRawPoint;
typedef struct { PadRawPoint position, velocity; } PadRawVector;
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;
    int32_t fingerID;
    int32_t handID;
    PadRawVector normalized;
    float size;
    int32_t reserved1;
    float angle;
    float majorAxis;
    float minorAxis;
    PadRawVector absolute;
    int32_t reserved2;
    int32_t reserved3;
    float density;
} PadRawTouch;

// Fingers in contact are in state 3 (just landed) or 4 (touching).
static inline bool PadRawTouchIsDown(PadRawTouch touch) {
    return touch.state == 3 || touch.state == 4;
}

// Called on a thread owned by the framework.
typedef void (*PadFrameHandler)(int32_t device, double aspect, const PadRawTouch *touches, int32_t count);

// Call all of these from one thread.
bool PadMultitouchAvailable(void);
// Starts every connected trackpad and returns how many there are.
int32_t PadMultitouchStart(PadFrameHandler handler);
void PadMultitouchStop(void);
// True when a trackpad was connected or removed since the last start.
bool PadMultitouchDevicesChanged(void);

#endif
