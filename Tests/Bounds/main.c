// Bounds/main.c
// Runs what the C part does with texts, folders and sound under `-fbounds-safety` and the address sanitizer. Reading or writing outside of what it
// was given ends the program. What it plays is silence. Tools/audit.sh runs it, with one word: hello.

#include "sound.h"
#include "system.h"
#include <stdio.h>

static int failed = 0;
static void expect(bool isRight, const char *what) { if (!isRight) { printf("Bounds: wrong: %s\n", what); failed = 1; } }

int main(void) {
    char room[4096];
    expect(sys_program(room, sizeof room) > 0 && room[0] == '/', "where the program is");
    expect(sys_program(room, 4) > 4, "a path that is longer than its room");
    expect(sys_argument(1, room, sizeof room) == 5 && memcmp(room, "hello", 5) == 0, "a word it was started with");
    expect(sys_argument(1, room, 2) == 5 && sys_argument(2, room, sizeof room) == -1, "a word with too little room, and one that isn't there");
    long names = sys_names("/usr", 5, room, sizeof room);
    expect(names > 5 && room[0] == '.' && room[1] == 0 && sys_names("/usr", 5, room, 3) == names, "names in a folder");
    int file = sys_open("/etc/hosts", 11);
    expect(file >= 0 && sys_size(file) > 0, "a file");
    close(file);
    expect(sys_open("/nowhere", 9) == -1 && sys_open("/etc/hosts", 10) == -1, "no file, and a path without a zero");
    expect(sys_changed("/usr", 5) < 0 && sys_changed("/nowhere", 9) == 0, "when something was changed");
    expect(sys_set("LOOM_TEST\0value", 16) == 0 && sys_set("LOOM_TEST", 10) == -1, "setting a word");
    expect(sys_variable("LOOM_TEST", 10, room, sizeof room) == 5 && memcmp(room, "value", 5) == 0, "a word of the environment");
    expect(sys_outcome(sys_spawn("sh\0-c\0exit $((3 + 4))", 22), true) == 7, "another program");

    // Where there is nothing to play on, there is nothing to test.
    long sound = sys_sound_open(48000, 2, 0.01);
    if (sound) {
        static float silence[2 * 48000];
        long all = 0;
        expect(sys_sound_turn(sound, true), "sound that begins");
        // Several times around the ring, in parts that don't fit it evenly.
        for (int i = 0; i < 100 && all < 20000; i++) { all += sys_sound_write(sound, silence, 2 * 1777); sys_sleep(0.01); }
        expect(all >= 20000 && sys_sound_written(sound) == all && sys_sound_heard(sound).uptime > 0, "sound that is played");
        sys_sound_close(sound);
    }
    if (!failed) printf("Bounds: right\n");
    return failed;
}
