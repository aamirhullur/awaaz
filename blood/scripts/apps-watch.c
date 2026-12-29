// Starts one app, watches it from outside, and prints one JSON line for each number. ci-apps.sh compiles and calls it.
//   apps-watch --app NAME --state NAME --round N --root FOLDER --log FILE [--hook PROGRAM] [--drive] --plan "STEP; STEP" -- PROGRAM ARGUMENTS
// The clock starts just before posix_spawn. A step that fails is printed as failed and the next one runs. The steps:
//   await-item MS              the menu bar item is on screen: a window at the status level that was not there before
//   await-ax MS                the same asked of the app itself, which answers once its loop runs
//   await-window MS            a normal window of the app, at least 400 by 300, is on screen
//   await-line NAME MS METRIC  the app printed {"step":"NAME"...}, stamped when it is read
//   quiet MS METRIC            when the first 2 s with less than 5% of a core began
//   sleep MS
//   sample                     memory and threads
//   idle MS                    CPU time and wakeups over that long
//   hook                       runs `PROGRAM --hook PID`, whose lines are `METRIC VALUE`
//   take NAME CLIP HOLD_MS     one dictation. With --drive this program presses the key, else the app's own script does
#include <ApplicationServices/ApplicationServices.h>
#include <errno.h>
#include <fcntl.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

extern char **environ;

enum { MOST_LINES = 4000, LINE_BYTES = 1024, STATUS_LEVEL = 25, MOST_ITEMS = 256 };

static const char *app = "", *state = "", *root = "", *hook = NULL, *log_path = "/dev/null";
static int round_number = 0;
static bool drives = false;
static pid_t child = 0;
static bool ended = false;
static uint64_t born = 0;
static double tick_ns = 1;

typedef struct { uint64_t at; char text[LINE_BYTES]; } Line;
static Line lines[MOST_LINES];
static int line_count = 0;
static int line_cursor = 0;
static pthread_mutex_t lines_lock = PTHREAD_MUTEX_INITIALIZER;

static int64_t items_before[MOST_ITEMS];
static int items_before_count = 0;

static uint64_t now_ns(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }
static double ms_since(uint64_t from, uint64_t to) { return to <= from ? 0 : (double)(to - from) / 1e6; }
static void sleep_us(useconds_t us) { usleep(us); }

static void print_string(const char *text) {
    putchar('"');
    for (const unsigned char *c = (const unsigned char *)text; *c; c++) {
        if (*c == '"' || *c == '\\') printf("\\%c", *c);
        else if (*c < 0x20) printf("\\u%04x", *c);
        else putchar(*c);
    }
    putchar('"');
}

static void begin(const char *in_state, const char *metric) {
    printf("{\"app\":\"%s\",\"state\":\"%s\",\"round\":%d,\"metric\":\"%s\"", app, in_state, round_number, metric);
}
static void end(void) { puts("}"); fflush(stdout); }
static void say_in(const char *in_state, const char *metric, double value) {
    begin(in_state, metric);
    printf(",\"value\":%.3f", value);
    end();
}
static void say(const char *metric, double value) { say_in(state, metric, value); }
static void say_failed_in(const char *in_state, const char *metric, const char *why) {
    begin(in_state, metric);
    printf(",\"failed\":");
    print_string(why);
    end();
}
static void say_failed(const char *metric, const char *why) { say_failed_in(state, metric, why); }

static bool is_alive(void) {
    if (ended) return false;
    int status = 0;
    if (waitpid(child, &status, WNOHANG) == child) {
        ended = true;
        char why[80];
        if (WIFSIGNALED(status)) snprintf(why, sizeof why, "ended early by signal %d", WTERMSIG(status));
        else snprintf(why, sizeof why, "ended early with %d", WEXITSTATUS(status));
        say_failed("app", why);
    }
    return !ended;
}

// What the app prints.

static void *read_lines(void *given) {
    int from = (int)(intptr_t)given;
    FILE *log = fopen(log_path, "a");
    char part[LINE_BYTES];
    size_t length = 0;
    char bytes[4096];
    ssize_t got;
    while ((got = read(from, bytes, sizeof bytes)) > 0) {
        uint64_t at = now_ns();
        for (ssize_t i = 0; i < got; i++) {
            if (bytes[i] != '\n') {
                if (length < sizeof part - 1) part[length++] = bytes[i];
                continue;
            }
            part[length] = 0;
            length = 0;
            pthread_mutex_lock(&lines_lock);
            if (line_count < MOST_LINES) {
                lines[line_count].at = at;
                memcpy(lines[line_count].text, part, sizeof part);
                line_count++;
            }
            pthread_mutex_unlock(&lines_lock);
            if (log) {
                fprintf(log, "%s %s %d %.3f %s\n", app, state, round_number, ms_since(born, at), part);
                fflush(log);
            }
        }
    }
    if (log) fclose(log);
    return NULL;
}

