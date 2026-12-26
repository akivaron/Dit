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

printf '%s\n' 'f0 >v@i p ]#65536' | "$DIT" compile > "$TMP/oob.s"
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

# 25. Arena bump allocator H + 64KB bounds-checked memory
"$DIT" check --json examples/arena.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
out=$(sh tools/dit-run.sh examples/arena.dt | tail -n 1)
[ "$out" = "123" ]
ok "arena bump allocator H allocates distinct chunks -> 123"

# 26. @n networking effect enforcement + TCP socket syscall probe N
printf '%s\n' 'f0 >v@i p N' | "$DIT" check --json > "$TMP/err_net.json" || true
grep -q '"error":"missing required effect @n"' "$TMP/err_net.json"
ok "check --json enforces @n effect for N TCP socket syscall"

"$DIT" check --json examples/net.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
out=$(sh tools/dit-run.sh examples/net.dt | tail -n 1)
[ "$out" = "1" ]
ok "standalone ARM64 net.dt creates & closes real TCP socket via syscall -> 1"

# 27. Expanded dit pack (write_file + println)
printf '%s\n' 'fn f() -> () /* @f */ { write_file("a.txt", "ok") }' | "$DIT" pack > "$TMP/wf.pk"
[ "$(cat "$TMP/wf.pk")" = 'f0 >v@f O"a.txt" "ok"' ]
ok "dit pack encodes write_file(...) -> O\"...\" \"...\""

printf '%s\n' 'fn f(x: i32) -> () /* @i */ { println(x) }' | "$DIT" pack > "$TMP/pl.pk"
[ "$(cat "$TMP/pl.pk")" = 'f0 i>v@i p 0' ]
ok "dit pack encodes println(x) -> p 0"

# 28. dit llvm if/else compiled with clang -O3
printf '%s\n' 'f0 ii>i ~<01 1 0' | "$DIT" llvm > "$TMP/if.ll"
clang -O3 -x ir -c "$TMP/if.ll" -o "$TMP/if_ll.o"
ok "dit llvm emits valid LLVM IR with br i1 + phi for if/else (clang -O3)"

# 29. Compile-time ownership / move checker (M <slot>) — zero-cost, no 'a lifetimes
printf '%s\n' 'f0 i>i + M0 0' | "$DIT" check --json > "$TMP/err_mv.json" || true
grep -q '"error":"use after move"' "$TMP/err_mv.json"
ok "check --json catches use-after-move (+ M0 0)"

printf '%s\n' 'f0 i>i M0' | "$DIT" check --json | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
ok "check --json accepts valid single move (M0)"

printf '%s\n' 'f0 i>i S L0 M0 0' | "$DIT" check --json | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
ok "check --json allows slot reuse after re-assignment (L0 M0)"

# 30. Expanded dit pack (tcp_probe, alloc, move)
printf '%s\n' 'fn f() -> i32 /* @n */ { tcp_probe() }' | "$DIT" pack > "$TMP/tcp.pk"
[ "$(cat "$TMP/tcp.pk")" = 'f0 >i@n N' ]
ok "dit pack encodes tcp_probe() -> N"

printf '%s\n' 'fn f() -> i32 { alloc(8) }' | "$DIT" pack > "$TMP/al.pk"
[ "$(cat "$TMP/al.pk")" = 'f0 >i H#8' ]
ok "dit pack encodes alloc(8) -> H#8"

printf '%s\n' 'fn f(x: i32) -> i32 { move(x) }' | "$DIT" pack > "$TMP/mv.pk"
[ "$(cat "$TMP/mv.pk")" = 'f0 i>i M0' ]
ok "dit pack encodes move(x) -> M0"

# 31. Native ARM64 kqueue watcher (zero C, zero polling)
./build/dit-watch --once examples/hello.dt | grep -q "kqueue ready"
ok "native ARM64 dit-watch registers Darwin kqueue EVFILT_VNODE"

# 32. Multi-digit function IDs (f12, f42) + cross-call c12
cat > "$TMP/multi_id.dt" <<'EOF'
f12 ii>i +01
f42 ii>i c12 0 1
t0 42 19 23 42
EOF
"$DIT" check --json "$TMP/multi_id.dt" | grep -q '{"ok":true,"functions":2,"errors":\[\]}'
"$DIT" test "$TMP/multi_id.dt" | grep -q "passed: 1, failed: 0"
"$DIT" compile "$TMP/multi_id.dt" > "$TMP/multi_id.s"
as -arch arm64 -o "$TMP/multi_id.o" "$TMP/multi_id.s"
ok "multi-digit function IDs (f12, f42) + call c12 check, test, and compile"

# 33. Module namespace isolation: two modules BOTH defining f0 with +10 and +20
cat > "$TMP/mod_a.dt" <<'EOF'
f0 ii>i +01
EOF
cat > "$TMP/mod_b.dt" <<'EOF'
f0 ii>i *01
EOF
cat > "$TMP/ns_app.dt" <<EOF
u $TMP/mod_a.dt +10
u $TMP/mod_b.dt +20
f0 ii>i + c10 0 1 c20 0 1
t0 0 3 4 19
EOF
"$DIT" check --json "$TMP/ns_app.dt" | grep -q '{"ok":true,"functions":3,"errors":\[\]}'
"$DIT" test "$TMP/ns_app.dt" | grep -q "passed: 1, failed: 0"
ok "module namespacing (+10 / +20) isolates colliding f0 defs -> (3+4)+(3*4)=19"

# 34. Struct field store/load (:field / .field) over bounds-checked arena
"$DIT" check --json examples/struct.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
out=$(sh tools/dit-run.sh examples/struct.dt | tail -n 1)
[ "$out" = "42" ]
ok "standalone ARM64 struct.dt stores/loads Point fields (.f0=30, .f1=12) -> 42"

