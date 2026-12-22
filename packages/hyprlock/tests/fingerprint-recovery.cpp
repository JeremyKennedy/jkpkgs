// The fingerprint recovery budget from patches/fingerprint-recovery.patch:
// three attempts backing off 1 s, 2 s, 4 s, then give up; a scan the reader
// answers, or a wake from sleep, starts the count over. The D-Bus calls
// around it (release, GetDefaultDevice, Claim, VerifyStart, and the fprintd
// service-owner watch) need fprintd and are not exercised here; foundAt()
// models the wake-time lookup on top of the real budget.
#include "FingerprintRecovery.hpp"

#include <cstdio>
#include <cstdlib>

using namespace std::chrono_literals;

static int failures = 0;

// The wake path when the reader re-enumerates (ember, a hibernate under
// Secure Boot, 2026-12-04): at the wake GetDefaultDevice answers
// NoSuchDevice ("couldn't connect to Fprint service"), and the Goodix reader
// is back about a second later. The patched startVerify() schedules a
// recovery for "no fingerprint device", and each recovery looks the device
// up again. The budget is reset at the wake. Returns when the lookup that
// finds the device runs, counted from the failed one, or nullopt once the
// attempts run out (password only until the next wake or lock).
static std::optional<std::chrono::milliseconds> foundAt(std::chrono::milliseconds deviceBackAfter) {
    CFingerprintRecovery      recovery;
    std::chrono::milliseconds t{0};
    while (const auto delay = recovery.next()) {
        t += *delay;
        if (t >= deviceBackAfter)
            return t;
    }
    return std::nullopt;
}

static void check(bool ok, const char* what) {
    if (!ok) {
        std::fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

int main() {
    CFingerprintRecovery recovery;
    check(recovery.attempts() == 0, "starts with no attempts");
    check(!recovery.exhausted(), "starts not exhausted");

    check(recovery.next() == std::optional{1000ms}, "first attempt after 1 s");
    check(recovery.next() == std::optional{2000ms}, "second attempt after 2 s");
    check(recovery.next() == std::optional{4000ms}, "third attempt after 4 s");
    check(recovery.attempts() == 3, "three attempts used");
    check(recovery.exhausted(), "exhausted after three attempts");

    check(!recovery.next().has_value(), "gives up after three attempts");
    check(!recovery.next().has_value(), "stays given up");
    check(recovery.attempts() == 3, "giving up uses no attempt");

    recovery.reset();
    check(recovery.attempts() == 0, "reset clears the attempts");
    check(!recovery.exhausted(), "reset clears exhaustion");
    check(recovery.next() == std::optional{1000ms}, "after a reset the backoff starts over");

    // The reader back within the second: the first recovery finds it.
    check(foundAt(900ms) == std::optional{1000ms}, "device back after 0.9 s: found at 1 s");
    check(foundAt(1000ms) == std::optional{1000ms}, "device back after 1 s: found at 1 s");
    // A little later: the second recovery, 2 s after the first.
    check(foundAt(1200ms) == std::optional{3000ms}, "device back after 1.2 s: found at 3 s");
    // The window is 7 s after the failed lookup.
    check(foundAt(7000ms) == std::optional{7000ms}, "device back after 7 s: found at 7 s");
    check(!foundAt(7001ms).has_value(), "device back after more than 7 s: gave up");

    if (failures != 0)
        return EXIT_FAILURE;
    std::puts("fingerprint recovery: ok");
    return EXIT_SUCCESS;
}