// Looks for a step's line after the last one found. `before` gets when the line in front of it came.
static bool find_line(const char *name, uint64_t *at, uint64_t *before) {
    char tight[128], loose[128];
    snprintf(tight, sizeof tight, "\"step\":\"%s\"", name);
    snprintf(loose, sizeof loose, "\"step\": \"%s\"", name);
    bool found = false;
    pthread_mutex_lock(&lines_lock);
    for (int i = line_cursor; i < line_count && !found; i++) {
        if (!strstr(lines[i].text, tight) && !strstr(lines[i].text, loose)) continue;
        found = true;
        *at = lines[i].at;
        if (before) *before = i > 0 ? lines[i - 1].at : lines[i].at;
        line_cursor = i + 1;
    }
    pthread_mutex_unlock(&lines_lock);
    return found;
}

// What the system says of its windows.

static int64_t number_of(CFDictionaryRef of, CFStringRef key) {
    int64_t value = -1;
    CFNumberRef number = CFDictionaryGetValue(of, key);
    if (number) CFNumberGetValue(number, kCFNumberSInt64Type, &value);
    return value;
}

static CFArrayRef windows(CGWindowListOption option) { return CGWindowListCopyWindowInfo(option, kCGNullWindowID); }

static void note_items(void) {
    CFArrayRef all = windows(kCGWindowListOptionAll);
    if (!all) return;
    for (CFIndex i = 0; i < CFArrayGetCount(all) && items_before_count < MOST_ITEMS; i++) {
        CFDictionaryRef one = CFArrayGetValueAtIndex(all, i);
        if (number_of(one, kCGWindowLayer) == STATUS_LEVEL) items_before[items_before_count++] = number_of(one, kCGWindowNumber);
    }
    CFRelease(all);
}

static bool was_there(int64_t window) {
    for (int i = 0; i < items_before_count; i++)
        if (items_before[i] == window) return true;
    return false;
}

// Newer systems draw every app's item in a window of Control Center, so a new one counts whoever owns it.
static bool sees_item(bool *is_own) {
    CFArrayRef all = windows(kCGWindowListOptionOnScreenOnly);
    if (!all) return false;
    bool found = false;
    for (CFIndex i = 0; i < CFArrayGetCount(all) && !found; i++) {
        CFDictionaryRef one = CFArrayGetValueAtIndex(all, i);
        if (number_of(one, kCGWindowLayer) != STATUS_LEVEL || was_there(number_of(one, kCGWindowNumber))) continue;
        found = true;
        *is_own = number_of(one, kCGWindowOwnerPID) == child;
    }
    CFRelease(all);
    return found;
}

static bool sees_window(void) {
    CFArrayRef all = windows(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements);
    if (!all) return false;
    bool found = false;
    for (CFIndex i = 0; i < CFArrayGetCount(all) && !found; i++) {
        CFDictionaryRef one = CFArrayGetValueAtIndex(all, i);
        if (number_of(one, kCGWindowOwnerPID) != child || number_of(one, kCGWindowLayer) != 0) continue;
        CFDictionaryRef bounds = CFDictionaryGetValue(one, kCGWindowBounds);
        CGRect frame;
        double alpha = 1;
        CFNumberRef shown = CFDictionaryGetValue(one, kCGWindowAlpha);
        if (shown) CFNumberGetValue(shown, kCFNumberDoubleType, &alpha);
        found = bounds && CGRectMakeWithDictionaryRepresentation(bounds, &frame) && frame.size.width >= 400 && frame.size.height >= 300 && alpha > 0;
    }
    CFRelease(all);
    return found;
}

static bool sees_ax_item(AXUIElementRef of) {
    CFTypeRef bar = NULL, children = NULL;
    if (AXUIElementCopyAttributeValue(of, CFSTR("AXExtrasMenuBar"), &bar) != kAXErrorSuccess || !bar) return false;
    bool found = false;
    if (AXUIElementCopyAttributeValue((AXUIElementRef)bar, CFSTR("AXChildren"), &children) == kAXErrorSuccess && children) {
        found = CFGetTypeID(children) == CFArrayGetTypeID() && CFArrayGetCount(children) > 0;
        CFRelease(children);
    }
    CFRelease(bar);
    return found;
}