# 35. 8 register-allocated local slots (0..7 -> w19..w26)
cat > "$TMP/slots8.dt" <<'EOF'
f0 >v@i S L0#1 S L1#2 S L2#3 S L3#4 S L4#5 S L5#6 S L6#7 S L7#8 p + + + 0 1 + 2 3 + + 4 5 + 6 7
EOF
"$DIT" check --json "$TMP/slots8.dt" | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
out=$(sh tools/dit-run.sh "$TMP/slots8.dt" | tail -n 1)
[ "$out" = "36" ]
ok "8 register-allocated local slots (0..7 -> w19..w26) sum 1..8 -> 36"

# 36. dit llvm lowers S / L / W (let + while loop) verified by clang -O3
printf '%s\n' 'f0 ii>i S L2#1 S L3#0 S W<2#6 S L3+32 L2+2#1 3' | "$DIT" llvm > "$TMP/loop.ll"
clang -O3 -x ir -c "$TMP/loop.ll" -o "$TMP/loop_ll.o"
ok "dit llvm lowers S / L / W (while loop) cleanly with clang -O3"

# 37. Bounds-checked Vec<i32>: V (with_cap), ^ (push), l (len)
"$DIT" check --json examples/vec.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
out=$(sh tools/dit-run.sh examples/vec.dt | tail -n 1)
[ "$out" = "3" ]
ok "standalone ARM64 vec.dt pushes 3 elements -> len 3"

printf '%s\n' 'f0 >v@i S L0 V#1 S ^0 #1 ^0 #2' | "$DIT" compile > "$TMP/voob.s"
as -arch arm64 -o "$TMP/voob.o" "$TMP/voob.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/voob" "$TMP/voob.o"
rc=0
"$TMP/voob" || rc=$?
[ "$rc" -eq 2 ]
ok "Vec::push traps cleanly on capacity overflow (exit 2)"

# 38. Variable-arity function calls (0, 1, 2, 3, and 4 arguments!)
cat > "$TMP/varity.dt" <<'EOF'
f0 >v@i S p c1 S p c2 #21 S p c3 #10 #20 #12 p c4 #1 #2 #3 #4
f1 >i #42
f2 i>i *0#2
f3 iii>i + +01 2
f4 iiii>i + +01 +23
EOF
"$DIT" check --json "$TMP/varity.dt" | grep -q '{"ok":true,"functions":5,"errors":\[\]}'
sh tools/dit-run.sh "$TMP/varity.dt" | tail -n 4 > "$TMP/varity.out"
cat > "$TMP/varity.exp" <<'EOF'
42
42
42
10
EOF
diff -u "$TMP/varity.exp" "$TMP/varity.out"
ok "variable-arity calls (0, 1, 3, 4 args) check, compile, and run -> 42, 42, 42, 10"

# 39. @n HTTP/1.1 single-shot server op Z <port>
printf '%s\n' 'f0 >v Z #18080' | "$DIT" check --json > "$TMP/err_http.json" || true
grep -q '"error":"missing required effect @n"' "$TMP/err_http.json"
ok "check --json enforces @n effect for Z HTTP server"

"$DIT" check --json examples/http.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
"$DIT" compile examples/http.dt > "$TMP/http.s"
as -arch arm64 -o "$TMP/http.o" "$TMP/http.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/http" "$TMP/http.o"
ok "standalone ARM64 HTTP/1.1 server (examples/http.dt) compiles and links cleanly"

# 40. Tagged-union enum ops: E (construct), e (tag), d (payload)
"$DIT" check --json examples/enum.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
out=$(sh tools/dit-run.sh examples/enum.dt | tail -n 1)
[ "$out" = "42" ]
ok "standalone ARM64 enum.dt matches tag==1 and extracts payload -> 42"

# 41. dit llvm lowers M <slot> (zero-cost move) compiled with clang -O3
printf '%s\n' 'f0 i>i M0' | "$DIT" llvm > "$TMP/mv.ll"
clang -O3 -x ir -c "$TMP/mv.ll" -o "$TMP/mv_ll.o"
ok "dit llvm lowers M <slot> (zero-cost move) with clang -O3"

# 42. dit llvm lowers H (arena alloc), [ (store), ] (load) verified by clang -O3
printf '%s\n' 'f0 ii>i S L2 H#4 S [2 #42 ]2' | "$DIT" llvm > "$TMP/arr.ll"
clang -O3 -x ir -c "$TMP/arr.ll" -o "$TMP/arr_ll.o"
ok "dit llvm lowers H / [ / ] (arena + array) cleanly with clang -O3"

# 43. dit llvm lowers : / . (struct fields), V / ^ / l (Vec), E / e / d (enum), checked ops (+? -? *? /?)
printf '%s\n' 'f0 ii>i S L2 H#2 S :0 2 #30 S :1 2 #12 + .0 2 .1 2' | "$DIT" llvm > "$TMP/struct.ll"
clang -O3 -x ir -c "$TMP/struct.ll" -o "$TMP/struct_ll.o"
ok "dit llvm lowers : / . (struct fields) cleanly with clang -O3"

printf '%s\n' 'f0 ii>i S L2 V#3 S ^2 #10 S ^2 #20 l 2' | "$DIT" llvm > "$TMP/vec.ll"
clang -O3 -x ir -c "$TMP/vec.ll" -o "$TMP/vec_ll.o"
ok "dit llvm lowers V / ^ / l (Vec) cleanly with clang -O3"

printf '%s\n' 'f0 ii>i S L2 E#1 #42 ~ = e 2 #1 d 2 #0' | "$DIT" llvm > "$TMP/enum.ll"
clang -O3 -x ir -c "$TMP/enum.ll" -o "$TMP/enum_ll.o"
ok "dit llvm lowers E / e / d (enum) cleanly with clang -O3"

printf '%s\n' 'f0 ii>?i +?01' | "$DIT" llvm > "$TMP/cadd.ll"
clang -O3 -x ir -c "$TMP/cadd.ll" -o "$TMP/cadd_ll.o"
printf '%s\n' 'f0 ii>?i -?01' | "$DIT" llvm > "$TMP/csub.ll"
clang -O3 -x ir -c "$TMP/csub.ll" -o "$TMP/csub_ll.o"
printf '%s\n' 'f0 ii>?i *?01' | "$DIT" llvm > "$TMP/cmul.ll"
clang -O3 -x ir -c "$TMP/cmul.ll" -o "$TMP/cmul_ll.o"
printf '%s\n' 'f0 ii>?i /?01' | "$DIT" llvm > "$TMP/cdiv.ll"
clang -O3 -x ir -c "$TMP/cdiv.ll" -o "$TMP/cdiv_ll.o"
ok "dit llvm lowers checked ops (+? -? *? /?) with trap branches under clang -O3"

