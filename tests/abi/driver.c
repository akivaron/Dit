/*
 * C-driver ABI smoke test for Dit native functions (macOS ARM64).
 *
 * Links against the object produced by `dit compile tests/abi/add.dt` and
 * calls the Dit functions from C with two i32 arguments. Callee-saved
 * sentinel coverage is x19-x28 (mask bit i = x(19+i)) via the call_checked
 * wrapper in tests/abi/call_checked.s; tests/abi/negative_control.c proves
 * that mechanism non-vacuous on every run.
 *
 * This is a minimal smoke test, not proof of full C ABI support; see
 * docs/C_ABI_V1.md for the verified result and the remaining gap analysis.
 *
 * Build and run via tests/abi/run.sh (artifacts go to build/abi/).
 */
#include <stdint.h>
#include <stdio.h>

#include "call_checked.h"

extern int32_t dit_f0(int32_t a, int32_t b); /* add.dt: f0 ii>i +01 (add) */
extern int32_t dit_f1(int32_t a, int32_t b); /* add.dt: f1 ii>i -01 (sub) */

static int failures = 0;

static void check(const char *name, int32_t got, int32_t want)
{
    if (got != want) {
        printf("FAIL %s: got %d, want %d\n", name, (int)got, (int)want);
        failures++;
    } else {
        printf("ok %s = %d\n", name, (int)got);
    }
}

static void check_callee_saved(const char *name, int32_t (*fn)(int32_t, int32_t),
                               int32_t a, int32_t b, int32_t want)
{
    int32_t got = 0;
    uint64_t bad = call_checked(fn, a, b, &got);

    if (got != want) {
        printf("FAIL %s: got %d, want %d\n", name, (int)got, (int)want);
        failures++;
    }
    if (bad != 0) {
        printf("FAIL %s: callee-saved clobber mask 0x%llx (bit i = x(19+i))\n",
               name, (unsigned long long)bad);
        failures++;
    }
    if (got == want && bad == 0)
        printf("ok %s = %d, x19-x28 preserved\n", name, (int)got);
}

int main(void)
{
    /* Plain C calls: two i32 args in w0/w1, i32 result in w0. */
    check("dit_f0(20, 22)", dit_f0(20, 22), 42);
    check("dit_f0(-7, 3)", dit_f0(-7, 3), -4);
    check("dit_f0(0, 0)", dit_f0(0, 0), 0);
    check("dit_f0(INT32_MAX, 0)", dit_f0(INT32_MAX, 0), INT32_MAX);
    check("dit_f0(INT32_MIN, 0)", dit_f0(INT32_MIN, 0), INT32_MIN);
    /* Dit `+` is a wrapping hardware add; C signed overflow is UB, so the
       expected value is the INT32_MIN constant, not a C computation. */
    check("dit_f0(INT32_MAX, 1) wraps", dit_f0(INT32_MAX, 1), INT32_MIN);
    check("dit_f1(10, 25)", dit_f1(10, 25), -15);
    check("dit_f1(-5, -5)", dit_f1(-5, -5), 0);
    check("dit_f1(0, 0)", dit_f1(0, 0), 0);

    /* Callee-saved x19-x28 must survive the call (Dit slots live in w19-w26). */
    check_callee_saved("dit_f0(20, 22)", dit_f0, 20, 22, 42);
    check_callee_saved("dit_f1(10, 25)", dit_f1, 10, 25, -15);

    if (failures != 0) {
        printf("FAIL: %d check(s) failed\n", failures);
        return 1;
    }
    printf("PASS: all C-driver ABI smoke checks passed\n");
    return 0;
}
