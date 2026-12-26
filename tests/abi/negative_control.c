/*
 * Negative control: proves the x19-x28 sentinel mechanism in call_checked.h
 * is non-vacuous. Links against negative_control.s, whose _dit_neg_clobber
 * deliberately clobbers x19 (bit 0) and x28 (bit 9) while still returning
 * a+b. PASS requires the exact mask 0x201 AND the correct result; a zero or
 * mis-mapped mask means the sentinel mechanism is broken (vacuous).
 */
#include <stdint.h>
#include <stdio.h>
#include "call_checked.h"

extern int32_t dit_neg_clobber(int32_t a, int32_t b);

int main(void)
{
    int32_t got = 0;
    uint64_t bad = call_checked(dit_neg_clobber, 20, 22, &got);

    if (got != 42) {
        printf("FAIL negative control: result %d, want 42\n", (int)got);
        return 1;
    }
    if (bad != 0x201) {
        printf("FAIL negative control: clobber mask 0x%llx, want 0x201 (x19|x28); mechanism vacuous or mis-mapped\n",
               (unsigned long long)bad);
        return 1;
    }
    printf("ok negative control: deliberate x19+x28 clobber detected, mask 0x%llx, result %d intact\n",
           (unsigned long long)bad, (int)got);
    printf("PASS: sentinel mechanism is non-vacuous (x19-x28)\n");
    return 0;
}