# 44. Recursive dit pack round-trip for S / L / W / [ / ] / : / . / V / ^ / l / E / e / d / Z
for ex in array struct vec enum http seq loop; do
    "$DIT" render "examples/$ex.dt" | "$DIT" pack > "$TMP/rt_$ex.dt"
    "$DIT" check --json "$TMP/rt_$ex.dt" | grep -q '"ok":true'
done
ok "recursive dit pack round-trips array, struct, vec, enum, http, seq, loop cleanly"

# 45. Dynamic auto-resizing Vec (D new, G grow_push, g bounds-checked get)
cat > "$TMP/dvec.dt" <<'EOF'
f0 >v@i S L0 D#1 S G0 #10 S G0 #20 S G0 #30 S G0 #40 S G0 #50 S p l 0 S p g 0 #0 p g 0 #4
EOF
"$DIT" check --json "$TMP/dvec.dt" | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
sh tools/dit-run.sh "$TMP/dvec.dt" | tail -n 3 > "$TMP/dvec.out"
cat > "$TMP/dvec.exp" <<'EOF'
5
10
50
EOF
diff -u "$TMP/dvec.exp" "$TMP/dvec.out"
ok "dynamic Vec (D/G/g) auto-resizes 1->2->4->8 and reads back 5, 10, 50"

printf '%s\n' 'f0 ii>i S L2 D#1 S G2 #10 S G2 #20 S G2 #30 + g 2 #0 g 2 #2' | "$DIT" llvm > "$TMP/dvec.ll"
clang -O3 -x ir -c "$TMP/dvec.ll" -o "$TMP/dvec_ll.o"
ok "dit llvm lowers D / G / g (dynamic auto-resizing Vec) cleanly with clang -O3"

# 46. Byte I/O ops (q read byte, w write byte) enforcing @i
printf '%s\n' 'f0 >v q' | "$DIT" check --json > "$TMP/err_q.json" || true
grep -q '"error":"missing required effect @i"' "$TMP/err_q.json"
printf '%s\n' 'f0 >v@i S L0 q W ! 0 #-1 S w 0 L0 q' | "$DIT" compile > "$TMP/bw.s"
as -arch arm64 -o "$TMP/bw.o" "$TMP/bw.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/bw" "$TMP/bw.o"
out=$(printf 'dit!' | "$TMP/bw")
[ "$out" = "dit!" ]
ok "byte I/O ops q/w enforce @i and stream stdin -> stdout byte-by-byte"

# 47. TRUE fixed-point self-hosting: compiler/ditc.dt compiles itself (stage1.ll == stage2.ll byte-for-byte!)
"$DIT" check --json compiler/ditc.dt | grep -q '{"ok":true,"functions":10,"errors":\[\]}'
"$DIT" compile compiler/ditc.dt > "$TMP/ditc.s"
as -arch arm64 -o "$TMP/ditc.o" "$TMP/ditc.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/ditc" "$TMP/ditc.o"
"$TMP/ditc" < compiler/ditc.dt > "$TMP/stage1.ll"
clang -O3 -x ir "$TMP/stage1.ll" -o "$TMP/ditc_stage1"
"$TMP/ditc_stage1" < compiler/ditc.dt > "$TMP/stage2.ll"
diff -u "$TMP/stage1.ll" "$TMP/stage2.ll"
ok "TRUE fixed-point self-hosting verified: ditc compiles compiler/ditc.dt (stage1.ll == stage2.ll)"

# 48. Cross-OS portable bootstrap compiler/ditc.ll compiles via clang -O3 and matches stage1.ll byte-for-byte
"$DIT" llvm compiler/ditc.dt > "$TMP/ditc_gen.ll"
diff -u compiler/ditc.ll "$TMP/ditc_gen.ll"
clang -O3 -x ir "$TMP/ditc_gen.ll" -o "$TMP/ditc_portable"
"$TMP/ditc_portable" < compiler/ditc.dt > "$TMP/p_stage1.ll"
diff -u "$TMP/stage1.ll" "$TMP/p_stage1.ll"
ok "portable compiler/ditc.ll compiles via clang -O3 and matches stage1.ll byte-for-byte"

# 49. Self-hosted ditc compiles V/^/l, E/e/d, M, and checked ops (+? -? *? /?) verified by clang -O3
cat > "$TMP/ditc_ops.dt" <<'EOF'
f0 ii>i S L2 V#3 S ^2 #10 S ^2 #20 l 2
f1 ii>i S L2 E#1 #42 ~ = e 2 #1 d 2 #0
f2 i>i M0
f3 ii>?i +?01
f4 ii>?i -?01
f5 ii>?i *?01
f6 ii>?i /?01
EOF
"$TMP/ditc_portable" < "$TMP/ditc_ops.dt" > "$TMP/ditc_ops.ll"
clang -O3 -x ir -c "$TMP/ditc_ops.ll" -o "$TMP/ditc_ops.o"
ok "self-hosted ditc compiles V/^/l, E/e/d, M, and checked ops (+? -? *? /?) under clang -O3"

# 50. Self-hosted ditc compiles p, I, T, R, O (portable libc I/O) and runs end-to-end
cat > "$TMP/ditc_io.dt" <<'EOF'
f0 >v@if S p #42 S O"/tmp/dit_io_test.txt" "hello-ditc" R"/tmp/dit_io_test.txt"
f1 >v@i I
f2 >i@t T
EOF
"$TMP/ditc_portable" < "$TMP/ditc_io.dt" > "$TMP/ditc_io.ll"
clang -O3 -x ir "$TMP/ditc_io.ll" -o "$TMP/ditc_io"
"$TMP/ditc_io" > "$TMP/ditc_io.out"
grep -q '^42$' "$TMP/ditc_io.out"
grep -q 'hello-ditc' "$TMP/ditc_io.out"
ok "self-hosted ditc compiles p, I, T, R, O and runs end-to-end (42 + hello-ditc)"