typedef enum { ITEM, AX_ITEM, WINDOW } Sight;

static void await_sight(Sight what, const char *metric, double limit_ms) {
    AXUIElementRef element = NULL;
    if (what == AX_ITEM) {
        if (!AXIsProcessTrusted()) return say_failed(metric, "no Accessibility grant");
        element = AXUIElementCreateApplication(child);
        AXUIElementSetMessagingTimeout(element, 1);
    }
    long looks = 0;
    bool found = false, is_own = false;
    uint64_t began = now_ns(), looked = began, at = began;
    while (!found && ms_since(born, looked) < limit_ms && is_alive()) {
        found = what == ITEM ? sees_item(&is_own) : what == WINDOW ? sees_window() : sees_ax_item(element);
        at = looked = now_ns();
        looks++;
        if (!found) sleep_us(1000);
    }
    if (element) CFRelease(element);
    if (!found) return say_failed(metric, "not seen in time");
    begin(state, metric);
    printf(",\"value\":%.3f,\"look_ms\":%.3f", ms_since(born, at), ms_since(began, at) / (double)looks);
    if (what == ITEM) printf(",\"owner\":\"%s\"", is_own ? "app" : "system");
    end();
}

// What the kernel counts for the process.

typedef struct { double cpu_ms, footprint_mb, rss_mb, peak_mb; uint64_t wakes, idle_wakes; } Usage;

static bool usage(pid_t of, Usage *out) {
    struct rusage_info_v4 info;
    if (proc_pid_rusage(of, RUSAGE_INFO_V4, (rusage_info_t *)&info) != 0) return false;
    out->cpu_ms = (double)(info.ri_user_time + info.ri_system_time) * tick_ns / 1e6;
    out->footprint_mb = (double)info.ri_phys_footprint / 1048576;
    out->rss_mb = (double)info.ri_resident_size / 1048576;
    out->peak_mb = (double)info.ri_lifetime_max_phys_footprint / 1048576;
    out->wakes = info.ri_interrupt_wkups;
    out->idle_wakes = info.ri_pkg_idle_wkups;
    return true;
}

// Whether the kernel counts CPU time in ticks or nanoseconds is not documented, so this process's own time decides.
static void find_tick(void) {
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    double ticks = (double)base.numer / base.denom;
    uint64_t until = now_ns() + 60000000;
    volatile uint64_t work = 0;
    while (now_ns() < until) work++;
    struct rusage own;
    Usage seen;
    getrusage(RUSAGE_SELF, &own);
    if (!usage(getpid(), &seen) || seen.cpu_ms <= 0) { tick_ns = ticks; return; }
    double ms = (double)(own.ru_utime.tv_sec + own.ru_stime.tv_sec) * 1e3 + (double)(own.ru_utime.tv_usec + own.ru_stime.tv_usec) / 1e3;
    double factor = ms / seen.cpu_ms;
    tick_ns = fabs(factor - ticks) < fabs(factor - 1) ? ticks : 1;
}

static void quiet(double limit_ms, const char *metric) {
    enum { EVERY_MS = 250, ENOUGH = 8 };
    int calm = 0;
    Usage last, next;
    if (!usage(child, &last)) return say_failed(metric, "no counts");
    uint64_t began = now_ns(), calm_from = began, before = began;
    while (ms_since(began, now_ns()) < limit_ms && is_alive()) {
        sleep_us(EVERY_MS * 1000);
        uint64_t now = now_ns();
        if (!usage(child, &next)) break;
        if ((next.cpu_ms - last.cpu_ms) / ms_since(before, now) < 0.05) {
            if (calm++ == 0) calm_from = before;
        } else calm = 0;
        last = next;
        before = now;
        if (calm == ENOUGH) return say(metric, ms_since(born, calm_from));
    }
    say_failed(metric, "never quiet");
}

static void sample(void) {
    Usage seen;
    if (!usage(child, &seen)) return say_failed("footprint_mb", "no counts");
    say("footprint_mb", seen.footprint_mb);
    say("rss_mb", seen.rss_mb);
    say("lifetime_peak_mb", seen.peak_mb);
    struct proc_taskinfo task;
    if (proc_pidinfo(child, PROC_PIDTASKINFO, 0, &task, sizeof task) == (int)sizeof task) say("threads", task.pti_threadnum);
    else say_failed("threads", "no counts");
}

