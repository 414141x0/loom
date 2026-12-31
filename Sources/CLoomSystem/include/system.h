// CLoomSystem/system.h
// The calls of the system that LoomSystem stands on.
//
// Every pointer says how much it points to and that it isn't kept, so that Swift hands over spans and has nothing to check by itself.
// All functions return a negative number when something fails, and never set anything else.

#pragma once

#include <crt_externs.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <lifetimebound.h>
#include <mach-o/dyld.h>
#include <mach/mach.h>
#include <pthread.h>
#include <ptrcheck.h>
#include <signal.h>
#include <spawn.h>
#include <pthread/qos.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/event.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syslimits.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

// MARK: Bytes

/// Bytes read, 0 at the end, -2 if there are none now.
static inline long sys_read(int fd, void *__sized_by(n) p __noescape, long n) {
    long r;
    do r = read(fd, p, (size_t)n); while (r < 0 && errno == EINTR);
    return r < 0 && errno == EAGAIN ? -2 : r;
}
/// The same from a place in a file, which doesn't change where others read on.
static inline long sys_read_at(int fd, void *__sized_by(n) p __noescape, long n, long long at) {
    long r;
    do r = pread(fd, p, (size_t)n, at); while (r < 0 && errno == EINTR);
    return r;
}
/// Bytes written, -2 if there is no room now.
static inline long sys_write(int fd, const void *__sized_by(n) p __noescape, long n) {
    long r;
    do r = write(fd, p, (size_t)n); while (r < 0 && errno == EINTR);
    return r < 0 && errno == EAGAIN ? -2 : r;
}

// MARK: Files. Paths end with a zero.

static inline bool sys_is_path(const char *__sized_by(n) path __noescape, long n) { return n > 0 && path[n - 1] == 0; }
/// A path that is known to be one, for functions that look for the zero by themselves.
#define SYS_PATH(path, n) __unsafe_null_terminated_from_indexable((const char *)(path), (const char *)(path) + (n) - 1)

static inline int sys_open(const char *__sized_by(n) path __noescape, long n) {
    return sys_is_path(path, n) ? open(SYS_PATH(path, n), O_RDONLY | O_CLOEXEC) : -1;
}
/// Opens a new file, or an old one that is to become empty.
static inline int sys_create(const char *__sized_by(n) path __noescape, long n, bool isPrivate) {
    return sys_is_path(path, n) ? open(SYS_PATH(path, n), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, isPrivate ? 0600 : 0644) : -1;
}
static inline long sys_size(int fd) { struct stat s; return fstat(fd, &s) == 0 ? (long)s.st_size : -1; }
/// When something was last changed, in seconds since 1970, less than 0 for a folder, and 0 if there is nothing.
static inline double sys_changed(const char *__sized_by(n) path __noescape, long n) {
    struct stat s;
    if (!sys_is_path(path, n) || stat(SYS_PATH(path, n), &s) != 0) return 0;
    double t = (double)s.st_mtimespec.tv_sec + (double)s.st_mtimespec.tv_nsec * 1e-9;
    return S_ISDIR(s.st_mode) ? -t : t;
}
static inline int sys_remove(const char *__sized_by(n) path __noescape, long n) { return sys_is_path(path, n) ? unlink(SYS_PATH(path, n)) : -1; }
/// What a link leads to. Returns its length.
static inline long sys_link(const char *__sized_by(n) path __noescape, long n, void *__sized_by(room) p __noescape, long room) {
    return sys_is_path(path, n) ? readlink(SYS_PATH(path, n), (char *)p, (size_t)room) : -1;
}
/// Makes a folder that only the user can look into, or makes sure that it is one.
static inline int sys_make_private_folder(const char *__sized_by(n) path __noescape, long n) {
    struct stat s;
    if (!sys_is_path(path, n)) return -1;
    if (mkdir(SYS_PATH(path, n), 0700) != 0 && errno != EEXIST) return -1;
    if (lstat(SYS_PATH(path, n), &s) != 0 || !S_ISDIR(s.st_mode) || s.st_uid != getuid()) return -1;
    return (s.st_mode & 077) == 0 ? 0 : chmod(SYS_PATH(path, n), 0700);
}
/// Writes the names of what is in a folder, each with a zero after it. Returns how many bytes that takes, also if there is less room.
static inline long sys_names(const char *__sized_by(n) path __noescape, long n, void *__sized_by(room) p __noescape, long room) {
    DIR *d = sys_is_path(path, n) ? opendir(SYS_PATH(path, n)) : NULL;
    if (!d) return -1;
    long used = 0;
    for (struct dirent *e; (e = readdir(d));) {
        long k = (long)e->d_namlen + 1;
        if (used + k <= room) memcpy((char *)p + used, e->d_name, (size_t)k);
        used += k;
    }
    closedir(d);
    return used;
}
/// The folder of the user for files that needn't last, with a zero after it.
static inline long sys_temporary_folder(void *__sized_by(room) p __noescape, long room) {
    return (long)confstr(_CS_DARWIN_USER_TEMP_DIR, (char *)p, (size_t)room);
}