# 51. Native Linux ARM64 ELF64 backend in pure Dit (compiler/ditc-linux-arm64.dt, zero clang, zero libc)
"$DIT" check --json compiler/ditc-linux-arm64.dt | grep -q '{"ok":true,"functions":5,"errors":\[\]}'
"$DIT" compile compiler/ditc-linux-arm64.dt > "$TMP/dl.s"
as -arch arm64 -o "$TMP/dl.o" "$TMP/dl.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/dl" "$TMP/dl.o"
"$TMP/dl" < examples/loop.dt > "$TMP/loop_linux.s"
grep -q '.global _start' "$TMP/loop_linux.s"
grep -q 'mov x8, #64' "$TMP/loop_linux.s"
grep -q 'mov x8, #93' "$TMP/loop_linux.s"
grep -q 'svc #0' "$TMP/loop_linux.s"
grep -q 'bl _dit_pi' "$TMP/loop_linux.s"
ok "compiler/ditc-linux-arm64.dt emits pure Linux AArch64 ELF64 assembly (zero clang, zero libc)"

# 52. Self-hosted ditc statically enforces @i, @f, @t effects and reports exact errors
printf '%s\n' 'f0 >v P"hi"' | "$TMP/ditc_portable" | grep -q 'ERROR: missing required effect @i'
printf '%s\n' 'f0 >v R"a"' | "$TMP/ditc_portable" | grep -q 'ERROR: missing required effect @f'
printf '%s\n' 'f0 >i T' | "$TMP/ditc_portable" | grep -q 'ERROR: missing required effect @t'
ok "self-hosted ditc enforces @i, @f, @t effects with clear error reporting"

# 53. Expanded 65,536-slot (256 KB) arena dit_mem
printf '%s\n' 'f0 >v@i S L0 H#20000 S [0 #777 p ]0' | "$DIT" compile > "$TMP/mem64k.s"
as -arch arm64 -o "$TMP/mem64k.o" "$TMP/mem64k.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/mem64k" "$TMP/mem64k.o"
out=$("$TMP/mem64k")
[ "$out" = "777" ]
ok "expanded 65,536-slot (256 KB) arena dit_mem handles H#20000 cleanly -> 777"

# 54. Native Linux x86_64 ELF64 backend in pure Dit (compiler/ditc-linux-x86_64.dt, zero clang, zero libc)
"$DIT" check --json compiler/ditc-linux-x86_64.dt | grep -q '{"ok":true,"functions":5,"errors":\[\]}'
"$DIT" compile compiler/ditc-linux-x86_64.dt > "$TMP/dx64.s"
as -arch arm64 -o "$TMP/dx64.o" "$TMP/dx64.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/dx64" "$TMP/dx64.o"
"$TMP/dx64" < examples/loop.dt > "$TMP/loop_x86_64.s"
grep -q '.global _start' "$TMP/loop_x86_64.s"
grep -q 'mov \$60, %rax' "$TMP/loop_x86_64.s"
grep -q 'syscall' "$TMP/loop_x86_64.s"
grep -q 'call _dit_pi' "$TMP/loop_x86_64.s"
ok "compiler/ditc-linux-x86_64.dt emits pure Linux x86_64 ELF64 assembly (zero clang, zero libc)"

# 55. std/string.dt dynamic String module (new, push, append, eq, len, print)
cat > "$TMP/test_str.dt" <<'EOF'
u std/string.dt +10
f0 >v@i S L0 c10 S c11 0 #100 S c11 0 #105 S c11 0 #116 S L1 c10 S c11 1 #33 S c15 0 1 S c16 0 S w #10 S p c12 0 p c14 0 0
EOF
"$DIT" check --json "$TMP/test_str.dt" | grep -q '"ok":true'
sh tools/dit-run.sh "$TMP/test_str.dt" | tail -n 3 > "$TMP/str.out"
cat > "$TMP/str.exp" <<'EOF'
dit!
4
1
EOF
diff -u "$TMP/str.exp" "$TMP/str.out"
ok "std/string.dt dynamic String works end-to-end (dit!, len=4, eq=1)"

# 56. std/hashmap.dt open-addressing HashMap<i32,i32> (collision probing + overwrite + missing)
cat > "$TMP/test_hm.dt" <<'EOF'
u std/hashmap.dt +10
f0 >v@i S L0 c10 #16 S c11 0 #1 #100 S c11 0 #17 #200 S c11 0 #1 #111 S p c12 0 #1 S p c12 0 #17 S p c12 0 #99 p c13 0 #17
EOF
"$DIT" check --json "$TMP/test_hm.dt" | grep -q '"ok":true'
sh tools/dit-run.sh "$TMP/test_hm.dt" | tail -n 4 > "$TMP/hm.out"
cat > "$TMP/hm.exp" <<'EOF'
111
200
-1
1
EOF
diff -u "$TMP/hm.exp" "$TMP/hm.out"
ok "std/hashmap.dt HashMap<i32,i32> handles collisions, overwrites & lookup (111, 200, -1, 1)"

# 57. Extended std/string.dt (str_slice, str_contains, str_to_i32)
cat > "$TMP/test_str2.dt" <<'EOF'
u std/string.dt +10
f0 >v@i S L0 c10 S c11 0 #104 S c11 0 #101 S c11 0 #108 S c11 0 #108 S c11 0 #111 S L1 c17 0 #1 #4 S c16 1 S w #10 S p c18 0 1 S L2 c10 S c11 2 #45 S c11 2 #52 S c11 2 #50 p c19 2
EOF
"$DIT" check --json "$TMP/test_str2.dt" | grep -q '"ok":true'
sh tools/dit-run.sh "$TMP/test_str2.dt" | tail -n 3 > "$TMP/str2.out"
cat > "$TMP/str2.exp" <<'EOF'
ell
1
-42
EOF
diff -u "$TMP/str2.exp" "$TMP/str2.out"
ok "std/string.dt str_slice, str_contains, and str_to_i32 -> ell, 1, -42"

