// CLoomSystem/sound.h
// Plays samples: a ring that a program writes into, and that the system reads from on a thread of its own. A speaker is known by a number, 0 for none.

#pragma once

#include <lifetimebound.h>
#include <ptrcheck.h>
#include <stdbool.h>

typedef struct { double sample, uptime; } sys_sound_moment;

void sys_sound_close(long id);
/// Something that plays with as many samples a second as they have, or 0 if there is nothing that could.
long sys_sound_open(double rate, int channels, double seconds);
/// Begins or stops. What was written stays.
bool sys_sound_turn(long id, bool on);
/// Lets the system's thread rest. What still sounds is cut off.
void sys_sound_rest(long id);
void sys_sound_set_volume(long id, float v);
/// Forgets all that was written and not played, and rests. Nobody may write meanwhile.
void sys_sound_drop(long id);
/// How many samples of each channel can be written now.
long sys_sound_room(long id);
/// Writes samples, those of all channels next to each other. Returns how many of each there was room for.
long sys_sound_write(long id, const float *__counted_by(n) p __noescape, long n);
/// How many samples of each channel were written since the beginning.
long sys_sound_written(long id);
/// Which sample is heard when. The time is less than 0 if none was heard since it was emptied.
sys_sound_moment sys_sound_heard(long id);
