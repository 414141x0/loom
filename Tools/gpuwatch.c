// gpuwatch: at what clocks the GPU runs, and what it uses. For developers only: IOReport isn't a public interface, so nothing of this belongs in an app.
//
//   clang -O2 -framework CoreFoundation -lIOReport -o gpuwatch gpuwatch.c && ./gpuwatch [seconds]
//
// It counts all programs that use the GPU. Compare with what it says while nothing of yours runs.
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef struct IOReportSubscription *Subscription;
CFMutableDictionaryRef IOReportCopyChannelsInGroup(CFStringRef, CFStringRef, uint64_t, uint64_t, uint64_t);
void IOReportMergeChannels(CFMutableDictionaryRef, CFDictionaryRef, CFTypeRef);
Subscription IOReportCreateSubscription(void *, CFMutableDictionaryRef, CFMutableDictionaryRef *, uint64_t, CFTypeRef);
CFDictionaryRef IOReportCreateSamples(Subscription, CFMutableDictionaryRef, CFTypeRef);
CFDictionaryRef IOReportCreateSamplesDelta(CFDictionaryRef, CFDictionaryRef, CFTypeRef);
CFStringRef IOReportChannelGetGroup(CFDictionaryRef), IOReportChannelGetSubGroup(CFDictionaryRef), IOReportChannelGetChannelName(CFDictionaryRef), IOReportChannelGetUnitLabel(CFDictionaryRef);
int IOReportStateGetCount(CFDictionaryRef);
int64_t IOReportStateGetResidency(CFDictionaryRef, int);
CFStringRef IOReportStateGetNameForIndex(CFDictionaryRef, int);
int64_t IOReportSimpleGetIntegerValue(CFDictionaryRef, int);

static void text(CFStringRef s, char *to, size_t n) { to[0] = 0; if (s) CFStringGetCString(s, to, (CFIndex)n, kCFStringEncodingUTF8); }

int main(int argc, char **argv) {
    double seconds = argc > 1 ? atof(argv[1]) : 2;
    CFMutableDictionaryRef wanted = IOReportCopyChannelsInGroup(CFSTR("GPU Stats"), CFSTR("GPU Performance States"), 0, 0, 0);
    CFDictionaryRef energy = IOReportCopyChannelsInGroup(CFSTR("Energy Model"), NULL, 0, 0, 0);
    if (!wanted || !energy) { fprintf(stderr, "There are no such counters here\n"); return 1; }
    IOReportMergeChannels(wanted, energy, NULL);
    CFMutableDictionaryRef got = NULL;
    Subscription s = IOReportCreateSubscription(NULL, wanted, &got, 0, NULL);
    if (!s) { fprintf(stderr, "Can't read the counters\n"); return 1; }
    CFDictionaryRef a = IOReportCreateSamples(s, got, NULL);
    usleep((useconds_t)(seconds * 1e6));
    CFDictionaryRef b = IOReportCreateSamples(s, got, NULL), d = IOReportCreateSamplesDelta(a, b, NULL);
    CFArrayRef all = CFDictionaryGetValue(d, CFSTR("IOReportChannels"));
    for (CFIndex i = 0; i < CFArrayGetCount(all); i++) {
        CFDictionaryRef c = CFArrayGetValueAtIndex(all, i);
        char name[128], unit[32], group[64];
        text(IOReportChannelGetChannelName(c), name, sizeof name); text(IOReportChannelGetUnitLabel(c), unit, sizeof unit); text(IOReportChannelGetGroup(c), group, sizeof group);
        if (!strcmp(group, "GPU Stats") && !strcmp(name, "GPUPH")) {
            int n = IOReportStateGetCount(c);
            double total = 0;
            for (int k = 0; k < n; k++) total += (double)IOReportStateGetResidency(c, k);
            printf("clock states ");
            for (int k = 0; k < n; k++) {
                char state[32];
                text(IOReportStateGetNameForIndex(c, k), state, sizeof state);
                double part = 100 * (double)IOReportStateGetResidency(c, k) / total;
                if (part >= 0.5) printf(" %s %.0f%%", state, part);
            }
            printf("\n");
        } else if (!strcmp(name, "GPU Energy") || !strcmp(name, "GPU")) {
            double j = (double)IOReportSimpleGetIntegerValue(c, 0) * (strstr(unit, "nJ") ? 1e-9 : strstr(unit, "uJ") ? 1e-6 : 1e-3);
            printf("%s %.0f mW\n", name, j / seconds * 1000);
        }
    }
    return 0;
}