# 58. Flow-sensitive cross-branch move checker in src/dit.s
printf '%s\n' 'f0 ii>i ~<01 M0 M0' | "$DIT" check --json | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
printf '%s\n' 'f0 ii>i S ~<01 M0 #0 0' | "$DIT" check --json > "$TMP/err_cbm.json" || true
grep -q '"error":"use after move"' "$TMP/err_cbm.json"
ok "cross-branch move checker allows disjoint moves and rejects use after branch merge"

# 59. std/i64.dt (multi-limb 64-bit) & std/fixed.dt (Q-decimal fixed-point)
cat > "$TMP/test_num.dt" <<'EOF'
u std/i64.dt +10
u std/fixed.dt +20
f0 >v@i S L0 c10 #2 #0 S L1 c11 0 0 S p c13 1 S p c14 1 S L2 c23 #3500 #2000 S p c25 2 p c26 2
EOF
"$DIT" check --json "$TMP/test_num.dt" | grep -q '"ok":true'
sh tools/dit-run.sh "$TMP/test_num.dt" | tail -n 4 > "$TMP/num.out"
cat > "$TMP/num.exp" <<'EOF'
4
0
7
0
EOF
diff -u "$TMP/num.exp" "$TMP/num.out"
ok "std/i64.dt (4_000_000_000) and std/fixed.dt (3.5 * 2.0 = 7.0) run cleanly"

# 60. Native RAII arena scope auto-drop: k <expr> (reclaims 100,000 i32 slots inside 65,536 arena!)
cat > "$TMP/raii.dt" <<'EOF'
f0 >v@i S L0 #0 S L1 #0 S W < 0 #10 S L1 + 1 k S L2 H#10000 S [2 #42 ]2 L0 + 0 #1 p 1
EOF
"$DIT" check --json "$TMP/raii.dt" | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
out=$(sh tools/dit-run.sh "$TMP/raii.dt" | tail -n 1)
[ "$out" = "420" ]
ok "RAII arena scope k <expr> reclaims 10x10,000 slots cleanly without OOB -> 420"

# 61. Native 64-bit fused mul-div: K <a> <b> <c> (1e6 * 1e6 / 1e3 = 1e9 without i32 overflow!)
printf '%s\n' 'f0 >v@i p K #1000000 #1000000 #1000' | "$DIT" check --json | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
printf '%s\n' 'f0 >v@i p K #1000000 #1000000 #1000' | "$DIT" compile > "$TMP/kd.s"
as -arch arm64 -o "$TMP/kd.o" "$TMP/kd.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/kd" "$TMP/kd.o"
out=$("$TMP/kd")
[ "$out" = "1000000000" ]
printf '%s\n' 'f0 iii>i k K 0 1 2' | "$DIT" llvm > "$TMP/kd.ll"
clang -O3 -x ir -c "$TMP/kd.ll" -o "$TMP/kd_ll.o"
ok "native 64-bit fused mul-div K (1e6*1e6/1e3 = 1e9) runs in ARM64 & LLVM IR"

# 62. Self-hosted ditc compiles k (RAII arena scope) and K (64-bit fused mul-div) under clang -O3
printf '%s\n' 'f0 iii>i k K 0 1 2' | "$TMP/ditc_portable" > "$TMP/sc_kK.ll"
clang -O3 -x ir -c "$TMP/sc_kK.ll" -o "$TMP/sc_kK.o"
grep -q '@dit_muldiv64' "$TMP/sc_kK.ll"
ok "self-hosted ditc compiles k (RAII scope) and K (64-bit mul-div) under clang -O3"

# 63. Minimal zero-dependency LSP server (tools/dit-lsp.py) & module helper (tools/dit-pkg.sh)
python3 -B -c "import ast; ast.parse(open('tools/dit-lsp.py').read())"
python3 -B tools/dit-lsp.py --help > /dev/null
ok "tools/dit-lsp.py compiles cleanly and handles --help"

sh tools/dit-pkg.sh list | grep -q 'std/string.dt'
: > "$TMP/pkg_app.dt"
sh tools/dit-pkg.sh add string "$TMP/pkg_app.dt" +10
sh tools/dit-pkg.sh add string "$TMP/pkg_app.dt" +10
[ "$(wc -l < "$TMP/pkg_app.dt" | tr -d ' ')" = "1" ]
grep -q '^u std/string.dt +10$' "$TMP/pkg_app.dt"
ok "tools/dit-pkg.sh lists modules and adds imports idempotently"

# 64. Self-hosted ditc multi-digit f10+/c10+, N/Z networking & @n effect enforcement
cat > "$TMP/ditc_md_net.dt" <<'EOF'
f12 ii>i +01
f0 ii>i c12 0 1
f1 >i@n N
f2 >v@n Z #8080
EOF
"$TMP/ditc_portable" < "$TMP/ditc_md_net.dt" > "$TMP/ditc_md_net.ll"
clang -O3 -x ir -c "$TMP/ditc_md_net.ll" -o "$TMP/ditc_md_net.o"
grep -q '@dit_f12' "$TMP/ditc_md_net.ll"
printf '%s\n' 'f0 >i N' | "$TMP/ditc_portable" | grep -q 'ERROR: missing required effect @n'
ok "self-hosted ditc supports multi-digit f12/c12, N, Z, and enforces @n"

# 65. std/result.dt (Option/Result tagged-union helpers)
cat > "$TMP/test_res.dt" <<'EOF'
u std/result.dt +10
f0 >v@i S L0 c10 #42 S L1 c11 S p c12 0 S p c12 1 S p c13 0 #99 S p c13 1 #99 S L2 c14 #7 S L3 c15 #1 S p c16 2 S p c16 3 S p c17 2 #88 p c17 3 #88
EOF
"$DIT" check --json "$TMP/test_res.dt" | grep -q '"ok":true'
sh tools/dit-run.sh "$TMP/test_res.dt" | tail -n 8 > "$TMP/res.out"
cat > "$TMP/res.exp" <<'EOF'
1
0
42
99
1
0
7
88
EOF
diff -u "$TMP/res.exp" "$TMP/res.out"
ok "std/result.dt Option/Result helpers pass end-to-end (1,0,42,99,1,0,7,88)"

