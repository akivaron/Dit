#ifndef ABI_CALL_CHECKED_H
#define ABI_CALL_CHECKED_H

#include <stdint.h>

/*
 * Call fn(a, b) with x19-x28 preloaded with a sentinel and return a bitmask
 * of the callee-saved registers the call clobbered (bit i = x(19+i)); fn's
 * i32 result is stored in *out. Implemented in tests/abi/call_checked.s as a
 * standalone ABI-conforming function (not inline asm): clang's ARM64 inline-asm
 * register pool (29 allocatable registers) cannot hold ten sentinel registers
 * plus an honest caller-saved clobber set plus operands in one asm block, and
 * a standalone wrapper contains any callee clobbering on its own stack frame,
 * so it is reliable at -O0 and -O2. See docs/C_ABI_V1.md.
 *
 * Only use with functions verified not to touch x18, the reserved platform
 * register: pure arithmetic functions qualify, heap/struct/Vec-using Dit
 * functions currently do not.
 */
uint64_t call_checked(int32_t (*fn)(int32_t, int32_t), int32_t a, int32_t b,
                      int32_t *out);

#endif