// MARK: Sockets between programs of one computer

static inline int sys_ready(int fd) {
    int one = 1;
    if (fd < 0) return -1;
    // Someone who has gone is no reason to end.
    if (fcntl(fd, F_SETFD, FD_CLOEXEC) == 0 && setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one) == 0) return fd;
    close(fd);
    return -1;
}
static inline int sys_socket(const char *__sized_by(n) path __noescape, long n, bool listens) {
    struct sockaddr_un a = {.sun_family = AF_UNIX};
    if (!sys_is_path(path, n) || n > (long)sizeof a.sun_path) return -1;
    memcpy(a.sun_path, path, (size_t)n);
    int fd = sys_ready(socket(AF_UNIX, SOCK_STREAM, 0));
    if (fd < 0) return -1;
    if (!listens && connect(fd, (struct sockaddr *)&a, sizeof a) == 0) return fd;
    if (listens && bind(fd, (struct sockaddr *)&a, sizeof a) == 0 && listen(fd, SOMAXCONN) == 0 && fcntl(fd, F_SETFL, O_NONBLOCK) == 0) {
        // Programs with windows may have 256 files open, unless they ask for more.
        struct rlimit l;
        if (getrlimit(RLIMIT_NOFILE, &l) == 0 && l.rlim_cur < OPEN_MAX) {
            l.rlim_cur = l.rlim_max < OPEN_MAX ? l.rlim_max : OPEN_MAX;
            setrlimit(RLIMIT_NOFILE, &l);
        }
        return fd;
    }
    close(fd);
    return -1;
}
static inline int sys_accept(int fd) {
    int c = sys_ready(accept(fd, NULL, NULL));
    if (c >= 0) fcntl(c, F_SETFL, O_NONBLOCK);
    return c;
}

// MARK: Waiting for many

typedef struct { int32_t fd; bool can_read, can_write, is_call; } sys_event;

static inline int sys_queue(void) {
    int q = kqueue();
    struct kevent e;
    EV_SET(&e, 0, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0, NULL);
    if (q >= 0 && kevent(q, &e, 1, NULL, 0, NULL) != 0) { close(q); return -1; }
    return q;
}
/// Tells when there is something to read, or once, when there is room to write.
static inline int sys_watch(int q, int fd, bool writes) {
    struct kevent e;
    EV_SET(&e, (uintptr_t)fd, writes ? EVFILT_WRITE : EVFILT_READ, writes ? EV_ADD | EV_ONESHOT : EV_ADD, 0, 0, NULL);
    return kevent(q, &e, 1, NULL, 0, NULL);
}
/// Wakes whoever waits. This may come from any thread.
static inline int sys_call(int q) {
    struct kevent e;
    EV_SET(&e, 0, EVFILT_USER, 0, NOTE_TRIGGER, 0, NULL);
    return kevent(q, &e, 1, NULL, 0, NULL);
}
/// Waits until something has happened. Returns how much.
static inline int sys_wait(int q, sys_event *__counted_by(n) events __noescape, int n) {
    struct kevent e[64];
    int k;
    do k = kevent(q, NULL, 0, e, n < 64 ? n : 64, NULL); while (k < 0 && errno == EINTR);
    for (int i = 0; i < k; i++)
        events[i] = (sys_event){(int32_t)e[i].ident, e[i].filter == EVFILT_READ, e[i].filter == EVFILT_WRITE, e[i].filter == EVFILT_USER};
    return k;
}

// MARK: Time and programs