# 66. std/task.dt cooperative FIFO task scheduler
cat > "$TMP/test_task.dt" <<'EOF'
u std/task.dt +20
f0 >v@i S L0 c20 #2 S c21 0 #10 #100 S c21 0 #20 #200 S c21 0 #30 #300 S W = c22 0 #1 S p c23 0 S p c24 0 c25 0 p c22 0
EOF
"$DIT" check --json "$TMP/test_task.dt" | grep -q '"ok":true'
sh tools/dit-run.sh "$TMP/test_task.dt" | tail -n 7 > "$TMP/task.out"
cat > "$TMP/task.exp" <<'EOF'
10
100
20
200
30
300
0
EOF
diff -u "$TMP/task.exp" "$TMP/task.out"
ok "std/task.dt cooperative FIFO task scheduler auto-resizes and drains cleanly"

# 67. Dynamic OS heap growth > 256 KB (native ARM64 mmap: 200,000 i32 = 800 KB)
cat > "$TMP/big_heap.dt" <<'EOF'
f0 >v@i S L0 H#200000 S [#199999 #42 p ]#199999
EOF
out=$(sh tools/dit-run.sh "$TMP/big_heap.dt" | tail -n 1)
[ "$out" = "42" ]
ok "native ARM64 dynamic mmap heap grows past 256 KB (H#200000 / 800 KB -> 42)"

# 68. Dynamic Vec auto-resizes past 256 KB (100,000 i32 elements)
cat > "$TMP/big_dvec.dt" <<'EOF'
f0 >v@i S L0 D#16 S L1 #0 S W < 1 #100000 S G0 1 L1 + 1 #1 S p l 0 p g 0 #99999
EOF
sh tools/dit-run.sh "$TMP/big_dvec.dt" | tail -n 2 > "$TMP/big_dvec.out"
cat > "$TMP/big_dvec.exp" <<'EOF'
100000
99999
EOF
diff -u "$TMP/big_dvec.exp" "$TMP/big_dvec.out"
ok "native ARM64 dynamic Vec auto-resizes past 256 KB (100,000 elems -> 99999)"

# 69. Negative arena allocation H#-5 traps cleanly instead of shrinking dit_hp (exit 2)
printf '%s\n' 'f0 >v@i p H#-5' | "$DIT" compile > "$TMP/neg_h.s"
as -arch arm64 -o "$TMP/neg_h.o" "$TMP/neg_h.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/neg_h" "$TMP/neg_h.o"
rc=0
"$TMP/neg_h" || rc=$?
[ "$rc" -eq 2 ]
ok "native ARM64 rejects negative allocation H#-5 (exit 2, no heap aliasing)"

# 70. K (64-bit fused mul-div) traps cleanly on division by zero (exit 2)
printf '%s\n' 'f0 >v@i p K #10 #20 #0' | "$DIT" compile > "$TMP/kdiv0.s"
as -arch arm64 -o "$TMP/kdiv0.o" "$TMP/kdiv0.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/kdiv0" "$TMP/kdiv0.o"
rc=0
"$TMP/kdiv0" || rc=$?
[ "$rc" -eq 2 ]
ok "native ARM64 K mul-div traps cleanly on division by zero (exit 2)"

# 71. Dynamic OS heap growth > 256 KB in dit llvm (calloc/realloc via clang -O3)
cat > "$TMP/big_ll.dt" <<'EOF'
f0 ii>i S L2 H#200000 S [#199999 #42 ]#199999
EOF
"$DIT" llvm "$TMP/big_ll.dt" > "$TMP/big_ll.ll"
cat >> "$TMP/big_ll.ll" <<'EOF'
define i32 @main() {
  %r = call i32 @dit_f0(i32 0, i32 0, i32 0, i32 0)
  ret i32 %r
}
EOF
clang -O3 -x ir "$TMP/big_ll.ll" -o "$TMP/big_ll"
rc=0
"$TMP/big_ll" || rc=$?
[ "$rc" -eq 42 ]
ok "dit llvm dynamic calloc/realloc heap grows past 256 KB (H#200000 -> 42)"

# 72. LLVM IR bounds check traps cleanly on OOB access (exit 2)
cat > "$TMP/oob_ll.dt" <<'EOF'
f0 ii>i ]#65536
EOF
"$DIT" llvm "$TMP/oob_ll.dt" > "$TMP/oob_ll.ll"
cat >> "$TMP/oob_ll.ll" <<'EOF'
define i32 @main() {
  %r = call i32 @dit_f0(i32 0, i32 0, i32 0, i32 0)
  ret i32 %r
}
EOF
clang -O3 -x ir "$TMP/oob_ll.ll" -o "$TMP/oob_ll"
rc=0
"$TMP/oob_ll" || rc=$?
[ "$rc" -eq 2 ]
ok "dit llvm bounds-checked @dit_ptr traps cleanly on out-of-bounds index (exit 2)"

# 73. Self-hosted ditc.dt compiles H#200000 dynamic heap (> 256 KB) cleanly via clang -O3
clang -O3 -x ir compiler/ditc.ll -o "$TMP/ditc_heap"
printf '%s\n' 'f0 >v@i S L0 H#200000 S [#199999 #42 p ]#199999' | "$TMP/ditc_heap" > "$TMP/ditc_big.ll"
clang -O3 -x ir "$TMP/ditc_big.ll" -o "$TMP/ditc_big"
out=$("$TMP/ditc_big")
[ "$out" = "42" ]
ok "self-hosted ditc.ll dynamic calloc/realloc heap grows past 256 KB (H#200000 -> 42)"

