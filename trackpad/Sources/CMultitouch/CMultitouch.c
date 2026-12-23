#include "CMultitouch.h"
#include <stddef.h>

_Static_assert(sizeof(PadRawTouch) == 96, "unexpected touch size");
_Static_assert(offsetof(PadRawTouch, normalized) == 32, "unexpected position offset");

#if __APPLE__
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <stdatomic.h>

#define MAX_DEVICES 8

typedef void *MTDeviceRef;
typedef int (*MTFrameCallback)(MTDeviceRef, PadRawTouch *, int, double, int);

static CFArrayRef (*createList)(void);
static void (*registerCallback)(MTDeviceRef, MTFrameCallback);
static void (*unregisterCallback)(MTDeviceRef, MTFrameCallback);
static int32_t (*startDevice)(MTDeviceRef, int);
static int32_t (*stopDevice)(MTDeviceRef);
static int32_t (*surfaceDimensions)(MTDeviceRef, int *, int *);

static CFArrayRef deviceList;
static MTDeviceRef devices[MAX_DEVICES];
static double aspects[MAX_DEVICES];
static int32_t deviceCount;
static CFIndex listedCount;
static _Atomic(PadFrameHandler) frameHandler;

bool PadMultitouchAvailable(void) {
    static bool loaded, available;
    if (loaded) return available;
    loaded = true;
    void *library = dlopen(
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY);
    if (!library) return false;
    createList = dlsym(library, "MTDeviceCreateList");
    registerCallback = dlsym(library, "MTRegisterContactFrameCallback");
    unregisterCallback = dlsym(library, "MTUnregisterContactFrameCallback");
    startDevice = dlsym(library, "MTDeviceStart");
    stopDevice = dlsym(library, "MTDeviceStop");
    surfaceDimensions = dlsym(library, "MTDeviceGetSensorSurfaceDimensions");
    available = createList && registerCallback && unregisterCallback && startDevice && stopDevice;
    return available;
}

static int onFrame(MTDeviceRef device, PadRawTouch *touches, int count, double time, int frame) {
    (void)time; (void)frame;
    PadFrameHandler handler = atomic_load(&frameHandler);
    if (!handler || count < 0 || (count > 0 && !touches)) return 0;
    for (int32_t i = 0; i < deviceCount; i++) {
        if (devices[i] == device) {
            handler(i, aspects[i], touches, count);
            break;
        }
    }
    return 0;
}

int32_t PadMultitouchStart(PadFrameHandler handler) {
    if (!PadMultitouchAvailable()) return 0;
    PadMultitouchStop();
    deviceList = createList();
    if (!deviceList) return 0;
    listedCount = CFArrayGetCount(deviceList);
    for (CFIndex i = 0; i < listedCount && deviceCount < MAX_DEVICES; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(deviceList, i);
        int width = 0, height = 0;
        if (surfaceDimensions) surfaceDimensions(device, &width, &height);
        // A Magic Mouse is listed too. Unlike every trackpad, it is taller than it is wide.
        if (width > 0 && height > width) continue;
        devices[deviceCount] = device;
        aspects[deviceCount] = width > 0 && height > 0 ? (double)width / height : 1.6;
        deviceCount++;
    }
    atomic_store(&frameHandler, handler);
    for (int32_t i = 0; i < deviceCount; i++) {
        registerCallback(devices[i], onFrame);
        startDevice(devices[i], 0);
    }
    return deviceCount;
}

void PadMultitouchStop(void) {
    atomic_store(&frameHandler, NULL);
    for (int32_t i = 0; i < deviceCount; i++) {
        unregisterCallback(devices[i], onFrame);
        stopDevice(devices[i]);
    }
    deviceCount = 0;
    // The list is deliberately not released: a frame may still be in flight on the
    // framework's thread. This happens only on wake or reconnect, and it is small.
    deviceList = NULL;
}

bool PadMultitouchDevicesChanged(void) {
    if (!PadMultitouchAvailable()) return false;
    CFArrayRef current = createList();
    CFIndex count = current ? CFArrayGetCount(current) : 0;
    if (current) CFRelease(current);
    return count != listedCount;
}

#else

bool PadMultitouchAvailable(void) { return false; }
int32_t PadMultitouchStart(PadFrameHandler handler) { (void)handler; return 0; }
void PadMultitouchStop(void) {}
bool PadMultitouchDevicesChanged(void) { return false; }

#endif