/// Seconds since 1970.
static inline double sys_now(void) { struct timespec t; clock_gettime(CLOCK_REALTIME, &t); return (double)t.tv_sec + (double)t.tv_nsec * 1e-9; }
/// Seconds that this computer was awake. The time of frames is counted like this.
static inline double sys_uptime(void) { return (double)clock_gettime_nsec_np(CLOCK_UPTIME_RAW) * 1e-9; }
/// Seconds the clock on the wall is ahead of Greenwich, without those of summer.
static inline long sys_zone_offset(void) {
    time_t now = time(NULL);
    struct tm t;
    return localtime_r(&now, &t) ? t.tm_gmtoff - (t.tm_isdst > 0 ? 3600 : 0) : 0;
}
/// A word this program was started with. Returns its length, or -1 after the last.
static inline long sys_argument(int i, void *__sized_by(room) p __noescape, long room) {
    if (i >= *_NSGetArgc()) return -1;
    char *__null_terminated *__unsafe_indexable all = *_NSGetArgv();
    char *__null_terminated word = all[i];
    long n = (long)strlen(word);
    memcpy(p, __unsafe_null_terminated_to_indexable(word), (size_t)(n < room ? n : room));
    return n;
}
/// Where this program is, without links. Returns its length.
static inline long sys_program(void *__sized_by(room) p __noescape, long room) {
    char path[PATH_MAX], whole[PATH_MAX];
    uint32_t size = sizeof path;
    if (_NSGetExecutablePath(path, &size) != 0 || !realpath(__unsafe_null_terminated_from_indexable(path), whole)) return -1;
    long n = (long)strnlen(whole, sizeof whole);
    memcpy(p, whole, (size_t)(n < room ? n : room));
    return n;
}
/// Starts a program, which is looked for as a shell does. Its words have a zero after each. Returns its number.
static inline int32_t sys_spawn(const char *__sized_by(n) words __noescape, long n) {
    char *__null_terminated all[64] = {0};
    int k = 0;
    pid_t id;
    if (!sys_is_path(words, n)) return -1;
    for (long i = 0; i < n && k < 63; i += (long)strnlen(words + i, (size_t)(n - i)) + 1) all[k++] = __unsafe_null_terminated_from_indexable((char *)words + i);
    return posix_spawnp(&id, all[0], NULL, NULL, __unsafe_null_terminated_from_indexable(all), *_NSGetEnviron()) == 0 ? id : -1;
}
/// What came of a program this one has started: 0 or more once it has ended, -2 as long as it runs.
static inline int sys_outcome(int32_t id, bool waits) {
    int s;
    pid_t r;
    do r = waitpid(id, &s, waits ? 0 : WNOHANG); while (r < 0 && errno == EINTR);
    return r == 0 ? -2 : r < 0 ? -1 : WIFEXITED(s) ? WEXITSTATUS(s) : 128 + WTERMSIG(s);
}
/// How many bytes of memory this program is charged with, or -1.
static inline long sys_footprint(void) {
    task_vm_info_data_t i;
    mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
    return task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&i, &n) == KERN_SUCCESS ? (long)i.phys_footprint : -1;
}
static inline int sys_stop(int32_t id) { return kill(id, SIGTERM); }
/// Sets a word for the programs that are started from now on. The name and the value have a zero after each.
static inline int sys_set(const char *__sized_by(n) words __noescape, long n) {
    long k = sys_is_path(words, n) ? (long)strnlen(words, (size_t)n) + 1 : n;
    return k < n ? setenv(__unsafe_null_terminated_from_indexable(words), SYS_PATH(words + k, n - k), 1) : -1;
}
/// What a word of the environment says. Returns its length, or -1 if there is none.
static inline long sys_variable(const char *__sized_by(n) name __noescape, long n, void *__sized_by(room) p __noescape, long room) {
    const char *__null_terminated v = sys_is_path(name, n) ? getenv(SYS_PATH(name, n)) : NULL;
    if (!v) return -1;
    long k = (long)strlen(v);
    memcpy(p, __unsafe_null_terminated_to_indexable(v), (size_t)(k < room ? k : room));
    return k;
}
static inline void sys_sleep(double seconds) {
    struct timespec t = {(time_t)seconds, (long)((seconds - (double)(time_t)seconds) * 1e9)};
    nanosleep(&t, NULL);
}
static inline bool sys_is_running(int32_t id) { return kill(id, 0) == 0 || errno == EPERM; }
static inline int sys_cores(void) { return (int)sysconf(_SC_NPROCESSORS_ONLN); }

// MARK: Threads

typedef struct { void (*body)(int32_t); int32_t number; } sys_start;
static inline void *sys_run(void *p) { sys_start s = *(sys_start *)p; free(p); s.body(s.number); return NULL; }
/// Runs a function in a thread of its own.
static inline int sys_thread(void (*body)(int32_t), int32_t number) {
    pthread_t __single t;
    pthread_attr_t a;
    sys_start *s = (sys_start *)malloc(sizeof *s);
    if (!s) return -1;
    *s = (sys_start){body, number};
    pthread_attr_init(&a);
    pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
    pthread_attr_set_qos_class_np(&a, QOS_CLASS_USER_INITIATED, 0);
    int r = pthread_create(&t, &a, sys_run, s);
    pthread_attr_destroy(&a);
    if (r != 0) free(s);
    return r == 0 ? 0 : -1;
}