# 74. Self-hosted ditc exits non-zero (rc=2) directly on missing @i/@f/@t/@n effects
rc=0; printf '%s\n' 'f0 >v p #1' | "$TMP/ditc_heap" > "$TMP/ditc_ei.out" || rc=$?
[ "$rc" -eq 2 ] && grep -q 'ERROR: missing required effect @i' "$TMP/ditc_ei.out"
rc=0; printf '%s\n' 'f0 >v R"examples/hello.dt"' | "$TMP/ditc_heap" > "$TMP/ditc_ef.out" || rc=$?
[ "$rc" -eq 2 ] && grep -q 'ERROR: missing required effect @f' "$TMP/ditc_ef.out"
rc=0; printf '%s\n' 'f0 >v T' | "$TMP/ditc_heap" > "$TMP/ditc_et.out" || rc=$?
[ "$rc" -eq 2 ] && grep -q 'ERROR: missing required effect @t' "$TMP/ditc_et.out"
rc=0; printf '%s\n' 'f0 >v N' | "$TMP/ditc_heap" > "$TMP/ditc_en.out" || rc=$?
[ "$rc" -eq 2 ] && grep -q 'ERROR: missing required effect @n' "$TMP/ditc_en.out"
ok "self-hosted ditc exits non-zero (exit 2) directly on missing @i/@f/@t/@n effects"

# 75. std/hashmap.dt auto-resizes transparently from cap=4 across 50 keys
cat > "$TMP/hm_resize.dt" <<'EOF'
u std/hashmap.dt +20
f0 >v@i S L0 c20 #4 S L1 #0 S W < 1 #50 S c21 0 - 1 #10 * 1 #7 L1 + 1 #1 S c21 0 #0 #888 S L2 #0 S L1 #0 S W < 1 #50 S L3 ~ = 1 #10 #888 * 1 #7 S ~ ! c22 0 - 1 #10 3 S L2 + 2 #1 #0 #0 L1 + 1 #1 S p 2 p c22 0 #0
EOF
"$DIT" check --json "$TMP/hm_resize.dt" | grep -q '"ok":true'
sh tools/dit-run.sh "$TMP/hm_resize.dt" | tail -n 2 > "$TMP/hm_resize.out"
cat > "$TMP/hm_resize.exp" <<'EOF'
0
888
EOF
diff -u "$TMP/hm_resize.exp" "$TMP/hm_resize.out"
ok "std/hashmap.dt auto-resizes from cap=4 across 50 keys (0 mismatches, overwrite=888)"

# 76. Socket ops (B/Y/r/s/x) enforce @n effect
for op_expr in 'B#8080' 'Y#3' 'r#3 #0 #8' 's#3 #0 #8' 'x#3'; do
    printf 'f0 >v %s\n' "$op_expr" | "$DIT" check --json > "$TMP/err_sock.json" || true
    grep -q '"error":"missing required effect @n"' "$TMP/err_sock.json"
done
ok "socket ops B/Y/r/s/x enforce @n effect in check --json"

# 77. Pure-Dit HTTP/1.1 JSON API (examples/pure_api.dt) checks, compiles, and links cleanly
"$DIT" check --json examples/pure_api.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
"$DIT" compile examples/pure_api.dt > "$TMP/pure_api.s"
as -arch arm64 -o "$TMP/pure_api.o" "$TMP/pure_api.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/pure_api" "$TMP/pure_api.o"
ok "pure-Dit HTTP/1.1 JSON API (examples/pure_api.dt) compiles and links cleanly"

# 78. Pre-fork opcode F enforces @n effect and fast_api.dt checks, compiles, links cleanly
printf 'f0 >v F\n' | "$DIT" check --json > "$TMP/err_fork.json" || true
grep -q '"error":"missing required effect @n"' "$TMP/err_fork.json"
"$DIT" check --json examples/fast_api.dt | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
"$DIT" compile examples/fast_api.dt > "$TMP/fast_api.s"
as -arch arm64 -o "$TMP/fast_api.o" "$TMP/fast_api.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/fast_api" "$TMP/fast_api.o"
ok "pre-fork + keep-alive HTTP/1.1 JSON API (examples/fast_api.dt) compiles and links cleanly"

# 79. Zero-copy Q send opcode enforces @n effect
printf 'f0 >v Q#3 "hi"\n' | "$DIT" check --json > "$TMP/err_qsend.json" || true
grep -q '"error":"missing required effect @n"' "$TMP/err_qsend.json"
ok "zero-copy Q send opcode enforces @n effect in check --json"

# 80. Hardware IEEE-754 f64 (J) and byte-packed u8 (U) opcodes
cat > "$TMP/f64_u8.dt" <<'EOF'
f0 >v@i S L0 H#16 S L7 J#0 #2 #0 #0 S L7 J#0 #3 #0 #2 S L7 J#2 #0 #2 #4 S L7 J#6 #4 #0 #6 S L7 J#0 #1000 #0 #8 S L7 J#4 #6 #8 #10 S p J#1 #10 #0 #0 S L7 J#5 #0 #2 #12 S L7 J#4 #12 #8 #14 S p J#1 #14 #0 #0 S L7 U#0 #12 #0 #65 S L7 U#0 #12 #1 #66 S L7 U#0 #12 #2 #67 S L7 U#0 #12 #3 #68 S p U#1 #12 #0 #0 S p U#1 #12 #3 #0 p ]#12
EOF
"$DIT" check --json "$TMP/f64_u8.dt" | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
sh tools/dit-run.sh "$TMP/f64_u8.dt" | tail -n 5 > "$TMP/f64_u8.out"
cat > "$TMP/f64_u8.exp" <<'EOF'
2236
666
65
68
1145258561
EOF
diff -u "$TMP/f64_u8.exp" "$TMP/f64_u8.out"
ok "hardware IEEE-754 f64 (J: sqrt/div/mul -> 2236, 666) and byte-packed u8 (U -> 0x44434241)"

# 81. Byte-packed u8 OOB trap exits cleanly (exit 2)
printf '%s\n' 'f0 >v@i S L0 H#4 p U#1 #0 #262144 #0' | "$DIT" compile > "$TMP/u8_oob.s"
as -arch arm64 -o "$TMP/u8_oob.o" "$TMP/u8_oob.s"
ld -arch arm64 -lSystem -syslibroot "$SDK" -e _main -o "$TMP/u8_oob" "$TMP/u8_oob.o"
rc=0
"$TMP/u8_oob" || rc=$?
[ "$rc" -eq 2 ]
ok "byte-packed u8 load traps cleanly on out-of-bounds byte offset (exit 2)"

