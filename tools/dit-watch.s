// dit-watch — Native macOS ARM64 kqueue file watcher (zero C, zero polling)
// Usage: build/dit-watch [--once] <file.dt>
// Uses Darwin kqueue (362) + kevent (363) with EVFILT_VNODE (-4).

.equ SYS_EXIT,   1
.equ SYS_WRITE,  4
.equ SYS_OPEN,   5
.equ SYS_CLOSE,  6
.equ SYS_KQUEUE, 362
.equ SYS_KEVENT, 363

.equ STDOUT,     1
.equ STDERR,     2

.equ O_EVTONLY,  0x8000             // Darwin O_EVTONLY
.equ EVFILT_VNODE, -4
.equ EV_ADD,     0x0001
.equ EV_CLEAR,   0x0020
.equ NOTE_WATCH, 0x0023             // NOTE_DELETE | NOTE_WRITE | NOTE_RENAME

// struct kevent (32 bytes on arm64 Darwin):
//   0: uint64 ident (fd)
//   8: int16  filter
//  10: uint16 flags
//  12: uint32 fflags
//  16: int64  data
//  24: void*  udata

.section __TEXT,__text,regular,pure_instructions
.align 2
.globl _main

_main:
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]

    mov     x19, x0                 // argc
    mov     x20, x1                 // argv
    mov     x21, #0                 // once = 0

    cmp     x19, #2
    b.lt    .Lusage

    // Check optional --once flag
    ldr     x22, [x20, #8]          // argv[1]
    adrp    x1, flag_once@PAGE
    add     x1, x1, flag_once@PAGEOFF
    mov     x0, x22
    bl      str_eq
    cbz     x0, .Lhave_path
    cmp     x19, #3
    b.lt    .Lusage
    mov     x21, #1                 // once = 1
    ldr     x22, [x20, #16]         // argv[2]

.Lhave_path:
    // Open file with O_EVTONLY
    mov     x0, x22
    mov     x1, #O_EVTONLY
    mov     x2, #0
    mov     x16, #SYS_OPEN
    svc     #0x80
    b.cs    .Lerr_open
    mov     x23, x0                 // file fd

    // Create kqueue fd
    mov     x16, #SYS_KQUEUE
    svc     #0x80
    b.cs    .Lerr_kq
    mov     x24, x0                 // kq fd

    // Populate changelist kevent at [sp, #-32]!
    sub     sp, sp, #64
    str     x23, [sp, #0]           // ident = file fd
    mov     w0, #EVFILT_VNODE
    strh    w0, [sp, #8]            // filter = EVFILT_VNODE
    mov     w0, #(EV_ADD | EV_CLEAR)
    strh    w0, [sp, #10]           // flags = EV_ADD | EV_CLEAR
    mov     w0, #NOTE_WATCH
    str     w0, [sp, #12]           // fflags
    str     xzr, [sp, #16]          // data
    str     xzr, [sp, #24]          // udata

    // Register event (and if --once, pass zero timeout at [sp, #32])
    cbz     x21, .Lwatch_loop

    str     xzr, [sp, #32]          // tv_sec = 0
    str     xzr, [sp, #40]          // tv_nsec = 0
    mov     x0, x24                 // kq
    mov     x1, sp                  // changelist
    mov     x2, #1                  // nchanges
    mov     x3, #0                  // eventlist
    mov     x4, #0                  // nevents
    add     x5, sp, #32             // zero timeout
    mov     x16, #SYS_KEVENT
    svc     #0x80
    b.cs    .Lerr_kq

    mov     x0, #STDOUT
    adrp    x1, msg_ok@PAGE
    add     x1, x1, msg_ok@PAGEOFF
    mov     x2, #msg_ok_len
    mov     x16, #SYS_WRITE
    svc     #0x80

    mov     x0, #0
    b       .Lexit

.Lwatch_loop:
    mov     x0, #STDOUT
    adrp    x1, msg_watching@PAGE
    add     x1, x1, msg_watching@PAGEOFF
    mov     x2, #msg_watching_len
    mov     x16, #SYS_WRITE
    svc     #0x80

    // Register changelist once
    mov     x0, x24
    mov     x1, sp
    mov     x2, #1
    mov     x3, #0
    mov     x4, #0
    mov     x5, #0
    mov     x16, #SYS_KEVENT
    svc     #0x80
    b.cs    .Lerr_kq

.Lwait_event:
    mov     x0, x24
    mov     x1, #0
    mov     x2, #0
    mov     x3, sp                  // reuse buffer as eventlist
    mov     x4, #1
    mov     x5, #0                  // block forever (0% CPU!)
    mov     x16, #SYS_KEVENT
    svc     #0x80
    b.cs    .Lerr_kq

    mov     x0, #STDOUT
    adrp    x1, msg_change@PAGE
    add     x1, x1, msg_change@PAGEOFF
    mov     x2, #msg_change_len
    mov     x16, #SYS_WRITE
    svc     #0x80
    b       .Lwait_event

.Lusage:
    mov     x0, #STDERR
    adrp    x1, msg_usage@PAGE
    add     x1, x1, msg_usage@PAGEOFF
    mov     x2, #msg_usage_len
    mov     x16, #SYS_WRITE
    svc     #0x80
    mov     x0, #1
    b       .Lexit

.Lerr_open:
    mov     x0, #STDERR
    adrp    x1, msg_err_open@PAGE
    add     x1, x1, msg_err_open@PAGEOFF
    mov     x2, #msg_err_open_len
    mov     x16, #SYS_WRITE
    svc     #0x80
    mov     x0, #1
    b       .Lexit

.Lerr_kq:
    mov     x0, #STDERR
    adrp    x1, msg_err_kq@PAGE
    add     x1, x1, msg_err_kq@PAGEOFF
    mov     x2, #msg_err_kq_len
    mov     x16, #SYS_WRITE
    svc     #0x80
    mov     x0, #1
    b       .Lexit

.Lexit:
    mov     x16, #SYS_EXIT
    svc     #0x80
    b       .Lexit

str_eq:
.Lse_loop:
    ldrb    w2, [x0], #1
    ldrb    w3, [x1], #1
    cmp     w2, w3
    b.ne    .Lse_ne
    cbnz    w2, .Lse_loop
    mov     x0, #1
    ret
.Lse_ne:
    mov     x0, #0
    ret

.section __TEXT,__cstring,cstring_literals
flag_once:      .asciz "--once"

.section __TEXT,__const
.align 2
msg_ok:         .ascii "[dit-watch] kqueue ready\n"
.equ msg_ok_len, . - msg_ok
msg_watching:   .ascii "[dit-watch] kqueue watching (0% CPU idle)...\n"
.equ msg_watching_len, . - msg_watching
msg_change:     .ascii "[dit-watch] change detected\n"
.equ msg_change_len, . - msg_change
msg_usage:      .ascii "usage: dit-watch [--once] <file.dt>\n"
.equ msg_usage_len, . - msg_usage
msg_err_open:   .ascii "dit-watch: cannot open file\n"
.equ msg_err_open_len, . - msg_err_open
msg_err_kq:     .ascii "dit-watch: kqueue/kevent error\n"
.equ msg_err_kq_len, . - msg_err_kq
