// CLoomSystem/sound.c
// Plays samples: a ring that a program writes into, and that the system reads from on a thread of its own.
//
// That thread must never wait, so that both sides only share numbers that are changed at once.

#include "sound.h"

#include <AudioToolbox/AudioToolbox.h>
#include <math.h>
#include <mach/mach_time.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdlib.h>
#include <ptrcheck.h>
#include <string.h>
#if TARGET_OS_OSX
#include <CoreAudio/CoreAudio.h>
#endif

typedef struct {
    AudioUnit unit;
    uint32_t channels, room;         // samples of each channel that there is room for, a power of 2
    double rate, tick;               // samples and ticks of the clock in a second
    _Atomic(uint64_t) written, read; // samples of each channel since the beginning
    _Atomic(float) volume;
    _Atomic(bool) is_on;
    float now;                       // how loud it is, on its way to what is wanted
    // When a sample is heard. The number is odd while this is changed.
    _Atomic(uint32_t) turn;
    _Atomic(uint64_t) heard, when;
    double late;
    size_t size;                     // of the ring
    float ring[__counted_by(size)];
} sys_sound;

static OSStatus sys_sound_render(void *p, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *t, UInt32 bus, UInt32 count, AudioBufferList *out) {
    (void)flags; (void)bus;
    sys_sound *__single s = __unsafe_forge_single(sys_sound *, p);
    float *to = __unsafe_forge_bidi_indexable(float *, out->mBuffers[0].mData, out->mBuffers[0].mDataByteSize);
    uint64_t end = atomic_load_explicit(&s->written, memory_order_acquire), at = atomic_load_explicit(&s->read, memory_order_relaxed);
    bool is_on = atomic_load_explicit(&s->is_on, memory_order_relaxed);
    float goal = is_on ? atomic_load_explicit(&s->volume, memory_order_relaxed) : 0, step = (float)(1 / (0.01 * s->rate));
    UInt32 n = 0;
    uint64_t first = at;
    // It gets quiet within a hundredth of a second, so that nothing clicks.
    for (; n < count && at < end && (is_on || s->now > 0); n++, at++) {
        s->now = s->now < goal ? fminf(s->now + step, goal) : fmaxf(s->now - step, goal);
        const float *from = s->ring + (at & (s->room - 1)) * s->channels;
        for (UInt32 c = 0; c < s->channels; c++) *to++ = from[c] * s->now;
    }
    if (n < count) memset(to, 0, (count - n) * s->channels * sizeof(float));
    atomic_store_explicit(&s->read, at, memory_order_release);
    if (n > 0 && (t->mFlags & kAudioTimeStampHostTimeValid)) {
        atomic_fetch_add_explicit(&s->turn, 1, memory_order_acq_rel);
        atomic_store_explicit(&s->heard, first, memory_order_relaxed);
        atomic_store_explicit(&s->when, t->mHostTime, memory_order_relaxed);
        atomic_fetch_add_explicit(&s->turn, 1, memory_order_release);
    }
    return 0;
}

static inline sys_sound *sys_sound_of(long id) { return __unsafe_forge_single(sys_sound *, id); }

void sys_sound_close(long id) {
    sys_sound *s = sys_sound_of(id);
    if (!s) return;
    if (s->unit) { AudioOutputUnitStop(s->unit); AudioUnitUninitialize(s->unit); AudioComponentInstanceDispose(s->unit); }
    free(s);
}
/// How long the way from the system to the ear is, in seconds.
static inline double sys_sound_latency(AudioUnit unit) {
    double all = 0;
    UInt32 size = sizeof(all);
    if (AudioUnitGetProperty(unit, kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0, &all, &size) != 0) all = 0;
#if TARGET_OS_OSX
    AudioDeviceID device = 0;
    size = sizeof(device);
    if (AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, &size) != 0) return all;
    UInt32 frames = 0, n = 0;
    double rate = 0;
    AudioObjectPropertyAddress a = { kAudioDevicePropertyLatency, kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain };
    size = sizeof(n);
    if (AudioObjectGetPropertyData(device, &a, 0, NULL, &size, &n) == 0) frames += n;
    a.mSelector = kAudioDevicePropertyNominalSampleRate; a.mScope = kAudioObjectPropertyScopeGlobal; size = sizeof(rate);
    if (AudioObjectGetPropertyData(device, &a, 0, NULL, &size, &rate) == 0 && rate > 0) all += frames / rate;