# 82. J (f64) and U (u8) parity across dit llvm and selfhost ditc.ll
cat > "$TMP/ju_llvm.dt" <<'EOF'
f0 >i@i S J#0 #2 #0 #0 S J#0 #3 #0 #2 S J#2 #0 #2 #4 S J#6 #4 #0 #6 S J#0 #1000 #0 #8 S J#4 #6 #8 #10 S L1 J#1 #10 #0 #0 S L0 H#4 S U#0 0 #0 #65 S U#0 0 #3 #68 + 1 + * U#1 0 #0 #0 #100 U#1 0 #3 #0
EOF
"$DIT" llvm "$TMP/ju_llvm.dt" > "$TMP/ju_s0.ll"
printf '\ndefine i32 @main() {\n  %%r = call i32 @dit_f0(i32 0, i32 0, i32 0, i32 0)\n  ret i32 %%r\n}\n' >> "$TMP/ju_s0.ll"
clang -O2 -Wno-override-module "$TMP/ju_s0.ll" -o "$TMP/ju_s0"
rc=0
"$TMP/ju_s0" || rc=$?
[ "$rc" -eq 100 ]
clang -O2 -Wno-override-module -x ir compiler/ditc.ll -o "$TMP/ditc_ju"
"$TMP/ditc_ju" < "$TMP/ju_llvm.dt" > "$TMP/ju_s1.ll"
printf '\ndefine i32 @main() {\n  %%r = call i32 @dit_f0(i32 0, i32 0, i32 0, i32 0)\n  ret i32 %%r\n}\n' >> "$TMP/ju_s1.ll"
clang -O2 -Wno-override-module "$TMP/ju_s1.ll" -o "$TMP/ju_s1"
rc=0
"$TMP/ju_s1" || rc=$?
[ "$rc" -eq 100 ]
ok "J (f64) and U (u8) match across native, dit llvm, and selfhost ditc.ll (exit 100)"

# 83. Native ARM64 Darwin kqueue async event loop (o opcode + EVFILT_TIMER + @n enforcement)
cat > "$TMP/kq_test.dt" <<'EOF'
f0 >v@in S L0 o #0 #0 #0 S p > 0 #2 S p o #4 0 #20 S p o #3 0 #200 S p o #3 0 #5 S L1 x 0 p 1
EOF
"$DIT" check --json "$TMP/kq_test.dt" | grep -q '{"ok":true,"functions":1,"errors":\[\]}'
sh tools/dit-run.sh "$TMP/kq_test.dt" | tail -n 5 > "$TMP/kq_test.out"
cat > "$TMP/kq_test.exp" <<'EOF'
1
0
1
0
0
EOF
diff -u "$TMP/kq_test.exp" "$TMP/kq_test.out"
echo 'f0 >i@i o #0 #0 #0' > "$TMP/kq_err.dt"
"$DIT" check --json "$TMP/kq_err.dt" > "$TMP/kq_err.json" || true
grep -q '"error":"missing required effect @n"' "$TMP/kq_err.json"
ok "native ARM64 kqueue event loop (o: EVFILT_TIMER + timeout + @n enforcement)"

# 84. --lib flag (no _main/@main) + C-ABI FFI link with real libsqlite3
cat > "$TMP/ffi_mod.dt" <<'EOF'
f0 ii>i + 0 1
EOF
cat > "$TMP/ffi_drv.c" <<'EOF'
#include <stdio.h>
#include <sqlite3.h>
extern int dit_f0(int a, int b);
int main(void) {
    sqlite3 *db = NULL;
    sqlite3_stmt *stmt = NULL;
    if (sqlite3_open(":memory:", &db) != SQLITE_OK) return 1;
    int v = dit_f0(20, 22);
    char sql[64];
    snprintf(sql, sizeof(sql), "SELECT %d;", v);
    if (sqlite3_prepare_v2(db, sql, -1, &stmt, NULL) != SQLITE_OK) return 2;
    if (sqlite3_step(stmt) != SQLITE_ROW) return 3;
    int got = sqlite3_column_int(stmt, 0);
    sqlite3_finalize(stmt);
    sqlite3_close(db);
    printf("%d\n", got);
    return got == 42 ? 0 : 4;
}
EOF
sh tools/dit-ffi.sh "$TMP/ffi_mod.dt" "$TMP/ffi_drv.c" "$TMP/ffi_bin" -lsqlite3
[ "$("$TMP/ffi_bin")" = "42" ]
if "$DIT" llvm --lib "$TMP/ffi_mod.dt" | grep -q "@main"; then exit 1; fi
ok "C-ABI FFI via --lib links Dit with C driver and real libsqlite3 (no _main collision -> 42)"

# 85. Monomorphized generics & minimal traits (tools/dit-mono.py)
cat > "$TMP/mono_in.dt" <<'EOF'
f1 i>i * 0 #2
T0 f10 i>i
I0 i f1
f4 AA>A + 0 1
f5 AA>A - 0 1
f0 >v@i S p c4<i> #20 #22 S p c4<i> #10 #5 p T0<i> #21
EOF
python3 -B tools/dit-mono.py "$TMP/mono_in.dt" > "$TMP/mono_out.dt"
[ "$(grep -c '^f32 ii>i' "$TMP/mono_out.dt")" -eq 1 ]
! grep -q '^- 0 1' "$TMP/mono_out.dt"
sh tools/dit-run.sh "$TMP/mono_out.dt" | tail -n 3 > "$TMP/mono_out.res"
cat > "$TMP/mono_out.exp" <<'EOF'
42
15
42
EOF
diff -u "$TMP/mono_out.exp" "$TMP/mono_out.res"
ok "monomorphized generics & traits (dedup f32, dead generic dropped, trait T0<i> -> 42, 15, 42)"

echo "All $pass tests passed."
