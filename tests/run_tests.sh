#!/bin/sh
set -eu

DIT=./build/dit
TMP=./build/tests
mkdir -p "$TMP"

pass=0
ok() {
    pass=$((pass + 1))
    printf "ok %d - %s\n" "$pass" "$1"
}

# 1. Version
"$DIT" version | grep -q "0.13.0-alpha"
ok "version prints 0.13.0-alpha"

# 2. Map (signature overview)
"$DIT" map examples/math.dt > "$TMP/map.out"
cat > "$TMP/map.exp" <<'EOF'
f0 ii>?i
f1 ii>i
f2 ii>b
f3 ii>i
f4 ii>?i
EOF
diff -u "$TMP/map.exp" "$TMP/map.out"
ok "map outputs compact signatures"

# 3. Check (valid text & JSON)
"$DIT" check examples/math.dt | grep -q "ok: 5 functions checked"
ok "check accepts valid math.dt"
"$DIT" check --json examples/math.dt | grep -q '{"ok":true,"functions":5,"errors":\[\]}'
ok "check --json outputs valid JSON"

# 4. Check (error cases)
if echo "f0 ii>b +01" | "$DIT" check --json > "$TMP/err1.json"; then
    echo "FAIL: expected return type mismatch" >&2
    exit 1
fi
grep -q '"error":"return type mismatch"' "$TMP/err1.json"
ok "check --json catches return type mismatch"

if echo "f0 ii>i +02" | "$DIT" check --json > "$TMP/err2.json"; then
    echo "FAIL: expected slot index out of bounds" >&2
    exit 1
fi
grep -q '"error":"slot index out of bounds"' "$TMP/err2.json"
ok "check --json catches out-of-bounds slot"

if echo "f0 ii>i@z +01" | "$DIT" check --json > "$TMP/err3.json"; then
    echo "FAIL: expected invalid effect code" >&2
    exit 1
fi
grep -q '"error":"invalid effect code"' "$TMP/err3.json"
ok "check --json catches invalid effect code"

# 5. Round-trip render -> pack --map -> diff both .dt and .dt.map
"$DIT" render examples/math.dt examples/math.dt.map > "$TMP/math.rs"
"$DIT" pack --map "$TMP/math.dt.map" "$TMP/math.rs" > "$TMP/math.dt"
grep '^f' examples/math.dt > "$TMP/math.f.exp"
diff -u "$TMP/math.f.exp" "$TMP/math.dt"
ok "round-trip render -> pack preserves .dt exactly"
diff -u examples/math.dt.map "$TMP/math.dt.map"
ok "round-trip render -> pack --map preserves .dt.map exactly"

# 6. Built-in test runner
"$DIT" test examples/math.dt | grep -q "passed: 8, failed: 0"
ok "dit test passes all 8 built-in tests (incl. overflow & div-by-zero)"

