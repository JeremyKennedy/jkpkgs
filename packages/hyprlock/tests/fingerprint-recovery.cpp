// The fingerprint recovery budget from patches/fingerprint-recovery.patch:
// three attempts backing off 1 s, 2 s, 4 s, then give up; a scan the reader
// answers, or a wake from sleep, starts the count over.
#include "FingerprintRecovery.hpp"

#include <cstdio>
#include <cstdlib>

using namespace std::chrono_literals;

static int failures = 0;

static void check(bool ok, const char* what) {
    if (!ok) {
        std::fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

int main() {
    CFingerprintRecovery recovery;
    check(recovery.attempts() == 0, "starts with no attempts");

    check(recovery.next() == std::optional{1000ms}, "first attempt after 1 s");
    check(recovery.next() == std::optional{2000ms}, "second attempt after 2 s");
    check(recovery.next() == std::optional{4000ms}, "third attempt after 4 s");
    check(recovery.attempts() == 3, "three attempts used");

    check(!recovery.next().has_value(), "gives up after three attempts");
    check(!recovery.next().has_value(), "stays given up");
    check(recovery.attempts() == 3, "giving up uses no attempt");

    recovery.reset();
    check(recovery.attempts() == 0, "reset clears the attempts");
    check(recovery.next() == std::optional{1000ms}, "after a reset the backoff starts over");

    if (failures != 0)
        return EXIT_FAILURE;
    std::puts("fingerprint recovery: ok");
    return EXIT_SUCCESS;
}