#endif
    return all;
}
/// Something that plays with as many samples a second as they have, or 0 if there is nothing that could.
long sys_sound_open(double rate, int channels, double seconds) {
    if (channels < 1 || channels > 2 || rate < 1000 || rate > 400000) return 0;
    uint32_t room = 4096;
    while (room < rate * seconds) room *= 2;
    sys_sound *s = (sys_sound *)calloc(1, sizeof(sys_sound) + (size_t)room * (size_t)channels * sizeof(float));
    if (!s) return 0;
    s->size = (size_t)room * (size_t)channels;
    s->channels = (uint32_t)channels; s->room = room; s->rate = rate;
    atomic_store(&s->volume, 1.0f);
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    s->tick = 1e9 * base.denom / base.numer;
#if TARGET_OS_OSX
    AudioComponentDescription what = { kAudioUnitType_Output, kAudioUnitSubType_DefaultOutput, kAudioUnitManufacturer_Apple, 0, 0 };
#else
    AudioComponentDescription what = { kAudioUnitType_Output, kAudioUnitSubType_RemoteIO, kAudioUnitManufacturer_Apple, 0, 0 };
#endif
    AudioComponent __single c = __unsafe_forge_single(AudioComponent, AudioComponentFindNext(NULL, &what));
    UInt32 frame = (UInt32)channels * 4;
    AudioStreamBasicDescription f = { rate, kAudioFormatLinearPCM, kAudioFormatFlagsNativeFloatPacked, frame, 1, frame, (UInt32)channels, 32, 0 };
    AURenderCallbackStruct call = { sys_sound_render, s };
    if (!c || AudioComponentInstanceNew(c, &s->unit) != 0
        || AudioUnitSetProperty(s->unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &f, sizeof(f)) != 0
        || AudioUnitSetProperty(s->unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &call, sizeof(call)) != 0
        || AudioUnitInitialize(s->unit) != 0) { sys_sound_close((long)s); return 0; }
    s->late = sys_sound_latency(s->unit);
    return (long)s;
}

/// Begins or stops. What was written stays.
bool sys_sound_turn(long id, bool on) {
    sys_sound *s = sys_sound_of(id);
    atomic_store(&s->is_on, on);
    if (!on) return true;
    s->late = sys_sound_latency(s->unit);
    return AudioOutputUnitStart(s->unit) == 0;
}
/// Lets the system's thread rest. What still sounds is cut off.
void sys_sound_rest(long id) { AudioOutputUnitStop(sys_sound_of(id)->unit); }
void sys_sound_set_volume(long id, float v) { atomic_store(&sys_sound_of(id)->volume, v); }
/// Forgets all that was written and not played, and rests. Nobody may write meanwhile.
void sys_sound_drop(long id) {
    sys_sound *s = sys_sound_of(id);
    AudioOutputUnitStop(s->unit);
    atomic_store(&s->read, atomic_load(&s->written));
    atomic_store(&s->turn, 0); s->now = 0;
}
/// How many samples of each channel can be written now.
long sys_sound_room(long id) { sys_sound *s = sys_sound_of(id); return (long)(s->room - (atomic_load(&s->written) - atomic_load(&s->read))); }
/// Writes samples, those of all channels next to each other. Returns how many of each there was room for.
long sys_sound_write(long id, const float *__counted_by(n) p __noescape, long n) {
    sys_sound *s = sys_sound_of(id);
    long count = n / s->channels, room = sys_sound_room(id);
    if (count > room) count = room;
    uint64_t at = atomic_load_explicit(&s->written, memory_order_relaxed);
    for (long i = 0; i < count; ) {
        uint32_t from = (uint32_t)((at + (uint64_t)i) & (s->room - 1));
        long part = s->room - from < count - i ? s->room - from : count - i;
        memcpy(s->ring + (size_t)from * s->channels, p + i * s->channels, (size_t)part * s->channels * sizeof(float));
        i += part;
    }
    atomic_store_explicit(&s->written, at + (uint64_t)count, memory_order_release);
    return count;
}
/// How many samples of each channel were written since the beginning.
long sys_sound_written(long id) { return (long)atomic_load(&sys_sound_of(id)->written); }
/// Which sample is heard when. The time is less than 0 if none was heard since it was emptied.
sys_sound_moment sys_sound_heard(long id) {
    sys_sound *s = sys_sound_of(id);
    for (;;) {
        uint32_t a = atomic_load_explicit(&s->turn, memory_order_acquire);
        if (a == 0) return (sys_sound_moment){ 0, -1 };
        uint64_t n = atomic_load_explicit(&s->heard, memory_order_relaxed), t = atomic_load_explicit(&s->when, memory_order_relaxed);
        atomic_thread_fence(memory_order_acquire);
        if (!(a & 1) && atomic_load_explicit(&s->turn, memory_order_relaxed) == a) return (sys_sound_moment){ (double)n, (double)t / s->tick + s->late };
    }
}