static void idle(useconds_t ms) {
    Usage from, to;
    uint64_t began = now_ns();
    bool is_counted = usage(child, &from);
    sleep_us(ms * 1000);
    double seconds = ms_since(began, now_ns()) / 1e3;
    if (!is_alive() || !is_counted || !usage(child, &to)) return say_failed("idle_cpu_ms_per_s", "no counts");
    say("idle_cpu_ms_per_s", (to.cpu_ms - from.cpu_ms) / seconds);
    say("idle_wakeups_per_s", (double)(to.wakes - from.wakes) / seconds);
    say("idle_package_wakeups_per_s", (double)(to.idle_wakes - from.idle_wakes) / seconds);
}

static void run_hook(void) {
    if (!hook) return;
    char command[2048], line[256], metric[64];
    double value;
    snprintf(command, sizeof command, "'%s' --hook %d %s-%s-%d", hook, child, app, state, round_number);
    FILE *from = popen(command, "r");
    if (!from) return say_failed("hook", "not run");
    while (fgets(line, sizeof line, from))
        if (sscanf(line, "%63s %lf", metric, &value) == 2) say(metric, value);
    pclose(from);
}

// One dictation.

static void post_key(const char *key) {
    double at = (double)now_ns() / 1e9;
    CFStringRef name = CFStringCreateWithCString(NULL, key, kCFStringEncodingUTF8);
    CFNumberRef time = CFNumberCreate(NULL, kCFNumberDoubleType, &at);
    CFArrayRef names = CFArrayCreate(NULL, (const void **)&name, 1, &kCFTypeArrayCallBacks);
    CFArrayRef times = CFArrayCreate(NULL, (const void **)&time, 1, &kCFTypeArrayCallBacks);
    const void *keys[] = {CFSTR("keys"), CFSTR("times")};
    const void *values[] = {names, times};
    CFDictionaryRef said = CFDictionaryCreate(NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    // PostedKeys.name of the Swift app.
    CFNotificationCenterPostNotificationWithOptions(
        CFNotificationCenterGetDistributedCenter(), CFSTR("com.razah.awaaz.e2e.dev.keys"), NULL, said, kCFNotificationDeliverImmediately);
    CFRelease(said);
    CFRelease(times);
    CFRelease(names);
    CFRelease(time);
    CFRelease(name);
}

static off_t size_of(const char *path) {
    struct stat info;
    return stat(path, &info) == 0 ? info.st_size : 0;
}

static bool name_clip(const char *clip) {
    char path[1024], next[1040];
    snprintf(path, sizeof path, "%s/say.txt", root);
    snprintf(next, sizeof next, "%s.next", path);
    FILE *to = fopen(next, "w");
    if (!to) return false;
    fputs(clip, to);
    return fclose(to) == 0 && rename(next, path) == 0;
}

static void take(const char *name, const char *clip, double hold_ms) {
    char in_state[64], landings[1024];
    snprintf(in_state, sizeof in_state, "take-%s", name);
    snprintf(landings, sizeof landings, "%s/landings.txt", root);
    off_t before = size_of(landings);
    if (drives) {
        if (!name_clip(clip)) return say_failed_in(in_state, "release_to_text_ms", "the clip was not named");
        post_key("press");
    }
    uint64_t pressed = 0, sent = 0, released = 0, landed = 0, asked = now_ns(), counted = 0;
    Usage first = {0}, seen = {0};
    double peak = 0;
    while (is_alive()) {
        uint64_t now = now_ns();
        if (!pressed && find_line("press", &pressed, NULL)) usage(child, &first);
        if (!pressed && ms_since(asked, now) > 60000) return say_failed_in(in_state, "release_to_text_ms", "the key was not pressed");
        if (pressed && drives && !sent && ms_since(pressed, now) >= hold_ms) {
            sent = now_ns();
            post_key("release");
        }
        if (pressed && !released) find_line("release", &released, drives ? NULL : &sent);
        if (pressed && !landed && size_of(landings) > before) landed = now_ns();
        if (pressed && now - counted > 4000000 && usage(child, &seen)) {
            counted = now;
            if (seen.footprint_mb > peak) peak = seen.footprint_mb;
        }
        if (landed && released) break;
        if (pressed && ms_since(pressed, now) > hold_ms + 30000) break;
        sleep_us(500);
    }
    if (peak > 0) say_in(in_state, "take_peak_footprint_mb", peak);
    if (!landed || !released) return say_failed_in(in_state, "release_to_text_ms", !released ? "the key was not let go" : "no text landed");
    if (usage(child, &seen)) say_in(in_state, "take_cpu_ms", seen.cpu_ms - first.cpu_ms);
    say_in(in_state, "release_to_text_ms", ms_since(released, landed));
    say_in(in_state, "release_sent_to_text_ms", ms_since(sent, landed));
    // The writer may still be at it.
    sleep_us(20000);
    char text[LINE_BYTES] = "";
    FILE *from = fopen(landings, "r");
    if (!from) return;
    fseeko(from, before, SEEK_SET);
    if (!fgets(text, sizeof text, from)) text[0] = 0;
    fclose(from);
    text[strcspn(text, "\n")] = 0;
    begin(in_state, "text");
    printf(",\"text\":");
    print_string(text);
    end();
}

static void run_step(char *step) {
    char *rest = step;
    char *words[5] = {0};
    for (int i = 0; i < 5; i++) words[i] = strsep(&rest, " ");
    const char *name = words[0];
    double first = words[1] ? atof(words[1]) : 0;
    if (!strcmp(name, "await-item")) await_sight(ITEM, "launch_item_ms", first);
    else if (!strcmp(name, "await-ax")) await_sight(AX_ITEM, "launch_item_answers_ms", first);
    else if (!strcmp(name, "await-window")) await_sight(WINDOW, "launch_window_ms", first);
    else if (!strcmp(name, "quiet") && words[2]) quiet(first, words[2]);
    else if (!strcmp(name, "sleep")) sleep_us((useconds_t)first * 1000);
    else if (!strcmp(name, "sample")) sample();
    else if (!strcmp(name, "idle")) idle((useconds_t)first);
    else if (!strcmp(name, "hook")) run_hook();
    else if (!strcmp(name, "take") && words[3]) take(words[1], words[2], atof(words[3]));
    else if (!strcmp(name, "await-line") && words[3]) {
        uint64_t at = 0;
        double limit = atof(words[2]);
        while (!find_line(words[1], &at, NULL)) {
            if (!is_alive() || ms_since(born, now_ns()) > limit) return say_failed(words[3], "not said in time");
            sleep_us(500);
        }
        say(words[3], ms_since(born, at));
    } else {
        fprintf(stderr, "no such step: %s\n", name);
        exit(64);
    }
}

static void give_up(int signal_number) {
    (void)signal_number;
    if (child > 0) kill(child, SIGKILL);
    _exit(4);
}

int main(int count, char **given) {
    char *plan = NULL;
    int i = 1;
    for (; i < count && strcmp(given[i], "--"); i++) {
        if (!strcmp(given[i], "--drive")) { drives = true; continue; }
        if (i + 1 == count) break;
        char *flag = given[i], *value = given[++i];
        if (!strcmp(flag, "--app")) app = value;
        else if (!strcmp(flag, "--state")) state = value;
        else if (!strcmp(flag, "--round")) round_number = atoi(value);
        else if (!strcmp(flag, "--root")) root = value;
        else if (!strcmp(flag, "--log")) log_path = value;
        else if (!strcmp(flag, "--hook")) hook = value;
        else if (!strcmp(flag, "--plan")) plan = value;
        else { fprintf(stderr, "no such flag: %s\n", flag); return 64; }
    }
    if (i + 1 >= count || !plan) { fprintf(stderr, "usage: the first lines of apps-watch.c\n"); return 64; }
    char **command = given + i + 1;
    // No plan may hold up the runner.
    signal(SIGALRM, give_up);
    signal(SIGTERM, give_up);
    alarm(600);
    find_tick();
    // The first call opens this program's own connection to the window server.
    note_items();

    int pipe_ends[2];
    if (pipe(pipe_ends) != 0) { perror("pipe"); return 1; }
    fcntl(pipe_ends[0], F_SETFD, FD_CLOEXEC);
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_adddup2(&actions, pipe_ends[1], 1);
    posix_spawn_file_actions_addclose(&actions, pipe_ends[1]);
    born = now_ns();
    int error = posix_spawn(&child, command[0], &actions, NULL, command, environ);
    if (error != 0) {
        child = 0;
        ended = true;
        say_failed("app", strerror(error));
        return 1;
    }
    close(pipe_ends[1]);
    pthread_t reader;
    pthread_create(&reader, NULL, read_lines, (void *)(intptr_t)pipe_ends[0]);

    char *step;
    while ((step = strsep(&plan, ";")) && is_alive()) {
        while (*step == ' ') step++;
        if (*step) run_step(step);
    }
    if (is_alive()) {
        kill(child, SIGTERM);
        for (int waited = 0; waited < 500; waited++) {
            if (waitpid(child, NULL, WNOHANG) == child) { ended = true; break; }
            sleep_us(10000);
        }
        if (!ended) { kill(child, SIGKILL); waitpid(child, NULL, 0); }
        ended = true;
    }
    return 0;
}