# 7. Native ARM64 compile -> assemble -> link -> execute real binary
"$DIT" compile examples/math.dt > "$TMP/math.s"
cat > "$TMP/driver.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.align 2
.globl _main
_main:
    stp x29, x30, [sp, #-16]!
    mov x29, sp

    // _dit_f1(20, 22) == 42
    mov w0, #20
    mov w1, #22
    bl _dit_f1
    cmp w0, #42
    b.ne .Lfail

    // _dit_f0(2147483647, 1) -> is_some == 0 (overflow)
    mov w0, #0x7fffffff
    mov w1, #1
    bl _dit_f0
    cbnz w1, .Lfail

    // _dit_f4(10, 0) -> is_some == 0 (div by zero)
    mov w0, #10
    mov w1, #0
    bl _dit_f4
    cbnz w1, .Lfail

    // _dit_f4(-2147483648, -1) -> is_some == 0 (INT_MIN / -1 overflow)
    mov w0, #0x80000000
    mov w1, #-1
    bl _dit_f4
    cbnz w1, .Lfail

    // _dit_f2(7, 7) == 1
    mov w0, #7
    mov w1, #7
    bl _dit_f2
    cmp w0, #1
    b.ne .Lfail

    mov w0, #0
    b .Lexit
.Lfail:
    mov w0, #1
.Lexit:
    mov x16, #1
    svc #0x80
EOF
SDK=$(xcrun -sdk macosx --show-sdk-path)
as -arch arm64 -o "$TMP/math.o" "$TMP/math.s"
as -arch arm64 -o "$TMP/driver.o" "$TMP/driver.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/run_math" "$TMP/math.o" "$TMP/driver.o"
"$TMP/run_math"
ok "compiled native ARM64 math binary links and executes all assertions"

# 8. v0.4 recursive expressions, if/else, literals, and recursion (examples/algo.dt)
"$DIT" check --json examples/algo.dt | grep -q '{"ok":true,"functions":4,"errors":\[\]}'
ok "check --json validates v0.4 algo.dt (nested expr, if/else, recursion)"

"$DIT" test examples/algo.dt | grep -q "passed: 6, failed: 0"
ok "dit test passes all 6 v0.4 tests (incl. recursive sum_to(10, 0) == 55)"

"$DIT" render examples/algo.dt examples/algo.dt.map | grep -q "sum_to(n - 1, acc + n)"
ok "render formats recursive v0.4 functions with symbol map"

"$DIT" compile examples/algo.dt > "$TMP/algo.s"
cat > "$TMP/driver_algo.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.align 2
.globl _main
_main:
    stp x29, x30, [sp, #-16]!
    mov x29, sp

    // max(10, 42) == 42
    mov w0, #10
    mov w1, #42
    bl _dit_f0
    cmp w0, #42
    b.ne .Lfail

    // sum_squares(3, 4) == 25
    mov w0, #3
    mov w1, #4
    bl _dit_f1
    cmp w0, #25
    b.ne .Lfail

    // recursive sum_to(10, 0) == 55
    mov w0, #10
    mov w1, #0
    bl _dit_f2
    cmp w0, #55
    b.ne .Lfail

    // abs_diff(3, 10) == 7
    mov w0, #3
    mov w1, #10
    bl _dit_f3
    cmp w0, #7
    b.ne .Lfail

    mov w0, #0
    b .Lexit
.Lfail:
    mov w0, #1
.Lexit:
    mov x16, #1
    svc #0x80
EOF
as -arch arm64 -o "$TMP/algo.o" "$TMP/algo.s"
as -arch arm64 -o "$TMP/driver_algo.o" "$TMP/driver_algo.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/run_algo" "$TMP/algo.o" "$TMP/driver_algo.o"
"$TMP/run_algo"
ok "compiled native ARM64 algo binary executes max, sum_squares, recursive sum_to, abs_diff"

# 9. v0.5 Blood-inspired agent commands: show & guide
"$DIT" show 2 examples/algo.dt > "$TMP/show.out"
grep -q '^f2 ii>i ~<0#1 1 c2 -0#1 +10$' "$TMP/show.out"
ok "dit show prints single function definition"

"$DIT" guide | grep -q "Dit v0.6 AI Guide"
ok "dit guide prints compact agent cheat sheet"

# 10. v0.6 ultra-compact format: compact <-> expand round-trip
"$DIT" compact examples/math.dt > "$TMP/math.dtu"
cat > "$TMP/math.dtu.exp" <<'EOF'
2?+?01
2+01
2b=01
2-01
2?/?01
EOF
diff -u "$TMP/math.dtu.exp" "$TMP/math.dtu"
ok "dit compact encodes math.dt into 25-byte ultra format"

"$DIT" expand "$TMP/math.dtu" > "$TMP/math.exp.dt"
grep '^f' examples/math.dt > "$TMP/math.f.exp"
diff -u "$TMP/math.f.exp" "$TMP/math.exp.dt"
ok "dit expand restores math.dtu to canonical .dt exactly"

"$DIT" compact examples/algo.dt > "$TMP/algo.dtu"
"$DIT" expand "$TMP/algo.dtu" | "$DIT" check --json | grep -q '{"ok":true,"functions":4,"errors":\[\]}'
ok "algo.dt compact -> expand -> check --json passes"

# 11. Lightweight module import (u <module.dt>) + hot reload watcher
"$DIT" check --json examples/app.dt | grep -q '{"ok":true,"functions":6,"errors":\[\]}'
ok "module import u examples/math.dt checks cleanly (6 functions)"

"$DIT" test examples/app.dt | grep -q "passed: 2, failed: 0"
ok "module import calls imported function f1 across files"

sh tools/dit-watch.sh --once examples/app.dt | grep -q "reloaded in"
ok "hot reload watcher runs check -> test -> compile"

# 12. v0.7 line numbers + enforced @i effect + standalone Hello, Dit! native binary
printf '%s\n' 'f0 >v P"nope\n"' | "$DIT" check --json > "$TMP/err_io.json" || true
grep -q '"error":"missing required effect @i"' "$TMP/err_io.json"
grep -q '"line":1' "$TMP/err_io.json"
ok "check --json enforces @i effect and reports line number"

"$DIT" check --json examples/hello.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
ok "check --json accepts valid hello.dt with @i effect"

"$DIT" compile examples/hello.dt > "$TMP/hello.s"
as -arch arm64 -o "$TMP/hello.o" "$TMP/hello.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/hello" "$TMP/hello.o"
"$TMP/hello" > "$TMP/hello.out"
[ "$(cat "$TMP/hello.out")" = "Hello, Dit!" ]
ok "standalone compiled ARM64 hello.dt prints 'Hello, Dit!' (zero driver/libc)"

# 13. v0.8 multi-statement S + print integer p + closed render comment
"$DIT" render examples/hello.dt examples/hello.dt.map | grep -q '/\* @i \*/'
ok "render closes /* @i */ effect comment cleanly"

"$DIT" check --json examples/seq.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
ok "check --json validates multi-statement seq.dt"

"$DIT" compile examples/seq.dt > "$TMP/seq.s"
as -arch arm64 -o "$TMP/seq.o" "$TMP/seq.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/seq" "$TMP/seq.o"
"$TMP/seq" > "$TMP/seq.out"
cat > "$TMP/seq.exp" <<'EOF'
sum=42
-7
EOF
diff -u "$TMP/seq.exp" "$TMP/seq.out"
ok "standalone compiled ARM64 seq.dt executes multi-statement S + p (42, -7)"

# 14. v0.9 let/assign L + while loop W (examples/loop.dt)
"$DIT" check --json examples/loop.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
ok "check --json validates loop.dt (L let/assign + W while loop)"

"$DIT" compile examples/loop.dt > "$TMP/loop.s"
as -arch arm64 -o "$TMP/loop.o" "$TMP/loop.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/loop" "$TMP/loop.o"
"$TMP/loop" > "$TMP/loop.out"
[ "$(cat "$TMP/loop.out")" = "15" ]
ok "standalone compiled ARM64 loop.dt sums 1..5 in while loop -> 15"

# 15. v1.0.0-alpha @f filesystem effect + R"<path>" syscall + dit-run.sh
printf '%s\n' 'f0 >v R"examples/hello.dt"' | "$DIT" check --json > "$TMP/err_fs.json" || true
grep -q '"error":"missing required effect @f"' "$TMP/err_fs.json"
ok "check --json enforces @f effect for R file read"

"$DIT" check --json examples/cat.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
ok "check --json validates examples/cat.dt with @f effect"

sh tools/dit-run.sh examples/cat.dt | tail -n 1 > "$TMP/cat.out"
diff -u examples/hello.dt "$TMP/cat.out"
ok "standalone ARM64 cat.dt reads and prints examples/hello.dt via syscalls"

# 16. v1.1.0-alpha @t clock effect + T (gettimeofday syscall)
printf '%s\n' 'f0 >v@i p T' | "$DIT" check --json > "$TMP/err_t.json" || true
grep -q '"error":"missing required effect @t"' "$TMP/err_t.json"
ok "check --json enforces @t effect for T clock syscall"

"$DIT" check --json examples/clock.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
ok "check --json validates examples/clock.dt with combined @it effects"

ts=$(sh tools/dit-run.sh examples/clock.dt | tail -n 1)
[ "$ts" -gt 1700000000 ]
ok "standalone ARM64 clock.dt prints live Unix timestamp ($ts)"

# 17. v1.2.0-alpha O"<path>" "<data>" file write syscall (enforces @f effect)
printf '%s\n' 'f0 >v O"build/tests/x.txt" "nope"' | "$DIT" check --json > "$TMP/err_wf.json" || true
grep -q '"error":"missing required effect @f"' "$TMP/err_wf.json"
ok "check --json enforces @f effect for O file write"

"$DIT" check --json examples/write.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
ok "check --json validates examples/write.dt"

out=$(sh tools/dit-run.sh examples/write.dt | tail -n 1)
[ "$out" = "hi from dit!" ]
[ "$(cat "$TMP/written.txt")" = "hi from dit!" ]
ok "standalone ARM64 write.dt writes and reads back 'hi from dit!'"

# 18. v1.3.0-alpha I (stdin -> stdout streaming pipe, enforces @i effect)
printf '%s\n' 'f0 >v I' | "$DIT" check --json > "$TMP/err_in.json" || true
grep -q '"error":"missing required effect @i"' "$TMP/err_in.json"
ok "check --json enforces @i effect for I stdin pipe"

"$DIT" check --json examples/echo.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
ok "check --json validates examples/echo.dt"

"$DIT" compile examples/echo.dt > "$TMP/echo.s"
as -arch arm64 -o "$TMP/echo.o" "$TMP/echo.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/echo" "$TMP/echo.o"
echo "piped into dit" | "$TMP/echo" > "$TMP/echo.out"
[ "$(cat "$TMP/echo.out")" = "piped into dit" ]
ok "standalone ARM64 echo.dt streams stdin -> stdout (9-byte source!)"

# 19. v1.4.0-alpha runtime CLI args: a (argc) and A (println argv[1], enforces @i)
printf '%s\n' 'f0 >v A' | "$DIT" check --json > "$TMP/err_arg.json" || true
grep -q '"error":"missing required effect @i"' "$TMP/err_arg.json"
ok "check --json enforces @i effect for A argv[1] print"

"$DIT" check --json examples/args.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
ok "check --json validates examples/args.dt"

"$DIT" compile examples/args.dt > "$TMP/args.s"
as -arch arm64 -o "$TMP/args.o" "$TMP/args.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/args" "$TMP/args.o"
"$TMP/args" hello_dit > "$TMP/args.out"
cat > "$TMP/args.exp" <<'EOF'
2
hello_dit
EOF
diff -u "$TMP/args.exp" "$TMP/args.out"
ok "standalone ARM64 args.dt prints argc (2) and argv[1] ('hello_dit')"

# 20. v1.5.0-alpha bounds-checked array ops: [ (store) and ] (load)
"$DIT" check --json examples/array.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
ok "check --json validates examples/array.dt"

out=$(sh tools/dit-run.sh examples/array.dt | tail -n 1)
[ "$out" = "100" ]
ok "standalone ARM64 array.dt stores/loads mem[0]=42, mem[1]=58 -> 100"

printf '%s\n' 'f0 >v@i p ]#1024' | "$DIT" compile > "$TMP/oob.s"
as -arch arm64 -o "$TMP/oob.o" "$TMP/oob.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/oob" "$TMP/oob.o"
rc=0
"$TMP/oob" || rc=$?
[ "$rc" -eq 2 ]
ok "bounds-checked array load traps cleanly on out-of-bounds index (exit 2)"

# 21. v0.11.0-alpha LLVM IR backend verified with real clang -O3
"$DIT" llvm examples/math.dt > "$TMP/math.ll"
clang -O3 -x ir -c "$TMP/math.ll" -o "$TMP/math_ll.o"
ok "dit llvm emits valid LLVM IR compiled by clang -O3"

# 22. v0.12.0-alpha module import deduplication
cat > "$TMP/dup_imp.dt" <<'EOF'
u examples/math.dt
u examples/math.dt
f5 ii>i c1 0 1
EOF
"$DIT" check --json "$TMP/dup_imp.dt" | grep -q '{"ok":true,"functions":6,"errors":\[\]}'
ok "module import deduplicates repeated u examples/math.dt cleanly"

# 23. v0.13.0-alpha expanded dit pack round-trip (I/O + if/else)
"$DIT" render examples/hello.dt examples/hello.dt.map | "$DIT" pack > "$TMP/hello.pk"
diff -u examples/hello.dt "$TMP/hello.pk"
ok "round-trip hello.dt render -> pack preserves @i and P\"...\""

"$DIT" render examples/echo.dt | "$DIT" pack > "$TMP/echo.pk"
diff -u examples/echo.dt "$TMP/echo.pk"
ok "round-trip echo.dt render -> pack preserves @i and I"

"$DIT" render examples/cat.dt | "$DIT" pack > "$TMP/cat.pk"
diff -u examples/cat.dt "$TMP/cat.pk"
ok "round-trip cat.dt render -> pack preserves @f and R\"...\""

printf '%s\n' 'fn max(a: i32, b: i32) -> i32 { if a < b { b } else { a } }' | "$DIT" pack > "$TMP/max.pk"
[ "$(cat "$TMP/max.pk")" = "f0 ii>i ~<01 1 0" ]
ok "dit pack encodes if/else expression to 'f0 ii>i ~<01 1 0'"

# 24. Recursive transitive module imports (level1 -> level2 -> math.dt)
cat > "$TMP/level2.dt" <<'EOF'
u examples/math.dt
f5 ii>i c1 0 1
EOF
cat > "$TMP/level1.dt" <<EOF
u $TMP/level2.dt
f6 ii>i c5 0 1
t0 6 20 22 42
EOF
"$DIT" check --json "$TMP/level1.dt" | grep -q '{"ok":true,"functions":7,"errors":\[\]}'
"$DIT" test "$TMP/level1.dt" | grep -q "passed: 1, failed: 0"
ok "recursive transitive module imports (level1 -> level2 -> math.dt) pass check & test"

echo "All $pass tests passed."
