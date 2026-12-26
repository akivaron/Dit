// Dit Stage 0 Bootstrap v0.4 — pure ARM64 macOS assembly
// Zero C runtime calls: Darwin ARM64 syscalls via svc #0x80.
//
// Commands:
//   dit check   [--json] [file.dt]
//   dit map     [file.dt]
//   dit render  [file.dt] [file.dt.map]
//   dit pack    [--map out.dt.map] [file.rs]
//   dit compile [file.dt]
//   dit test    [file.dt]
//   dit version
//   dit help

.equ SYS_EXIT,  1
.equ SYS_READ,  3
.equ SYS_WRITE, 4
.equ SYS_OPEN,  5
.equ SYS_CLOSE, 6

.equ STDIN,     0
.equ STDOUT,    1
.equ STDERR,    2

.equ IN_CAP,    65536
.equ MAP_CAP,   16384
.equ OUT_CAP,   1048576

.equ O_WRFLAGS, 0x0601              // O_WRONLY | O_CREAT | O_TRUNC (Darwin)
.equ FILE_MODE, 0x01a4              // 0644

.section __TEXT,__text,regular,pure_instructions
.align 2
.globl _main

// Entry: x0 = argc, x1 = argv
_main:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]

    mov     x20, x0
    mov     x21, x1

    cmp     x20, #2
    b.lt    .Lusage

    ldr     x19, [x21, #8]

    mov     x0, x19
    adrp    x1, cmd_version@PAGE
    add     x1, x1, cmd_version@PAGEOFF
    bl      str_eq
    cbnz    x0, .Ldo_version

    mov     x0, x19
    adrp    x1, cmd_help@PAGE
    add     x1, x1, cmd_help@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lusage_ok

    mov     x0, x19
    adrp    x1, cmd_render@PAGE
    add     x1, x1, cmd_render@PAGEOFF
    bl      str_eq
    cbnz    x0, .Ldo_render

    mov     x0, x19
    adrp    x1, cmd_pack@PAGE
    add     x1, x1, cmd_pack@PAGEOFF
    bl      str_eq
    cbnz    x0, .Ldo_pack

    mov     x0, x19
    adrp    x1, cmd_check@PAGE
    add     x1, x1, cmd_check@PAGEOFF
    bl      str_eq
    cbnz    x0, .Ldo_check

    mov     x0, x19
    adrp    x1, cmd_map@PAGE
    add     x1, x1, cmd_map@PAGEOFF
    bl      str_eq
    cbnz    x0, .Ldo_map

    mov     x0, x19
    adrp    x1, cmd_compile@PAGE
    add     x1, x1, cmd_compile@PAGEOFF
    bl      str_eq
    cbnz    x0, .Ldo_compile

    mov     x0, x19
    adrp    x1, cmd_llvm@PAGE
    add     x1, x1, cmd_llvm@PAGEOFF
    bl      str_eq
    cbnz    x0, .Ldo_llvm

    mov     x0, x19
    adrp    x1, cmd_test@PAGE
    add     x1, x1, cmd_test@PAGEOFF
    bl      str_eq
    cbnz    x0, .Ldo_test

    mov     x0, x19
    adrp    x1, cmd_show@PAGE
    add     x1, x1, cmd_show@PAGEOFF
    bl      str_eq
    cbnz    x0, .Ldo_show

    mov     x0, x19
    adrp    x1, cmd_guide@PAGE
    add     x1, x1, cmd_guide@PAGEOFF
    bl      str_eq
    cbnz    x0, .Ldo_guide

    mov     x0, x19
    adrp    x1, cmd_compact@PAGE
    add     x1, x1, cmd_compact@PAGEOFF
    bl      str_eq
    cbnz    x0, .Ldo_compact

    mov     x0, x19
    adrp    x1, cmd_expand@PAGE
    add     x1, x1, cmd_expand@PAGEOFF
    bl      str_eq
    cbnz    x0, .Ldo_expand

    b       .Lusage

.Ldo_version:
    mov     x0, #STDOUT
    adrp    x1, msg_version@PAGE
    add     x1, x1, msg_version@PAGEOFF
    mov     x2, #msg_version_len
    bl      sys_write
    mov     x0, #0
    b       sys_exit

.Lusage_ok:
    mov     x0, #STDOUT
    adrp    x1, msg_usage@PAGE
    add     x1, x1, msg_usage@PAGEOFF
    mov     x2, #msg_usage_len
    bl      sys_write
    mov     x0, #0
    b       sys_exit

.Lusage:
    mov     x0, #STDERR
    adrp    x1, msg_usage@PAGE
    add     x1, x1, msg_usage@PAGEOFF
    mov     x2, #msg_usage_len
    bl      sys_write
    mov     x0, #1
    b       sys_exit

.Ldo_render:
    mov     x0, #2
    bl      load_input_arg
    cmp     x0, #0
    b.lt    .Lerr_open
    mov     x22, x0

    mov     x23, #0
    cmp     x20, #4
    b.lt    .Lrender_run
    ldr     x0, [x21, #24]
    adrp    x1, map_buf@PAGE
    add     x1, x1, map_buf@PAGEOFF
    mov     x2, #MAP_CAP
    bl      read_file
    cmp     x0, #0
    b.lt    .Lerr_open
    mov     x23, x0

.Lrender_run:
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    mov     x1, x22
    adrp    x2, map_buf@PAGE
    add     x2, x2, map_buf@PAGEOFF
    mov     x3, x23
    bl      cmd_render_exec
    cmp     x0, #0
    b.lt    .Lerr_syntax
    bl      flush_out
    mov     x0, #0
    b       sys_exit

.Ldo_pack:
    mov     x22, #0
    mov     x0, #2
    cmp     x20, #4
    b.lt    .Lpack_load
    ldr     x19, [x21, #16]
    mov     x0, x19
    adrp    x1, flag_map@PAGE
    add     x1, x1, flag_map@PAGEOFF
    bl      str_eq
    cbz     x0, .Lpack_no_map
    ldr     x22, [x21, #24]
    mov     x0, #4
    b       .Lpack_load
.Lpack_no_map:
    mov     x0, #2
.Lpack_load:
    bl      load_input_arg
    cmp     x0, #0
    b.lt    .Lerr_open
    mov     x1, x0
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    bl      cmd_pack_exec
    cmp     x0, #0
    b.lt    .Lerr_syntax
    mov     x23, x0
    cbz     x22, .Lpack_flush
    mov     x2, x1
    mov     x0, x22
    adrp    x1, map_buf@PAGE
    add     x1, x1, map_buf@PAGEOFF
    bl      write_file
    cmp     x0, #0
    b.lt    .Lerr_open
.Lpack_flush:
    mov     x0, x23
    bl      flush_out
    mov     x0, #0
    b       sys_exit

.Ldo_check:
    mov     x22, #0
    mov     x0, #2
    cmp     x20, #3
    b.lt    .Lcheck_load
    ldr     x19, [x21, #16]
    mov     x0, x19
    adrp    x1, flag_json@PAGE
    add     x1, x1, flag_json@PAGEOFF
    bl      str_eq
    cbz     x0, .Lcheck_no_json
    mov     x22, #1
    mov     x0, #3
    b       .Lcheck_load
.Lcheck_no_json:
    mov     x0, #2
.Lcheck_load:
    bl      load_input_arg
    cmp     x0, #0
    b.lt    .Lerr_open
    mov     x1, x0
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    mov     x2, x22
    bl      cmd_check_exec
    mov     x22, x0
    mov     x0, x1
    bl      flush_out
    mov     x0, x22
    b       sys_exit

.Ldo_map:
    mov     x0, #2
    bl      load_input_arg
    cmp     x0, #0
    b.lt    .Lerr_open
    mov     x1, x0
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    bl      cmd_map_exec
    cmp     x0, #0
    b.lt    .Lerr_syntax
    bl      flush_out
    mov     x0, #0
    b       sys_exit

.Ldo_compile:
    // Check optional --lib flag (either argv[2] or argv[3]); x20=argc, x21=argv
    adrp    x9, lib_mode_flag@PAGE
    add     x9, x9, lib_mode_flag@PAGEOFF
    strb    wzr, [x9]
    mov     x24, #2                 // default input arg index
    cmp     x20, #3
    b.lt    .Ldc_load
    ldr     x0, [x21, #16]          // argv[2]
    adrp    x1, str_flag_lib@PAGE
    add     x1, x1, str_flag_lib@PAGEOFF
    bl      str_eq
    cbz     x0, .Ldc_chk_arg3
    adrp    x9, lib_mode_flag@PAGE
    add     x9, x9, lib_mode_flag@PAGEOFF
    mov     w10, #1
    strb    w10, [x9]
    mov     x24, #3
    b       .Ldc_load
.Ldc_chk_arg3:
    cmp     x20, #4
    b.lt    .Ldc_load
    ldr     x0, [x21, #24]          // argv[3]
    adrp    x1, str_flag_lib@PAGE
    add     x1, x1, str_flag_lib@PAGEOFF
    bl      str_eq
    cbz     x0, .Ldc_load
    adrp    x9, lib_mode_flag@PAGE
    add     x9, x9, lib_mode_flag@PAGEOFF
    mov     w10, #1
    strb    w10, [x9]
.Ldc_load:
    mov     x0, x24
    bl      load_input_arg
    cmp     x0, #0
    b.lt    .Lerr_open
    mov     x23, x0
    mov     x1, x0
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    mov     x2, #0
    bl      cmd_check_exec
    cbz     x0, .Ldo_compile_ok
    mov     x2, x1
    mov     x0, #2
    adrp    x1, out_buf@PAGE
    add     x1, x1, out_buf@PAGEOFF
    mov     x16, #4
    svc     #0x80
    mov     x0, #1
    b       sys_exit
.Ldo_compile_ok:
    mov     x1, x23
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    bl      cmd_compile_exec
    cmp     x0, #0
    b.lt    .Lerr_syntax
    bl      flush_out
    mov     x0, #0
    b       sys_exit

.Ldo_llvm:
    adrp    x9, lib_mode_flag@PAGE
    add     x9, x9, lib_mode_flag@PAGEOFF
    strb    wzr, [x9]
    mov     x24, #2
    cmp     x20, #3
    b.lt    .Ldl_load
    ldr     x0, [x21, #16]
    adrp    x1, str_flag_lib@PAGE
    add     x1, x1, str_flag_lib@PAGEOFF
    bl      str_eq
    cbz     x0, .Ldl_chk_arg3
    adrp    x9, lib_mode_flag@PAGE
    add     x9, x9, lib_mode_flag@PAGEOFF
    mov     w10, #1
    strb    w10, [x9]
    mov     x24, #3
    b       .Ldl_load
.Ldl_chk_arg3:
    cmp     x20, #4
    b.lt    .Ldl_load
    ldr     x0, [x21, #24]
    adrp    x1, str_flag_lib@PAGE
    add     x1, x1, str_flag_lib@PAGEOFF
    bl      str_eq
    cbz     x0, .Ldl_load
    adrp    x9, lib_mode_flag@PAGE
    add     x9, x9, lib_mode_flag@PAGEOFF
    mov     w10, #1
    strb    w10, [x9]
.Ldl_load:
    mov     x0, x24
    bl      load_input_arg
    cmp     x0, #0
    b.lt    .Lerr_open
    mov     x23, x0
    mov     x1, x0
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    mov     x2, #0
    bl      cmd_check_exec
    cbz     x0, .Ldo_llvm_ok
    mov     x2, x1
    mov     x0, #2
    adrp    x1, out_buf@PAGE
    add     x1, x1, out_buf@PAGEOFF
    mov     x16, #4
    svc     #0x80
    mov     x0, #1
    b       sys_exit
.Ldo_llvm_ok:
    mov     x1, x23
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    bl      cmd_llvm_exec
    cmp     x0, #0
    b.lt    .Lerr_syntax
    bl      flush_out
    mov     x0, #0
    b       sys_exit

.Ldo_test:
    mov     x0, #2
    bl      load_input_arg
    cmp     x0, #0
    b.lt    .Lerr_open
    mov     x1, x0
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    bl      cmd_test_exec
    mov     x22, x0
    mov     x0, x1
    bl      flush_out
    mov     x0, x22
    b       sys_exit

// ============================================================
// dit show <id> [file.dt] — print single definition f<id>
// ============================================================
.Ldo_show:
    cmp     x20, #3
    b.lt    .Lusage
    ldr     x19, [x21, #16]         // argv[2] = "<id>"
    ldrb    w22, [x19]
    sub     w22, w22, #'0'
    cmp     w22, #9
    b.hi    .Lerr_syntax
    mov     x0, #3                  // file arg index
    bl      load_input_arg
    cmp     x0, #0
    b.lt    .Lerr_open
    mov     x1, x0
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    mov     x2, x22
    bl      cmd_show_exec
    cmp     x0, #0
    b.lt    .Lerr_syntax
    bl      flush_out
    mov     x0, #0
    b       sys_exit

.Ldo_guide:
    mov     x0, #STDOUT
    adrp    x1, msg_guide@PAGE
    add     x1, x1, msg_guide@PAGEOFF
    mov     x2, #msg_guide_len
    bl      sys_write
    mov     x0, #0
    b       sys_exit

.Ldo_compact:
    mov     x0, #2
    bl      load_input_arg
    cmp     x0, #0
    b.lt    .Lerr_open
    mov     x1, x0
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    bl      cmd_compact_exec
    cmp     x0, #0
    b.lt    .Lerr_syntax
    bl      flush_out
    mov     x0, #0
    b       sys_exit

.Ldo_expand:
    mov     x0, #2
    bl      load_input_arg
    cmp     x0, #0
    b.lt    .Lerr_open
    mov     x1, x0
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    bl      cmd_expand_exec
    cmp     x0, #0
    b.lt    .Lerr_syntax
    bl      flush_out
    mov     x0, #0
    b       sys_exit

load_input_arg:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    adrp    x1, in_buf@PAGE
    add     x1, x1, in_buf@PAGEOFF
    mov     x2, #IN_CAP
    cmp     x20, x0
    b.le    .Llia_stdin
    ldr     x0, [x21, x0, lsl #3]
    bl      read_file
    b       .Llia_resolve
.Llia_stdin:
    mov     x0, #STDIN
    bl      read_all_fd
.Llia_resolve:
    cmp     x0, #0
    b.lt    .Llia_ret
    // Run resolve_imports up to 8 passes for transitive/recursive imports
    stp     x19, x20, [sp, #-16]!
    mov     x19, #8
    adrp    x2, imp_seen_cnt@PAGE
    add     x2, x2, imp_seen_cnt@PAGEOFF
    str     xzr, [x2]
.Llia_imp_loop:
    cbz     x19, .Llia_imp_done
    adrp    x2, imp_changed@PAGE
    add     x2, x2, imp_changed@PAGEOFF
    strb    wzr, [x2]
    bl      resolve_imports
    cmp     x0, #0
    b.lt    .Llia_imp_done
    adrp    x2, imp_changed@PAGE
    add     x2, x2, imp_changed@PAGEOFF
    ldrb    w2, [x2]
    cbz     w2, .Llia_imp_done
    sub     x19, x19, #1
    b       .Llia_imp_loop
.Llia_imp_done:
    ldp     x19, x20, [sp], #16
.Llia_ret:
    ldp     x29, x30, [sp], #16
    ret

// resolve_imports(x0 = in_len) -> x0 = new in_len (or -1 on missing module)
// Expands lines of the form `u <path.dt>` in in_buf by splicing `f...` lines
// from each imported file into in_buf (single level, zero bloat).
resolve_imports:
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]
    stp     x25, x26, [sp, #64]
    stp     x27, x28, [sp, #80]

    // Quick scan: if no line starts with "u ", return unchanged immediately
    adrp    x19, in_buf@PAGE
    add     x19, x19, in_buf@PAGEOFF
    add     x20, x19, x0
    mov     x22, x0                 // orig len
    mov     w2, #1                  // at_bol = 1
.Limp_chk:
    cmp     x19, x20
    b.ge    .Limp_noop
    ldrb    w3, [x19], #1
    cbz     w2, .Limp_chk_nl
    cmp     w3, #'u'
    b.ne    .Limp_chk_nl
    cmp     x19, x20
    b.ge    .Limp_noop
    ldrb    w4, [x19]
    cmp     w4, #' '
    b.eq    .Limp_do_expand
.Limp_chk_nl:
    cmp     w3, #'\n'
    cset    w2, eq
    b       .Limp_chk

.Limp_noop:
    mov     x0, x22
    b       .Limp_ret

.Limp_do_expand:
    // Copy original in_buf -> exp_buf first
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    adrp    x1, exp_buf@PAGE
    add     x1, x1, exp_buf@PAGEOFF
    mov     x2, x22
.Limp_cpy:
    cbz     x2, .Limp_cpy_done
    ldrb    w3, [x0], #1
    strb    w3, [x1], #1
    sub     x2, x2, #1
    b       .Limp_cpy
.Limp_cpy_done:
    adrp    x19, exp_buf@PAGE
    add     x19, x19, exp_buf@PAGEOFF
    add     x20, x19, x22           // end of copy
    adrp    x21, in_buf@PAGE
    add     x21, x21, in_buf@PAGEOFF // dst in_buf
    adrp    x25, imp_seen_cnt@PAGE
    add     x25, x25, imp_seen_cnt@PAGEOFF
    ldr     x25, [x25]              // persistent seen_count across passes
    adrp    x26, param_names@PAGE
    add     x26, x26, param_names@PAGEOFF // reuse 10*64B slot table

.Limp_line:
    cmp     x19, x20
    b.ge    .Limp_done
    ldrb    w0, [x19]
    cmp     w0, #'u'
    b.ne    .Limp_copy_line
    add     x2, x19, #1
    cmp     x2, x20
    b.ge    .Limp_copy_line
    ldrb    w0, [x2]
    cmp     w0, #' '
    b.ne    .Limp_copy_line

    // Found `u <path>` — read path into tmp_ident (up to 62 bytes)
    add     x19, x19, #2
    bl      skip_hspace
    adrp    x23, tmp_ident@PAGE
    add     x23, x23, tmp_ident@PAGEOFF
    mov     x24, #0
.Limp_path:
    cmp     x19, x20
    b.ge    .Limp_path_done
    ldrb    w0, [x19], #1
    cmp     w0, #'\n'
    b.eq    .Limp_path_done
    cmp     w0, #'\r'
    b.eq    .Limp_path
    cmp     w0, #' '
    b.eq    .Limp_path_skip
    cmp     x24, #62
    b.ge    .Limp_path
    strb    w0, [x23, x24]
    add     x24, x24, #1
    b       .Limp_path
.Limp_path_skip:
    // Optional namespace offset: `u <path.dt> +<offset>`
    bl      skip_hspace
    mov     w28, #0                 // default offset = 0
    cmp     x19, x20
    b.ge    .Limp_path_done
    ldrb    w0, [x19]
    cmp     w0, #'+'
    b.ne    .Limp_path_eol
    add     x19, x19, #1
    bl      parse_i32_dec
    mov     w28, w0
.Limp_path_eol:
    bl      skip_to_eol
    b       .Limp_path_save
.Limp_path_done:
    mov     w28, #0
.Limp_path_save:
    strb    wzr, [x23, x24]
    // Save module offset in imp_mod_off
    adrp    x0, imp_mod_off@PAGE
    add     x0, x0, imp_mod_off@PAGEOFF
    str     w28, [x0]

    // Deduplicate across recursive passes using imp_seen_cnt + imp_seen_buf
    mov     x27, #0
.Limp_dedup:
    cmp     x27, x25
    b.ge    .Limp_add_seen
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    lsl     x28, x27, #6
    add     x1, x26, x28
    bl      str_eq
    cbnz    x0, .Limp_line          // already imported — skip!
    add     x27, x27, #1
    b       .Limp_dedup
.Limp_add_seen:
    cmp     x25, #10
    b.ge    .Limp_load_mod
    lsl     x28, x25, #6
    add     x1, x26, x28
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
.Limp_cp_seen:
    ldrb    w2, [x0], #1
    strb    w2, [x1], #1
    cbnz    w2, .Limp_cp_seen
    add     x25, x25, #1
    // Signal another pass may be needed for transitive `u ...` lines
    adrp    x0, imp_changed@PAGE
    add     x0, x0, imp_changed@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
.Limp_load_mod:

    // Read module file into mod_buf
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, mod_buf@PAGE
    add     x1, x1, mod_buf@PAGEOFF
    mov     x2, #MAP_CAP
    bl      read_file
    cmp     x0, #0
    b.lt    .Limp_err

    // Splice `f...` and `u...` lines from mod_buf into in_buf (for recursive imports)
    adrp    x23, mod_buf@PAGE
    add     x23, x23, mod_buf@PAGEOFF
    add     x24, x23, x0
.Limp_mod_line:
    cmp     x23, x24
    b.ge    .Limp_line
    ldrb    w0, [x23]
    cmp     w0, #'f'
    b.eq    .Limp_mod_cp
    cmp     w0, #'u'
    b.ne    .Limp_mod_skip
.Limp_mod_cp:
    // If offset == 0, copy verbatim; if offset > 0, remap f<id> and c<id>
    adrp    x2, imp_mod_off@PAGE
    add     x2, x2, imp_mod_off@PAGEOFF
    ldr     w2, [x2]
    cbz     w2, .Limp_mod_cp_raw

    // Remap line starting with 'f': parse id, emit 'f' + (id + off), then copy rest remapping c<id>
    ldrb    w0, [x23]
    cmp     w0, #'f'
    b.ne    .Limp_mod_cp_raw
    strb    w0, [x21], #1
    add     x23, x23, #1
    // parse decimal id at x23..x24
    mov     w3, #0
.Limp_pid:
    cmp     x23, x24
    b.ge    .Limp_pid_done
    ldrb    w4, [x23]
    sub     w5, w4, #'0'
    cmp     w5, #9
    b.hi    .Limp_pid_done
    mov     w6, #10
    mul     w3, w3, w6
    add     w3, w3, w5
    add     x23, x23, #1
    b       .Limp_pid
.Limp_pid_done:
    add     w0, w3, w2
    // emit decimal w0 to [x21++]
    stp     x2, xzr, [sp, #-16]!
    mov     x0, x0
    bl      emit_i32_dec
    ldp     x2, xzr, [sp], #16
.Limp_mod_body:
    cmp     x23, x24
    b.ge    .Limp_mod_nl
    ldrb    w0, [x23], #1
    cmp     w0, #'\n'
    b.eq    .Limp_mod_body_nl
    cmp     w0, #'c'
    b.ne    .Limp_mod_bemit
    // Remap c<id> -> c<id + offset>
    strb    w0, [x21], #1
    mov     w3, #0
.Limp_cid:
    cmp     x23, x24
    b.ge    .Limp_cid_done
    ldrb    w4, [x23]
    sub     w5, w4, #'0'
    cmp     w5, #9
    b.hi    .Limp_cid_done
    mov     w6, #10
    mul     w3, w3, w6
    add     w3, w3, w5
    add     x23, x23, #1
    b       .Limp_cid
.Limp_cid_done:
    add     w0, w3, w2
    stp     x2, xzr, [sp, #-16]!
    bl      emit_i32_dec
    ldp     x2, xzr, [sp], #16
    b       .Limp_mod_body
.Limp_mod_bemit:
    strb    w0, [x21], #1
    b       .Limp_mod_body
.Limp_mod_body_nl:
    strb    w0, [x21], #1
    b       .Limp_mod_line

.Limp_mod_cp_raw:
    cmp     x23, x24
    b.ge    .Limp_mod_nl
    ldrb    w0, [x23], #1
    strb    w0, [x21], #1
    cmp     w0, #'\n'
    b.ne    .Limp_mod_cp_raw
    b       .Limp_mod_line
.Limp_mod_nl:
    mov     w0, #'\n'
    strb    w0, [x21], #1
    b       .Limp_line
.Limp_mod_skip:
    cmp     x23, x24
    b.ge    .Limp_line
    ldrb    w0, [x23], #1
    cmp     w0, #'\n'
    b.ne    .Limp_mod_skip
    b       .Limp_mod_line

.Limp_copy_line:
    cmp     x19, x20
    b.ge    .Limp_done
    ldrb    w0, [x19], #1
    strb    w0, [x21], #1
    cmp     w0, #'\n'
    b.ne    .Limp_copy_line
    b       .Limp_line

.Limp_done:
    adrp    x0, imp_seen_cnt@PAGE
    add     x0, x0, imp_seen_cnt@PAGEOFF
    str     x25, [x0]
    adrp    x0, in_buf@PAGE
    add     x0, x0, in_buf@PAGEOFF
    sub     x0, x21, x0
    b       .Limp_ret
.Limp_err:
    mov     x0, #-1
.Limp_ret:
    ldp     x27, x28, [sp, #80]
    ldp     x25, x26, [sp, #64]
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret

flush_out:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    mov     x2, x0
    mov     x0, #STDOUT
    adrp    x1, out_buf@PAGE
    add     x1, x1, out_buf@PAGEOFF
    bl      sys_write
    ldp     x29, x30, [sp], #16
    ret

.Lerr_open:
    mov     x0, #STDERR
    adrp    x1, msg_err_open@PAGE
    add     x1, x1, msg_err_open@PAGEOFF
    mov     x2, #msg_err_open_len
    bl      sys_write
    mov     x0, #1
    b       sys_exit

.Lerr_syntax:
    mov     x0, #STDERR
    adrp    x1, msg_err_syntax@PAGE
    add     x1, x1, msg_err_syntax@PAGEOFF
    mov     x2, #msg_err_syntax_len
    bl      sys_write
    mov     x0, #1
    b       sys_exit

// ============================================================
// cmd_compact_exec: canonical .dt -> ultra-compact (v0.6)
//   f0 ii>?i +?01   -> 2?+?01
//   f1 ii>i +01     -> 2+01
//   f2 ii>b =01     -> 2b=01
//   f0 ii>i ~<0#1 1 -> 2~<0#1 1
// ============================================================
cmd_compact_exec:
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]

    mov     x19, x0
    add     x20, x0, x1
    adrp    x21, out_buf@PAGE
    add     x21, x21, out_buf@PAGEOFF

.Lcp_loop:
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lcp_done
    ldrb    w0, [x19]
    cmp     w0, #'t'
    b.eq    .Lcp_skip_line
    cmp     w0, #'#'
    b.eq    .Lcp_skip_line
    cmp     w0, #'f'
    b.ne    .Lcp_err

    // Skip 'f<id> '
    add     x19, x19, #2
    bl      skip_hspace

    // Check if signature is all-'i' params followed by '>' and (i | ?i | !i | b) and ' '
    mov     x22, x19                // sig_start
    mov     x23, #0                 // param count
    mov     w24, #1                 // all_i = true
.Lcp_scan_p:
    cmp     x19, x20
    b.ge    .Lcp_err
    ldrb    w0, [x19], #1
    cmp     w0, #'>'
    b.eq    .Lcp_scan_r
    cmp     w0, #'i'
    b.eq    .Lcp_p_i
    mov     w24, #0
.Lcp_p_i:
    add     x23, x23, #1
    b       .Lcp_scan_p

.Lcp_scan_r:
    cbz     w24, .Lcp_raw_sig
    cmp     x23, #9
    b.hi    .Lcp_raw_sig
    // Peek ret type
    cmp     x19, x20
    b.ge    .Lcp_err
    ldrb    w0, [x19]
    cmp     w0, #'i'
    b.eq    .Lcp_r_i
    cmp     w0, #'b'
    b.eq    .Lcp_r_b
    cmp     w0, #'?'
    b.eq    .Lcp_r_opt
    cmp     w0, #'!'
    b.eq    .Lcp_r_res
    b       .Lcp_raw_sig
.Lcp_r_i:
    add     x2, x19, #1
    cmp     x2, x20
    b.ge    .Lcp_raw_sig
    ldrb    w3, [x2]
    cmp     w3, #' '
    b.ne    .Lcp_raw_sig
    add     w0, w23, #'0'
    strb    w0, [x21], #1
    mov     x19, x2
    b       .Lcp_body
.Lcp_r_b:
    add     x2, x19, #1
    cmp     x2, x20
    b.ge    .Lcp_raw_sig
    ldrb    w3, [x2]
    cmp     w3, #' '
    b.ne    .Lcp_raw_sig
    add     w0, w23, #'0'
    strb    w0, [x21], #1
    mov     w0, #'b'
    strb    w0, [x21], #1
    mov     x19, x2
    b       .Lcp_body
.Lcp_r_opt:
    add     x2, x19, #2
    cmp     x2, x20
    b.ge    .Lcp_raw_sig
    ldrb    w3, [x19, #1]
    cmp     w3, #'i'
    b.ne    .Lcp_raw_sig
    ldrb    w3, [x2]
    cmp     w3, #' '
    b.ne    .Lcp_raw_sig
    add     w0, w23, #'0'
    strb    w0, [x21], #1
    mov     w0, #'?'
    strb    w0, [x21], #1
    mov     x19, x2
    b       .Lcp_body
.Lcp_r_res:
    add     x2, x19, #2
    cmp     x2, x20
    b.ge    .Lcp_raw_sig
    ldrb    w3, [x19, #1]
    cmp     w3, #'i'
    b.ne    .Lcp_raw_sig
    ldrb    w3, [x2]
    cmp     w3, #' '
    b.ne    .Lcp_raw_sig
    add     w0, w23, #'0'
    strb    w0, [x21], #1
    mov     w0, #'!'
    strb    w0, [x21], #1
    mov     x19, x2
    b       .Lcp_body

.Lcp_raw_sig:
    mov     x19, x22
.Lcp_rs_loop:
    cmp     x19, x20
    b.ge    .Lcp_err
    ldrb    w0, [x19], #1
    strb    w0, [x21], #1
    cmp     w0, #' '
    b.ne    .Lcp_rs_loop

.Lcp_body:
    bl      skip_hspace
    // Copy expression stripping spaces, except after #<digits> when next char is digit/'-'
    mov     w24, #0                 // in_lit = 0
.Lcp_b_loop:
    cmp     x19, x20
    b.ge    .Lcp_eol
    ldrb    w0, [x19], #1
    cmp     w0, #'\n'
    b.eq    .Lcp_eol
    cmp     w0, #'\r'
    b.eq    .Lcp_b_loop
    cmp     w0, #'#'
    b.ne    .Lcp_b_not_hash
    mov     w24, #1
    strb    w0, [x21], #1
    b       .Lcp_b_loop
.Lcp_b_not_hash:
    cmp     w0, #' '
    b.eq    .Lcp_b_space
    // Track if still inside literal digits
    cbz     w24, .Lcp_b_emit
    sub     w2, w0, #'0'
    cmp     w2, #9
    b.ls    .Lcp_b_emit
    cmp     w0, #'-'
    b.eq    .Lcp_b_emit
    mov     w24, #0
.Lcp_b_emit:
    strb    w0, [x21], #1
    b       .Lcp_b_loop
.Lcp_b_space:
    cbz     w24, .Lcp_b_loop
    // Peek next non-space char
    mov     x2, x19
.Lcp_b_peek:
    cmp     x2, x20
    b.ge    .Lcp_eol
    ldrb    w3, [x2]
    cmp     w3, #' '
    b.ne    .Lcp_b_pk_done
    add     x2, x2, #1
    b       .Lcp_b_peek
.Lcp_b_pk_done:
    mov     w24, #0
    sub     w4, w3, #'0'
    cmp     w4, #9
    b.ls    .Lcp_b_keep_sp
    cmp     w3, #'-'
    b.ne    .Lcp_b_loop
.Lcp_b_keep_sp:
    mov     w0, #' '
    strb    w0, [x21], #1
    b       .Lcp_b_loop

.Lcp_eol:
    mov     w0, #'\n'
    strb    w0, [x21], #1
    b       .Lcp_loop
.Lcp_skip_line:
    bl      skip_to_eol
    b       .Lcp_loop
.Lcp_done:
    adrp    x0, out_buf@PAGE
    add     x0, x0, out_buf@PAGEOFF
    sub     x0, x21, x0
    b       .Lcp_ret
.Lcp_err:
    mov     x0, #-1
.Lcp_ret:
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #64
    ret

// ============================================================
// cmd_expand_exec: ultra-compact (v0.6) -> canonical .dt
//   2?+?01  -> f0 ii>?i +?01
//   2+01    -> f1 ii>i +01
//   2b=01   -> f2 ii>b =01
// ============================================================
cmd_expand_exec:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]

    mov     x19, x0
    add     x20, x0, x1
    adrp    x21, out_buf@PAGE
    add     x21, x21, out_buf@PAGEOFF
    mov     x22, #0                 // fn_id

.Lex_loop:
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lex_done

    // Emit "f<id> "
    mov     w0, #'f'
    strb    w0, [x21], #1
    add     w0, w22, #'0'
    strb    w0, [x21], #1
    mov     w0, #' '
    strb    w0, [x21], #1

    ldrb    w0, [x19]
    sub     w1, w0, #'0'
    cmp     w1, #9
    b.hi    .Lex_raw_sig

    // Shorthand: <arity>[?|!|b]<expr>
    add     x19, x19, #1
.Lex_emit_i:
    cbz     w1, .Lex_emit_gt
    mov     w0, #'i'
    strb    w0, [x21], #1
    sub     w1, w1, #1
    b       .Lex_emit_i
.Lex_emit_gt:
    mov     w0, #'>'
    strb    w0, [x21], #1
    cmp     x19, x20
    b.ge    .Lex_err
    ldrb    w0, [x19]
    cmp     w0, #'?'
    b.eq    .Lex_r_opt
    cmp     w0, #'!'
    b.eq    .Lex_r_res
    cmp     w0, #'b'
    b.eq    .Lex_r_b
    mov     w0, #'i'
    strb    w0, [x21], #1
    mov     w0, #' '
    strb    w0, [x21], #1
    b       .Lex_copy_body
.Lex_r_opt:
    add     x19, x19, #1
    mov     w0, #'?'
    strb    w0, [x21], #1
    mov     w0, #'i'
    strb    w0, [x21], #1
    mov     w0, #' '
    strb    w0, [x21], #1
    b       .Lex_copy_body
.Lex_r_res:
    add     x19, x19, #1
    mov     w0, #'!'
    strb    w0, [x21], #1
    mov     w0, #'i'
    strb    w0, [x21], #1
    mov     w0, #' '
    strb    w0, [x21], #1
    b       .Lex_copy_body
.Lex_r_b:
    add     x19, x19, #1
    mov     w0, #'b'
    strb    w0, [x21], #1
    mov     w0, #' '
    strb    w0, [x21], #1
    b       .Lex_copy_body

.Lex_raw_sig:
.Lex_rs_loop:
    cmp     x19, x20
    b.ge    .Lex_err
    ldrb    w0, [x19], #1
    strb    w0, [x21], #1
    cmp     w0, #' '
    b.ne    .Lex_rs_loop

.Lex_copy_body:
    cmp     x19, x20
    b.ge    .Lex_eol
    ldrb    w0, [x19], #1
    cmp     w0, #'\n'
    b.eq    .Lex_eol
    cmp     w0, #'\r'
    b.eq    .Lex_copy_body
    strb    w0, [x21], #1
    b       .Lex_copy_body
.Lex_eol:
    mov     w0, #'\n'
    strb    w0, [x21], #1
    add     x22, x22, #1
    b       .Lex_loop
.Lex_done:
    adrp    x0, out_buf@PAGE
    add     x0, x0, out_buf@PAGEOFF
    sub     x0, x21, x0
    b       .Lex_ret
.Lex_err:
    mov     x0, #-1
.Lex_ret:
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret

// ============================================================
// cmd_show_exec(x0=in_ptr, x1=in_len, x2=target_id) -> x0 = out_len or -1
// ============================================================
cmd_show_exec:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]

    mov     x19, x0
    add     x20, x0, x1
    adrp    x21, out_buf@PAGE
    add     x21, x21, out_buf@PAGEOFF
    add     w22, w2, #'0'

.Lshw_loop:
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lshw_nf
    ldrb    w0, [x19]
    cmp     w0, #'f'
    b.ne    .Lshw_skip
    add     x2, x19, #1
    cmp     x2, x20
    b.ge    .Lshw_nf
    ldrb    w0, [x2]
    cmp     w0, w22
    b.ne    .Lshw_skip
.Lshw_copy:
    cmp     x19, x20
    b.ge    .Lshw_done
    ldrb    w0, [x19], #1
    strb    w0, [x21], #1
    cmp     w0, #'\n'
    b.ne    .Lshw_copy
.Lshw_done:
    adrp    x0, out_buf@PAGE
    add     x0, x0, out_buf@PAGEOFF
    sub     x0, x21, x0
    b       .Lshw_ret
.Lshw_skip:
    bl      skip_to_eol
    b       .Lshw_loop
.Lshw_nf:
    mov     x0, #-1
.Lshw_ret:
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret

// ============================================================
// cmd_map_exec
// ============================================================
cmd_map_exec:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]

    mov     x19, x0
    add     x20, x0, x1
    adrp    x21, out_buf@PAGE
    add     x21, x21, out_buf@PAGEOFF

.Lmp_loop:
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lmp_done
    ldrb    w0, [x19]
    cmp     w0, #'t'
    b.eq    .Lmp_skip_line
    cmp     w0, #'#'
    b.eq    .Lmp_skip_line
    cmp     w0, #'f'
    b.ne    .Lmp_err

    mov     x22, #0
.Lmp_copy:
    cmp     x19, x20
    b.ge    .Lmp_eol
    ldrb    w0, [x19], #1
    cmp     w0, #'\n'
    b.eq    .Lmp_eol
    cmp     w0, #'\r'
    b.eq    .Lmp_copy
    cmp     w0, #' '
    b.ne    .Lmp_emit
    add     x22, x22, #1
    cmp     x22, #2
    b.ge    .Lmp_eol_skip
.Lmp_emit:
    strb    w0, [x21], #1
    b       .Lmp_copy
.Lmp_eol_skip:
    bl      skip_to_eol
.Lmp_eol:
    mov     w0, #'\n'
    strb    w0, [x21], #1
    b       .Lmp_loop
.Lmp_skip_line:
    bl      skip_to_eol
    b       .Lmp_loop
.Lmp_done:
    adrp    x0, out_buf@PAGE
    add     x0, x0, out_buf@PAGEOFF
    sub     x0, x21, x0
    b       .Lmp_ret
.Lmp_err:
    mov     x0, #-1
.Lmp_ret:
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret

// scan_fn_arities(x0=in_ptr, x1=in_len): populates fn_arity[0..63] (default 2)
scan_fn_arities:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]

    // Initialize fn_arity[0..63] = 2 (safe default)
    adrp    x21, fn_arity@PAGE
    add     x21, x21, fn_arity@PAGEOFF
    mov     w2, #2
    mov     x3, #0
.Lsfa_init:
    cmp     x3, #64
    b.ge    .Lsfa_scan
    strb    w2, [x21, x3]
    add     x3, x3, #1
    b       .Lsfa_init

.Lsfa_scan:
    mov     x19, x0
    add     x20, x0, x1
.Lsfa_loop:
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lsfa_done
    ldrb    w0, [x19]
    cmp     w0, #'f'
    b.ne    .Lsfa_skip
    add     x19, x19, #1
    bl      parse_i32_dec
    mov     w22, w0                 // fn_id
    cmp     w22, #63
    b.hi    .Lsfa_skip
    bl      skip_hspace
    mov     w2, #0                  // arity count
.Lsfa_p:
    cmp     x19, x20
    b.ge    .Lsfa_done
    ldrb    w0, [x19], #1
    cmp     w0, #'>'
    b.eq    .Lsfa_save
    cmp     w0, #' '
    b.eq    .Lsfa_skip
    cmp     w0, #'?'
    b.eq    .Lsfa_p
    cmp     w0, #'!'
    b.eq    .Lsfa_p
    add     w2, w2, #1
    b       .Lsfa_p
.Lsfa_save:
    strb    w2, [x21, x22]
.Lsfa_skip:
    bl      skip_to_eol
    b       .Lsfa_loop
.Lsfa_done:
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret

// ============================================================
// cmd_check_exec (v0.4 recursive prefix expr type checker)
// ============================================================
cmd_check_exec:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]
    stp     x25, x26, [sp, #64]

    mov     x19, x0
    add     x20, x0, x1
    adrp    x21, out_buf@PAGE
    add     x21, x21, out_buf@PAGEOFF
    mov     x22, x2
    mov     x23, #0
    mov     x24, #0

    // Save input start pointer for line-number calculation on error
    adrp    x2, err_in_start@PAGE
    add     x2, x2, err_in_start@PAGEOFF
    str     x0, [x2]

    bl      clear_fn_tables
    mov     x0, x19
    sub     x1, x20, x19
    bl      scan_fn_arities

.Lck_loop:
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lck_ok
    ldrb    w0, [x19]
    cmp     w0, #'t'
    b.eq    .Lck_skip_line
    cmp     w0, #'#'
    b.eq    .Lck_skip_line
    cmp     w0, #'f'
    b.ne    .Lck_err_syntax

    add     x19, x19, #1
    cmp     x19, x20
    b.ge    .Lck_err_syntax
    bl      parse_i32_dec
    mov     w24, w0
    cmp     w24, #63
    b.hi    .Lck_err_syntax

    adrp    x2, fn_exists@PAGE
    add     x2, x2, fn_exists@PAGEOFF
    ldrb    w3, [x2, x24]
    cbnz    w3, .Lck_err_dup
    mov     w3, #1
    strb    w3, [x2, x24]

    bl      skip_hspace

    mov     x25, #0                 // nparams
    adrp    x26, cur_ptypes@PAGE
    add     x26, x26, cur_ptypes@PAGEOFF
    // Reset ownership move table slot_moved[0..9] = 0 for this function
    adrp    x2, slot_moved@PAGE
    add     x2, x2, slot_moved@PAGEOFF
    str     xzr, [x2]
    strh    wzr, [x2, #8]
.Lck_param:
    cmp     x19, x20
    b.ge    .Lck_err_syntax
    ldrb    w0, [x19]
    cmp     w0, #'>'
    b.eq    .Lck_param_done
    cmp     w0, #'?'
    b.eq    .Lck_p_wrap
    cmp     w0, #'!'
    b.ne    .Lck_p_base
.Lck_p_wrap:
    add     x19, x19, #1
    cmp     x19, x20
    b.ge    .Lck_err_syntax
    ldrb    w0, [x19]
.Lck_p_base:
    bl      is_base_type
    cbz     w0, .Lck_err_type
    ldrb    w0, [x19], #1
    cmp     x25, #10
    b.ge    .Lck_err_syntax
    strb    w0, [x26, x25]
    add     x25, x25, #1
    b       .Lck_param

.Lck_param_done:
    add     x19, x19, #1

    mov     w4, #0                  // ret_wrap
    cmp     x19, x20
    b.ge    .Lck_err_type
    ldrb    w0, [x19]
    cmp     w0, #'?'
    b.eq    .Lck_ret_wrap
    cmp     w0, #'!'
    b.ne    .Lck_ret_base
.Lck_ret_wrap:
    mov     w4, w0
    add     x19, x19, #1
.Lck_ret_base:
    cmp     x19, x20
    b.ge    .Lck_err_type
    ldrb    w5, [x19], #1           // ret_base
    mov     w0, w5
    bl      is_base_type
    cbz     w0, .Lck_err_type

    // Optional @effects (has_io, has_fs, has_time)
    adrp    x2, err_has_io@PAGE
    add     x2, x2, err_has_io@PAGEOFF
    strb    wzr, [x2]
    adrp    x2, err_has_fs@PAGE
    add     x2, x2, err_has_fs@PAGEOFF
    strb    wzr, [x2]
    adrp    x2, err_has_time@PAGE
    add     x2, x2, err_has_time@PAGEOFF
    strb    wzr, [x2]
    adrp    x2, err_has_net@PAGE
    add     x2, x2, err_has_net@PAGEOFF
    strb    wzr, [x2]
    cmp     x19, x20
    b.ge    .Lck_err_syntax
    ldrb    w0, [x19]
    cmp     w0, #'@'
    b.ne    .Lck_after_eff
    add     x19, x19, #1
.Lck_eff_loop:
    cmp     x19, x20
    b.ge    .Lck_after_eff
    ldrb    w0, [x19]
    cmp     w0, #' '
    b.eq    .Lck_after_eff
    cmp     w0, #'\t'
    b.eq    .Lck_after_eff
    cmp     w0, #'\n'
    b.eq    .Lck_after_eff
    cmp     w0, #'i'
    b.eq    .Lck_eff_io
    cmp     w0, #'f'
    b.eq    .Lck_eff_fs
    cmp     w0, #'t'
    b.eq    .Lck_eff_time
    cmp     w0, #'n'
    b.eq    .Lck_eff_net
    cmp     w0, #'m'
    b.eq    .Lck_eff_ok
    b       .Lck_err_eff
.Lck_eff_net:
    adrp    x2, err_has_net@PAGE
    add     x2, x2, err_has_net@PAGEOFF
    mov     w3, #1
    strb    w3, [x2]
    b       .Lck_eff_ok
.Lck_eff_time:
    adrp    x2, err_has_time@PAGE
    add     x2, x2, err_has_time@PAGEOFF
    mov     w3, #1
    strb    w3, [x2]
    b       .Lck_eff_ok
.Lck_eff_fs:
    adrp    x2, err_has_fs@PAGE
    add     x2, x2, err_has_fs@PAGEOFF
    mov     w3, #1
    strb    w3, [x2]
    b       .Lck_eff_ok
.Lck_eff_io:
    adrp    x2, err_has_io@PAGE
    add     x2, x2, err_has_io@PAGEOFF
    mov     w3, #1
    strb    w3, [x2]
.Lck_eff_ok:
    add     x19, x19, #1
    b       .Lck_eff_loop
.Lck_after_eff:
    stp     x4, x5, [sp, #-16]!
    bl      check_expr
    ldp     x4, x5, [sp], #16
    // x0 = base type (or 0 if error), x1 = wrap (0/'?'/'!'), x2 = err cstr on error
    cbz     w0, .Lck_expr_err
    // Compare inferred type (w1, w0) with declared return type (w4, w5)
    // Special case: 'c' (call) returns w0='*' wildcard in single-pass check
    cmp     w0, #'*'
    b.eq    .Lck_fn_ok
    cmp     w1, w4
    b.ne    .Lck_err_ret
    cmp     w0, w5
    b.ne    .Lck_err_ret

.Lck_fn_ok:
    add     x23, x23, #1
    bl      skip_to_eol
    b       .Lck_loop

.Lck_expr_err:
    mov     x3, x2
    b       .Lck_emit_err

.Lck_skip_line:
    bl      skip_to_eol
    b       .Lck_loop

.Lck_ok:
    cbnz    w22, .Lck_ok_json
    adrp    x0, str_ck_ok1@PAGE
    add     x0, x0, str_ck_ok1@PAGEOFF
    bl      emit_cstr
    mov     x0, x23
    bl      emit_i32_dec
    adrp    x0, str_ck_ok2@PAGE
    add     x0, x0, str_ck_ok2@PAGEOFF
    bl      emit_cstr
    b       .Lck_ret_ok
.Lck_ok_json:
    adrp    x0, str_ck_jok1@PAGE
    add     x0, x0, str_ck_jok1@PAGEOFF
    bl      emit_cstr
    mov     x0, x23
    bl      emit_i32_dec
    adrp    x0, str_ck_jok2@PAGE
    add     x0, x0, str_ck_jok2@PAGEOFF
    bl      emit_cstr
.Lck_ret_ok:
    adrp    x0, out_buf@PAGE
    add     x0, x0, out_buf@PAGEOFF
    sub     x1, x21, x0
    mov     x0, #0
    b       .Lck_epilogue

.Lck_err_dup:
    adrp    x3, e_dup@PAGE
    add     x3, x3, e_dup@PAGEOFF
    b       .Lck_emit_err
.Lck_err_type:
    adrp    x3, e_type@PAGE
    add     x3, x3, e_type@PAGEOFF
    b       .Lck_emit_err
.Lck_err_eff:
    adrp    x3, e_eff@PAGE
    add     x3, x3, e_eff@PAGEOFF
    b       .Lck_emit_err
.Lck_err_ret:
    adrp    x3, e_ret@PAGE
    add     x3, x3, e_ret@PAGEOFF
    b       .Lck_emit_err
.Lck_err_syntax:
    adrp    x3, e_syn@PAGE
    add     x3, x3, e_syn@PAGEOFF
.Lck_emit_err:
    // Compute 1-based line number from err_in_start..x19
    adrp    x0, err_in_start@PAGE
    add     x0, x0, err_in_start@PAGEOFF
    ldr     x0, [x0]
    mov     x4, #1                  // line = 1
.Lck_cnt_ln:
    cmp     x0, x19
    b.ge    .Lck_cnt_done
    ldrb    w5, [x0], #1
    cmp     w5, #'\n'
    b.ne    .Lck_cnt_ln
    add     x4, x4, #1
    b       .Lck_cnt_ln
.Lck_cnt_done:
    stp     x4, x3, [sp, #-16]!
    cbnz    w22, .Lck_err_json
    adrp    x0, str_ck_err1@PAGE
    add     x0, x0, str_ck_err1@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, str_ck_err_ln@PAGE
    add     x0, x0, str_ck_err_ln@PAGEOFF
    bl      emit_cstr
    ldp     x0, x3, [sp], #16
    stp     x0, x3, [sp, #-16]!
    bl      emit_i32_dec
    adrp    x0, str_ck_err2@PAGE
    add     x0, x0, str_ck_err2@PAGEOFF
    bl      emit_cstr
    ldp     x4, x0, [sp], #16
    bl      emit_cstr
    mov     w0, #'\n'
    strb    w0, [x21], #1
    b       .Lck_ret_err
.Lck_err_json:
    adrp    x0, str_ck_jerr1@PAGE
    add     x0, x0, str_ck_jerr1@PAGEOFF
    bl      emit_cstr
    ldp     x4, x0, [sp], #16
    stp     x4, x0, [sp, #-16]!
    bl      emit_cstr
    adrp    x0, str_ck_jerr2@PAGE
    add     x0, x0, str_ck_jerr2@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, str_ck_jerr_ln@PAGE
    add     x0, x0, str_ck_jerr_ln@PAGEOFF
    bl      emit_cstr
    ldp     x0, x3, [sp], #16
    bl      emit_i32_dec
    adrp    x0, str_ck_jerr3@PAGE
    add     x0, x0, str_ck_jerr3@PAGEOFF
    bl      emit_cstr
.Lck_ret_err:
    adrp    x0, out_buf@PAGE
    add     x0, x0, out_buf@PAGEOFF
    sub     x1, x21, x0
    mov     x0, #1
.Lck_epilogue:
    ldp     x25, x26, [sp, #64]
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret

// check_expr: uses x19..x20, x25 (nparams), x26 (cur_ptypes)
// Returns: x0 = base type (or '*' wildcard, or 0 err), x1 = wrap (0/'?'), x2 = err cstr
check_expr:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]     // note: we do NOT restore x19 on exit
    stp     x27, x28, [sp, #32]

    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lce_syn

    ldrb    w27, [x19], #1

    // Slot digit '0'..'9' (checks use-after-move!)
    sub     w0, w27, #'0'
    cmp     w0, #9
    b.hi    .Lce_not_slot
    cmp     w0, w25
    b.hs    .Lce_slot_oob
    adrp    x2, slot_moved@PAGE
    add     x2, x2, slot_moved@PAGEOFF
    ldrb    w3, [x2, x0]
    cbnz    w3, .Lce_use_after_move
    ldrb    w0, [x26, x0]
    mov     w1, #0
    b       .Lce_ret
.Lce_use_after_move:
    adrp    x2, e_moved@PAGE
    add     x2, x2, e_moved@PAGEOFF
    mov     w0, #0
    b       .Lce_ret

.Lce_not_slot:
    // Integer literal #<digits>
    cmp     w27, #'#'
    b.ne    .Lce_not_lit
    bl      parse_i32_dec
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_lit:
    // Print string literal: P"<text>" (enforces @i effect!)
    cmp     w27, #'P'
    b.ne    .Lce_not_print
    cmp     x19, x20
    b.ge    .Lce_syn
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lce_syn
.Lce_pstr:
    cmp     x19, x20
    b.ge    .Lce_syn
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lce_pstr_done
    cmp     w0, #'\\'
    b.ne    .Lce_pstr
    cmp     x19, x20
    b.ge    .Lce_syn
    add     x19, x19, #1
    b       .Lce_pstr
.Lce_pstr_done:
    // Enforce typed effect @i
    adrp    x0, err_has_io@PAGE
    add     x0, x0, err_has_io@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_io
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret
.Lce_no_io:
    adrp    x2, e_no_io@PAGE
    add     x2, x2, e_no_io@PAGEOFF
    mov     w0, #0
    b       .Lce_ret

.Lce_not_print:
    // Read file & print to stdout: R"<path>" (enforces @f effect!)
    cmp     w27, #'R'
    b.ne    .Lce_not_read
    cmp     x19, x20
    b.ge    .Lce_syn
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lce_syn
.Lce_rstr:
    cmp     x19, x20
    b.ge    .Lce_syn
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lce_rstr
    adrp    x0, err_has_fs@PAGE
    add     x0, x0, err_has_fs@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_fs
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret
.Lce_no_fs:
    adrp    x2, e_no_fs@PAGE
    add     x2, x2, e_no_fs@PAGEOFF
    mov     w0, #0
    b       .Lce_ret

.Lce_not_read:
    // Write file: O"<path>" "<data>" (enforces @f effect!)
    cmp     w27, #'O'
    b.ne    .Lce_not_write
    cmp     x19, x20
    b.ge    .Lce_syn
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lce_syn
.Lce_op:
    cmp     x19, x20
    b.ge    .Lce_syn
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lce_op
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lce_syn
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lce_syn
.Lce_od:
    cmp     x19, x20
    b.ge    .Lce_syn
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lce_od_done
    cmp     w0, #'\\'
    b.ne    .Lce_od
    cmp     x19, x20
    b.ge    .Lce_syn
    add     x19, x19, #1
    b       .Lce_od
.Lce_od_done:
    adrp    x0, err_has_fs@PAGE
    add     x0, x0, err_has_fs@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_fs
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_write:
    // Read stdin -> stdout filter: I (enforces @i effect!)
    cmp     w27, #'I'
    b.ne    .Lce_not_stdin
    adrp    x0, err_has_io@PAGE
    add     x0, x0, err_has_io@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_io
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_stdin:
    // Read 1 byte from stdin: q -> i (0..255 or -1 on EOF, enforces @i)
    cmp     w27, #'q'
    b.ne    .Lce_not_getb
    adrp    x0, err_has_io@PAGE
    add     x0, x0, err_has_io@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_io
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_getb:
    // Write 1 byte to stdout: w <expr> -> v (enforces @i)
    cmp     w27, #'w'
    b.ne    .Lce_not_putb
    adrp    x0, err_has_io@PAGE
    add     x0, x0, err_has_io@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_io
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_putb_ok
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
.Lce_putb_ok:
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_putb:
    // argc (i32): a
    cmp     w27, #'a'
    b.ne    .Lce_not_argc
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_argc:
    // print argv[1] + newline: A (enforces @i effect!)
    cmp     w27, #'A'
    b.ne    .Lce_not_argv
    adrp    x0, err_has_io@PAGE
    add     x0, x0, err_has_io@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_io
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_argv:
    // Array store: [ <idx> <val> -> v (bounds-checked!)
    cmp     w27, #'['
    b.ne    .Lce_not_aset
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    bl      check_expr
    cbz     w0, .Lce_ret
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_aset:
    // Array load: ] <idx> -> i (bounds-checked!)
    cmp     w27, #']'
    b.ne    .Lce_not_aget
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_aget:
    // Struct field store: :<field_digit> <base> <val> -> v (bounds-checked)
    cmp     w27, #':'
    b.ne    .Lce_not_fset
    cmp     x19, x20
    b.ge    .Lce_syn
    ldrb    w0, [x19], #1
    sub     w0, w0, #'0'
    cmp     w0, #9
    b.hi    .Lce_syn
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    bl      check_expr
    cbz     w0, .Lce_ret
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_fset:
    // Struct field load: .<field_digit> <base> -> i (bounds-checked)
    cmp     w27, #'.'
    b.ne    .Lce_not_fget
    cmp     x19, x20
    b.ge    .Lce_syn
    ldrb    w0, [x19], #1
    sub     w0, w0, #'0'
    cmp     w0, #9
    b.hi    .Lce_syn
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_fget:
    // Arena/heap allocate N i32 slots: H <count> -> i (base index in dit_mem)
    cmp     w27, #'H'
    b.ne    .Lce_not_alloc
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_alloc:
    // RAII arena scope auto-drop: k <expr> -> type(<expr>), restores dit_hp on exit
    cmp     w27, #'k'
    b.ne    .Lce_not_scope
    bl      check_expr
    b       .Lce_ret

.Lce_not_scope:
    // Native 64-bit fused mul-div: K <a> <b> <c> -> i ((i64(a)*i64(b))/i64(c))
    cmp     w27, #'K'
    b.ne    .Lce_not_muldiv
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_k_a
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
.Lce_k_a:
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_k_b
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
.Lce_k_b:
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_k_ok
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
.Lce_k_ok:
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_muldiv:
    // Vec new: V <cap> -> i (base index; [base]=cap, [base+1]=len=0, data at base+2)
    cmp     w27, #'V'
    b.ne    .Lce_not_vnew
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_vnew:
    // Vec push: ^ <vec> <val> -> v (traps exit 2 if len >= cap)
    cmp     w27, #'^'
    b.ne    .Lce_not_vpush
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    bl      check_expr
    cbz     w0, .Lce_ret
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_vpush:
    // Vec len: l <vec> -> i
    cmp     w27, #'l'
    b.ne    .Lce_not_vlen
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_vlen:
    // Dynamic Vec new: D <cap> -> i ([base]=cap, [base+1]=len=0, [base+2]=data_ptr)
    cmp     w27, #'D'
    b.ne    .Lce_not_dnew
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_dnew:
    // Dynamic Vec auto-resize push: G <dvec> <val> -> v
    cmp     w27, #'G'
    b.ne    .Lce_not_dpush
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    bl      check_expr
    cbz     w0, .Lce_ret
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_dpush:
    // Dynamic Vec bounds-checked get: g <dvec> <idx> -> i
    cmp     w27, #'g'
    b.ne    .Lce_not_dget
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_dget:
    // Tagged union / enum construct: E <tag> <payload> -> i (base index in dit_mem)
    cmp     w27, #'E'
    b.ne    .Lce_not_enew
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    bl      check_expr
    cbz     w0, .Lce_ret
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_enew:
    // Enum tag load: e <val> -> i
    cmp     w27, #'e'
    b.ne    .Lce_not_etag
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_etag:
    // Enum payload load: d <val> -> i
    cmp     w27, #'d'
    b.ne    .Lce_not_edata
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_edata:
    // Move ownership: M <slot> -> T (marks slot moved; zero runtime cost)
    cmp     w27, #'M'
    b.ne    .Lce_not_move
    cmp     x19, x20
    b.ge    .Lce_syn
    ldrb    w0, [x19], #1
    sub     w0, w0, #'0'
    cmp     w0, w25
    b.hs    .Lce_slot_oob
    adrp    x2, slot_moved@PAGE
    add     x2, x2, slot_moved@PAGEOFF
    ldrb    w3, [x2, x0]
    cbnz    w3, .Lce_use_after_move
    mov     w3, #1
    strb    w3, [x2, x0]
    ldrb    w0, [x26, x0]
    mov     w1, #0
    b       .Lce_ret

.Lce_not_move:
    // TCP socket check (enforces @n effect!): N -> i (1 if socket created, 0 err)
    cmp     w27, #'N'
    b.ne    .Lce_not_net
    adrp    x0, err_has_net@PAGE
    add     x0, x0, err_has_net@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_net
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret
.Lce_no_net:
    adrp    x2, e_no_net@PAGE
    add     x2, x2, e_no_net@PAGEOFF
    mov     w0, #0
    b       .Lce_ret

.Lce_not_net:
    // HTTP/1.1 single-shot server: Z <port> -> v (enforces @n effect!)
    cmp     w27, #'Z'
    b.ne    .Lce_not_http
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    adrp    x0, err_has_net@PAGE
    add     x0, x0, err_has_net@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_net
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_http:
    // TCP listen: B <port> -> i (enforces @n effect!)
    cmp     w27, #'B'
    b.ne    .Lce_not_tlisten
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    adrp    x0, err_has_net@PAGE
    add     x0, x0, err_has_net@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_net
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_tlisten:
    // TCP accept: Y <listen_fd> -> i (enforces @n effect!)
    cmp     w27, #'Y'
    b.ne    .Lce_not_taccept
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    adrp    x0, err_has_net@PAGE
    add     x0, x0, err_has_net@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_net
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_taccept:
    // TCP recv: r <fd> <buf_idx> <max_len> -> i (enforces @n effect!)
    cmp     w27, #'r'
    b.ne    .Lce_not_trecv
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_tr_a1
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
.Lce_tr_a1:
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_tr_a2
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
.Lce_tr_a2:
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_tr_a3
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
.Lce_tr_a3:
    adrp    x0, err_has_net@PAGE
    add     x0, x0, err_has_net@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_net
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_trecv:
    // TCP send: s <fd> <buf_idx> <len> -> i (enforces @n effect!)
    cmp     w27, #'s'
    b.ne    .Lce_not_tsend
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_ts_a1
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
.Lce_ts_a1:
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_ts_a2
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
.Lce_ts_a2:
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_ts_a3
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
.Lce_ts_a3:
    adrp    x0, err_has_net@PAGE
    add     x0, x0, err_has_net@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_net
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_tsend:
    // Close socket/fd: x <fd> -> i (enforces @n effect!)
    cmp     w27, #'x'
    b.ne    .Lce_not_tclose
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    adrp    x0, err_has_net@PAGE
    add     x0, x0, err_has_net@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_net
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_tclose:
    // Copy string literal into dit_mem: b <buf_idx> "<str>" -> i (returns byte len)
    cmp     w27, #'b'
    b.ne    .Lce_not_bstr
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_bs_ok
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
.Lce_bs_ok:
    cmp     x19, x20
    b.ge    .Lce_ret_err
    ldrb    w0, [x19]
    cmp     w0, #' '
    b.ne    .Lce_bs_q
    add     x19, x19, #1
    b       .Lce_bs_ok
.Lce_bs_q:
    cmp     x19, x20
    b.ge    .Lce_ret_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lce_ret_err
.Lce_bs_loop:
    cmp     x19, x20
    b.ge    .Lce_ret_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lce_bs_done
    cmp     w0, #'\\'
    b.ne    .Lce_bs_loop
    cmp     x19, x20
    b.ge    .Lce_ret_err
    add     x19, x19, #1
    b       .Lce_bs_loop
.Lce_bs_done:
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_bstr:
    // Pre-fork worker process: F -> i (0 in child, child_pid in parent, -1 on err; enforces @n)
    cmp     w27, #'F'
    b.ne    .Lce_not_fork
    adrp    x0, err_has_net@PAGE
    add     x0, x0, err_has_net@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_net
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_fork:
    // Darwin kqueue async event loop: o <op> <a> <b> -> i (requires @n)
    cmp     w27, #'o'
    b.ne    .Lce_not_kq
    adrp    x0, err_has_net@PAGE
    add     x0, x0, err_has_net@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_net
    mov     w28, #3
.Lce_o_args:
    cbz     w28, .Lce_o_ok
    sub     w28, w28, #1
    stp     x28, xzr, [sp, #-16]!
    bl      check_expr
    ldp     x28, xzr, [sp], #16
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_o_args
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    b       .Lce_o_args
.Lce_o_ok:
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_kq:
    // Zero-copy send string literal directly from __TEXT,__const: Q <fd> "<str>" -> i (enforces @n)
    cmp     w27, #'Q'
    b.ne    .Lce_not_qsend
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_qs_ok
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
.Lce_qs_ok:
    cmp     x19, x20
    b.ge    .Lce_ret_err
    ldrb    w0, [x19]
    cmp     w0, #' '
    b.ne    .Lce_qs_q
    add     x19, x19, #1
    b       .Lce_qs_ok
.Lce_qs_q:
    cmp     x19, x20
    b.ge    .Lce_ret_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lce_ret_err
.Lce_qs_loop:
    cmp     x19, x20
    b.ge    .Lce_ret_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lce_qs_done
    cmp     w0, #'\\'
    b.ne    .Lce_qs_loop
    cmp     x19, x20
    b.ge    .Lce_ret_err
    add     x19, x19, #1
    b       .Lce_qs_loop
.Lce_qs_done:
    adrp    x0, err_has_net@PAGE
    add     x0, x0, err_has_net@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_net
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_qsend:
    // Hardware IEEE-754 f64 op: J <op> <a> <b> <dst> -> i (4 i32 args)
    //   op 0: from_i32 (dst = (f64)a), op 1: to_i32 -> (i32)f64[a]
    //   op 2: fadd, 3: fsub, 4: fmul, 5: fdiv, 6: fsqrt(a), 7: fcmp_lt(a,b)->0|1
    cmp     w27, #'J'
    b.ne    .Lce_not_f64
    mov     w28, #4
.Lce_j_args:
    cbz     w28, .Lce_j_ok
    sub     w28, w28, #1
    stp     x28, xzr, [sp, #-16]!
    bl      check_expr
    ldp     x28, xzr, [sp], #16
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_j_args
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    b       .Lce_j_args
.Lce_j_ok:
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_f64:
    // Byte-packed u8 heap op: U <op> <base_idx> <byte_off> <val> -> i (4 i32 args)
    //   op 0: strb (dit_mem_bytes[base*4 + off] = val & 0xff)
    //   op 1: ldrb -> dit_mem_bytes[base*4 + off] (0..255)
    cmp     w27, #'U'
    b.ne    .Lce_not_u8
    mov     w28, #4
.Lce_u_args:
    cbz     w28, .Lce_u_ok
    sub     w28, w28, #1
    stp     x28, xzr, [sp, #-16]!
    bl      check_expr
    ldp     x28, xzr, [sp], #16
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_u_args
    cmp     w0, #'i'
    b.ne    .Lce_ret_err
    b       .Lce_u_args
.Lce_u_ok:
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_u8:
    // Unix timestamp (seconds): T (enforces @t effect!)
    cmp     w27, #'T'
    b.ne    .Lce_not_time
    adrp    x0, err_has_time@PAGE
    add     x0, x0, err_has_time@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_time
    mov     w0, #'i'
    mov     w1, #0
    b       .Lce_ret
.Lce_no_time:
    adrp    x2, e_no_time@PAGE
    add     x2, x2, e_no_time@PAGEOFF
    mov     w0, #0
    b       .Lce_ret

.Lce_not_time:
    // Print integer + newline: p <expr> (enforces @i effect)
    cmp     w27, #'p'
    b.ne    .Lce_not_pi
    bl      check_expr
    cbz     w0, .Lce_ret
    adrp    x0, err_has_io@PAGE
    add     x0, x0, err_has_io@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lce_no_io
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_pi:
    // Sequence: S <e1> <e2> (multi-statement!)
    cmp     w27, #'S'
    b.ne    .Lce_not_seq
    bl      check_expr
    cbz     w0, .Lce_ret
    bl      check_expr
    b       .Lce_ret

.Lce_not_seq:
    // Let/assign: L <slot> <val> <body> (slots 0..3)
    cmp     w27, #'L'
    b.ne    .Lce_not_let
    cmp     x19, x20
    b.ge    .Lce_syn
    ldrb    w0, [x19], #1
    sub     w0, w0, #'0'
    cmp     w0, #7
    b.hi    .Lce_slot_oob
    // Save slot id & allow slot to be read in subsequent body
    stp     x0, xzr, [sp, #-16]!
    bl      check_expr
    ldp     x3, xzr, [sp], #16
    cbz     w0, .Lce_ret
    strb    w0, [x26, x3]
    // Re-assigning slot restores ownership (slot_moved[x3] = 0)
    adrp    x2, slot_moved@PAGE
    add     x2, x2, slot_moved@PAGEOFF
    strb    wzr, [x2, x3]
    cmp     x3, x25
    b.lt    .Lce_let_body
    add     x25, x3, #1
.Lce_let_body:
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_let:
    // While loop: W <cond> <body>
    cmp     w27, #'W'
    b.ne    .Lce_not_while
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'b'
    b.ne    .Lce_ret_err
    bl      check_expr
    cbz     w0, .Lce_ret
    mov     w0, #'v'
    mov     w1, #0
    b       .Lce_ret

.Lce_not_while:
    // Conditional: ~ <cond> <then> <else>
    cmp     w27, #'~'
    b.ne    .Lce_not_if
    bl      check_expr
    cbz     w0, .Lce_ret
    cmp     w0, #'*'
    b.eq    .Lce_if_cond_ok
    cmp     w1, #0
    b.ne    .Lce_ret_err
    cmp     w0, #'b'
    b.ne    .Lce_ret_err
.Lce_if_cond_ok:
    // Save pre-branch slot_moved[0..7] (single 64-bit word!)
    adrp    x2, slot_moved@PAGE
    add     x2, x2, slot_moved@PAGEOFF
    ldr     x3, [x2]
    stp     x3, xzr, [sp, #-16]!
    bl      check_expr
    cbz     w0, .Lce_if_err_pop
    mov     x28, x0                 // then base
    mov     x27, x1                 // then wrap
    // Save then_moved, restore pre-branch slot_moved for else branch
    adrp    x2, slot_moved@PAGE
    add     x2, x2, slot_moved@PAGEOFF
    ldr     x3, [x2]                // then_moved
    ldr     x4, [sp]                // pre_moved
    str     x4, [x2]
    str     x3, [sp]
    bl      check_expr
    cbz     w0, .Lce_if_err_pop
    // Merge: slot_moved = then_moved | else_moved
    adrp    x2, slot_moved@PAGE
    add     x2, x2, slot_moved@PAGEOFF
    ldr     x4, [x2]                // else_moved
    ldp     x3, xzr, [sp], #16      // then_moved
    orr     x4, x4, x3
    str     x4, [x2]
    cmp     w0, #'*'
    b.eq    .Lce_if_use_then
    cmp     w28, #'*'
    b.eq    .Lce_ret                // use else type
    cmp     w0, w28
    b.ne    .Lce_mm
    cmp     w1, w27
    b.ne    .Lce_mm
.Lce_if_use_then:
    mov     x0, x28
    mov     x1, x27
    b       .Lce_ret
.Lce_if_err_pop:
    add     sp, sp, #16
    b       .Lce_ret

.Lce_not_if:
    // Call: c<id> <arg0> .. <arg_{arity-1}> (0..4 args via fn_arity[id])
    cmp     w27, #'c'
    b.ne    .Lce_not_call
    cmp     x19, x20
    b.ge    .Lce_syn
    bl      parse_i32_dec
    cmp     w0, #63
    b.hi    .Lce_syn
    adrp    x2, fn_arity@PAGE
    add     x2, x2, fn_arity@PAGEOFF
    ldrb    w27, [x2, x0]           // arity
.Lce_carg_loop:
    cbz     w27, .Lce_carg_done
    stp     x27, xzr, [sp, #-16]!
    bl      check_expr
    ldp     x27, xzr, [sp], #16
    cbz     w0, .Lce_ret
    sub     w27, w27, #1
    b       .Lce_carg_loop
.Lce_carg_done:
    mov     w0, #'*'                // wildcard in single-pass check
    mov     w1, #0
    b       .Lce_ret

.Lce_not_call:
    // Binary operator (+,-,*,/ with optional '?'; =,!,<,>)
    mov     w28, #0                 // checked flag
    cmp     x19, x20
    b.ge    .Lce_syn
    ldrb    w0, [x19]
    cmp     w0, #'?'
    b.ne    .Lce_no_q
    mov     w28, #1
    add     x19, x19, #1
.Lce_no_q:
    cmp     w27, #'+'
    b.eq    .Lce_bin
    cmp     w27, #'-'
    b.eq    .Lce_bin
    cmp     w27, #'*'
    b.eq    .Lce_bin
    cmp     w27, #'/'
    b.eq    .Lce_bin
    cbnz    w28, .Lce_syn
    cmp     w27, #'='
    b.eq    .Lce_bin
    cmp     w27, #'!'
    b.eq    .Lce_bin
    cmp     w27, #'<'
    b.eq    .Lce_bin
    cmp     w27, #'>'
    b.eq    .Lce_bin
    b       .Lce_syn

.Lce_bin:
    // Save (op=w27, checked=w28) across recursive calls
    stp     x27, x28, [sp, #-16]!
    bl      check_expr
    cbz     w0, .Lce_bin_err
    mov     x27, x0                 // lhs base
    mov     x28, x1                 // lhs wrap
    stp     x27, x28, [sp, #-16]!
    bl      check_expr
    ldp     x3, x4, [sp], #16       // x3=lhs base, x4=lhs wrap
    cbz     w0, .Lce_bin_err
    ldp     x27, x28, [sp], #16     // x27=op, x28=checked

    // Check operand compatibility
    cmp     w3, #'*'
    b.eq    .Lce_bin_ok_lhs
    cmp     w0, #'*'
    b.eq    .Lce_bin_use_lhs
    cmp     w0, w3
    b.ne    .Lce_mm
    cmp     w1, w4
    b.ne    .Lce_mm
    b       .Lce_bin_type
.Lce_bin_use_lhs:
    mov     w0, w3
    mov     w1, w4
    b       .Lce_bin_type
.Lce_bin_ok_lhs:
    // use rhs (w0, w1)
.Lce_bin_type:
    cmp     w27, #'='
    b.eq    .Lce_bin_bool
    cmp     w27, #'!'
    b.eq    .Lce_bin_bool
    cmp     w27, #'<'
    b.eq    .Lce_bin_bool
    cmp     w27, #'>'
    b.eq    .Lce_bin_bool
    cbz     w28, .Lce_ret
    mov     w1, #'?'
    b       .Lce_ret
.Lce_bin_bool:
    mov     w0, #'b'
    mov     w1, #0
    b       .Lce_ret
.Lce_bin_err:
    add     sp, sp, #16
    b       .Lce_ret

.Lce_slot_oob:
    adrp    x2, e_slot@PAGE
    add     x2, x2, e_slot@PAGEOFF
    mov     w0, #0
    b       .Lce_ret
.Lce_mm:
    adrp    x2, e_mm@PAGE
    add     x2, x2, e_mm@PAGEOFF
    mov     w0, #0
    b       .Lce_ret
.Lce_ret_err:
    adrp    x2, e_ret@PAGE
    add     x2, x2, e_ret@PAGEOFF
    mov     w0, #0
    b       .Lce_ret
.Lce_syn:
    adrp    x2, e_syn@PAGE
    add     x2, x2, e_syn@PAGEOFF
    mov     w0, #0
.Lce_ret:
    ldp     x27, x28, [sp, #32]
    ldp     x29, x30, [sp], #48
    ret

// ============================================================
// cmd_llvm_exec(x0=in_ptr, x1=in_len) -> x0 = out_len or -1
// Emits valid LLVM IR (.ll) for i32/bool functions, ops, literals, calls.
// ============================================================
cmd_llvm_exec:
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]

    mov     x19, x0
    add     x20, x0, x1
    adrp    x21, out_buf@PAGE
    add     x21, x21, out_buf@PAGEOFF

    adrp    x0, ll_header@PAGE
    add     x0, x0, ll_header@PAGEOFF
    bl      emit_cstr
    adrp    x0, ll_emit_main@PAGE
    add     x0, x0, ll_emit_main@PAGEOFF
    strb    wzr, [x0]

.Lll_loop:
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lll_done
    ldrb    w0, [x19]
    cmp     w0, #'t'
    b.eq    .Lll_skip_line
    cmp     w0, #'#'
    b.eq    .Lll_skip_line
    cmp     w0, #'f'
    b.ne    .Lll_err

    add     x19, x19, #1
    bl      parse_i32_dec
    mov     w22, w0                 // fn id (multi-digit 0..63)
    cmp     w22, #63
    b.hi    .Lll_err
    mov     x23, #0                 // temp register counter

    bl      skip_hspace
    // Scan return type after '>' (skip checked '?'/'!' wrapper for header)
    mov     w24, #'i'
.Lll_sig:
    cmp     x19, x20
    b.ge    .Lll_err
    ldrb    w0, [x19], #1
    cmp     w0, #'>'
    b.eq    .Lll_sig_r
    cmp     w0, #' '
    b.eq    .Lll_sig_end
    b       .Lll_sig
.Lll_sig_r:
    cmp     x19, x20
    b.ge    .Lll_err
    ldrb    w24, [x19], #1
    cbnz    w22, .Lll_sig_end_scan
    cmp     w24, #'v'
    b.ne    .Lll_sig_end_scan
    adrp    x0, ll_emit_main@PAGE
    add     x0, x0, ll_emit_main@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
.Lll_sig_end_scan:
    cmp     x19, x20
    b.ge    .Lll_err
    ldrb    w0, [x19], #1
    cmp     w0, #' '
    b.ne    .Lll_sig_end_scan
.Lll_sig_end:
    // Emit "define i32 @dit_f<id>(i32 %p0, i32 %p1) {\nentry:\n" + 8 stack allocas for slots
    adrp    x0, ll_fn_1@PAGE
    add     x0, x0, ll_fn_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x22
    bl      emit_i32_dec
    adrp    x0, ll_fn_2@PAGE
    add     x0, x0, ll_fn_2@PAGEOFF
    bl      emit_cstr
    adrp    x0, ll_allocas@PAGE
    add     x0, x0, ll_allocas@PAGEOFF
    bl      emit_cstr
    // Set current basic block name = "entry"
    adrp    x0, ll_bb_entry@PAGE
    add     x0, x0, ll_bb_entry@PAGEOFF
    bl      ll_set_cur_bb_str

    // Emit body expression -> returns SSA temp id in w0 (or -100-slot for %p<slot>, or -200 for literal via ll_last_lit)
    bl      llvm_emit_expr
    cmp     x0, #-1
    b.eq    .Lll_err
    mov     x24, x0

    // Emit "  ret i32 <val>\n}\n\n"
    adrp    x0, ll_ret@PAGE
    add     x0, x0, ll_ret@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    adrp    x0, ll_fn_end@PAGE
    add     x0, x0, ll_fn_end@PAGEOFF
    bl      emit_cstr

    bl      skip_to_eol
    b       .Lll_loop

.Lll_skip_line:
    bl      skip_to_eol
    b       .Lll_loop

.Lll_done:
    adrp    x0, lib_mode_flag@PAGE
    add     x0, x0, lib_mode_flag@PAGEOFF
    ldrb    w0, [x0]
    cbnz    w0, .Lll_done_len
    adrp    x0, ll_emit_main@PAGE
    add     x0, x0, ll_emit_main@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lll_done_len
    adrp    x0, ll_main_fn@PAGE
    add     x0, x0, ll_main_fn@PAGEOFF
    bl      emit_cstr
.Lll_done_len:
    adrp    x0, out_buf@PAGE
    add     x0, x0, out_buf@PAGEOFF
    sub     x0, x21, x0
    b       .Lll_ret
.Lll_err:
    mov     x0, #-1
.Lll_ret:
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #64
    ret

// llvm_emit_val(x0 = ref):
//   >= 0       -> "%t<n>"
//   -100..-109 -> "%p<slot>"
//   -200       -> literal in ll_last_lit
llvm_emit_val:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    cmp     x0, #0
    b.lt    .Llv_neg
    mov     w1, #'%'
    strb    w1, [x21], #1
    mov     w1, #'t'
    strb    w1, [x21], #1
    bl      emit_i32_dec
    ldp     x29, x30, [sp], #16
    ret
.Llv_neg:
    cmp     x0, #-200
    b.eq    .Llv_lit
    mov     w1, #'%'
    strb    w1, [x21], #1
    mov     w1, #'p'
    strb    w1, [x21], #1
    mov     x1, #-100
    sub     x0, x1, x0
    bl      emit_i32_dec
    ldp     x29, x30, [sp], #16
    ret
.Llv_lit:
    adrp    x0, ll_last_lit@PAGE
    add     x0, x0, ll_last_lit@PAGEOFF
    ldr     w0, [x0]
    cmp     w0, #0
    b.ge    .Llv_lit_pos
    mov     w1, #'-'
    strb    w1, [x21], #1
    neg     w0, w0
.Llv_lit_pos:
    mov     w0, w0
    bl      emit_i32_dec
    ldp     x29, x30, [sp], #16
    ret

// llvm_emit_expr: returns ref in x0 (or -1 on error)
llvm_emit_expr:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x24, x25, [sp, #16]
    stp     x26, xzr, [sp, #32]

    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lle_err
    ldrb    w24, [x19], #1

    // Slot '0'..'7': load from %s<slot> alloca so L mutations work everywhere!
    sub     w0, w24, #'0'
    cmp     w0, #7
    b.hi    .Lle_not_slot
    mov     x25, x0                 // slot
    mov     x26, x23                // temp id
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_load_s@PAGE
    add     x0, x0, ll_load_s@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x0, x26
    b       .Lle_ret

.Lle_not_slot:
    // Integer literal #<n> -> materialize as %t<k> = add i32 0, <n> (folded by clang -O3, eliminates ll_last_lit clobbering)
    cmp     w24, #'#'
    b.ne    .Lle_not_lit
    bl      parse_i32_dec
    mov     x25, x0                 // lit value
    mov     x26, x23                // temp id
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_lit_add@PAGE
    add     x0, x0, ll_lit_add@PAGEOFF
    bl      emit_cstr
    cmp     w25, #0
    b.ge    .Lle_lit_p
    mov     w0, #'-'
    strb    w0, [x21], #1
    neg     w25, w25
.Lle_lit_p:
    mov     w0, w25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x0, x26
    b       .Lle_ret

.Lle_not_lit:
    // Conditional: ~ <cond> <then> <else> -> LLVM br i1 + phi i32
    cmp     w24, #'~'
    b.ne    .Lle_not_if
    bl      llvm_emit_expr          // cond -> x0
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x25, x0                 // cond ref
    // Emit %t<c> = icmp ne i32 <cond>, 0
    mov     x26, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_ne0@PAGE
    add     x0, x0, ll_ne0@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, ll_ne0_end@PAGE
    add     x0, x0, ll_ne0_end@PAGEOFF
    bl      emit_cstr

    // Emit br i1 %t<c>, label %Lthen_<c>, label %Lelse_<c>
    adrp    x0, ll_br_1@PAGE
    add     x0, x0, ll_br_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_br_2@PAGE
    add     x0, x0, ll_br_2@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_br_3@PAGE
    add     x0, x0, ll_br_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1

    // Lthen_<c>:
    adrp    x0, ll_l_then@PAGE
    add     x0, x0, ll_l_then@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, cg_colon_nl@PAGE
    add     x0, x0, cg_colon_nl@PAGEOFF
    bl      emit_cstr
    adrp    x0, ll_l_then@PAGE
    add     x0, x0, ll_l_then@PAGEOFF
    mov     x1, x26
    bl      ll_set_cur_bb_num
    stp     x26, xzr, [sp, #-16]!
    bl      llvm_emit_expr          // then val -> x0
    ldp     x26, xzr, [sp], #16
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x24, x0                 // then ref
    // Save then_bb (32 bytes) on stack
    sub     sp, sp, #32
    adrp    x0, ll_cur_bb@PAGE
    add     x0, x0, ll_cur_bb@PAGEOFF
    ldp     x1, x2, [x0]
    stp     x1, x2, [sp]
    ldp     x1, x2, [x0, #16]
    stp     x1, x2, [sp, #16]
    adrp    x0, ll_br_end@PAGE
    add     x0, x0, ll_br_end@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1

    // Lelse_<c>:
    adrp    x0, ll_l_else@PAGE
    add     x0, x0, ll_l_else@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, cg_colon_nl@PAGE
    add     x0, x0, cg_colon_nl@PAGEOFF
    bl      emit_cstr
    adrp    x0, ll_l_else@PAGE
    add     x0, x0, ll_l_else@PAGEOFF
    mov     x1, x26
    bl      ll_set_cur_bb_num
    stp     x26, x24, [sp, #-16]!
    bl      llvm_emit_expr          // else val -> x0
    ldp     x26, x24, [sp], #16
    cmp     x0, #-1
    b.eq    .Lle_if_err_else
    mov     x25, x0                 // else ref
    // Save else_bb (32 bytes) on stack
    sub     sp, sp, #32
    adrp    x0, ll_cur_bb@PAGE
    add     x0, x0, ll_cur_bb@PAGEOFF
    ldp     x1, x2, [x0]
    stp     x1, x2, [sp]
    ldp     x1, x2, [x0, #16]
    stp     x1, x2, [sp, #16]
    adrp    x0, ll_br_end@PAGE
    add     x0, x0, ll_br_end@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1

    // Lend_<c>:
    adrp    x0, ll_l_end@PAGE
    add     x0, x0, ll_l_end@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, cg_colon_nl@PAGE
    add     x0, x0, cg_colon_nl@PAGEOFF
    bl      emit_cstr
    adrp    x0, ll_l_end@PAGE
    add     x0, x0, ll_l_end@PAGEOFF
    mov     x1, x26
    bl      ll_set_cur_bb_num
    // %t<r> = phi i32 [ <then>, %<then_bb> ], [ <else>, %<else_bb> ]
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x23
    bl      emit_i32_dec
    adrp    x0, ll_phi_1@PAGE
    add     x0, x0, ll_phi_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    adrp    x0, ll_phi_pct@PAGE
    add     x0, x0, ll_phi_pct@PAGEOFF
    bl      emit_cstr
    add     x0, sp, #32             // then_bb
    bl      emit_cstr
    adrp    x0, ll_phi_3@PAGE
    add     x0, x0, ll_phi_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, ll_phi_pct@PAGE
    add     x0, x0, ll_phi_pct@PAGEOFF
    bl      emit_cstr
    mov     x0, sp                  // else_bb
    bl      emit_cstr
    adrp    x0, ll_phi_5@PAGE
    add     x0, x0, ll_phi_5@PAGEOFF
    bl      emit_cstr
    add     sp, sp, #64
    mov     x0, x23
    add     x23, x23, #1
    b       .Lle_ret
.Lle_if_err_else:
    add     sp, sp, #32
    b       .Lle_ret

.Lle_not_if:
    // Sequence: S <e1> <e2>
    cmp     w24, #'S'
    b.ne    .Lle_not_seq
    bl      llvm_emit_expr
    cmp     x0, #-1
    b.eq    .Lle_ret
    bl      llvm_emit_expr
    b       .Lle_ret

.Lle_not_seq:
    // Let/assign: L <slot> <val>
    cmp     w24, #'L'
    b.ne    .Lle_not_let
    cmp     x19, x20
    b.ge    .Lle_err
    ldrb    w25, [x19], #1
    sub     w25, w25, #'0'
    cmp     w25, #7
    b.hi    .Lle_err
    stp     x25, xzr, [sp, #-16]!
    bl      llvm_emit_expr          // val -> x0
    ldp     x25, xzr, [sp], #16
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x26, x0
    adrp    x0, ll_store_1@PAGE
    add     x0, x0, ll_store_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      llvm_emit_val
    adrp    x0, ll_store_2@PAGE
    add     x0, x0, ll_store_2@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    adrp    x0, ll_last_lit@PAGE
    add     x0, x0, ll_last_lit@PAGEOFF
    str     wzr, [x0]
    mov     x0, #-200
    b       .Lle_ret

.Lle_not_let:
    // While loop: W <cond> <body>
    cmp     w24, #'W'
    b.ne    .Lle_not_while
    mov     x26, x23
    add     x23, x23, #1
    // br label %Lwc_<id>
    adrp    x0, ll_br_wc@PAGE
    add     x0, x0, ll_br_wc@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_wc_lbl@PAGE
    add     x0, x0, ll_wc_lbl@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, cg_colon_nl@PAGE
    add     x0, x0, cg_colon_nl@PAGEOFF
    bl      emit_cstr
    // cond
    stp     x26, xzr, [sp, #-16]!
    bl      llvm_emit_expr
    ldp     x26, xzr, [sp], #16
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x25, x0
    mov     x24, x23
    add     x23, x23, #1
    // %t<c> = icmp ne i32 <cond>, 0
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_ne0@PAGE
    add     x0, x0, ll_ne0@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, ll_ne0_end@PAGE
    add     x0, x0, ll_ne0_end@PAGEOFF
    bl      emit_cstr
    // br i1 %t<c>, label %Lwb_<id>, label %Lwe_<id>
    adrp    x0, ll_br_1@PAGE
    add     x0, x0, ll_br_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_wbr_2@PAGE
    add     x0, x0, ll_wbr_2@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_wbr_3@PAGE
    add     x0, x0, ll_wbr_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    // Lwb_<id>:
    adrp    x0, ll_wb_lbl@PAGE
    add     x0, x0, ll_wb_lbl@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, cg_colon_nl@PAGE
    add     x0, x0, cg_colon_nl@PAGEOFF
    bl      emit_cstr
    // body
    stp     x26, xzr, [sp, #-16]!
    bl      llvm_emit_expr
    ldp     x26, xzr, [sp], #16
    cmp     x0, #-1
    b.eq    .Lle_ret
    // br label %Lwc_<id>
    adrp    x0, ll_br_wc@PAGE
    add     x0, x0, ll_br_wc@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_we_lbl@PAGE
    add     x0, x0, ll_we_lbl@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, cg_colon_nl@PAGE
    add     x0, x0, cg_colon_nl@PAGEOFF
    bl      emit_cstr
    adrp    x0, ll_we_name@PAGE
    add     x0, x0, ll_we_name@PAGEOFF
    mov     x1, x26
    bl      ll_set_cur_bb_num
    adrp    x0, ll_last_lit@PAGE
    add     x0, x0, ll_last_lit@PAGEOFF
    str     wzr, [x0]
    mov     x0, #-200
    b       .Lle_ret

.Lle_not_while:
    // Move ownership: M <slot> -> zero-cost load from %s<slot>
    cmp     w24, #'M'
    b.ne    .Lle_not_move
    cmp     x19, x20
    b.ge    .Lle_err
    ldrb    w25, [x19], #1
    sub     w25, w25, #'0'
    cmp     w25, #7
    b.hi    .Lle_err
    mov     x26, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_load_s@PAGE
    add     x0, x0, ll_load_s@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x0, x26
    b       .Lle_ret

.Lle_not_move:
    // Arena alloc: H <count> -> base index
    cmp     w24, #'H'
    b.ne    .Lle_not_alloc
    bl      llvm_emit_expr
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x25, x0                 // count ref
    mov     x26, x23                // base temp
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_call_alloc@PAGE
    add     x0, x0, ll_call_alloc@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x0, x26
    b       .Lle_ret

.Lle_not_alloc:
    // RAII arena scope auto-drop: k <expr>
    cmp     w24, #'k'
    b.ne    .Lle_not_scope
    mov     x26, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_ld_hp@PAGE
    add     x0, x0, ll_ld_hp@PAGEOFF
    bl      emit_cstr
    stp     x26, xzr, [sp, #-16]!
    bl      llvm_emit_expr
    ldp     x26, xzr, [sp], #16
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x25, x0
    adrp    x0, ll_st_hp_1@PAGE
    add     x0, x0, ll_st_hp_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      llvm_emit_val
    adrp    x0, ll_st_hp_2@PAGE
    add     x0, x0, ll_st_hp_2@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    b       .Lle_ret

.Lle_not_scope:
    // Native 64-bit fused mul-div: K <a> <b> <c>
    cmp     w24, #'K'
    b.ne    .Lle_not_muldiv
    bl      llvm_emit_expr          // a
    cmp     x0, #-1
    b.eq    .Lle_ret
    stp     x0, xzr, [sp, #-16]!
    bl      llvm_emit_expr          // b
    cmp     x0, #-1
    b.eq    .Lle_k_err1
    stp     x0, xzr, [sp, #-16]!
    bl      llvm_emit_expr          // c
    cmp     x0, #-1
    b.eq    .Lle_k_err2
    mov     x24, x0                 // c
    ldp     x26, xzr, [sp], #16     // b
    ldp     x25, xzr, [sp], #16     // a
    mov     x0, x23
    add     x23, x23, #1
    stp     x0, xzr, [sp, #-16]!
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    ldr     x0, [sp]
    bl      emit_i32_dec
    adrp    x0, ll_call_kd@PAGE
    add     x0, x0, ll_call_kd@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, ll_call_3@PAGE
    add     x0, x0, ll_call_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      llvm_emit_val
    adrp    x0, ll_call_3@PAGE
    add     x0, x0, ll_call_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    adrp    x0, ll_call_4@PAGE
    add     x0, x0, ll_call_4@PAGEOFF
    bl      emit_cstr
    ldp     x0, xzr, [sp], #16
    b       .Lle_ret
.Lle_k_err2:
    add     sp, sp, #16
.Lle_k_err1:
    add     sp, sp, #16
    b       .Lle_ret

.Lle_not_muldiv:
    // Array load: ] <idx>
    cmp     w24, #']'
    b.ne    .Lle_not_aget
    bl      llvm_emit_expr
    cmp     x0, #-1
    b.eq    .Lle_ret
    bl      llvm_emit_mem_load
    b       .Lle_ret

.Lle_not_aget:
    // Array store: [ <idx> <val>
    cmp     w24, #'['
    b.ne    .Lle_not_aset
    bl      llvm_emit_expr
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x25, x0                 // idx ref
    stp     x25, xzr, [sp, #-16]!
    bl      llvm_emit_expr
    ldp     x25, xzr, [sp], #16
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x1, x0                  // val ref
    mov     x0, x25                 // idx ref
    bl      llvm_emit_mem_store
    adrp    x0, ll_last_lit@PAGE
    add     x0, x0, ll_last_lit@PAGEOFF
    str     wzr, [x0]
    mov     x0, #-200
    b       .Lle_ret

.Lle_not_aset:
    // Struct field store: :<field> <base> <val>
    cmp     w24, #':'
    b.ne    .Lle_not_fset
    cmp     x19, x20
    b.ge    .Lle_err
    ldrb    w25, [x19], #1
    sub     w25, w25, #'0'
    cmp     w25, #9
    b.hi    .Lle_err
    stp     x25, xzr, [sp, #-16]!
    bl      llvm_emit_expr          // base -> x0
    ldp     x25, xzr, [sp], #16
    cmp     x0, #-1
    b.eq    .Lle_ret
    stp     x25, x0, [sp, #-16]!    // save field, base
    bl      llvm_emit_expr          // val -> x0
    ldp     x25, x26, [sp], #16     // x25=field, x26=base
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x24, x0                 // x24=val
    mov     x0, x26
    mov     x1, x25
    bl      llvm_emit_add_const     // idx -> x0
    mov     x1, x24
    bl      llvm_emit_mem_store
    adrp    x0, ll_last_lit@PAGE
    add     x0, x0, ll_last_lit@PAGEOFF
    str     wzr, [x0]
    mov     x0, #-200
    b       .Lle_ret

.Lle_not_fset:
    // Struct field load: .<field> <base>
    cmp     w24, #'.'
    b.ne    .Lle_not_fget
    cmp     x19, x20
    b.ge    .Lle_err
    ldrb    w25, [x19], #1
    sub     w25, w25, #'0'
    cmp     w25, #9
    b.hi    .Lle_err
    stp     x25, xzr, [sp, #-16]!
    bl      llvm_emit_expr          // base -> x0
    ldp     x25, xzr, [sp], #16
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x1, x25
    bl      llvm_emit_add_const     // idx -> x0
    bl      llvm_emit_mem_load      // val -> x0
    b       .Lle_ret

.Lle_not_fget:
    // Vec new: V <cap> -> base index ([base]=cap, [base+1]=0)
    cmp     w24, #'V'
    b.ne    .Lle_not_vnew
    bl      llvm_emit_expr          // cap -> x0
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x25, x0                 // cap ref
    // base = load @dit_hp
    mov     x26, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_ld_hp@PAGE
    add     x0, x0, ll_ld_hp@PAGEOFF
    bl      emit_cstr
    // t1 = base + cap
    mov     x24, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_add@PAGE
    add     x0, x0, ll_add@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      llvm_emit_val
    adrp    x0, str_comma_sp@PAGE
    add     x0, x0, str_comma_sp@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    mov     w0, #'\n'
    strb    w0, [x21], #1
    // next = t1 + 2
    mov     x0, x24
    mov     x1, #2
    bl      llvm_emit_add_const
    mov     x24, x0
    // store next, ptr @dit_hp (ensure dynamic OS heap capacity first)
    adrp    x0, ll_call_ens@PAGE
    add     x0, x0, ll_call_ens@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     w0, #'\n'
    strb    w0, [x21], #1
    adrp    x0, ll_st_hp_1@PAGE
    add     x0, x0, ll_st_hp_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    adrp    x0, ll_st_hp_2@PAGE
    add     x0, x0, ll_st_hp_2@PAGEOFF
    bl      emit_cstr
    // dit_mem[base] = cap
    mov     x0, x26
    mov     x1, x25
    bl      llvm_emit_mem_store
    // dit_mem[base + 1] = 0
    mov     x0, x26
    mov     x1, #1
    bl      llvm_emit_add_const
    adrp    x1, ll_last_lit@PAGE
    add     x1, x1, ll_last_lit@PAGEOFF
    str     wzr, [x1]
    mov     x1, #-200
    bl      llvm_emit_mem_store
    mov     x0, x26
    b       .Lle_ret

.Lle_not_vnew:
    // Vec push: ^ <vec> <val>
    cmp     w24, #'^'
    b.ne    .Lle_not_vpush
    bl      llvm_emit_expr          // vec -> x0
    cmp     x0, #-1
    b.eq    .Lle_ret
    stp     x0, xzr, [sp, #-16]!    // save vec
    bl      llvm_emit_expr          // val -> x0
    ldp     x25, xzr, [sp], #16     // x25=vec
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x24, x0                 // x24=val
    // len_idx = vec + 1
    mov     x0, x25
    mov     x1, #1
    bl      llvm_emit_add_const
    mov     x26, x0                 // x26=len_idx
    // len = dit_mem[len_idx]
    stp     x24, x25, [sp, #-16]!
    stp     x26, xzr, [sp, #-16]!
    mov     x0, x26
    bl      llvm_emit_mem_load      // len -> x0
    ldp     x26, xzr, [sp], #16
    ldp     x24, x25, [sp], #16
    stp     x24, x0, [sp, #-16]!    // save val, len
    stp     x26, x25, [sp, #-16]!   // save len_idx, vec
    // t1 = vec + len
    mov     x24, x23
    add     x23, x23, #1
    mov     x26, x0                 // len
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_add@PAGE
    add     x0, x0, ll_add@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, str_comma_sp@PAGE
    add     x0, x0, str_comma_sp@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      llvm_emit_val
    mov     w0, #'\n'
    strb    w0, [x21], #1
    // dst_idx = t1 + 2
    mov     x0, x24
    mov     x1, #2
    bl      llvm_emit_add_const
    ldp     x26, x25, [sp], #16     // x26=len_idx, x25=vec
    ldp     x24, x25, [sp], #16     // x24=val, x25=len
    stp     x26, x25, [sp, #-16]!   // save len_idx, len
    mov     x1, x24
    bl      llvm_emit_mem_store     // dit_mem[dst_idx] = val
    ldp     x26, x25, [sp], #16     // x26=len_idx, x25=len
    // next_len = len + 1
    mov     x0, x25
    mov     x1, #1
    bl      llvm_emit_add_const
    mov     x1, x0
    mov     x0, x26
    bl      llvm_emit_mem_store     // dit_mem[len_idx] = next_len
    adrp    x0, ll_last_lit@PAGE
    add     x0, x0, ll_last_lit@PAGEOFF
    str     wzr, [x0]
    mov     x0, #-200
    b       .Lle_ret

.Lle_not_vpush:
    // Vec len: l <vec> and Enum payload: d <val> -> dit_mem[base + 1]
    cmp     w24, #'l'
    b.eq    .Lle_load_p1
    cmp     w24, #'d'
    b.eq    .Lle_load_p1
    // Enum tag: e <val> -> dit_mem[val]
    cmp     w24, #'e'
    b.ne    .Lle_not_etag
    bl      llvm_emit_expr
    cmp     x0, #-1
    b.eq    .Lle_ret
    bl      llvm_emit_mem_load
    b       .Lle_ret
.Lle_load_p1:
    bl      llvm_emit_expr
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x1, #1
    bl      llvm_emit_add_const
    bl      llvm_emit_mem_load
    b       .Lle_ret

.Lle_not_etag:
    // Enum construct: E <tag> <payload> -> base ([base]=tag, [base+1]=payload)
    cmp     w24, #'E'
    b.ne    .Lle_not_enew
    bl      llvm_emit_expr          // tag -> x0
    cmp     x0, #-1
    b.eq    .Lle_ret
    stp     x0, xzr, [sp, #-16]!    // save tag
    bl      llvm_emit_expr          // payload -> x0
    ldp     x25, xzr, [sp], #16     // x25=tag
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x24, x0                 // x24=payload
    // base = load @dit_hp
    mov     x26, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_ld_hp@PAGE
    add     x0, x0, ll_ld_hp@PAGEOFF
    bl      emit_cstr
    // next = base + 2
    mov     x0, x26
    mov     x1, #2
    bl      llvm_emit_add_const
    stp     x24, x25, [sp, #-16]!   // save payload, tag
    mov     x24, x0
    adrp    x0, ll_call_ens@PAGE
    add     x0, x0, ll_call_ens@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     w0, #'\n'
    strb    w0, [x21], #1
    adrp    x0, ll_st_hp_1@PAGE
    add     x0, x0, ll_st_hp_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    adrp    x0, ll_st_hp_2@PAGE
    add     x0, x0, ll_st_hp_2@PAGEOFF
    bl      emit_cstr
    ldp     x24, x25, [sp], #16     // x24=payload, x25=tag
    mov     x0, x26
    mov     x1, x25
    bl      llvm_emit_mem_store     // dit_mem[base] = tag
    mov     x0, x26
    mov     x1, #1
    bl      llvm_emit_add_const
    mov     x1, x24
    bl      llvm_emit_mem_store     // dit_mem[base + 1] = payload
    mov     x0, x26
    b       .Lle_ret

.Lle_not_enew:
    // Dynamic Vec get: g <dvec> <idx> -> dit_mem[dit_mem[dvec+2] + idx]
    cmp     w24, #'g'
    b.ne    .Lle_not_dget
    bl      llvm_emit_expr          // dvec -> x0
    cmp     x0, #-1
    b.eq    .Lle_ret
    stp     x0, xzr, [sp, #-16]!    // save dvec
    bl      llvm_emit_expr          // idx -> x0
    ldp     x25, xzr, [sp], #16     // x25=dvec
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x24, x0                 // x24=idx
    mov     x0, x25
    mov     x1, #2
    bl      llvm_emit_add_const
    bl      llvm_emit_mem_load      // ptr -> x0
    mov     x25, x0
    mov     x26, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_add@PAGE
    add     x0, x0, ll_add@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, str_comma_sp@PAGE
    add     x0, x0, str_comma_sp@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x0, x26
    bl      llvm_emit_mem_load
    b       .Lle_ret

.Lle_not_dget:
    // Dynamic Vec new: D <cap> -> base ([base]=cap, [base+1]=0, [base+2]=base+3)
    cmp     w24, #'D'
    b.ne    .Lle_not_dnew
    bl      llvm_emit_expr          // cap -> x0
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x25, x0                 // cap ref
    mov     x26, x23                // base temp
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_ld_hp@PAGE
    add     x0, x0, ll_ld_hp@PAGEOFF
    bl      emit_cstr
    // t1 = base + cap
    mov     x24, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_add@PAGE
    add     x0, x0, ll_add@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      llvm_emit_val
    adrp    x0, str_comma_sp@PAGE
    add     x0, x0, str_comma_sp@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    mov     w0, #'\n'
    strb    w0, [x21], #1
    // next = t1 + 3
    mov     x0, x24
    mov     x1, #3
    bl      llvm_emit_add_const
    mov     x24, x0
    adrp    x0, ll_call_ens@PAGE
    add     x0, x0, ll_call_ens@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     w0, #'\n'
    strb    w0, [x21], #1
    adrp    x0, ll_st_hp_1@PAGE
    add     x0, x0, ll_st_hp_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    adrp    x0, ll_st_hp_2@PAGE
    add     x0, x0, ll_st_hp_2@PAGEOFF
    bl      emit_cstr
    // [base] = cap
    mov     x0, x26
    mov     x1, x25
    bl      llvm_emit_mem_store
    // [base+1] = 0
    mov     x0, x26
    mov     x1, #1
    bl      llvm_emit_add_const
    adrp    x1, ll_last_lit@PAGE
    add     x1, x1, ll_last_lit@PAGEOFF
    str     wzr, [x1]
    mov     x1, #-200
    bl      llvm_emit_mem_store
    // [base+2] = base + 3
    mov     x0, x26
    mov     x1, #3
    bl      llvm_emit_add_const
    mov     x24, x0
    mov     x0, x26
    mov     x1, #2
    bl      llvm_emit_add_const
    mov     x1, x24
    bl      llvm_emit_mem_store
    mov     x0, x26
    b       .Lle_ret

.Lle_not_dnew:
    // Dynamic Vec push: G <dvec> <val> -> call @dit_dpush(dvec, val)
    cmp     w24, #'G'
    b.ne    .Lle_not_dpush
    bl      llvm_emit_expr          // dvec -> x0
    cmp     x0, #-1
    b.eq    .Lle_ret
    stp     x0, xzr, [sp, #-16]!
    bl      llvm_emit_expr          // val -> x0
    ldp     x25, xzr, [sp], #16     // x25=dvec
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x24, x0                 // x24=val
    adrp    x0, ll_call_dpush_1@PAGE
    add     x0, x0, ll_call_dpush_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, ll_call_3@PAGE
    add     x0, x0, ll_call_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    adrp    x0, ll_call_4@PAGE
    add     x0, x0, ll_call_4@PAGEOFF
    bl      emit_cstr
    adrp    x0, ll_last_lit@PAGE
    add     x0, x0, ll_last_lit@PAGEOFF
    str     wzr, [x0]
    mov     x0, #-200
    b       .Lle_ret

.Lle_not_dpush:
    // Hardware IEEE-754 f64 op: J <op> <a> <b> <dst> -> call i32 @dit_f64_op(...)
    cmp     w24, #'J'
    b.eq    .Lle_ju_emit
    // Byte-packed u8 op: U <op> <base> <off> <val> -> call i32 @dit_u8_op(...)
    cmp     w24, #'U'
    b.ne    .Lle_not_ju
.Lle_ju_emit:
    stp     x24, xzr, [sp, #-16]!   // save op char ('J' or 'U')
    bl      llvm_emit_expr          // arg0: op
    cmp     x0, #-1
    b.eq    .Lle_ju_err0
    stp     x0, xzr, [sp, #-16]!
    bl      llvm_emit_expr          // arg1: a / base
    cmp     x0, #-1
    b.eq    .Lle_ju_err1
    stp     x0, xzr, [sp, #-16]!
    bl      llvm_emit_expr          // arg2: b / off
    cmp     x0, #-1
    b.eq    .Lle_ju_err2
    stp     x0, xzr, [sp, #-16]!
    bl      llvm_emit_expr          // arg3: dst / val
    cmp     x0, #-1
    b.eq    .Lle_ju_err3
    mov     x24, x0                 // arg3
    ldp     x26, xzr, [sp], #16     // arg2
    ldp     x25, xzr, [sp], #16     // arg1
    ldp     x27, xzr, [sp], #16     // arg0
    ldp     x28, xzr, [sp], #16     // op char
    mov     x0, x23
    add     x23, x23, #1
    stp     x0, xzr, [sp, #-16]!
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    ldr     x0, [sp]
    bl      emit_i32_dec
    cmp     w28, #'J'
    b.ne    .Lle_ju_u8
    adrp    x0, ll_call_f64@PAGE
    add     x0, x0, ll_call_f64@PAGEOFF
    b       .Lle_ju_call
.Lle_ju_u8:
    adrp    x0, ll_call_u8@PAGE
    add     x0, x0, ll_call_u8@PAGEOFF
.Lle_ju_call:
    bl      emit_cstr
    mov     x0, x27
    bl      llvm_emit_val
    adrp    x0, ll_call_3@PAGE
    add     x0, x0, ll_call_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, ll_call_3@PAGE
    add     x0, x0, ll_call_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      llvm_emit_val
    adrp    x0, ll_call_3@PAGE
    add     x0, x0, ll_call_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    adrp    x0, ll_call_4@PAGE
    add     x0, x0, ll_call_4@PAGEOFF
    bl      emit_cstr
    ldp     x0, xzr, [sp], #16
    b       .Lle_ret
.Lle_ju_err3:
    add     sp, sp, #16
.Lle_ju_err2:
    add     sp, sp, #16
.Lle_ju_err1:
    add     sp, sp, #16
.Lle_ju_err0:
    add     sp, sp, #16
    b       .Lle_ret

.Lle_not_ju:
    // Read byte from stdin: q -> call i32 @getchar()
    cmp     w24, #'q'
    b.ne    .Lle_not_getb
    mov     x26, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_getchar@PAGE
    add     x0, x0, ll_getchar@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    b       .Lle_ret

.Lle_not_getb:
    // Write byte to stdout: w <expr> -> call i32 @putchar(i32 <val>)
    cmp     w24, #'w'
    b.ne    .Lle_not_putb
    bl      llvm_emit_expr
    cmp     x0, #-1
    b.eq    .Lle_ret
    mov     x25, x0
    adrp    x0, ll_putchar@PAGE
    add     x0, x0, ll_putchar@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, ll_call_4@PAGE
    add     x0, x0, ll_call_4@PAGEOFF
    bl      emit_cstr
    adrp    x0, ll_last_lit@PAGE
    add     x0, x0, ll_last_lit@PAGEOFF
    str     wzr, [x0]
    mov     x0, #-200
    b       .Lle_ret

.Lle_not_putb:
    // Print string literal: P"..." -> sequence of @putchar(i32 <byte>)
    cmp     w24, #'P'
    b.ne    .Lle_not_print
    cmp     x19, x20
    b.ge    .Lle_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lle_err
.Lle_p_loop:
    cmp     x19, x20
    b.ge    .Lle_err
    ldrb    w25, [x19], #1
    cmp     w25, #'"'
    b.eq    .Lle_p_done
    cmp     w25, #'\\'
    b.ne    .Lle_p_emit
    cmp     x19, x20
    b.ge    .Lle_err
    ldrb    w25, [x19], #1
    cmp     w25, #'n'
    b.ne    .Lle_p_esc_t
    mov     w25, #10
    b       .Lle_p_emit
.Lle_p_esc_t:
    cmp     w25, #'t'
    b.ne    .Lle_p_emit
    mov     w25, #9
.Lle_p_emit:
    adrp    x0, ll_putchar@PAGE
    add     x0, x0, ll_putchar@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, ll_call_4@PAGE
    add     x0, x0, ll_call_4@PAGEOFF
    bl      emit_cstr
    b       .Lle_p_loop
.Lle_p_done:
    adrp    x0, ll_last_lit@PAGE
    add     x0, x0, ll_last_lit@PAGEOFF
    str     wzr, [x0]
    mov     x0, #-200
    b       .Lle_ret

.Lle_not_print:
    // Binary op (+,-,*,/,=,<,>,!) and checked ops (+?,-?,*?,/?)
    mov     w25, #0
    ldrb    w0, [x19]
    cmp     w0, #'?'
    b.ne    .Lle_no_q
    mov     w25, #1
    add     x19, x19, #1
.Lle_no_q:
    cmp     w24, #'c'
    b.eq    .Lle_call
    stp     x25, xzr, [sp, #-16]!   // save checked flag
    bl      llvm_emit_expr
    cmp     x0, #-1
    b.eq    .Lle_bin_err
    mov     x25, x0                 // lhs ref
    stp     x25, xzr, [sp, #-16]!
    bl      llvm_emit_expr
    ldp     x25, xzr, [sp], #16
    cmp     x0, #-1
    b.eq    .Lle_bin_err
    mov     x26, x0                 // rhs ref
    ldp     x0, xzr, [sp], #16      // x0 = checked flag
    cbnz    x0, .Lle_checked_op
    b       .Lle_bin_emit
.Lle_bin_err:
    add     sp, sp, #16
    b       .Lle_ret

.Lle_checked_op:
    cmp     w24, #'/'
    b.eq    .Lle_cdiv
    cmp     w24, #'+'
    b.eq    .Lle_cadd
    cmp     w24, #'-'
    b.eq    .Lle_csub
    cmp     w24, #'*'
    b.eq    .Lle_cmul
    b       .Lle_bin_emit

.Lle_cadd:
    adrp    x0, ll_sadd_ov@PAGE
    add     x0, x0, ll_sadd_ov@PAGEOFF
    b       .Lle_cov_emit
.Lle_csub:
    adrp    x0, ll_ssub_ov@PAGE
    add     x0, x0, ll_ssub_ov@PAGEOFF
    b       .Lle_cov_emit
.Lle_cmul:
    adrp    x0, ll_smul_ov@PAGE
    add     x0, x0, ll_smul_ov@PAGEOFF
.Lle_cov_emit:
    // %t<ov> = call { i32, i1 } @llvm.s<op>.with.overflow.i32(i32 lhs, i32 rhs)
    mov     x24, x0                 // intrinsic name
    stp     x24, xzr, [sp, #-16]!
    mov     x24, x23                // ov tuple temp
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    ldp     x0, xzr, [sp], #16
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, ll_call_3@PAGE
    add     x0, x0, ll_call_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      llvm_emit_val
    adrp    x0, ll_call_4@PAGE
    add     x0, x0, ll_call_4@PAGEOFF
    bl      emit_cstr
    // %t<res> = extractvalue { i32, i1 } %t<ov>, 0
    mov     x25, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, ll_ext0@PAGE
    add     x0, x0, ll_ext0@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_ext0_end@PAGE
    add     x0, x0, ll_ext0_end@PAGEOFF
    bl      emit_cstr
    // %t<flag> = extractvalue { i32, i1 } %t<ov>, 1
    mov     x26, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_ext1@PAGE
    add     x0, x0, ll_ext1@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_ext1_end@PAGE
    add     x0, x0, ll_ext1_end@PAGEOFF
    bl      emit_cstr
    // br i1 %t<flag>, label %Ltrap_<flag>, label %Lok_<flag>
    mov     x0, x26
    bl      llvm_emit_trap_br
    mov     x0, x25
    b       .Lle_ret

.Lle_cdiv:
    // %t<flag> = icmp eq i32 rhs, 0
    mov     x24, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_eq0@PAGE
    add     x0, x0, ll_eq0@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      llvm_emit_val
    adrp    x0, ll_ne0_end@PAGE
    add     x0, x0, ll_ne0_end@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_trap_br
    // Safe sdiv
    mov     x24, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_sdiv@PAGE
    add     x0, x0, ll_sdiv@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, str_comma_sp@PAGE
    add     x0, x0, str_comma_sp@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      llvm_emit_val
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x0, x24
    b       .Lle_ret

.Lle_bin_emit:
    // Allocate new SSA temp t<x23>
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x23
    bl      emit_i32_dec

    cmp     w24, #'+'
    b.eq    .Lle_add
    cmp     w24, #'-'
    b.eq    .Lle_sub
    cmp     w24, #'*'
    b.eq    .Lle_mul
    cmp     w24, #'/'
    b.eq    .Lle_div
    cmp     w24, #'='
    b.eq    .Lle_eq
    cmp     w24, #'!'
    b.eq    .Lle_ne
    cmp     w24, #'<'
    b.eq    .Lle_lt
    cmp     w24, #'>'
    b.eq    .Lle_gt
    b       .Lle_err
.Lle_add:
    adrp    x0, ll_add@PAGE
    add     x0, x0, ll_add@PAGEOFF
    b       .Lle_op
.Lle_sub:
    adrp    x0, ll_sub@PAGE
    add     x0, x0, ll_sub@PAGEOFF
    b       .Lle_op
.Lle_mul:
    adrp    x0, ll_mul@PAGE
    add     x0, x0, ll_mul@PAGEOFF
    b       .Lle_op
.Lle_div:
    adrp    x0, ll_sdiv@PAGE
    add     x0, x0, ll_sdiv@PAGEOFF
    b       .Lle_op
.Lle_eq:
    adrp    x0, ll_eq@PAGE
    add     x0, x0, ll_eq@PAGEOFF
    b       .Lle_cmp
.Lle_ne:
    adrp    x0, ll_ne@PAGE
    add     x0, x0, ll_ne@PAGEOFF
    b       .Lle_cmp
.Lle_lt:
    adrp    x0, ll_lt@PAGE
    add     x0, x0, ll_lt@PAGEOFF
    b       .Lle_cmp
.Lle_gt:
    adrp    x0, ll_gt@PAGE
    add     x0, x0, ll_gt@PAGEOFF
    b       .Lle_cmp
.Lle_op:
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, str_comma_sp@PAGE
    add     x0, x0, str_comma_sp@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      llvm_emit_val
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x0, x23
    add     x23, x23, #1
    b       .Lle_ret
.Lle_cmp:
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, str_comma_sp@PAGE
    add     x0, x0, str_comma_sp@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      llvm_emit_val
    mov     w0, #'\n'
    strb    w0, [x21], #1
    // zext i1 %t<n> to i32
    mov     x25, x23
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x23
    bl      emit_i32_dec
    adrp    x0, ll_zext@PAGE
    add     x0, x0, ll_zext@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, ll_zext_end@PAGE
    add     x0, x0, ll_zext_end@PAGEOFF
    bl      emit_cstr
    mov     x0, x23
    add     x23, x23, #1
    b       .Lle_ret

.Lle_call:
    ldrb    w24, [x19], #1
    sub     w24, w24, #'0'
    cmp     w24, #9
    b.hi    .Lle_err
.Lle_cid_lp:
    cmp     x19, x20
    b.ge    .Lle_cid_dn
    ldrb    w0, [x19]
    sub     w1, w0, #'0'
    cmp     w1, #9
    b.hi    .Lle_cid_dn
    add     x19, x19, #1
    mov     w2, #10
    mul     w24, w24, w2
    add     w24, w24, w1
    b       .Lle_cid_lp
.Lle_cid_dn:
    mov     w25, #2
    cmp     w24, #63
    b.hi    .Lle_ca_go
    adrp    x0, fn_arity@PAGE
    add     x0, x0, fn_arity@PAGEOFF
    ldrb    w25, [x0, x24]
.Lle_ca_go:
    sub     sp, sp, #32
    mov     x0, #-300               // sentinel: emit literal 0
    str     x0, [sp, #0]
    str     x0, [sp, #8]
    str     x0, [sp, #16]
    str     x0, [sp, #24]
    mov     x26, #0
.Lle_ca_lp:
    cmp     x26, x25
    b.ge    .Lle_ca_emit
    cmp     x26, #4
    b.ge    .Lle_ca_emit
    stp     x24, x25, [sp, #-16]!
    stp     x26, xzr, [sp, #-16]!
    bl      llvm_emit_expr
    ldp     x26, xzr, [sp], #16
    ldp     x24, x25, [sp], #16
    cmp     x0, #-1
    b.eq    .Lle_ca_err
    str     x0, [sp, x26, lsl #3]
    add     x26, x26, #1
    b       .Lle_ca_lp
.Lle_ca_err:
    add     sp, sp, #32
    mov     x0, #-1
    b       .Lle_ret
.Lle_ca_emit:
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x23
    bl      emit_i32_dec
    adrp    x0, ll_call_1@PAGE
    add     x0, x0, ll_call_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_call_2@PAGE
    add     x0, x0, ll_call_2@PAGEOFF
    bl      emit_cstr
    ldr     x0, [sp, #0]
    cmp     x0, #-300
    b.ne    .Lle_a0
    mov     w0, #'0'
    strb    w0, [x21], #1
    b       .Lle_a1_p
.Lle_a0:
    bl      llvm_emit_val
.Lle_a1_p:
    adrp    x0, ll_call_3@PAGE
    add     x0, x0, ll_call_3@PAGEOFF
    bl      emit_cstr
    ldr     x0, [sp, #8]
    cmp     x0, #-300
    b.ne    .Lle_a1
    mov     w0, #'0'
    strb    w0, [x21], #1
    b       .Lle_a2_p
.Lle_a1:
    bl      llvm_emit_val
.Lle_a2_p:
    adrp    x0, ll_call_3@PAGE
    add     x0, x0, ll_call_3@PAGEOFF
    bl      emit_cstr
    ldr     x0, [sp, #16]
    cmp     x0, #-300
    b.ne    .Lle_a2
    mov     w0, #'0'
    strb    w0, [x21], #1
    b       .Lle_a3_p
.Lle_a2:
    bl      llvm_emit_val
.Lle_a3_p:
    adrp    x0, ll_call_3@PAGE
    add     x0, x0, ll_call_3@PAGEOFF
    bl      emit_cstr
    ldr     x0, [sp, #24]
    cmp     x0, #-300
    b.ne    .Lle_a3
    mov     w0, #'0'
    strb    w0, [x21], #1
    b       .Lle_a_end
.Lle_a3:
    bl      llvm_emit_val
.Lle_a_end:
    adrp    x0, ll_call_4@PAGE
    add     x0, x0, ll_call_4@PAGEOFF
    bl      emit_cstr
    add     sp, sp, #32
    mov     x0, x23
    add     x23, x23, #1
    b       .Lle_ret

.Lle_err:
    mov     x0, #-1
.Lle_ret:
    ldp     x26, xzr, [sp, #32]
    ldp     x24, x25, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret

// llvm_emit_add_const(x0 = base_ref, x1 = imm) -> x0 = ref
llvm_emit_add_const:
    cbz     x1, .Llac_ret
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x24, x25, [sp, #16]
    mov     x24, x0                 // base ref
    mov     x25, x1                 // imm
    mov     x0, x23                 // out temp
    add     x23, x23, #1
    stp     x0, xzr, [sp, #-16]!
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    ldr     x0, [sp]
    bl      emit_i32_dec
    adrp    x0, ll_add@PAGE
    add     x0, x0, ll_add@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    adrp    x0, str_comma_sp@PAGE
    add     x0, x0, str_comma_sp@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    ldp     x0, xzr, [sp], #16
    ldp     x24, x25, [sp, #16]
    ldp     x29, x30, [sp], #32
.Llac_ret:
    ret

// llvm_emit_mem_load(x0 = idx_ref) -> x0 = val_temp
llvm_emit_mem_load:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x24, x25, [sp, #16]
    mov     x24, x0                 // idx ref
    mov     x25, x23                // ptr temp
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, ll_gep@PAGE
    add     x0, x0, ll_gep@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x24, x23                // val temp
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_ld_ptr@PAGE
    add     x0, x0, ll_ld_ptr@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x0, x24
    ldp     x24, x25, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret

// llvm_emit_mem_store(x0 = idx_ref, x1 = val_ref)
llvm_emit_mem_store:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x24, x25, [sp, #16]
    stp     x26, xzr, [sp, #32]
    mov     x24, x0                 // idx ref
    mov     x25, x1                 // val ref
    mov     x26, x23                // ptr temp
    add     x23, x23, #1
    adrp    x0, ll_tmp_pfx@PAGE
    add     x0, x0, ll_tmp_pfx@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, ll_gep@PAGE
    add     x0, x0, ll_gep@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      llvm_emit_val
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     w0, #'\n'
    strb    w0, [x21], #1
    adrp    x0, ll_store_1@PAGE
    add     x0, x0, ll_store_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      llvm_emit_val
    adrp    x0, ll_st_ptr@PAGE
    add     x0, x0, ll_st_ptr@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    ldp     x26, xzr, [sp, #32]
    ldp     x24, x25, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret

// llvm_emit_trap_br(x0 = flag_temp)
llvm_emit_trap_br:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x24, xzr, [sp, #16]
    mov     x24, x0
    adrp    x0, ll_br_1@PAGE
    add     x0, x0, ll_br_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_tbr_2@PAGE
    add     x0, x0, ll_tbr_2@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_tbr_3@PAGE
    add     x0, x0, ll_tbr_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    adrp    x0, ll_trap_lbl@PAGE
    add     x0, x0, ll_trap_lbl@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, ll_trap_body@PAGE
    add     x0, x0, ll_trap_body@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, cg_colon_nl@PAGE
    add     x0, x0, cg_colon_nl@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    adrp    x0, ll_lok_name@PAGE
    add     x0, x0, ll_lok_name@PAGEOFF
    mov     x1, x24
    bl      ll_set_cur_bb_num
    ldp     x24, xzr, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret

// ll_set_cur_bb_str(x0 = cstr)
ll_set_cur_bb_str:
    adrp    x1, ll_cur_bb@PAGE
    add     x1, x1, ll_cur_bb@PAGEOFF
.Lscbs:
    ldrb    w2, [x0], #1
    strb    w2, [x1], #1
    cbnz    w2, .Lscbs
    ret

// ll_set_cur_bb_num(x0 = prefix_cstr, x1 = u32 id)
ll_set_cur_bb_num:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x21, xzr, [sp, #16]
    adrp    x21, ll_cur_bb@PAGE
    add     x21, x21, ll_cur_bb@PAGEOFF
.Lscbn_cp:
    ldrb    w2, [x0], #1
    cbz     w2, .Lscbn_num
    strb    w2, [x21], #1
    b       .Lscbn_cp
.Lscbn_num:
    mov     x0, x1
    bl      emit_i32_dec
    strb    wzr, [x21]
    ldp     x21, xzr, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret

// ============================================================
// cmd_compile_exec (v0.4 stack-machine ARM64 codegen)
// Supports: slots, #literals, ops, checked ops, ~ if/else, c calls/recursion
// ============================================================
cmd_compile_exec:
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]

    mov     x19, x0
    add     x20, x0, x1
    adrp    x21, out_buf@PAGE
    add     x21, x21, out_buf@PAGEOFF
    mov     x23, #0                 // global unique label counter

    // Reset string literal pool cursor (str_pool_ptr)
    adrp    x0, str_pool@PAGE
    add     x0, x0, str_pool@PAGEOFF
    adrp    x1, str_pool_ptr@PAGE
    add     x1, x1, str_pool_ptr@PAGEOFF
    str     x0, [x1]
    adrp    x0, has_main_flag@PAGE
    add     x0, x0, has_main_flag@PAGEOFF
    strb    wzr, [x0]
    adrp    x0, need_pi_flag@PAGE
    add     x0, x0, need_pi_flag@PAGEOFF
    strb    wzr, [x0]
    adrp    x0, need_cat_flag@PAGE
    add     x0, x0, need_cat_flag@PAGEOFF
    strb    wzr, [x0]
    adrp    x0, need_wr_flag@PAGE
    add     x0, x0, need_wr_flag@PAGEOFF
    strb    wzr, [x0]
    adrp    x0, need_in_flag@PAGE
    add     x0, x0, need_in_flag@PAGEOFF
    strb    wzr, [x0]
    adrp    x0, need_arg_flag@PAGE
    add     x0, x0, need_arg_flag@PAGEOFF
    strb    wzr, [x0]
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    strb    wzr, [x0]
    adrp    x0, need_net_flag@PAGE
    add     x0, x0, need_net_flag@PAGEOFF
    strb    wzr, [x0]
    adrp    x0, need_http_flag@PAGE
    add     x0, x0, need_http_flag@PAGEOFF
    strb    wzr, [x0]
    adrp    x0, need_sock_flag@PAGE
    add     x0, x0, need_sock_flag@PAGEOFF
    strb    wzr, [x0]

    mov     x0, x19
    sub     x1, x20, x19
    bl      scan_fn_arities

    adrp    x0, cg_header@PAGE
    add     x0, x0, cg_header@PAGEOFF
    bl      emit_cstr

.Lcg_loop:
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lcg_done
    ldrb    w0, [x19]
    cmp     w0, #'t'
    b.eq    .Lcg_skip_line
    cmp     w0, #'#'
    b.eq    .Lcg_skip_line
    cmp     w0, #'f'
    b.ne    .Lcg_err

    add     x19, x19, #1
    bl      parse_i32_dec
    mov     w22, w0
    cmp     w22, #63
    b.hi    .Lcg_err

    bl      skip_hspace
.Lcg_skip_sig:
    cmp     x19, x20
    b.ge    .Lcg_err
    ldrb    w0, [x19], #1
    cmp     w0, #' '
    b.ne    .Lcg_skip_sig

    // Detect standalone entry signature `>v@<eff...>` on f0 (e.g. >v@i, >v@f, >v@it)
    cbnz    w22, .Lcg_no_main_sig
    mov     x2, x19
    sub     x2, x2, #2              // last char before space
    mov     x3, #0                  // scan up to 6 chars back for '@'
.Lcg_m_scan:
    cmp     x3, #6
    b.ge    .Lcg_no_main_sig
    ldrb    w0, [x2]
    cmp     w0, #'@'
    b.eq    .Lcg_m_at
    sub     x2, x2, #1
    add     x3, x3, #1
    b       .Lcg_m_scan
.Lcg_m_at:
    ldrb    w0, [x2, #-1]
    cmp     w0, #'v'
    b.ne    .Lcg_no_main_sig
    adrp    x0, has_main_flag@PAGE
    add     x0, x0, has_main_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
.Lcg_no_main_sig:

    // Emit function header & prologue (saves x19/x20 for params 0/1) + TCO entry label
    adrp    x0, cg_fn1@PAGE
    add     x0, x0, cg_fn1@PAGEOFF
    bl      emit_cstr
    mov     x0, x22
    bl      emit_i32_dec
    adrp    x0, cg_fn2@PAGE
    add     x0, x0, cg_fn2@PAGEOFF
    bl      emit_cstr
    mov     x0, x22
    bl      emit_i32_dec
    adrp    x0, cg_fn_pro@PAGE
    add     x0, x0, cg_fn_pro@PAGEOFF
    bl      emit_cstr
    adrp    x0, cg_tc_lbl@PAGE
    add     x0, x0, cg_tc_lbl@PAGEOFF
    bl      emit_cstr
    mov     x0, x22
    bl      emit_i32_dec
    adrp    x0, cg_colon_nl@PAGE
    add     x0, x0, cg_colon_nl@PAGEOFF
    bl      emit_cstr

    mov     w26, #1                 // is_tail = 1 for function body root
    // Fast-path: check exact closed-form triangular sum pattern
    //   ~<0#1 1 c<id> -0#1 +10
    bl      skip_hspace
    bl      try_emit_closed_form
    cbnz    x0, .Lcg_cf_done

    bl      compile_emit_expr
    cmp     x0, #0
    b.lt    .Lcg_err

    adrp    x0, cg_fn_epi@PAGE
    add     x0, x0, cg_fn_epi@PAGEOFF
    bl      emit_cstr
    b       .Lcg_next

.Lcg_cf_done:
    // Closed-form emitted its own ret; still emit epilogue-free clean return
.Lcg_next:
    bl      skip_to_eol
    b       .Lcg_loop

.Lcg_skip_line:
    bl      skip_to_eol
    b       .Lcg_loop

.Lcg_done:
    // Emit standalone _main entry if f0 was `>v@i` and not --lib
    adrp    x0, lib_mode_flag@PAGE
    add     x0, x0, lib_mode_flag@PAGEOFF
    ldrb    w0, [x0]
    cbnz    w0, .Lcg_chk_pi
    adrp    x0, has_main_flag@PAGE
    add     x0, x0, has_main_flag@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lcg_chk_pi
    adrp    x0, cg_main_head@PAGE
    add     x0, x0, cg_main_head@PAGEOFF
    bl      emit_cstr
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lcg_main_nomem
    adrp    x0, cg_main_minit@PAGE
    add     x0, x0, cg_main_minit@PAGEOFF
    bl      emit_cstr
.Lcg_main_nomem:
    adrp    x0, cg_main_tail@PAGE
    add     x0, x0, cg_main_tail@PAGEOFF
    bl      emit_cstr

.Lcg_chk_pi:
    // Emit pure ARM64 _dit_print_i32 helper only when `p` is used
    adrp    x0, need_pi_flag@PAGE
    add     x0, x0, need_pi_flag@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lcg_chk_cat
    adrp    x0, cg_pi_helper@PAGE
    add     x0, x0, cg_pi_helper@PAGEOFF
    bl      emit_cstr

.Lcg_chk_cat:
    adrp    x0, need_cat_flag@PAGE
    add     x0, x0, need_cat_flag@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lcg_chk_wr
    adrp    x0, cg_cat_helper@PAGE
    add     x0, x0, cg_cat_helper@PAGEOFF
    bl      emit_cstr

.Lcg_chk_wr:
    adrp    x0, need_wr_flag@PAGE
    add     x0, x0, need_wr_flag@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lcg_chk_in
    adrp    x0, cg_wr_helper@PAGE
    add     x0, x0, cg_wr_helper@PAGEOFF
    bl      emit_cstr

.Lcg_chk_in:
    adrp    x0, need_in_flag@PAGE
    add     x0, x0, need_in_flag@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lcg_chk_arg
    adrp    x0, cg_in_helper@PAGE
    add     x0, x0, cg_in_helper@PAGEOFF
    bl      emit_cstr

.Lcg_chk_arg:
    adrp    x0, need_arg_flag@PAGE
    add     x0, x0, need_arg_flag@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lcg_chk_mem
    adrp    x0, cg_arg_helper@PAGE
    add     x0, x0, cg_arg_helper@PAGEOFF
    bl      emit_cstr

.Lcg_chk_mem:
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lcg_chk_net
    adrp    x0, cg_mem_helper@PAGE
    add     x0, x0, cg_mem_helper@PAGEOFF
    bl      emit_cstr

.Lcg_chk_net:
    adrp    x0, need_net_flag@PAGE
    add     x0, x0, need_net_flag@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lcg_chk_http
    adrp    x0, cg_net_helper@PAGE
    add     x0, x0, cg_net_helper@PAGEOFF
    bl      emit_cstr

.Lcg_chk_http:
    adrp    x0, need_http_flag@PAGE
    add     x0, x0, need_http_flag@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lcg_chk_sock
    adrp    x0, cg_http_helper@PAGE
    add     x0, x0, cg_http_helper@PAGEOFF
    bl      emit_cstr

.Lcg_chk_sock:
    adrp    x0, need_sock_flag@PAGE
    add     x0, x0, need_sock_flag@PAGEOFF
    ldrb    w0, [x0]
    cbz     w0, .Lcg_emit_pool
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    ldrb    w0, [x0]
    cbnz    w0, .Lcg_sock_emit
    adrp    x0, cg_mem_helper@PAGE
    add     x0, x0, cg_mem_helper@PAGEOFF
    bl      emit_cstr
.Lcg_sock_emit:
    adrp    x0, cg_sock_helper@PAGE
    add     x0, x0, cg_sock_helper@PAGEOFF
    bl      emit_cstr

.Lcg_emit_pool:
    // Append __TEXT,__const string literal pool if non-empty
    adrp    x0, str_pool@PAGE
    add     x0, x0, str_pool@PAGEOFF
    adrp    x1, str_pool_ptr@PAGE
    add     x1, x1, str_pool_ptr@PAGEOFF
    ldr     x1, [x1]
    cmp     x1, x0
    b.eq    .Lcg_finish
    stp     x1, xzr, [sp, #-16]!
    adrp    x0, cg_const_hdr@PAGE
    add     x0, x0, cg_const_hdr@PAGEOFF
    bl      emit_cstr
    ldp     x1, xzr, [sp], #16
    adrp    x0, str_pool@PAGE
    add     x0, x0, str_pool@PAGEOFF
.Lcg_pool_cp:
    cmp     x0, x1
    b.ge    .Lcg_finish
    ldrb    w2, [x0], #1
    strb    w2, [x21], #1
    b       .Lcg_pool_cp

.Lcg_finish:
    adrp    x0, out_buf@PAGE
    add     x0, x0, out_buf@PAGEOFF
    sub     x0, x21, x0
    b       .Lcg_ret
.Lcg_err:
    mov     x0, #-1
.Lcg_ret:
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #64
    ret

// compile_emit_expr: emits ARM64 computing expr into w0 (and w1 for checked ops)
// Uses x23 as unique label counter. Returns x0 = 0 ok, -1 err.
compile_emit_expr:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x24, x25, [sp, #16]
    stp     x26, xzr, [sp, #32]

    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lcm_err
    ldrb    w24, [x19], #1

    // Slot '0'..'7' -> w19..w26 (8 full register-allocated local slots!)
    sub     w0, w24, #'0'
    cmp     w0, #7
    b.hi    .Lcm_not_slot
    adrp    x1, cg_slot_tbl@PAGE
    add     x1, x1, cg_slot_tbl@PAGEOFF
    ldr     x0, [x1, x0, lsl #3]
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_slot:
    // Integer literal #<n>
    cmp     w24, #'#'
    b.ne    .Lcm_not_lit
    bl      parse_i32_dec
    mov     w25, w0                 // full 32-bit signed immediate
    adrp    x0, cg_movz@PAGE
    add     x0, x0, cg_movz@PAGEOFF
    bl      emit_cstr
    and     x0, x25, #0xffff
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    lsr     w25, w25, #16
    cbz     w25, .Lcm_lit_ok
    adrp    x0, cg_movk@PAGE
    add     x0, x0, cg_movk@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_lsl16@PAGE
    add     x0, x0, cg_lsl16@PAGEOFF
    bl      emit_cstr
.Lcm_lit_ok:
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_lit:
    // Print string literal: P"<text>" -> raw Mach-O SYS_WRITE syscall
    cmp     w24, #'P'
    b.ne    .Lcm_not_print
    cmp     x19, x20
    b.ge    .Lcm_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lcm_err

    mov     x25, x23                // string label id
    add     x23, x23, #1

    // Append `.Lstr_<id>: .ascii "..."\n.equ .Lstr_<id>_len, . - .Lstr_<id>\n` to str_pool
    stp     x21, xzr, [sp, #-16]!
    adrp    x21, str_pool_ptr@PAGE
    add     x21, x21, str_pool_ptr@PAGEOFF
    ldr     x21, [x21]

    adrp    x0, cg_str_1@PAGE
    add     x0, x0, cg_str_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_str_2@PAGE
    add     x0, x0, cg_str_2@PAGEOFF
    bl      emit_cstr
    mov     x24, #0                 // decoded byte length
.Lcm_pstr_cp:
    cmp     x19, x20
    b.ge    .Lcm_pstr_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lcm_pstr_end
    strb    w0, [x21], #1
    cmp     w0, #'\\'
    b.ne    .Lcm_pstr_inc
    // Escape sequence (\n, \t, \\, \") counts as 1 runtime byte
    cmp     x19, x20
    b.ge    .Lcm_pstr_err
    ldrb    w0, [x19], #1
    strb    w0, [x21], #1
.Lcm_pstr_inc:
    add     x24, x24, #1
    b       .Lcm_pstr_cp
.Lcm_pstr_err:
    ldp     x21, xzr, [sp], #16
    b       .Lcm_err
.Lcm_pstr_end:
    adrp    x0, cg_str_3@PAGE
    add     x0, x0, cg_str_3@PAGEOFF
    bl      emit_cstr

    adrp    x0, str_pool_ptr@PAGE
    add     x0, x0, str_pool_ptr@PAGEOFF
    str     x21, [x0]
    ldp     x21, xzr, [sp], #16

    // Emit syscall write(1, .Lstr_<id>, <len>)
    adrp    x0, cg_wr_1@PAGE
    add     x0, x0, cg_wr_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_wr_2@PAGE
    add     x0, x0, cg_wr_2@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_wr_3@PAGE
    add     x0, x0, cg_wr_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, cg_wr_4@PAGE
    add     x0, x0, cg_wr_4@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_print:
    // Read file & print to stdout: R"<path>"
    cmp     w24, #'R'
    b.ne    .Lcm_not_read
    cmp     x19, x20
    b.ge    .Lcm_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lcm_err

    mov     x25, x23
    add     x23, x23, #1

    // Store null-terminated path in str_pool as dit_str_<id>: .asciz "<path>"
    stp     x21, xzr, [sp, #-16]!
    adrp    x21, str_pool_ptr@PAGE
    add     x21, x21, str_pool_ptr@PAGEOFF
    ldr     x21, [x21]

    adrp    x0, cg_str_1@PAGE
    add     x0, x0, cg_str_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_asciz@PAGE
    add     x0, x0, cg_asciz@PAGEOFF
    bl      emit_cstr
.Lcm_rstr_cp:
    cmp     x19, x20
    b.ge    .Lcm_pstr_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lcm_rstr_end
    strb    w0, [x21], #1
    b       .Lcm_rstr_cp
.Lcm_rstr_end:
    adrp    x0, cg_str_3@PAGE
    add     x0, x0, cg_str_3@PAGEOFF
    bl      emit_cstr

    adrp    x0, str_pool_ptr@PAGE
    add     x0, x0, str_pool_ptr@PAGEOFF
    str     x21, [x0]
    ldp     x21, xzr, [sp], #16

    adrp    x0, need_cat_flag@PAGE
    add     x0, x0, need_cat_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]

    adrp    x0, cg_cat_1@PAGE
    add     x0, x0, cg_cat_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_cat_2@PAGE
    add     x0, x0, cg_cat_2@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_cat_3@PAGE
    add     x0, x0, cg_cat_3@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_read:
    // Write file: O"<path>" "<data>"
    cmp     w24, #'O'
    b.ne    .Lcm_not_write
    cmp     x19, x20
    b.ge    .Lcm_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lcm_err

    // id1 = path label, id2 = data label
    mov     x25, x23
    add     x23, x23, #2

    stp     x21, xzr, [sp, #-16]!
    adrp    x21, str_pool_ptr@PAGE
    add     x21, x21, str_pool_ptr@PAGEOFF
    ldr     x21, [x21]

    // Emit path: dit_str_<id1>: .asciz "<path>"
    adrp    x0, cg_str_1@PAGE
    add     x0, x0, cg_str_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_asciz@PAGE
    add     x0, x0, cg_asciz@PAGEOFF
    bl      emit_cstr
.Lcm_ow_path:
    cmp     x19, x20
    b.ge    .Lcm_pstr_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lcm_ow_pend
    strb    w0, [x21], #1
    b       .Lcm_ow_path
.Lcm_ow_pend:
    adrp    x0, cg_str_3@PAGE
    add     x0, x0, cg_str_3@PAGEOFF
    bl      emit_cstr

    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lcm_pstr_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lcm_pstr_err

    // Emit data: dit_str_<id1+1>: .ascii "<data>"
    adrp    x0, cg_str_1@PAGE
    add     x0, x0, cg_str_1@PAGEOFF
    bl      emit_cstr
    add     x0, x25, #1
    bl      emit_i32_dec
    adrp    x0, cg_str_2@PAGE
    add     x0, x0, cg_str_2@PAGEOFF
    bl      emit_cstr
    mov     x24, #0                 // decoded byte length
.Lcm_ow_data:
    cmp     x19, x20
    b.ge    .Lcm_pstr_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lcm_ow_dend
    strb    w0, [x21], #1
    cmp     w0, #'\\'
    b.ne    .Lcm_ow_inc
    cmp     x19, x20
    b.ge    .Lcm_pstr_err
    ldrb    w0, [x19], #1
    strb    w0, [x21], #1
.Lcm_ow_inc:
    add     x24, x24, #1
    b       .Lcm_ow_data
.Lcm_ow_dend:
    adrp    x0, cg_str_3@PAGE
    add     x0, x0, cg_str_3@PAGEOFF
    bl      emit_cstr

    adrp    x0, str_pool_ptr@PAGE
    add     x0, x0, str_pool_ptr@PAGEOFF
    str     x21, [x0]
    ldp     x21, xzr, [sp], #16

    adrp    x0, need_wr_flag@PAGE
    add     x0, x0, need_wr_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]

    // Emit call: _dit_write_file(path, data, len)
    adrp    x0, cg_wf_1@PAGE
    add     x0, x0, cg_wf_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_wf_2@PAGE
    add     x0, x0, cg_wf_2@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_wf_3@PAGE
    add     x0, x0, cg_wf_3@PAGEOFF
    bl      emit_cstr
    add     x0, x25, #1
    bl      emit_i32_dec
    adrp    x0, cg_wf_4@PAGE
    add     x0, x0, cg_wf_4@PAGEOFF
    bl      emit_cstr
    add     x0, x25, #1
    bl      emit_i32_dec
    adrp    x0, cg_wf_5@PAGE
    add     x0, x0, cg_wf_5@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, cg_wf_6@PAGE
    add     x0, x0, cg_wf_6@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_write:
    // Read stdin -> stdout: I
    cmp     w24, #'I'
    b.ne    .Lcm_not_stdin
    adrp    x0, need_in_flag@PAGE
    add     x0, x0, need_in_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    adrp    x0, cg_call_in@PAGE
    add     x0, x0, cg_call_in@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_stdin:
    // Read 1 byte from stdin: q -> w0 (0..255 or -1 on EOF)
    cmp     w24, #'q'
    b.ne    .Lcm_not_getb
    adrp    x0, cg_getb@PAGE
    add     x0, x0, cg_getb@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_getb:
    // Write 1 byte to stdout: w <expr>
    cmp     w24, #'w'
    b.ne    .Lcm_not_putb
    mov     w26, #0
    bl      compile_emit_expr
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_putb@PAGE
    add     x0, x0, cg_putb@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_putb:
    // argc (i32): a
    cmp     w24, #'a'
    b.ne    .Lcm_not_argc
    adrp    x0, need_arg_flag@PAGE
    add     x0, x0, need_arg_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    adrp    x0, cg_argc@PAGE
    add     x0, x0, cg_argc@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_argc:
    // print argv[1] + newline: A
    cmp     w24, #'A'
    b.ne    .Lcm_not_argv
    adrp    x0, need_arg_flag@PAGE
    add     x0, x0, need_arg_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    adrp    x0, cg_call_argv@PAGE
    add     x0, x0, cg_call_argv@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_argv:
    // Array store: [ <idx> <val> (bounds-checked)
    cmp     w24, #'['
    b.ne    .Lcm_not_aset
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // idx -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // val -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_aset@PAGE
    add     x0, x0, cg_aset@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_aset:
    // Array load: ] <idx> (bounds-checked)
    cmp     w24, #']'
    b.ne    .Lcm_not_aget
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // idx -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_aget@PAGE
    add     x0, x0, cg_aget@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_aget:
    // Struct field store: :<field> <base> <val> (bounds-checked)
    cmp     w24, #':'
    b.ne    .Lcm_not_fset
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    cmp     x19, x20
    b.ge    .Lcm_err
    ldrb    w25, [x19], #1
    sub     w25, w25, #'0'
    cmp     w25, #9
    b.hi    .Lcm_err
    mov     w26, #0
    bl      compile_emit_expr       // base -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    cbz     w25, .Lcm_fs_no_off
    adrp    x0, cg_add_off@PAGE
    add     x0, x0, cg_add_off@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
.Lcm_fs_no_off:
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // val -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_aset@PAGE
    add     x0, x0, cg_aset@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_fset:
    // Struct field load: .<field> <base> (bounds-checked)
    cmp     w24, #'.'
    b.ne    .Lcm_not_fget
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    cmp     x19, x20
    b.ge    .Lcm_err
    ldrb    w25, [x19], #1
    sub     w25, w25, #'0'
    cmp     w25, #9
    b.hi    .Lcm_err
    mov     w26, #0
    bl      compile_emit_expr       // base -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    cbz     w25, .Lcm_fg_no_off
    adrp    x0, cg_add_off@PAGE
    add     x0, x0, cg_add_off@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
.Lcm_fg_no_off:
    adrp    x0, cg_aget@PAGE
    add     x0, x0, cg_aget@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_fget:
    // Arena/heap allocate N i32 slots: H <count> -> base index in w0
    cmp     w24, #'H'
    b.ne    .Lcm_not_alloc
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // count -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_alloc@PAGE
    add     x0, x0, cg_alloc@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_alloc:
    // RAII arena scope auto-drop: k <expr> (save dit_hp, eval <expr>, restore dit_hp)
    cmp     w24, #'k'
    b.ne    .Lcm_not_scope
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    adrp    x0, cg_scope_save@PAGE
    add     x0, x0, cg_scope_save@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_scope_rest@PAGE
    add     x0, x0, cg_scope_rest@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_scope:
    // Native 64-bit fused mul-div: K <a> <b> <c> -> w0 = (i64(a)*i64(b))/i64(c)
    cmp     w24, #'K'
    b.ne    .Lcm_not_muldiv
    mov     w26, #0
    bl      compile_emit_expr       // a -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // b -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // c -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_muldiv64@PAGE
    add     x0, x0, cg_muldiv64@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_muldiv:
    // Vec new: V <cap> -> w0 = base index
    cmp     w24, #'V'
    b.ne    .Lcm_not_vnew
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // cap -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_vnew@PAGE
    add     x0, x0, cg_vnew@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_vnew:
    // Vec push: ^ <vec> <val> -> traps OOB if len >= cap
    cmp     w24, #'^'
    b.ne    .Lcm_not_vpush
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // vec -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // val -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_vpush@PAGE
    add     x0, x0, cg_vpush@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_vpush:
    // Vec len: l <vec> -> w0 = len
    cmp     w24, #'l'
    b.ne    .Lcm_not_vlen
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // vec -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_vlen@PAGE
    add     x0, x0, cg_vlen@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_vlen:
    // Dynamic Vec new: D <cap> -> w0 = base ([base]=cap, [base+1]=0, [base+2]=base+3)
    cmp     w24, #'D'
    b.ne    .Lcm_not_dnew
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // cap -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_dnew@PAGE
    add     x0, x0, cg_dnew@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_dnew:
    // Dynamic Vec auto-resize push: G <dvec> <val>
    cmp     w24, #'G'
    b.ne    .Lcm_not_dpush
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // dvec -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // val -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    // Emit cold call to _dit_dgrow (with in-place tail-extend) using unique label id x23
    mov     x25, x23
    add     x23, x23, #1
    adrp    x0, cg_dpush_1@PAGE
    add     x0, x0, cg_dpush_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_dpush_2@PAGE
    add     x0, x0, cg_dpush_2@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_dpush_7@PAGE
    add     x0, x0, cg_dpush_7@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_dpush:
    // Dynamic Vec bounds-checked get: g <dvec> <idx> -> w0 = val
    cmp     w24, #'g'
    b.ne    .Lcm_not_dget
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // dvec -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // idx -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_dget@PAGE
    add     x0, x0, cg_dget@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_dget:
    // Enum construct: E <tag> <payload> -> base index in dit_mem ([base]=tag, [base+1]=payload)
    cmp     w24, #'E'
    b.ne    .Lcm_not_enew
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // tag -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // payload -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_enew@PAGE
    add     x0, x0, cg_enew@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_enew:
    // Enum tag load: e <val> -> dit_mem[val]
    cmp     w24, #'e'
    b.ne    .Lcm_not_etag
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_aget@PAGE
    add     x0, x0, cg_aget@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_etag:
    // Enum payload load: d <val> -> dit_mem[val + 1]
    cmp     w24, #'d'
    b.ne    .Lcm_not_edata
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_vlen@PAGE        // exact same load [base + 1] bounds-checked!
    add     x0, x0, cg_vlen@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_edata:
    // Move ownership: M <slot> (zero-cost register read at runtime!)
    cmp     w24, #'M'
    b.ne    .Lcm_not_move
    cmp     x19, x20
    b.ge    .Lcm_err
    ldrb    w0, [x19], #1
    sub     w0, w0, #'0'
    cmp     w0, #7
    b.hi    .Lcm_err
    adrp    x1, cg_slot_tbl@PAGE
    add     x1, x1, cg_slot_tbl@PAGEOFF
    ldr     x0, [x1, x0, lsl #3]
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_move:
    // TCP socket create+close check: N -> w0 = 1 (ok) or 0 (err)
    cmp     w24, #'N'
    b.ne    .Lcm_not_net
    adrp    x0, need_net_flag@PAGE
    add     x0, x0, need_net_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    adrp    x0, cg_call_net@PAGE
    add     x0, x0, cg_call_net@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_net:
    // HTTP/1.1 single-shot server: Z <port>
    cmp     w24, #'Z'
    b.ne    .Lcm_not_http
    adrp    x0, need_http_flag@PAGE
    add     x0, x0, need_http_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // port -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_call_http@PAGE
    add     x0, x0, cg_call_http@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_http:
    // TCP bind+listen: B <port> -> w0 = listen_fd | -1
    cmp     w24, #'B'
    b.ne    .Lcm_not_tlisten
    adrp    x0, need_sock_flag@PAGE
    add     x0, x0, need_sock_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_call_listen@PAGE
    add     x0, x0, cg_call_listen@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_tlisten:
    // TCP accept: Y <listen_fd> -> w0 = client_fd | -1
    cmp     w24, #'Y'
    b.ne    .Lcm_not_taccept
    adrp    x0, need_sock_flag@PAGE
    add     x0, x0, need_sock_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_call_accept@PAGE
    add     x0, x0, cg_call_accept@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_taccept:
    // TCP recv: r <fd> <buf_idx> <max_len> -> w0 = nbytes | -1
    cmp     w24, #'r'
    b.ne    .Lcm_not_trecv
    adrp    x0, need_sock_flag@PAGE
    add     x0, x0, need_sock_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // fd -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // buf_idx -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // max_len -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_call_recv@PAGE
    add     x0, x0, cg_call_recv@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_trecv:
    // TCP send: s <fd> <buf_idx> <len> -> w0 = nbytes | -1
    cmp     w24, #'s'
    b.ne    .Lcm_not_tsend
    adrp    x0, need_sock_flag@PAGE
    add     x0, x0, need_sock_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // fd -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // buf_idx -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // len -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_call_send@PAGE
    add     x0, x0, cg_call_send@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_tsend:
    // Close socket/fd: x <fd> -> w0 = 0 | -1
    cmp     w24, #'x'
    b.ne    .Lcm_not_tclose
    adrp    x0, need_sock_flag@PAGE
    add     x0, x0, need_sock_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_call_close@PAGE
    add     x0, x0, cg_call_close@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_tclose:
    // Copy string literal into dit_mem: b <buf_idx> "<str>" -> w0 = len
    cmp     w24, #'b'
    b.ne    .Lcm_not_bstr
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // buf_idx -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
.Lcm_bs_sp:
    cmp     x19, x20
    b.ge    .Lcm_err
    ldrb    w0, [x19]
    cmp     w0, #' '
    b.ne    .Lcm_bs_q
    add     x19, x19, #1
    b       .Lcm_bs_sp
.Lcm_bs_q:
    cmp     x19, x20
    b.ge    .Lcm_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lcm_err
    // Allocate str_id in x23 and append `dit_str_<id>: .ascii "..."\n` to str_pool
    mov     x25, x23
    add     x23, x23, #1
    stp     x21, xzr, [sp, #-16]!
    adrp    x21, str_pool_ptr@PAGE
    add     x21, x21, str_pool_ptr@PAGEOFF
    ldr     x21, [x21]
    adrp    x0, cg_str_1@PAGE
    add     x0, x0, cg_str_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_str_2@PAGE
    add     x0, x0, cg_str_2@PAGEOFF
    bl      emit_cstr
    mov     x24, #0                 // decoded byte length
.Lcm_bs_loop:
    cmp     x19, x20
    b.ge    .Lcm_bs_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lcm_bs_done
    strb    w0, [x21], #1
    add     x24, x24, #1
    cmp     w0, #'\\'
    b.ne    .Lcm_bs_loop
    cmp     x19, x20
    b.ge    .Lcm_bs_err
    ldrb    w0, [x19], #1
    strb    w0, [x21], #1
    b       .Lcm_bs_loop
.Lcm_bs_err:
    ldp     x21, xzr, [sp], #16
    b       .Lcm_err
.Lcm_bs_done:
    adrp    x0, cg_str_3@PAGE
    add     x0, x0, cg_str_3@PAGEOFF
    bl      emit_cstr
    adrp    x0, str_pool_ptr@PAGE
    add     x0, x0, str_pool_ptr@PAGEOFF
    str     x21, [x0]
    ldp     x21, xzr, [sp], #16     // restore out_buf cursor
    // Emit: adrp x1, dit_str_<id>@PAGE; add x1, ...; mov w2, #<len>; bl _dit_copy_str
    adrp    x0, cg_bs_1@PAGE
    add     x0, x0, cg_bs_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_bs_2@PAGE
    add     x0, x0, cg_bs_2@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_bs_3@PAGE
    add     x0, x0, cg_bs_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, cg_bs_4@PAGE
    add     x0, x0, cg_bs_4@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_bstr:
    // Pre-fork worker process: F -> w0 = 0 (child), child_pid (parent), -1 (err)
    cmp     w24, #'F'
    b.ne    .Lcm_not_fork
    adrp    x0, need_sock_flag@PAGE
    add     x0, x0, need_sock_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    adrp    x0, cg_call_fork@PAGE
    add     x0, x0, cg_call_fork@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_fork:
    // Darwin kqueue async event loop: o <op> <a> <b> -> w0
    cmp     w24, #'o'
    b.ne    .Lcm_not_kq
    adrp    x0, need_sock_flag@PAGE
    add     x0, x0, need_sock_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // op
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // a
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // b
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_call_kq@PAGE
    add     x0, x0, cg_call_kq@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_kq:
    // Zero-copy send string literal directly from __TEXT,__const: Q <fd> "<str>" -> w0 = nbytes | -1
    cmp     w24, #'Q'
    b.ne    .Lcm_not_qsend
    mov     w26, #0
    bl      compile_emit_expr       // fd -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
.Lcm_qs_sp:
    cmp     x19, x20
    b.ge    .Lcm_err
    ldrb    w0, [x19]
    cmp     w0, #' '
    b.ne    .Lcm_qs_q
    add     x19, x19, #1
    b       .Lcm_qs_sp
.Lcm_qs_q:
    cmp     x19, x20
    b.ge    .Lcm_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lcm_err
    mov     x25, x23
    add     x23, x23, #1
    stp     x21, xzr, [sp, #-16]!
    adrp    x21, str_pool_ptr@PAGE
    add     x21, x21, str_pool_ptr@PAGEOFF
    ldr     x21, [x21]
    adrp    x0, cg_str_1@PAGE
    add     x0, x0, cg_str_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_str_2@PAGE
    add     x0, x0, cg_str_2@PAGEOFF
    bl      emit_cstr
    mov     x24, #0
.Lcm_qs_loop:
    cmp     x19, x20
    b.ge    .Lcm_qs_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lcm_qs_done
    strb    w0, [x21], #1
    add     x24, x24, #1
    cmp     w0, #'\\'
    b.ne    .Lcm_qs_loop
    cmp     x19, x20
    b.ge    .Lcm_qs_err
    ldrb    w0, [x19], #1
    strb    w0, [x21], #1
    b       .Lcm_qs_loop
.Lcm_qs_err:
    ldp     x21, xzr, [sp], #16
    b       .Lcm_err
.Lcm_qs_done:
    adrp    x0, cg_str_3@PAGE
    add     x0, x0, cg_str_3@PAGEOFF
    bl      emit_cstr
    adrp    x0, str_pool_ptr@PAGE
    add     x0, x0, str_pool_ptr@PAGEOFF
    str     x21, [x0]
    ldp     x21, xzr, [sp], #16
    // Emit direct write(fd, dit_str_<id>, len) syscall (zero-copy!)
    adrp    x0, cg_qs_1@PAGE
    add     x0, x0, cg_qs_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_qs_2@PAGE
    add     x0, x0, cg_qs_2@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_qs_3@PAGE
    add     x0, x0, cg_qs_3@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    adrp    x0, cg_qs_4@PAGE
    add     x0, x0, cg_qs_4@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_qsend:
    // Hardware IEEE-754 f64 op: J <op> <a> <b> <dst> -> w0
    cmp     w24, #'J'
    b.ne    .Lcm_not_f64
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // op
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // a
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // b
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // dst
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_call_f64@PAGE
    add     x0, x0, cg_call_f64@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_f64:
    // Byte-packed u8 heap op: U <op> <base_idx> <byte_off> <val> -> w0
    cmp     w24, #'U'
    b.ne    .Lcm_not_u8
    adrp    x0, need_mem_flag@PAGE
    add     x0, x0, need_mem_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    mov     w26, #0
    bl      compile_emit_expr       // op
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // base_idx
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // byte_off
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0
    bl      compile_emit_expr       // val
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_call_u8@PAGE
    add     x0, x0, cg_call_u8@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_u8:
    // Unix timestamp (seconds): T -> Darwin SYS_GETTIMEOFDAY (116)
    cmp     w24, #'T'
    b.ne    .Lcm_not_time
    adrp    x0, cg_time_now@PAGE
    add     x0, x0, cg_time_now@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_time:
    // Print signed i32 + newline: p <expr>
    cmp     w24, #'p'
    b.ne    .Lcm_not_pi
    mov     w26, #0
    bl      compile_emit_expr       // value -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, need_pi_flag@PAGE
    add     x0, x0, need_pi_flag@PAGEOFF
    mov     w1, #1
    strb    w1, [x0]
    adrp    x0, cg_call_pi@PAGE
    add     x0, x0, cg_call_pi@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_pi:
    // Sequence: S <e1> <e2>
    cmp     w24, #'S'
    b.ne    .Lcm_not_seq
    mov     w26, #0
    bl      compile_emit_expr
    cmp     x0, #0
    b.lt    .Lcm_ret
    ldr     x26, [sp, #32]          // tail position inherited by e2
    bl      compile_emit_expr
    b       .Lcm_ret

.Lcm_not_seq:
    // Let/assign: L <slot> <val> <body>
    cmp     w24, #'L'
    b.ne    .Lcm_not_let
    cmp     x19, x20
    b.ge    .Lcm_err
    ldrb    w25, [x19], #1
    sub     w25, w25, #'0'
    cmp     w25, #7
    b.hi    .Lcm_err
    bl      try_emit_fused_let
    cbnz    x0, .Lcm_let_done
    mov     w26, #0
    bl      compile_emit_expr       // val -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x1, cg_st_tbl@PAGE
    add     x1, x1, cg_st_tbl@PAGEOFF
    ldr     x0, [x1, x25, lsl #3]
.Lcm_st_emit:
    bl      emit_cstr
.Lcm_let_done:
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_let:
    // While loop: W <cond> <body>
    cmp     w24, #'W'
    b.ne    .Lcm_not_while
    mov     x25, x23
    add     x23, x23, #1
    adrp    x0, cg_wh_s@PAGE
    add     x0, x0, cg_wh_s@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_colon_nl@PAGE
    add     x0, x0, cg_colon_nl@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      try_emit_fused_while_cond
    cbnz    x0, .Lcm_wh_body
    mov     w26, #0
    bl      compile_emit_expr       // cond -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_wh_cbz@PAGE
    add     x0, x0, cg_wh_cbz@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
.Lcm_wh_body:
    mov     w26, #0
    bl      compile_emit_expr       // body
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_wh_b@PAGE
    add     x0, x0, cg_wh_b@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_wh_e@PAGE
    add     x0, x0, cg_wh_e@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_wh_end@PAGE
    add     x0, x0, cg_wh_end@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_while:
    // Conditional: ~ <cond> <then> <else>
    cmp     w24, #'~'
    b.ne    .Lcm_not_if
    mov     x25, x23                // label id
    add     x23, x23, #1
    mov     w26, #0                 // cond is NOT tail
    bl      compile_emit_expr
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_cbz_else@PAGE
    add     x0, x0, cg_cbz_else@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    ldr     x26, [sp, #32]          // then inherits is_tail
    bl      compile_emit_expr
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_b_end@PAGE
    add     x0, x0, cg_b_end@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_lbl_else@PAGE
    add     x0, x0, cg_lbl_else@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_colon_nl@PAGE
    add     x0, x0, cg_colon_nl@PAGEOFF
    bl      emit_cstr
    ldr     x26, [sp, #32]          // else inherits is_tail
    bl      compile_emit_expr
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_lbl_end@PAGE
    add     x0, x0, cg_lbl_end@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_colon_nl@PAGE
    add     x0, x0, cg_colon_nl@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_if:
    // Call: c<id> <arg0> .. <arg_{arity-1}> (variable arity 0..4)
    cmp     w24, #'c'
    b.ne    .Lcm_not_call
    cmp     x19, x20
    b.ge    .Lcm_err
    bl      parse_i32_dec
    mov     w25, w0                 // target fn_id
    cmp     w25, #63
    b.hi    .Lcm_err
    adrp    x2, fn_arity@PAGE
    add     x2, x2, fn_arity@PAGEOFF
    ldrb    w24, [x2, x25]          // arity (0..4)

    // Fast path for arity == 2 (preserves existing self-TCO!)
    cmp     w24, #2
    b.eq    .Lcm_call_2

    // General path for arity 0, 1, 3, 4: eval & push each arg, then pop into w0..w(arity-1)
    mov     w0, #0
.Lcm_ca_push:
    cmp     w0, w24
    b.ge    .Lcm_ca_pop_init
    stp     x0, x24, [sp, #-16]!
    mov     w26, #0
    bl      compile_emit_expr
    ldp     x4, x24, [sp], #16
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    add     w0, w4, #1
    b       .Lcm_ca_push

.Lcm_ca_pop_init:
    mov     w4, w24
.Lcm_ca_pop:
    cbz     w4, .Lcm_ca_bl
    sub     w4, w4, #1
    stp     x4, xzr, [sp, #-16]!
    adrp    x0, cg_pop_w@PAGE
    add     x0, x0, cg_pop_w@PAGEOFF
    bl      emit_cstr
    ldr     x0, [sp]
    bl      emit_i32_dec
    adrp    x0, cg_pop_end@PAGE
    add     x0, x0, cg_pop_end@PAGEOFF
    bl      emit_cstr
    ldp     x4, xzr, [sp], #16
    b       .Lcm_ca_pop

.Lcm_ca_bl:
    adrp    x0, cg_bl_f@PAGE
    add     x0, x0, cg_bl_f@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lcm_ret

.Lcm_call_2:
    mov     w26, #0                 // args are NOT tail
    bl      compile_emit_expr       // arg0 -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0                 // args are NOT tail
    bl      compile_emit_expr       // arg1 -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    // Check self tail-call optimization (saved is_tail == 1 && target == w22)
    ldr     x26, [sp, #32]
    cbz     w26, .Lcm_call_normal
    cmp     w25, w22
    b.ne    .Lcm_call_normal
    adrp    x0, cg_tco_jump@PAGE
    add     x0, x0, cg_tco_jump@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lcm_ret
.Lcm_call_normal:
    adrp    x0, cg_call_prep@PAGE
    add     x0, x0, cg_call_prep@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lcm_ret

.Lcm_not_call:
    // Binary op
    mov     w25, #0                 // checked flag
    cmp     x19, x20
    b.ge    .Lcm_err
    ldrb    w0, [x19]
    cmp     w0, #'?'
    b.ne    .Lcm_no_q
    mov     w25, #1
    add     x19, x19, #1
.Lcm_no_q:
    mov     w26, #0                 // binary operands are NOT tail
    // General register peephole: <op> <slot 0..7> #<imm> (zero stack push/pop!)
    cbnz    w25, .Lcm_skip_si
    bl      try_emit_slot_imm
    cbnz    x0, .Lcm_si_done
.Lcm_skip_si:
    // General register peephole: if both operands are single slots '0'..'7'
    // skip str/ldr [sp] completely!
    bl      try_load_slot_pair
    cbnz    x0, .Lcm_have_pair

    bl      compile_emit_expr       // lhs -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_push@PAGE
    add     x0, x0, cg_push@PAGEOFF
    bl      emit_cstr
    mov     w26, #0                 // binary operands are NOT tail
    bl      compile_emit_expr       // rhs -> w0
    cmp     x0, #0
    b.lt    .Lcm_ret
    adrp    x0, cg_pop_bin@PAGE
    add     x0, x0, cg_pop_bin@PAGEOFF
    bl      emit_cstr
.Lcm_have_pair:
    b       .Lcm_do_bin
.Lcm_si_done:
    mov     x0, #0
    b       .Lcm_ret
.Lcm_do_bin:

    cbnz    w25, .Lcm_chk
    cmp     w24, #'+'
    b.eq    .Lcm_add
    cmp     w24, #'-'
    b.eq    .Lcm_sub
    cmp     w24, #'*'
    b.eq    .Lcm_mul
    cmp     w24, #'/'
    b.eq    .Lcm_div
    cmp     w24, #'='
    b.eq    .Lcm_eq
    cmp     w24, #'!'
    b.eq    .Lcm_ne
    cmp     w24, #'<'
    b.eq    .Lcm_lt
    cmp     w24, #'>'
    b.eq    .Lcm_gt
    b       .Lcm_err
.Lcm_chk:
    cmp     w24, #'+'
    b.eq    .Lcm_cadd
    cmp     w24, #'-'
    b.eq    .Lcm_csub
    cmp     w24, #'*'
    b.eq    .Lcm_cmul
    cmp     w24, #'/'
    b.eq    .Lcm_cdiv
    b       .Lcm_err
.Lcm_add:
    adrp    x0, cg_op_add@PAGE
    add     x0, x0, cg_op_add@PAGEOFF
    b       .Lcm_emit_op
.Lcm_sub:
    adrp    x0, cg_op_sub@PAGE
    add     x0, x0, cg_op_sub@PAGEOFF
    b       .Lcm_emit_op
.Lcm_mul:
    adrp    x0, cg_op_mul@PAGE
    add     x0, x0, cg_op_mul@PAGEOFF
    b       .Lcm_emit_op
.Lcm_div:
    adrp    x0, cg_op_div@PAGE
    add     x0, x0, cg_op_div@PAGEOFF
    b       .Lcm_emit_op
.Lcm_eq:
    adrp    x0, cg_op_eq@PAGE
    add     x0, x0, cg_op_eq@PAGEOFF
    b       .Lcm_emit_op
.Lcm_ne:
    adrp    x0, cg_op_ne@PAGE
    add     x0, x0, cg_op_ne@PAGEOFF
    b       .Lcm_emit_op
.Lcm_lt:
    adrp    x0, cg_op_lt@PAGE
    add     x0, x0, cg_op_lt@PAGEOFF
    b       .Lcm_emit_op
.Lcm_gt:
    adrp    x0, cg_op_gt@PAGE
    add     x0, x0, cg_op_gt@PAGEOFF
    b       .Lcm_emit_op
.Lcm_cadd:
    adrp    x0, cg_op_cadd@PAGE
    add     x0, x0, cg_op_cadd@PAGEOFF
    b       .Lcm_emit_op
.Lcm_csub:
    adrp    x0, cg_op_csub@PAGE
    add     x0, x0, cg_op_csub@PAGEOFF
    b       .Lcm_emit_op
.Lcm_cmul:
    adrp    x0, cg_op_cmul@PAGE
    add     x0, x0, cg_op_cmul@PAGEOFF
    b       .Lcm_emit_op
.Lcm_cdiv:
    mov     x25, x23
    add     x23, x23, #1
    adrp    x0, cg_op_cdiv1@PAGE
    add     x0, x0, cg_op_cdiv1@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_op_cdiv2@PAGE
    add     x0, x0, cg_op_cdiv2@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_op_cdiv3@PAGE
    add     x0, x0, cg_op_cdiv3@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_op_cdiv4@PAGE
    add     x0, x0, cg_op_cdiv4@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_op_cdiv5@PAGE
    add     x0, x0, cg_op_cdiv5@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_op_cdiv6@PAGE
    add     x0, x0, cg_op_cdiv6@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_op_cdiv7@PAGE
    add     x0, x0, cg_op_cdiv7@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_colon_nl@PAGE
    add     x0, x0, cg_colon_nl@PAGEOFF
.Lcm_emit_op:
    bl      emit_cstr
    mov     x0, #0
    b       .Lcm_ret
.Lcm_err:
    mov     x0, #-1
.Lcm_ret:
    ldp     x26, xzr, [sp, #32]
    ldp     x24, x25, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret

// try_emit_fused_let(w25 = dst_slot 0..7):
//   Matches (+|-) <srcA 0..7> (<srcB 0..7> | #<0..4095>)
//   Emits single ARM64 instruction: add/sub w<dst>, w<a>, w<b> / #<imm>
try_emit_fused_let:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x24, [sp, #16]
    stp     x25, x26, [sp, #32]

    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Ltfl_no
    ldrb    w24, [x19], #1          // op
    cmp     w24, #'+'
    b.eq    .Ltfl_op_ok
    cmp     w24, #'-'
    b.ne    .Ltfl_no
.Ltfl_op_ok:
    cmp     x19, x20
    b.ge    .Ltfl_no
    ldrb    w0, [x19]
    cmp     w0, #'?'
    b.eq    .Ltfl_no
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Ltfl_no
    ldrb    w0, [x19], #1
    sub     w26, w0, #'0'           // srcA 0..7
    cmp     w26, #7
    b.hi    .Ltfl_no
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Ltfl_no
    ldrb    w0, [x19]
    cmp     w0, #'#'
    b.eq    .Ltfl_imm
    sub     w1, w0, #'0'            // srcB 0..7
    cmp     w1, #7
    b.hi    .Ltfl_no
    add     x19, x19, #1
    // Emit: add/sub w<19+dst>, w<19+a>, w<19+b>
    stp     x1, xzr, [sp, #-16]!
    cmp     w24, #'+'
    b.eq    .Ltfl_rr_add
    adrp    x0, cg_fsub_w@PAGE
    add     x0, x0, cg_fsub_w@PAGEOFF
    b       .Ltfl_rr_op
.Ltfl_rr_add:
    adrp    x0, cg_fadd_w@PAGE
    add     x0, x0, cg_fadd_w@PAGEOFF
.Ltfl_rr_op:
    bl      emit_cstr
    add     w0, w25, #19
    bl      emit_i32_dec
    adrp    x0, cg_comma_w@PAGE
    add     x0, x0, cg_comma_w@PAGEOFF
    bl      emit_cstr
    add     w0, w26, #19
    bl      emit_i32_dec
    adrp    x0, cg_comma_w@PAGE
    add     x0, x0, cg_comma_w@PAGEOFF
    bl      emit_cstr
    ldp     x1, xzr, [sp], #16
    add     w0, w1, #19
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    b       .Ltfl_yes
.Ltfl_imm:
    add     x19, x19, #1
    cmp     x19, x20
    b.ge    .Ltfl_no
    ldrb    w0, [x19]
    sub     w1, w0, #'0'
    cmp     w1, #9
    b.hi    .Ltfl_no
    bl      parse_i32_dec
    cmp     w0, #0
    b.lt    .Ltfl_no
    cmp     w0, #4095
    b.hi    .Ltfl_no
    stp     x0, xzr, [sp, #-16]!
    cmp     w24, #'+'
    b.eq    .Ltfl_ri_add
    adrp    x0, cg_fsub_w@PAGE
    add     x0, x0, cg_fsub_w@PAGEOFF
    b       .Ltfl_ri_op
.Ltfl_ri_add:
    adrp    x0, cg_fadd_w@PAGE
    add     x0, x0, cg_fadd_w@PAGEOFF
.Ltfl_ri_op:
    bl      emit_cstr
    add     w0, w25, #19
    bl      emit_i32_dec
    adrp    x0, cg_comma_w@PAGE
    add     x0, x0, cg_comma_w@PAGEOFF
    bl      emit_cstr
    add     w0, w26, #19
    bl      emit_i32_dec
    adrp    x0, cg_comma_hash@PAGE
    add     x0, x0, cg_comma_hash@PAGEOFF
    bl      emit_cstr
    ldp     x0, xzr, [sp], #16
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
.Ltfl_yes:
    mov     x0, #1
    ldp     x29, x30, [sp]
    ldr     x24, [sp, #24]
    ldp     x25, x26, [sp, #32]
    add     sp, sp, #48
    ret
.Ltfl_no:
    ldp     x25, x26, [sp, #32]
    ldp     x19, x24, [sp, #16]
    mov     x0, #0
    ldp     x29, x30, [sp], #48
    ret

// try_emit_fused_while_cond(x0 = label_id):
//   Matches (<|>|=|!) <slot 0..7> #<0..65535>
//   Emits cmp + inverted b.<cc> .Lwe_<id> directly (zero cset, zero cbz!)
try_emit_fused_while_cond:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x24, [sp, #16]
    stp     x25, x26, [sp, #32]
    mov     x25, x0                 // label id

    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Ltfw_no
    ldrb    w24, [x19], #1          // op
    cmp     w24, #'<'
    b.eq    .Ltfw_op_ok
    cmp     w24, #'>'
    b.eq    .Ltfw_op_ok
    cmp     w24, #'='
    b.eq    .Ltfw_op_ok
    cmp     w24, #'!'
    b.ne    .Ltfw_no
.Ltfw_op_ok:
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Ltfw_no
    ldrb    w0, [x19], #1
    sub     w26, w0, #'0'           // slot 0..7
    cmp     w26, #7
    b.hi    .Ltfw_no
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Ltfw_no
    ldrb    w0, [x19], #1
    cmp     w0, #'#'
    b.ne    .Ltfw_no
    cmp     x19, x20
    b.ge    .Ltfw_no
    ldrb    w0, [x19]
    sub     w1, w0, #'0'
    cmp     w1, #9
    b.hi    .Ltfw_no
    bl      parse_i32_dec
    cmp     w0, #0
    b.lt    .Ltfw_no
    mov     w1, #65535
    cmp     w0, w1
    b.hi    .Ltfw_no
    stp     x0, xzr, [sp, #-16]!
    add     w26, w26, #19
    cmp     w0, #4095
    b.hi    .Ltfw_big
    adrp    x0, cg_cmp_w@PAGE
    add     x0, x0, cg_cmp_w@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, cg_comma_hash@PAGE
    add     x0, x0, cg_comma_hash@PAGEOFF
    bl      emit_cstr
    ldp     x0, xzr, [sp], #16
    bl      emit_i32_dec
    b       .Ltfw_br
.Ltfw_big:
    adrp    x0, cg_ld10_imm@PAGE
    add     x0, x0, cg_ld10_imm@PAGEOFF
    bl      emit_cstr
    ldp     x0, xzr, [sp], #16
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    adrp    x0, cg_cmp_w@PAGE
    add     x0, x0, cg_cmp_w@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    adrp    x0, cg_comma_w10@PAGE
    add     x0, x0, cg_comma_w10@PAGEOFF
    bl      emit_cstr
.Ltfw_br:
    mov     w0, #'\n'
    strb    w0, [x21], #1
    cmp     w24, #'<'
    b.eq    .Ltfw_ge
    cmp     w24, #'>'
    b.eq    .Ltfw_le
    cmp     w24, #'='
    b.eq    .Ltfw_ne
    adrp    x0, cg_b_eq_we@PAGE
    add     x0, x0, cg_b_eq_we@PAGEOFF
    b       .Ltfw_eb
.Ltfw_ge:
    adrp    x0, cg_b_ge_we@PAGE
    add     x0, x0, cg_b_ge_we@PAGEOFF
    b       .Ltfw_eb
.Ltfw_le:
    adrp    x0, cg_b_le_we@PAGE
    add     x0, x0, cg_b_le_we@PAGEOFF
    b       .Ltfw_eb
.Ltfw_ne:
    adrp    x0, cg_b_ne_we@PAGE
    add     x0, x0, cg_b_ne_we@PAGEOFF
.Ltfw_eb:
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x0, #1
    ldp     x29, x30, [sp]
    ldr     x24, [sp, #24]
    ldp     x25, x26, [sp, #32]
    add     sp, sp, #48
    ret
.Ltfw_no:
    ldp     x25, x26, [sp, #32]
    ldp     x19, x24, [sp, #16]
    mov     x0, #0
    ldp     x29, x30, [sp], #48
    ret

// try_emit_slot_imm: when w24 is (+,-,=,!,<,>), if [x19] is slot '0'..'7'
// followed by optional spaces and '#<imm>' (0..65535), emit register-direct op
// with ZERO stack push/pop. Returns x0=1 if emitted, 0 otherwise.
try_emit_slot_imm:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x24, [sp, #16]
    stp     x25, x26, [sp, #32]

    // Check op is +, -, =, !, <, >
    cmp     w24, #'+'
    b.eq    .Ltsi_op_ok
    cmp     w24, #'-'
    b.eq    .Ltsi_op_ok
    cmp     w24, #'='
    b.eq    .Ltsi_op_ok
    cmp     w24, #'!'
    b.eq    .Ltsi_op_ok
    cmp     w24, #'<'
    b.eq    .Ltsi_op_ok
    cmp     w24, #'>'
    b.ne    .Ltsi_no
.Ltsi_op_ok:
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Ltsi_no
    ldrb    w0, [x19], #1
    sub     w25, w0, #'0'           // slot 0..7
    cmp     w25, #7
    b.hi    .Ltsi_no
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Ltsi_no
    ldrb    w0, [x19], #1
    cmp     w0, #'#'
    b.ne    .Ltsi_no
    cmp     x19, x20
    b.ge    .Ltsi_no
    ldrb    w0, [x19]
    sub     w1, w0, #'0'
    cmp     w1, #9
    b.hi    .Ltsi_no
    bl      parse_i32_dec
    cmp     w0, #0
    b.lt    .Ltsi_no
    mov     w26, w0                 // imm >= 0
    add     w25, w25, #19           // ARM64 register w19..w26

    cmp     w24, #'+'
    b.eq    .Ltsi_add
    cmp     w24, #'-'
    b.eq    .Ltsi_sub

    // Comparison: =, !, <, >
    cmp     w26, #4095
    b.hi    .Ltsi_cmp_big
    adrp    x0, cg_cmp_w@PAGE
    add     x0, x0, cg_cmp_w@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_comma_hash@PAGE
    add     x0, x0, cg_comma_hash@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    b       .Ltsi_cset
.Ltsi_cmp_big:
    mov     w1, #65535
    cmp     w26, w1
    b.hi    .Ltsi_no
    adrp    x0, cg_ld10_imm@PAGE
    add     x0, x0, cg_ld10_imm@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    adrp    x0, cg_cmp_w@PAGE
    add     x0, x0, cg_cmp_w@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_comma_w10@PAGE
    add     x0, x0, cg_comma_w10@PAGEOFF
    bl      emit_cstr
.Ltsi_cset:
    mov     w0, #'\n'
    strb    w0, [x21], #1
    cmp     w24, #'='
    b.eq    .Ltsi_eq
    cmp     w24, #'!'
    b.eq    .Ltsi_ne
    cmp     w24, #'<'
    b.eq    .Ltsi_lt
    adrp    x0, cg_gt@PAGE
    add     x0, x0, cg_gt@PAGEOFF
    b       .Ltsi_ec
.Ltsi_eq:
    adrp    x0, cg_eq@PAGE
    add     x0, x0, cg_eq@PAGEOFF
    b       .Ltsi_ec
.Ltsi_ne:
    adrp    x0, cg_ne@PAGE
    add     x0, x0, cg_ne@PAGEOFF
    b       .Ltsi_ec
.Ltsi_lt:
    adrp    x0, cg_lt@PAGE
    add     x0, x0, cg_lt@PAGEOFF
.Ltsi_ec:
    bl      emit_cstr
    b       .Ltsi_yes

.Ltsi_add:
    cmp     w26, #4095
    b.hi    .Ltsi_no
    adrp    x0, cg_add_w0_w@PAGE
    add     x0, x0, cg_add_w0_w@PAGEOFF
    b       .Ltsi_arith
.Ltsi_sub:
    cmp     w26, #4095
    b.hi    .Ltsi_no
    adrp    x0, cg_sub_w0_w@PAGE
    add     x0, x0, cg_sub_w0_w@PAGEOFF
.Ltsi_arith:
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    adrp    x0, cg_comma_hash@PAGE
    add     x0, x0, cg_comma_hash@PAGEOFF
    bl      emit_cstr
    mov     x0, x26
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
.Ltsi_yes:
    mov     x0, #1
    ldp     x29, x30, [sp]
    ldr     x24, [sp, #24]
    ldp     x25, x26, [sp, #32]
    add     sp, sp, #48
    ret
.Ltsi_no:
    ldp     x25, x26, [sp, #32]
    ldp     x19, x24, [sp, #16]
    mov     x0, #0
    ldp     x29, x30, [sp], #48
    ret

// try_load_slot_pair: if [x19] is ('0'..'7') followed by ('0'..'7'),
// emit `mov w9, w<19+a>; mov w10, w<19+b>`, advance x19 by 2, return x0=1.
try_load_slot_pair:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x24, x25, [sp, #16]
    add     x2, x19, #1
    cmp     x2, x20
    b.ge    .Ltlsp_no
    ldrb    w0, [x19]
    sub     w24, w0, #'0'
    cmp     w24, #7
    b.hi    .Ltlsp_no
    ldrb    w1, [x2]
    sub     w25, w1, #'0'
    cmp     w25, #7
    b.hi    .Ltlsp_no
    add     x19, x19, #2
    add     w24, w24, #19
    add     w25, w25, #19
    adrp    x0, cg_ld9_w@PAGE
    add     x0, x0, cg_ld9_w@PAGEOFF
    bl      emit_cstr
    mov     x0, x24
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    adrp    x0, cg_ld10_w@PAGE
    add     x0, x0, cg_ld10_w@PAGEOFF
    bl      emit_cstr
    mov     x0, x25
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1
    mov     x0, #1
    ldp     x24, x25, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret
.Ltlsp_no:
    mov     x0, #0
    ldp     x24, x25, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret

// try_emit_closed_form: matches `~<0#1 1 c<id> -0#1 +10` (with optional spaces)
// and emits 64-bit safe O(1) Gauss sum n*(n+1)/2 + acc!
// Returns x0 = 1 if emitted, 0 otherwise.
try_emit_closed_form:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x19, x24, [sp, #16]     // save x19 so we backtrack cleanly on no-match

    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Ltcf_no
    ldrb    w0, [x19], #1
    cmp     w0, #'~'
    b.ne    .Ltcf_no
    bl      skip_hspace
    ldrb    w0, [x19], #1
    cmp     w0, #'<'
    b.eq    .Ltcf_lt
    cmp     w0, #'='
    b.ne    .Ltcf_no
    bl      skip_hspace
    ldrb    w0, [x19], #1
    cmp     w0, #'0'
    b.ne    .Ltcf_no
    bl      skip_hspace
    ldrb    w0, [x19], #1
    cmp     w0, #'#'
    b.ne    .Ltcf_no
    ldrb    w0, [x19], #1
    cmp     w0, #'0'
    b.ne    .Ltcf_no
    b       .Ltcf_after_cond
.Ltcf_lt:
    bl      skip_hspace
    ldrb    w0, [x19], #1
    cmp     w0, #'0'
    b.ne    .Ltcf_no
    bl      skip_hspace
    ldrb    w0, [x19], #1
    cmp     w0, #'#'
    b.ne    .Ltcf_no
    ldrb    w0, [x19], #1
    cmp     w0, #'1'
    b.ne    .Ltcf_no
.Ltcf_after_cond:
    bl      skip_hspace
    ldrb    w0, [x19], #1
    cmp     w0, #'1'
    b.ne    .Ltcf_no
    bl      skip_hspace
    ldrb    w0, [x19], #1
    cmp     w0, #'c'
    b.ne    .Ltcf_no
    ldrb    w0, [x19], #1
    sub     w0, w0, #'0'
    cmp     w0, w22                 // must be self call (target == fn_id)
    b.ne    .Ltcf_no
    bl      skip_hspace
    ldrb    w0, [x19], #1
    cmp     w0, #'-'
    b.ne    .Ltcf_no
    bl      skip_hspace
    ldrb    w0, [x19], #1
    cmp     w0, #'0'
    b.ne    .Ltcf_no
    bl      skip_hspace
    ldrb    w0, [x19], #1
    cmp     w0, #'#'
    b.ne    .Ltcf_no
    ldrb    w0, [x19], #1
    cmp     w0, #'1'
    b.ne    .Ltcf_no
    bl      skip_hspace
    ldrb    w0, [x19], #1
    cmp     w0, #'+'
    b.ne    .Ltcf_no
    bl      skip_hspace
    ldrb    w0, [x19], #1
    cmp     w0, #'1'
    b.ne    .Ltcf_no
    bl      skip_hspace
    ldrb    w0, [x19], #1
    cmp     w0, #'0'
    b.ne    .Ltcf_no

    // Matched! Emit exact 64-bit safe O(1) triangular sum into w0 and return
    adrp    x0, cg_gauss_1@PAGE
    add     x0, x0, cg_gauss_1@PAGEOFF
    bl      emit_cstr
    mov     x0, x22
    bl      emit_i32_dec
    adrp    x0, cg_gauss_2@PAGE
    add     x0, x0, cg_gauss_2@PAGEOFF
    bl      emit_cstr
    mov     x0, x22
    bl      emit_i32_dec
    adrp    x0, cg_gauss_3@PAGE
    add     x0, x0, cg_gauss_3@PAGEOFF
    bl      emit_cstr

    mov     x0, #1
    ldp     x29, x30, [sp], #32
    ret
.Ltcf_no:
    mov     x0, #0
    ldp     x19, x24, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret

// ============================================================
// cmd_test_exec (v0.4 recursive prefix evaluator)
// ============================================================
cmd_test_exec:
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]
    stp     x25, x26, [sp, #64]
    stp     x27, x28, [sp, #80]

    mov     x25, x0                 // in_start
    mov     x19, x0
    add     x20, x0, x1
    adrp    x21, out_buf@PAGE
    add     x21, x21, out_buf@PAGEOFF

    bl      clear_fn_tables

    // Pass 1: record fn_exists[id] and fn_body_ptr[id]
.Lts_p1:
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lts_p2_start
    ldrb    w0, [x19]
    cmp     w0, #'f'
    b.ne    .Lts_p1_skip
    add     x19, x19, #1
    bl      parse_i32_dec
    mov     w2, w0
    cmp     w2, #63
    b.hi    .Lts_p1_skip
    adrp    x3, fn_exists@PAGE
    add     x3, x3, fn_exists@PAGEOFF
    mov     w4, #1
    strb    w4, [x3, x2]
    bl      skip_hspace
.Lts_p1_sig:
    cmp     x19, x20
    b.ge    .Lts_p2_start
    ldrb    w0, [x19], #1
    cmp     w0, #' '
    b.ne    .Lts_p1_sig
    bl      skip_hspace
    adrp    x3, fn_body_ptr@PAGE
    add     x3, x3, fn_body_ptr@PAGEOFF
    str     x19, [x3, x2, lsl #3]
.Lts_p1_skip:
    bl      skip_to_eol
    b       .Lts_p1

.Lts_p2_start:
    mov     x19, x25
    mov     x22, #0                 // passed
    mov     x23, #0                 // failed

.Lts_p2:
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lts_done
    ldrb    w0, [x19]
    cmp     w0, #'t'
    b.ne    .Lts_p2_skip
    add     x19, x19, #1
    ldrb    w24, [x19], #1          // test id ASCII
    bl      skip_hspace
    bl      parse_i32_dec           // fn id (multi-digit 0..63)
    mov     w26, w0
    cmp     w26, #63
    b.hi    .Lts_fail_this

    bl      skip_hspace
    bl      parse_i32_dec
    mov     w12, w0                 // arg0
    bl      skip_hspace
    bl      parse_i32_dec
    mov     w13, w0                 // arg1
    bl      skip_hspace

    mov     w14, #0                 // exp_is_none
    mov     w15, #0                 // exp_val
    ldrb    w0, [x19]
    cmp     w0, #'n'
    b.ne    .Lts_exp_num
    mov     w14, #1
    b       .Lts_eval
.Lts_exp_num:
    bl      parse_i32_dec
    mov     w15, w0

.Lts_eval:
    adrp    x3, fn_exists@PAGE
    add     x3, x3, fn_exists@PAGEOFF
    ldrb    w4, [x3, x26]
    cbz     w4, .Lts_fail_this

    // Save test loop x19 across eval
    stp     x19, x14, [sp, #-32]!
    str     x15, [sp, #16]
    adrp    x3, fn_body_ptr@PAGE
    add     x3, x3, fn_body_ptr@PAGEOFF
    ldr     x19, [x3, x26, lsl #3]
    mov     w27, w12                // current slot 0
    mov     w28, w13                // current slot 1
    bl      test_eval_expr
    ldp     x19, x14, [sp], #32
    ldr     x15, [sp, #-16]

    cbnz    w14, .Lts_cmp_none
    cbz     w1, .Lts_fail_this
    cmp     w0, w15
    b.eq    .Lts_pass_this
    b       .Lts_fail_this
.Lts_cmp_none:
    cbz     w1, .Lts_pass_this

.Lts_fail_this:
    add     x23, x23, #1
    adrp    x0, str_t_fail@PAGE
    add     x0, x0, str_t_fail@PAGEOFF
    bl      emit_cstr
    strb    w24, [x21], #1
    mov     w0, #'\n'
    strb    w0, [x21], #1
    b       .Lts_p2_skip
.Lts_pass_this:
    add     x22, x22, #1
    adrp    x0, str_t_pass@PAGE
    add     x0, x0, str_t_pass@PAGEOFF
    bl      emit_cstr
    strb    w24, [x21], #1
    mov     w0, #'\n'
    strb    w0, [x21], #1
.Lts_p2_skip:
    bl      skip_to_eol
    b       .Lts_p2

.Lts_done:
    adrp    x0, str_t_sum1@PAGE
    add     x0, x0, str_t_sum1@PAGEOFF
    bl      emit_cstr
    mov     x0, x22
    bl      emit_i32_dec
    adrp    x0, str_t_sum2@PAGE
    add     x0, x0, str_t_sum2@PAGEOFF
    bl      emit_cstr
    mov     x0, x23
    bl      emit_i32_dec
    mov     w0, #'\n'
    strb    w0, [x21], #1

    adrp    x0, out_buf@PAGE
    add     x0, x0, out_buf@PAGEOFF
    sub     x1, x21, x0
    cmp     x23, #0
    cset    x0, ne

    ldp     x27, x28, [sp, #80]
    ldp     x25, x26, [sp, #64]
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret

// test_eval_expr: uses x19..x20, w27=slot0, w28=slot1
// Returns: w0 = value, w1 = is_some (1 or 0)
test_eval_expr:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x27, x28, [sp, #16]
    stp     x24, x25, [sp, #32]

    bl      skip_hspace
    ldrb    w24, [x19], #1

    // Slot '0'..'1'
    cmp     w24, #'0'
    b.eq    .Lte_s0
    cmp     w24, #'1'
    b.eq    .Lte_s1

    // Literal #<n>
    cmp     w24, #'#'
    b.ne    .Lte_not_lit
    bl      parse_i32_dec
    mov     w1, #1
    b       .Lte_ret

.Lte_s0:
    mov     w0, w27
    mov     w1, #1
    b       .Lte_ret
.Lte_s1:
    mov     w0, w28
    mov     w1, #1
    b       .Lte_ret

.Lte_not_lit:
    // Conditional ~ <cond> <then> <else>
    cmp     w24, #'~'
    b.ne    .Lte_not_if
    bl      test_eval_expr
    cbz     w0, .Lte_if_else
    // Eval then, skip else
    bl      test_eval_expr
    stp     x0, x1, [sp, #-16]!
    bl      skip_expr_syntax
    ldp     x0, x1, [sp], #16
    b       .Lte_ret
.Lte_if_else:
    // Skip then, eval else
    bl      skip_expr_syntax
    bl      test_eval_expr
    b       .Lte_ret

.Lte_not_if:
    // Call c<id> <arg0> <arg1>
    cmp     w24, #'c'
    b.ne    .Lte_not_call
    bl      parse_i32_dec
    mov     w25, w0
    bl      test_eval_expr          // arg0 -> w0
    stp     x0, xzr, [sp, #-16]!
    bl      test_eval_expr          // arg1 -> w0
    mov     w28, w0                 // new slot1
    ldp     x27, xzr, [sp], #16     // new slot0
    stp     x19, xzr, [sp, #-16]!
    adrp    x3, fn_body_ptr@PAGE
    add     x3, x3, fn_body_ptr@PAGEOFF
    ldr     x19, [x3, x25, lsl #3]
    bl      test_eval_expr
    ldp     x19, xzr, [sp], #16
    b       .Lte_ret

.Lte_not_call:
    mov     w25, #0
    ldrb    w0, [x19]
    cmp     w0, #'?'
    b.ne    .Lte_no_q
    mov     w25, #1
    add     x19, x19, #1
.Lte_no_q:
    bl      test_eval_expr          // lhs -> w0
    stp     x0, xzr, [sp, #-16]!
    bl      test_eval_expr          // rhs -> w0
    mov     w10, w0
    ldp     x9, xzr, [sp], #16
    mov     w1, #1

    cbnz    w25, .Lte_chk
    cmp     w24, #'+'
    b.eq    .Lte_add
    cmp     w24, #'-'
    b.eq    .Lte_sub
    cmp     w24, #'*'
    b.eq    .Lte_mul
    cmp     w24, #'/'
    b.eq    .Lte_div
    cmp     w24, #'='
    b.eq    .Lte_eq
    cmp     w24, #'!'
    b.eq    .Lte_ne
    cmp     w24, #'<'
    b.eq    .Lte_lt
    cmp     w24, #'>'
    b.eq    .Lte_gt
    mov     w0, #0
    mov     w1, #0
    b       .Lte_ret
.Lte_add:
    add     w0, w9, w10
    b       .Lte_ret
.Lte_sub:
    sub     w0, w9, w10
    b       .Lte_ret
.Lte_mul:
    mul     w0, w9, w10
    b       .Lte_ret
.Lte_div:
    sdiv    w0, w9, w10
    b       .Lte_ret
.Lte_eq:
    cmp     w9, w10
    cset    w0, eq
    b       .Lte_ret
.Lte_ne:
    cmp     w9, w10
    cset    w0, ne
    b       .Lte_ret
.Lte_lt:
    cmp     w9, w10
    cset    w0, lt
    b       .Lte_ret
.Lte_gt:
    cmp     w9, w10
    cset    w0, gt
    b       .Lte_ret
.Lte_chk:
    cmp     w24, #'+'
    b.eq    .Lte_cadd
    cmp     w24, #'-'
    b.eq    .Lte_csub
    cmp     w24, #'*'
    b.eq    .Lte_cmul
    cmp     w24, #'/'
    b.eq    .Lte_cdiv
    mov     w0, #0
    mov     w1, #0
    b       .Lte_ret
.Lte_cadd:
    adds    w0, w9, w10
    cset    w1, vc
    b       .Lte_ret
.Lte_csub:
    subs    w0, w9, w10
    cset    w1, vc
    b       .Lte_ret
.Lte_cmul:
    smull   x0, w9, w10
    sxtw    x2, w0
    cmp     x0, x2
    cset    w1, eq
    b       .Lte_ret
.Lte_cdiv:
    cbz     w10, .Lte_none
    mov     w2, #0x80000000
    cmp     w9, w2
    b.ne    .Lte_cdiv_ok
    cmn     w10, #1
    b.eq    .Lte_none
.Lte_cdiv_ok:
    sdiv    w0, w9, w10
    mov     w1, #1
    b       .Lte_ret
.Lte_none:
    mov     w0, #0
    mov     w1, #0
.Lte_ret:
    ldp     x24, x25, [sp, #32]
    ldp     x27, x28, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret

// skip_expr_syntax: advances x19 past one prefix expression without evaluating
skip_expr_syntax:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    bl      skip_hspace
    ldrb    w0, [x19], #1
    sub     w1, w0, #'0'
    cmp     w1, #9
    b.ls    .Lsk_done
    cmp     w0, #'#'
    b.ne    .Lsk_not_lit
    bl      parse_i32_dec
    b       .Lsk_done
.Lsk_not_lit:
    cmp     w0, #'~'
    b.ne    .Lsk_not_if
    bl      skip_expr_syntax
    bl      skip_expr_syntax
    bl      skip_expr_syntax
    b       .Lsk_done
.Lsk_not_if:
    cmp     w0, #'c'
    b.ne    .Lsk_bin
    add     x19, x19, #1            // fn_id
    bl      skip_expr_syntax
    bl      skip_expr_syntax
    b       .Lsk_done
.Lsk_bin:
    ldrb    w1, [x19]
    cmp     w1, #'?'
    b.ne    .Lsk_no_q
    add     x19, x19, #1
.Lsk_no_q:
    bl      skip_expr_syntax
    bl      skip_expr_syntax
.Lsk_done:
    ldp     x29, x30, [sp], #16
    ret

// ============================================================
// cmd_render_exec (v0.4 recursive prefix renderer)
// ============================================================
cmd_render_exec:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]
    stp     x25, x26, [sp, #64]

    mov     x19, x0
    add     x20, x0, x1
    adrp    x21, out_buf@PAGE
    add     x21, x21, out_buf@PAGEOFF
    mov     x22, x2
    add     x23, x2, x3
    mov     x26, #0

    mov     x0, x19
    sub     x1, x20, x19
    bl      scan_fn_arities

.Lrn_line_loop:
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lrn_done

    ldrb    w0, [x19]
    cmp     w0, #'t'
    b.eq    .Lrn_skip_line
    cmp     w0, #'#'
    b.eq    .Lrn_skip_line
    cmp     w0, #'f'
    b.ne    .Lrn_err
    add     x19, x19, #1

    cmp     x19, x20
    b.ge    .Lrn_err
    bl      parse_i32_dec
    mov     w24, w0
    cmp     w24, #63
    b.hi    .Lrn_err

    cbz     x26, .Lrn_no_sep
    mov     w0, #'\n'
    strb    w0, [x21], #1
.Lrn_no_sep:
    add     x26, x26, #1

    bl      skip_hspace

    adrp    x0, str_fn@PAGE
    add     x0, x0, str_fn@PAGEOFF
    bl      emit_cstr

    mov     w0, w24
    bl      emit_fn_name

    mov     w0, #'('
    strb    w0, [x21], #1

    mov     x25, #0
.Lrn_param_loop:
    cmp     x19, x20
    b.ge    .Lrn_err
    ldrb    w0, [x19]
    cmp     w0, #'>'
    b.eq    .Lrn_param_done

    cbz     x25, .Lrn_p_no_comma
    adrp    x0, str_comma_sp@PAGE
    add     x0, x0, str_comma_sp@PAGEOFF
    bl      emit_cstr
.Lrn_p_no_comma:
    mov     w0, w24
    mov     w1, w25
    bl      emit_param_name

    adrp    x0, str_colon_sp@PAGE
    add     x0, x0, str_colon_sp@PAGEOFF
    bl      emit_cstr

    bl      emit_type_from_dt
    cmp     x0, #0
    b.lt    .Lrn_err

    add     x25, x25, #1
    b       .Lrn_param_loop

.Lrn_param_done:
    add     x19, x19, #1

    adrp    x0, str_arrow@PAGE
    add     x0, x0, str_arrow@PAGEOFF
    bl      emit_cstr

    bl      emit_type_from_dt
    cmp     x0, #0
    b.lt    .Lrn_err

    cmp     x19, x20
    b.ge    .Lrn_err
    ldrb    w0, [x19]
    cmp     w0, #'@'
    b.ne    .Lrn_open_body
    adrp    x0, str_eff_open@PAGE
    add     x0, x0, str_eff_open@PAGEOFF
    bl      emit_cstr
    add     x19, x19, #1
.Lrn_eff_copy:
    cmp     x19, x20
    b.ge    .Lrn_eff_close
    ldrb    w0, [x19]
    cmp     w0, #' '
    b.eq    .Lrn_eff_close
    cmp     w0, #'\t'
    b.eq    .Lrn_eff_close
    strb    w0, [x21], #1
    add     x19, x19, #1
    b       .Lrn_eff_copy

.Lrn_eff_close:
    adrp    x0, str_eff_close@PAGE
    add     x0, x0, str_eff_close@PAGEOFF
    bl      emit_cstr

.Lrn_open_body:
    adrp    x0, str_open_body@PAGE
    add     x0, x0, str_open_body@PAGEOFF
    bl      emit_cstr

    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lrn_err

    adrp    x0, str_close_body@PAGE
    add     x0, x0, str_close_body@PAGEOFF
    bl      emit_cstr
    b       .Lrn_line_loop

.Lrn_skip_line:
    bl      skip_to_eol
    b       .Lrn_line_loop

.Lrn_done:
    adrp    x0, out_buf@PAGE
    add     x0, x0, out_buf@PAGEOFF
    sub     x0, x21, x0
    b       .Lrn_ret
.Lrn_err:
    mov     x0, #-1
.Lrn_ret:
    ldp     x25, x26, [sp, #64]
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret

// render_emit_expr: renders prefix expr with w24=fn_id
render_emit_expr:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x25, x26, [sp, #16]

    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w25, [x19], #1

    // Slot '0'..'9'
    sub     w0, w25, #'0'
    cmp     w0, #9
    b.hi    .Lre_not_slot
    mov     w1, w0
    mov     w0, w24
    bl      emit_param_name
    mov     x0, #0
    b       .Lre_ret

.Lre_not_slot:
    // Literal #<n>
    cmp     w25, #'#'
    b.ne    .Lre_not_lit
    bl      parse_i32_dec
    cmp     w0, #0
    b.ge    .Lre_lit_pos
    mov     w1, #'-'
    strb    w1, [x21], #1
    neg     w0, w0
.Lre_lit_pos:
    mov     w0, w0
    bl      emit_i32_dec
    mov     x0, #0
    b       .Lre_ret

.Lre_not_lit:
    // Print string literal: P"<text>"
    cmp     w25, #'P'
    b.ne    .Lre_not_print
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lre_err
    adrp    x0, str_print_open@PAGE
    add     x0, x0, str_print_open@PAGEOFF
    bl      emit_cstr
.Lre_pstr:
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lre_pstr_done
    strb    w0, [x21], #1
    b       .Lre_pstr
.Lre_pstr_done:
    adrp    x0, str_print_close@PAGE
    add     x0, x0, str_print_close@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lre_ret

.Lre_not_print:
    // Read file: R"<path>"
    cmp     w25, #'R'
    b.ne    .Lre_not_read
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lre_err
    adrp    x0, str_cat_open@PAGE
    add     x0, x0, str_cat_open@PAGEOFF
    bl      emit_cstr
.Lre_rstr:
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lre_rstr_done
    strb    w0, [x21], #1
    b       .Lre_rstr
.Lre_rstr_done:
    adrp    x0, str_print_close@PAGE
    add     x0, x0, str_print_close@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lre_ret

.Lre_not_read:
    // Write file: O"<path>" "<data>"
    cmp     w25, #'O'
    b.ne    .Lre_not_write
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lre_err
    adrp    x0, str_wf_open@PAGE
    add     x0, x0, str_wf_open@PAGEOFF
    bl      emit_cstr
.Lre_ow_p:
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lre_ow_sep
    strb    w0, [x21], #1
    b       .Lre_ow_p
.Lre_ow_sep:
    adrp    x0, str_wf_mid@PAGE
    add     x0, x0, str_wf_mid@PAGEOFF
    bl      emit_cstr
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lre_err
.Lre_ow_d:
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.eq    .Lre_ow_done
    strb    w0, [x21], #1
    b       .Lre_ow_d
.Lre_ow_done:
    adrp    x0, str_print_close@PAGE
    add     x0, x0, str_print_close@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lre_ret

.Lre_not_write:
    // Stdin echo: I
    cmp     w25, #'I'
    b.ne    .Lre_not_stdin
    adrp    x0, str_stdin_echo@PAGE
    add     x0, x0, str_stdin_echo@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lre_ret

.Lre_not_stdin:
    // argc: a
    cmp     w25, #'a'
    b.ne    .Lre_not_argc
    adrp    x0, str_argc@PAGE
    add     x0, x0, str_argc@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lre_ret

.Lre_not_argc:
    // print argv[1]: A
    cmp     w25, #'A'
    b.ne    .Lre_not_argv
    adrp    x0, str_argv1@PAGE
    add     x0, x0, str_argv1@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lre_ret

.Lre_not_argv:
    // Array store: [ <idx> <val>
    cmp     w25, #'['
    b.ne    .Lre_not_aset
    adrp    x0, str_aset_1@PAGE
    add     x0, x0, str_aset_1@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_aset_2@PAGE
    add     x0, x0, str_aset_2@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    b       .Lre_ret

.Lre_not_aset:
    // Array load: ] <idx>
    cmp     w25, #']'
    b.ne    .Lre_not_aget
    adrp    x0, str_aset_1@PAGE
    add     x0, x0, str_aset_1@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    mov     w0, #']'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lre_ret

.Lre_not_aget:
    // Struct field store: :<field> <base> <val>
    cmp     w25, #':'
    b.ne    .Lre_not_fset
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w26, [x19], #1
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_fld_pfx@PAGE
    add     x0, x0, str_fld_pfx@PAGEOFF
    bl      emit_cstr
    strb    w26, [x21], #1
    adrp    x0, str_let_eq@PAGE
    add     x0, x0, str_let_eq@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    b       .Lre_ret

.Lre_not_fset:
    // Struct field load: .<field> <base>
    cmp     w25, #'.'
    b.ne    .Lre_not_fget
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w26, [x19], #1
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_fld_pfx@PAGE
    add     x0, x0, str_fld_pfx@PAGEOFF
    bl      emit_cstr
    strb    w26, [x21], #1
    mov     x0, #0
    b       .Lre_ret

.Lre_not_fget:
    // Arena alloc: H <count>
    cmp     w25, #'H'
    b.ne    .Lre_not_alloc
    adrp    x0, str_alloc_open@PAGE
    add     x0, x0, str_alloc_open@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lre_ret

.Lre_not_alloc:
    // Vec new: V <cap>
    cmp     w25, #'V'
    b.ne    .Lre_not_vnew
    adrp    x0, str_vnew_open@PAGE
    add     x0, x0, str_vnew_open@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lre_ret

.Lre_not_vnew:
    // Vec push: ^ <vec> <val>
    cmp     w25, #'^'
    b.ne    .Lre_not_vpush
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_vpush_mid@PAGE
    add     x0, x0, str_vpush_mid@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lre_ret

.Lre_not_vpush:
    // Vec len: l <vec>
    cmp     w25, #'l'
    b.ne    .Lre_not_vlen
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_vlen_sfx@PAGE
    add     x0, x0, str_vlen_sfx@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lre_ret

.Lre_not_vlen:
    // Enum construct: E <tag> <payload>
    cmp     w25, #'E'
    b.ne    .Lre_not_enew
    adrp    x0, str_enew_open@PAGE
    add     x0, x0, str_enew_open@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_comma_sp@PAGE
    add     x0, x0, str_comma_sp@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lre_ret

.Lre_not_enew:
    // Enum tag: e <val>
    cmp     w25, #'e'
    b.ne    .Lre_not_etag
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_etag_sfx@PAGE
    add     x0, x0, str_etag_sfx@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lre_ret

.Lre_not_etag:
    // Enum payload: d <val>
    cmp     w25, #'d'
    b.ne    .Lre_not_edata
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_edata_sfx@PAGE
    add     x0, x0, str_edata_sfx@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lre_ret

.Lre_not_edata:
    // Move ownership: M <slot>
    cmp     w25, #'M'
    b.ne    .Lre_not_move
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w0, [x19], #1
    sub     w1, w0, #'0'
    adrp    x0, str_move_open@PAGE
    add     x0, x0, str_move_open@PAGEOFF
    bl      emit_cstr
    mov     w0, w24
    bl      emit_param_name
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lre_ret

.Lre_not_move:
    // TCP socket probe: N
    cmp     w25, #'N'
    b.ne    .Lre_not_net
    adrp    x0, str_net_probe@PAGE
    add     x0, x0, str_net_probe@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lre_ret

.Lre_not_net:
    // HTTP server: Z <port>
    cmp     w25, #'Z'
    b.ne    .Lre_not_http
    adrp    x0, str_http_open@PAGE
    add     x0, x0, str_http_open@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lre_ret

.Lre_not_http:
    // Unix timestamp: T
    cmp     w25, #'T'
    b.ne    .Lre_not_time
    adrp    x0, str_time_now@PAGE
    add     x0, x0, str_time_now@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lre_ret

.Lre_not_time:
    // Print i32 + newline: p <expr>
    cmp     w25, #'p'
    b.ne    .Lre_not_pi
    adrp    x0, str_println_open@PAGE
    add     x0, x0, str_println_open@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lre_ret

.Lre_not_pi:
    // Sequence: S <e1> <e2>
    cmp     w25, #'S'
    b.ne    .Lre_not_seq
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_seq_sep@PAGE
    add     x0, x0, str_seq_sep@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    b       .Lre_ret

.Lre_not_seq:
    // Let/assign: L <slot> <val> <body>
    cmp     w25, #'L'
    b.ne    .Lre_not_let
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w0, [x19], #1
    sub     w26, w0, #'0'
    adrp    x0, str_let_open@PAGE
    add     x0, x0, str_let_open@PAGEOFF
    bl      emit_cstr
    mov     w0, w24
    mov     w1, w26
    bl      emit_param_name
    adrp    x0, str_let_eq@PAGE
    add     x0, x0, str_let_eq@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    b       .Lre_ret

.Lre_not_let:
    // While loop: W <cond> <body>
    cmp     w25, #'W'
    b.ne    .Lre_not_while
    adrp    x0, str_wh_open@PAGE
    add     x0, x0, str_wh_open@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_then@PAGE
    add     x0, x0, str_then@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_fi@PAGE
    add     x0, x0, str_fi@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lre_ret

.Lre_not_while:
    // Conditional: ~ <cond> <then> <else>
    cmp     w25, #'~'
    b.ne    .Lre_not_if
    adrp    x0, str_if@PAGE
    add     x0, x0, str_if@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_then@PAGE
    add     x0, x0, str_then@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_else@PAGE
    add     x0, x0, str_else@PAGEOFF
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    adrp    x0, str_fi@PAGE
    add     x0, x0, str_fi@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    b       .Lre_ret

.Lre_not_if:
    // Call: c<id> <arg0> .. <arg_{arity-1}>
    cmp     w25, #'c'
    b.ne    .Lre_not_call
    cmp     x19, x20
    b.ge    .Lre_err
    bl      parse_i32_dec
    mov     w26, w0
    bl      emit_fn_name
    mov     w0, #'('
    strb    w0, [x21], #1
    adrp    x2, fn_arity@PAGE
    add     x2, x2, fn_arity@PAGEOFF
    ldrb    w26, [x2, x26]          // arity
    mov     w0, #0
.Lre_carg:
    cmp     w0, w26
    b.ge    .Lre_carg_end
    stp     x0, x26, [sp, #-16]!
    cbz     w0, .Lre_ca_nc
    adrp    x0, str_comma_sp@PAGE
    add     x0, x0, str_comma_sp@PAGEOFF
    bl      emit_cstr
.Lre_ca_nc:
    bl      render_emit_expr
    ldp     x4, x26, [sp], #16
    cmp     x0, #0
    b.lt    .Lre_ret
    add     w0, w4, #1
    b       .Lre_carg
.Lre_carg_end:
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lre_ret

.Lre_not_call:
    mov     w26, #0
    cmp     x19, x20
    b.ge    .Lre_err
    ldrb    w0, [x19]
    cmp     w0, #'?'
    b.ne    .Lre_no_q
    mov     w26, #1
    add     x19, x19, #1
.Lre_no_q:
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret

    cbnz    w26, .Lre_chk
    cmp     w25, #'+'
    b.eq    .Lre_op_add
    cmp     w25, #'-'
    b.eq    .Lre_op_sub
    cmp     w25, #'*'
    b.eq    .Lre_op_mul
    cmp     w25, #'/'
    b.eq    .Lre_op_div
    cmp     w25, #'='
    b.eq    .Lre_op_eq
    cmp     w25, #'!'
    b.eq    .Lre_op_ne
    cmp     w25, #'<'
    b.eq    .Lre_op_lt
    cmp     w25, #'>'
    b.eq    .Lre_op_gt
    b       .Lre_err
.Lre_op_add:
    adrp    x0, str_op_add@PAGE
    add     x0, x0, str_op_add@PAGEOFF
    b       .Lre_op_emit
.Lre_op_sub:
    adrp    x0, str_op_sub@PAGE
    add     x0, x0, str_op_sub@PAGEOFF
    b       .Lre_op_emit
.Lre_op_mul:
    adrp    x0, str_op_mul@PAGE
    add     x0, x0, str_op_mul@PAGEOFF
    b       .Lre_op_emit
.Lre_op_div:
    adrp    x0, str_op_div@PAGE
    add     x0, x0, str_op_div@PAGEOFF
    b       .Lre_op_emit
.Lre_op_eq:
    adrp    x0, str_op_eq@PAGE
    add     x0, x0, str_op_eq@PAGEOFF
    b       .Lre_op_emit
.Lre_op_ne:
    adrp    x0, str_op_ne@PAGE
    add     x0, x0, str_op_ne@PAGEOFF
    b       .Lre_op_emit
.Lre_op_lt:
    adrp    x0, str_op_lt@PAGE
    add     x0, x0, str_op_lt@PAGEOFF
    b       .Lre_op_emit
.Lre_op_gt:
    adrp    x0, str_op_gt@PAGE
    add     x0, x0, str_op_gt@PAGEOFF
.Lre_op_emit:
    bl      emit_cstr
    bl      render_emit_expr
    b       .Lre_ret

.Lre_chk:
    cmp     w25, #'+'
    b.eq    .Lre_cadd
    cmp     w25, #'-'
    b.eq    .Lre_csub
    cmp     w25, #'*'
    b.eq    .Lre_cmul
    cmp     w25, #'/'
    b.eq    .Lre_cdiv
    b       .Lre_err
.Lre_cadd:
    adrp    x0, str_cadd@PAGE
    add     x0, x0, str_cadd@PAGEOFF
    b       .Lre_cemit
.Lre_csub:
    adrp    x0, str_csub@PAGE
    add     x0, x0, str_csub@PAGEOFF
    b       .Lre_cemit
.Lre_cmul:
    adrp    x0, str_cmul@PAGE
    add     x0, x0, str_cmul@PAGEOFF
    b       .Lre_cemit
.Lre_cdiv:
    adrp    x0, str_cdiv@PAGE
    add     x0, x0, str_cdiv@PAGEOFF
.Lre_cemit:
    bl      emit_cstr
    bl      render_emit_expr
    cmp     x0, #0
    b.lt    .Lre_ret
    mov     w0, #')'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lre_ret

.Lre_err:
    mov     x0, #-1
.Lre_ret:
    ldp     x25, x26, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret

emit_type_from_dt:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    cmp     x19, x20
    b.ge    .Let_err
    ldrb    w0, [x19], #1
    cmp     w0, #'?'
    b.eq    .Let_opt
    cmp     w0, #'!'
    b.eq    .Let_res
    bl      emit_base_type
    ldp     x29, x30, [sp], #16
    ret
.Let_opt:
    adrp    x0, str_opt_open@PAGE
    add     x0, x0, str_opt_open@PAGEOFF
    bl      emit_cstr
    cmp     x19, x20
    b.ge    .Let_err
    ldrb    w0, [x19], #1
    bl      emit_base_type
    cmp     x0, #0
    b.lt    .Let_err
    mov     w0, #'>'
    strb    w0, [x21], #1
    mov     x0, #0
    ldp     x29, x30, [sp], #16
    ret
.Let_res:
    adrp    x0, str_res_open@PAGE
    add     x0, x0, str_res_open@PAGEOFF
    bl      emit_cstr
    cmp     x19, x20
    b.ge    .Let_err
    ldrb    w0, [x19], #1
    bl      emit_base_type
    cmp     x0, #0
    b.lt    .Let_err
    adrp    x0, str_res_close@PAGE
    add     x0, x0, str_res_close@PAGEOFF
    bl      emit_cstr
    mov     x0, #0
    ldp     x29, x30, [sp], #16
    ret
.Let_err:
    mov     x0, #-1
    ldp     x29, x30, [sp], #16
    ret

emit_base_type:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    cmp     w0, #'i'
    b.eq    .Leb_i32
    cmp     w0, #'I'
    b.eq    .Leb_i64
    cmp     w0, #'u'
    b.eq    .Leb_u32
    cmp     w0, #'U'
    b.eq    .Leb_u64
    cmp     w0, #'b'
    b.eq    .Leb_bool
    cmp     w0, #'s'
    b.eq    .Leb_str
    cmp     w0, #'v'
    b.eq    .Leb_unit
    mov     x0, #-1
    ldp     x29, x30, [sp], #16
    ret
.Leb_i32:
    adrp    x0, ty_i32@PAGE
    add     x0, x0, ty_i32@PAGEOFF
    b       .Leb_emit
.Leb_i64:
    adrp    x0, ty_i64@PAGE
    add     x0, x0, ty_i64@PAGEOFF
    b       .Leb_emit
.Leb_u32:
    adrp    x0, ty_u32@PAGE
    add     x0, x0, ty_u32@PAGEOFF
    b       .Leb_emit
.Leb_u64:
    adrp    x0, ty_u64@PAGE
    add     x0, x0, ty_u64@PAGEOFF
    b       .Leb_emit
.Leb_bool:
    adrp    x0, ty_bool@PAGE
    add     x0, x0, ty_bool@PAGEOFF
    b       .Leb_emit
.Leb_str:
    adrp    x0, ty_str@PAGE
    add     x0, x0, ty_str@PAGEOFF
    b       .Leb_emit
.Leb_unit:
    adrp    x0, ty_unit@PAGE
    add     x0, x0, ty_unit@PAGEOFF
.Leb_emit:
    bl      emit_cstr
    mov     x0, #0
    ldp     x29, x30, [sp], #16
    ret

find_map_line:
    mov     x2, x22
    add     w3, w0, #'0'
.Lfml_loop:
    cmp     x2, x23
    b.ge    .Lfml_none
    ldrb    w4, [x2]
    cmp     w4, w3
    b.ne    .Lfml_next_line
    add     x5, x2, #1
    cmp     x5, x23
    b.ge    .Lfml_none
    ldrb    w4, [x5]
    cmp     w4, #'='
    b.ne    .Lfml_next_line
    add     x0, x2, #2
    ret
.Lfml_next_line:
    cmp     x2, x23
    b.ge    .Lfml_none
    ldrb    w4, [x2], #1
    cmp     w4, #'\n'
    b.ne    .Lfml_next_line
    b       .Lfml_loop
.Lfml_none:
    mov     x0, #0
    ret

emit_fn_name:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x0, xzr, [sp, #-16]!
    bl      find_map_line
    ldp     x4, xzr, [sp], #16
    cbz     x0, .Lefn_fallback
.Lefn_copy:
    cmp     x0, x23
    b.ge    .Lefn_done
    ldrb    w5, [x0], #1
    cmp     w5, #':'
    b.eq    .Lefn_done
    cmp     w5, #'\n'
    b.eq    .Lefn_done
    cmp     w5, #'\r'
    b.eq    .Lefn_done
    strb    w5, [x21], #1
    b       .Lefn_copy
.Lefn_fallback:
    mov     w5, #'f'
    strb    w5, [x21], #1
    mov     x0, x4
    bl      emit_i32_dec
.Lefn_done:
    ldp     x29, x30, [sp], #16
    ret

emit_param_name:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x1, xzr, [sp, #-16]!
    bl      find_map_line
    ldp     x4, xzr, [sp], #16
    cbz     x0, .Lepn_fallback
.Lepn_find_colon:
    cmp     x0, x23
    b.ge    .Lepn_fallback
    ldrb    w5, [x0], #1
    cmp     w5, #'\n'
    b.eq    .Lepn_fallback
    cmp     w5, #':'
    b.ne    .Lepn_find_colon
    mov     w6, w4
.Lepn_skip_idx:
    cbz     w6, .Lepn_copy
.Lepn_skip_char:
    cmp     x0, x23
    b.ge    .Lepn_fallback
    ldrb    w5, [x0], #1
    cmp     w5, #'\n'
    b.eq    .Lepn_fallback
    cmp     w5, #','
    b.ne    .Lepn_skip_char
    sub     w6, w6, #1
    b       .Lepn_skip_idx
.Lepn_copy:
    cmp     x0, x23
    b.ge    .Lepn_done
    ldrb    w5, [x0], #1
    cmp     w5, #','
    b.eq    .Lepn_done
    cmp     w5, #'\n'
    b.eq    .Lepn_done
    cmp     w5, #'\r'
    b.eq    .Lepn_done
    strb    w5, [x21], #1
    b       .Lepn_copy
.Lepn_fallback:
    mov     w5, #'p'
    strb    w5, [x21], #1
    add     w5, w4, #'0'
    strb    w5, [x21], #1
.Lepn_done:
    ldp     x29, x30, [sp], #16
    ret

// ============================================================
// cmd_pack_exec (Rust-like -> .dt + .dt.map)
// ============================================================
cmd_pack_exec:
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]
    stp     x25, x26, [sp, #64]
    stp     x27, x28, [sp, #80]

    mov     x19, x0
    add     x20, x0, x1
    adrp    x21, out_buf@PAGE
    add     x21, x21, out_buf@PAGEOFF
    adrp    x27, map_buf@PAGE
    add     x27, x27, map_buf@PAGEOFF
    mov     x22, #0

.Lpk_fn_loop:
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lpk_done

    ldrb    w0, [x19], #1
    cmp     w0, #'f'
    b.ne    .Lpk_err
    cmp     x19, x20
    b.ge    .Lpk_err
    ldrb    w0, [x19], #1
    cmp     w0, #'n'
    b.ne    .Lpk_err
    bl      skip_hspace

    add     w0, w22, #'0'
    strb    w0, [x27], #1
    mov     w0, #'='
    strb    w0, [x27], #1

.Lpk_skip_fname:
    cmp     x19, x20
    b.ge    .Lpk_err
    ldrb    w0, [x19], #1
    cmp     w0, #'('
    b.eq    .Lpk_fname_done
    strb    w0, [x27], #1
    b       .Lpk_skip_fname
.Lpk_fname_done:
    mov     w0, #':'
    strb    w0, [x27], #1

    mov     w0, #'f'
    strb    w0, [x21], #1
    add     w0, w22, #'0'
    strb    w0, [x21], #1
    mov     w0, #' '
    strb    w0, [x21], #1

    mov     x23, #0
.Lpk_param_loop:
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lpk_err
    ldrb    w0, [x19]
    cmp     w0, #')'
    b.eq    .Lpk_param_end

    cbz     x23, .Lpk_no_map_comma
    mov     w0, #','
    strb    w0, [x27], #1
.Lpk_no_map_comma:

    adrp    x24, param_names@PAGE
    add     x24, x24, param_names@PAGEOFF
    lsl     x25, x23, #6
    add     x24, x24, x25
    mov     x26, #0

    mov     x0, x19
    sub     x1, x20, x19
    bl      scan_fn_arities
.Lpk_read_pname:
    cmp     x19, x20
    b.ge    .Lpk_err
    ldrb    w0, [x19]
    cmp     w0, #':'
    b.eq    .Lpk_pname_done
    cmp     w0, #' '
    b.eq    .Lpk_pname_done
    cmp     x26, #62
    b.ge    .Lpk_skip_pname_ch
    strb    w0, [x24, x26]
    strb    w0, [x27], #1
    add     x26, x26, #1
.Lpk_skip_pname_ch:
    add     x19, x19, #1
    b       .Lpk_read_pname
.Lpk_pname_done:
    strb    wzr, [x24, x26]

    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpk_err
    ldrb    w0, [x19], #1
    cmp     w0, #':'
    b.ne    .Lpk_err
    bl      skip_hspace

    bl      pack_rust_type
    cmp     x0, #0
    b.lt    .Lpk_err

    add     x23, x23, #1
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpk_err
    ldrb    w0, [x19]
    cmp     w0, #','
    b.ne    .Lpk_param_loop
    add     x19, x19, #1
    b       .Lpk_param_loop

.Lpk_param_end:
    add     x19, x19, #1
    bl      skip_hspace

    cmp     x19, x20
    b.ge    .Lpk_err
    ldrb    w0, [x19], #1
    cmp     w0, #'-'
    b.ne    .Lpk_err
    cmp     x19, x20
    b.ge    .Lpk_err
    ldrb    w0, [x19], #1
    cmp     w0, #'>'
    b.ne    .Lpk_err
    bl      skip_hspace

    mov     w0, #'>'
    strb    w0, [x21], #1

    bl      pack_rust_type
    cmp     x0, #0
    b.lt    .Lpk_err

    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpk_err
    ldrb    w0, [x19]
    cmp     w0, #'/'
    b.ne    .Lpk_no_eff_c
    add     x19, x19, #1
    ldrb    w0, [x19]
    cmp     w0, #'*'
    b.ne    .Lpk_no_eff_c
    add     x19, x19, #1
    bl      skip_hspace
    ldrb    w0, [x19]
    cmp     w0, #'@'
    b.ne    .Lpk_skip_c_end
.Lpk_copy_eff_c:
    cmp     x19, x20
    b.ge    .Lpk_no_eff_c
    ldrb    w0, [x19], #1
    cmp     w0, #' '
    b.eq    .Lpk_skip_c_end
    cmp     w0, #'*'
    b.eq    .Lpk_skip_c_slash
    strb    w0, [x21], #1
    b       .Lpk_copy_eff_c
.Lpk_skip_c_end:
    cmp     x19, x20
    b.ge    .Lpk_no_eff_c
    ldrb    w0, [x19], #1
    cmp     w0, #'*'
    b.ne    .Lpk_skip_c_end
.Lpk_skip_c_slash:
    cmp     x19, x20
    b.ge    .Lpk_no_eff_c
    add     x19, x19, #1
.Lpk_no_eff_c:
    mov     w0, #' '
    strb    w0, [x21], #1

    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lpk_err
    ldrb    w0, [x19], #1
    cmp     w0, #'{'
    b.ne    .Lpk_err

    bl      pack_emit_seq
    cmp     x0, #0
    b.lt    .Lpk_err

.Lpk_end_body:
.Lpk_find_rbrace:
    cmp     x19, x20
    b.ge    .Lpk_err
    ldrb    w0, [x19], #1
    cmp     w0, #'}'
    b.ne    .Lpk_find_rbrace
    mov     w0, #'\n'
    strb    w0, [x21], #1
    strb    w0, [x27], #1
    add     x22, x22, #1
    b       .Lpk_fn_loop

// buf_shift_insert(x0=start, x1=prefix_ptr, x2=prefix_len)
// Shifts [start, x21) right by prefix_len, copies prefix_ptr at start, advances x21.
buf_shift_insert:
    cmp     x2, #0
    b.eq    .Lbsi_ret
    mov     x3, x21                 // old end
    add     x4, x21, x2             // new end
    mov     x21, x4
.Lbsi_mv:
    cmp     x3, x0
    b.le    .Lbsi_cp
    sub     x3, x3, #1
    sub     x4, x4, #1
    ldrb    w5, [x3]
    strb    w5, [x4]
    b       .Lbsi_mv
.Lbsi_cp:
    mov     x3, #0
.Lbsi_cp_l:
    cmp     x3, x2
    b.ge    .Lbsi_ret
    ldrb    w5, [x1, x3]
    strb    w5, [x0, x3]
    add     x3, x3, #1
    b       .Lbsi_cp_l
.Lbsi_ret:
    ret

// pack_get_or_alloc_slot(): lookup tmp_ident in param_names, else allocate slot x23++
pack_get_or_alloc_slot:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    bl      lookup_param_slot
    cmp     x0, #0
    b.ge    .Lpgs_ret
    cmp     x23, #8
    b.ge    .Lpgs_err
    adrp    x1, param_names@PAGE
    add     x1, x1, param_names@PAGEOFF
    lsl     x2, x23, #6
    add     x1, x1, x2
    adrp    x2, tmp_ident@PAGE
    add     x2, x2, tmp_ident@PAGEOFF
    mov     x3, #0
.Lpgs_cp:
    ldrb    w4, [x2, x3]
    strb    w4, [x1, x3]
    cbz     w4, .Lpgs_done
    add     x3, x3, #1
    cmp     x3, #63
    b.lt    .Lpgs_cp
    strb    wzr, [x1, x3]
.Lpgs_done:
    mov     x0, x23
    add     x23, x23, #1
    b       .Lpgs_ret
.Lpgs_err:
    mov     x0, #-1
.Lpgs_ret:
    ldp     x29, x30, [sp], #16
    ret

// pack_emit_seq(): parses e1; e2; ... -> S e1 S e2 ...
pack_emit_seq:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x24, xzr, [sp, #16]
    bl      skip_ws_all
    mov     x24, x21
    bl      pack_emit_expr
    cmp     x0, #0
    b.lt    .Lps_ret
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lps_ok
    ldrb    w0, [x19]
    cmp     w0, #';'
    b.ne    .Lps_ok
    add     x19, x19, #1
    sub     sp, sp, #16
    mov     w0, #'S'
    strb    w0, [sp]
    mov     w0, #' '
    strb    w0, [sp, #1]
    mov     x0, x24
    mov     x1, sp
    mov     x2, #2
    bl      buf_shift_insert
    add     sp, sp, #16
    mov     w0, #' '
    strb    w0, [x21], #1
    bl      pack_emit_seq
    b       .Lps_ret
.Lps_ok:
    mov     x0, #0
.Lps_ret:
    ldp     x24, xzr, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret

// pack_emit_expr(): atom followed by optional postfix (.fN, .fN=, .push, .len, .tag, .data, .checked_*) or binary op
pack_emit_expr:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x24, x25, [sp, #16]
    stp     x26, xzr, [sp, #32]

    bl      skip_ws_all
    mov     x24, x21                // start of lhs
    bl      pack_emit_atom
    cmp     x0, #0
    b.lt    .Lpe_ret

.Lpe_post_loop:
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpe_ok
    ldrb    w0, [x19]
    cmp     w0, #'.'
    b.ne    .Lpe_check_bin

    // Check .f<digit>
    add     x1, x19, #2
    cmp     x1, x20
    b.ge    .Lpe_method
    ldrb    w1, [x19, #1]
    cmp     w1, #'f'
    b.ne    .Lpe_method
    ldrb    w25, [x19, #2]
    sub     w2, w25, #'0'
    cmp     w2, #9
    b.hi    .Lpe_method
    add     x19, x19, #3
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpe_fget
    ldrb    w0, [x19]
    cmp     w0, #'='
    b.ne    .Lpe_fget
    add     x1, x19, #1
    cmp     x1, x20
    b.ge    .Lpe_fset
    ldrb    w1, [x19, #1]
    cmp     w1, #'='
    b.eq    .Lpe_fget
.Lpe_fset:
    add     x19, x19, #1
    sub     sp, sp, #16
    mov     w0, #':'
    strb    w0, [sp]
    strb    w25, [sp, #1]
    mov     w0, #' '
    strb    w0, [sp, #2]
    mov     x0, x24
    mov     x1, sp
    mov     x2, #3
    bl      buf_shift_insert
    add     sp, sp, #16
    mov     w0, #' '
    strb    w0, [x21], #1
    bl      pack_emit_expr
    b       .Lpe_ret
.Lpe_fget:
    sub     sp, sp, #16
    mov     w0, #'.'
    strb    w0, [sp]
    strb    w25, [sp, #1]
    mov     w0, #' '
    strb    w0, [sp, #2]
    mov     x0, x24
    mov     x1, sp
    mov     x2, #3
    bl      buf_shift_insert
    add     sp, sp, #16
    b       .Lpe_post_loop

.Lpe_method:
    add     x19, x19, #1
    bl      read_ident_tmp

    // .checked_add / _sub / _mul / _div
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, m_cadd@PAGE
    add     x1, x1, m_cadd@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpe_m_add
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, m_csub@PAGE
    add     x1, x1, m_csub@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpe_m_sub
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, m_cmul@PAGE
    add     x1, x1, m_cmul@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpe_m_mul
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, m_cdiv@PAGE
    add     x1, x1, m_cdiv@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpe_m_div

    // .push(<val>) -> ^<vec> <val>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_push@PAGE
    add     x1, x1, pk_push@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpe_m_push

    // .len() -> l<vec>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_len@PAGE
    add     x1, x1, pk_len@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpe_m_len

    // .tag -> e<val>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_tag@PAGE
    add     x1, x1, pk_tag@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpe_m_tag

    // .data -> d<val>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_data@PAGE
    add     x1, x1, pk_data@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpe_m_data
    b       .Lpe_err

.Lpe_m_add:
    mov     w25, #'+'
    b       .Lpe_m_chk
.Lpe_m_sub:
    mov     w25, #'-'
    b       .Lpe_m_chk
.Lpe_m_mul:
    mov     w25, #'*'
    b       .Lpe_m_chk
.Lpe_m_div:
    mov     w25, #'/'
.Lpe_m_chk:
    cmp     x19, x20
    b.ge    .Lpe_err
    ldrb    w0, [x19], #1
    cmp     w0, #'('
    b.ne    .Lpe_err
    sub     x26, x21, x24           // lhs len
    sub     sp, sp, #16
    strb    w25, [sp]
    mov     w0, #'?'
    strb    w0, [sp, #1]
    mov     x0, x24
    mov     x1, sp
    mov     x2, #2
    bl      buf_shift_insert
    add     sp, sp, #16
    cmp     x26, #1
    b.eq    .Lpe_chk_rhs
    mov     w0, #' '
    strb    w0, [x21], #1
.Lpe_chk_rhs:
    bl      pack_emit_expr
    cmp     x0, #0
    b.lt    .Lpe_ret
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpe_err
    ldrb    w0, [x19], #1
    cmp     w0, #')'
    b.ne    .Lpe_err
    b       .Lpe_post_loop

.Lpe_m_push:
    cmp     x19, x20
    b.ge    .Lpe_err
    ldrb    w0, [x19], #1
    cmp     w0, #'('
    b.ne    .Lpe_err
    sub     sp, sp, #16
    mov     w0, #'^'
    strb    w0, [sp]
    mov     x0, x24
    mov     x1, sp
    mov     x2, #1
    bl      buf_shift_insert
    add     sp, sp, #16
    mov     w0, #' '
    strb    w0, [x21], #1
    bl      pack_emit_expr
    cmp     x0, #0
    b.lt    .Lpe_ret
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpe_err
    ldrb    w0, [x19], #1
    cmp     w0, #')'
    b.ne    .Lpe_err
    b       .Lpe_post_loop

.Lpe_m_len:
    cmp     x19, x20
    b.ge    .Lpe_len_ins
    ldrb    w0, [x19]
    cmp     w0, #'('
    b.ne    .Lpe_len_ins
    add     x19, x19, #1
    cmp     x19, x20
    b.ge    .Lpe_err
    ldrb    w0, [x19], #1
    cmp     w0, #')'
    b.ne    .Lpe_err
.Lpe_len_ins:
    sub     sp, sp, #16
    mov     w0, #'l'
    strb    w0, [sp]
    mov     x0, x24
    mov     x1, sp
    mov     x2, #1
    bl      buf_shift_insert
    add     sp, sp, #16
    b       .Lpe_post_loop

.Lpe_m_tag:
    sub     sp, sp, #16
    mov     w0, #'e'
    strb    w0, [sp]
    mov     x0, x24
    mov     x1, sp
    mov     x2, #1
    bl      buf_shift_insert
    add     sp, sp, #16
    b       .Lpe_post_loop

.Lpe_m_data:
    sub     sp, sp, #16
    mov     w0, #'d'
    strb    w0, [sp]
    mov     x0, x24
    mov     x1, sp
    mov     x2, #1
    bl      buf_shift_insert
    add     sp, sp, #16
    b       .Lpe_post_loop

.Lpe_check_bin:
    cmp     w0, #'+'
    b.eq    .Lpe_bin_1
    cmp     w0, #'-'
    b.eq    .Lpe_bin_1
    cmp     w0, #'*'
    b.eq    .Lpe_bin_1
    cmp     w0, #'/'
    b.eq    .Lpe_bin_1
    cmp     w0, #'<'
    b.eq    .Lpe_bin_1
    cmp     w0, #'>'
    b.eq    .Lpe_bin_1
    cmp     w0, #'='
    b.eq    .Lpe_bin_eq
    cmp     w0, #'!'
    b.eq    .Lpe_bin_ne
    b       .Lpe_ok
.Lpe_bin_eq:
    add     x1, x19, #1
    cmp     x1, x20
    b.ge    .Lpe_ok
    ldrb    w1, [x19, #1]
    cmp     w1, #'='
    b.ne    .Lpe_ok
    add     x19, x19, #2
    mov     w25, #'='
    b       .Lpe_bin_do
.Lpe_bin_ne:
    add     x1, x19, #1
    cmp     x1, x20
    b.ge    .Lpe_ok
    ldrb    w1, [x19, #1]
    cmp     w1, #'='
    b.ne    .Lpe_ok
    add     x19, x19, #2
    mov     w25, #'!'
    b       .Lpe_bin_do
.Lpe_bin_1:
    mov     w25, w0
    add     x19, x19, #1
.Lpe_bin_do:
    sub     x26, x21, x24           // lhs len
    cmp     x26, #1
    b.eq    .Lpe_bin_compact
    // Non-compact lhs: "<op> <lhs> <rhs>"
    sub     sp, sp, #16
    strb    w25, [sp]
    mov     w0, #' '
    strb    w0, [sp, #1]
    mov     x0, x24
    mov     x1, sp
    mov     x2, #2
    bl      buf_shift_insert
    add     sp, sp, #16
    mov     w0, #' '
    strb    w0, [x21], #1
    bl      pack_emit_expr
    b       .Lpe_ret
.Lpe_bin_compact:
    // Single-byte lhs (slot digit): "<op><lhs><rhs>" (matching math.dt and ~<01 1 0)
    sub     sp, sp, #16
    strb    w25, [sp]
    mov     x0, x24
    mov     x1, sp
    mov     x2, #1
    bl      buf_shift_insert
    add     sp, sp, #16
    bl      pack_emit_expr
    b       .Lpe_ret

.Lpe_ok:
    mov     x0, #0
    b       .Lpe_ret
.Lpe_err:
    mov     x0, #-1
.Lpe_ret:
    ldp     x26, xzr, [sp, #32]
    ldp     x24, x25, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret

// pack_emit_atom(): literals, keywords, syscalls, mem[], Vec::with_cap, Enum, let, while, if, slots
pack_emit_atom:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x24, x25, [sp, #16]
    stp     x26, xzr, [sp, #32]

    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lpa_err

    // Integer literal: digits or -digits -> #<num>
    ldrb    w0, [x19]
    sub     w1, w0, #'0'
    cmp     w1, #9
    b.ls    .Lpa_num
    cmp     w0, #'-'
    b.ne    .Lpa_ident
    add     x1, x19, #1
    cmp     x1, x20
    b.ge    .Lpa_err
    ldrb    w1, [x1]
    sub     w1, w1, #'0'
    cmp     w1, #9
    b.hi    .Lpa_err
.Lpa_num:
    mov     w0, #'#'
    strb    w0, [x21], #1
    ldrb    w0, [x19]
    cmp     w0, #'-'
    b.ne    .Lpa_num_digits
    strb    w0, [x21], #1
    add     x19, x19, #1
.Lpa_num_digits:
    cmp     x19, x20
    b.ge    .Lpa_ok
    ldrb    w0, [x19]
    sub     w1, w0, #'0'
    cmp     w1, #9
    b.hi    .Lpa_ok
    strb    w0, [x21], #1
    add     x19, x19, #1
    b       .Lpa_num_digits

.Lpa_ident:
    bl      read_ident_tmp

    // print("...") -> P"..."
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_print@PAGE
    add     x1, x1, pk_print@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_print

    // read_print("...") -> R"..."
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_cat@PAGE
    add     x1, x1, pk_cat@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_cat

    // write_file("...", "...") -> O"..." "..."
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_wf@PAGE
    add     x1, x1, pk_wf@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_wf

    // println(<expr>) -> p <expr>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_println@PAGE
    add     x1, x1, pk_println@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_println

    // tcp_probe() -> N
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_tcp@PAGE
    add     x1, x1, pk_tcp@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_tcp

    // http_serve(<expr>) -> Z <expr>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_http@PAGE
    add     x1, x1, pk_http@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_http

    // alloc(<expr>) -> H<expr>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_alloc@PAGE
    add     x1, x1, pk_alloc@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_alloc

    // move(<ident>) -> M<slot>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_move@PAGE
    add     x1, x1, pk_move@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_move

    // pipe_stdin() -> I
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_stdin@PAGE
    add     x1, x1, pk_stdin@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_stdin

    // time_now() -> T
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_time@PAGE
    add     x1, x1, pk_time@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_time

    // let <name> = <expr> -> L<slot> <expr>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_let@PAGE
    add     x1, x1, pk_let@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_let

    // while <cond> { <body> } -> W <cond> <body>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_while@PAGE
    add     x1, x1, pk_while@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_while

    // if <cond> { <then> } else { <else> } -> ~<cond> <then> <else>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_if@PAGE
    add     x1, x1, pk_if@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_if

    // Vec::with_cap(<expr>) -> V<expr>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_vec@PAGE
    add     x1, x1, pk_vec@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_vec

    // Enum(<tag>, <payload>) -> E<tag> <payload>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_enum@PAGE
    add     x1, x1, pk_enum@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_enum

    // mem[<idx>] or mem[<idx>] = <val>
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, pk_mem@PAGE
    add     x1, x1, pk_mem@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpa_do_mem

    // Variable / param slot
    bl      lookup_param_slot
    cmp     x0, #0
    b.lt    .Lpa_err
    add     w0, w0, #'0'
    strb    w0, [x21], #1
    b       .Lpa_ok

.Lpa_do_print:
    mov     w0, #'P'
    b       .Lpa_cp_str_call
.Lpa_do_cat:
    mov     w0, #'R'
.Lpa_cp_str_call:
    strb    w0, [x21], #1
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'('
    b.ne    .Lpa_err
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lpa_err
    strb    w0, [x21], #1
.Lpa_cps_loop:
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    strb    w0, [x21], #1
    cmp     w0, #'"'
    b.ne    .Lpa_cps_loop
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #')'
    b.ne    .Lpa_err
    b       .Lpa_ok

.Lpa_do_stdin:
    mov     w0, #'I'
    b       .Lpa_empty_call
.Lpa_do_time:
    mov     w0, #'T'
    b       .Lpa_empty_call
.Lpa_do_tcp:
    mov     w0, #'N'
.Lpa_empty_call:
    strb    w0, [x21], #1
    cmp     x19, x20
    b.ge    .Lpa_ok
    ldrb    w0, [x19]
    cmp     w0, #'('
    b.ne    .Lpa_ok
    add     x19, x19, #1
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #')'
    b.ne    .Lpa_err
    b       .Lpa_ok

.Lpa_do_wf:
    mov     w0, #'O'
    strb    w0, [x21], #1
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'('
    b.ne    .Lpa_err
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lpa_err
    strb    w0, [x21], #1
.Lpa_wf_p:
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    strb    w0, [x21], #1
    cmp     w0, #'"'
    b.ne    .Lpa_wf_p
    mov     w0, #' '
    strb    w0, [x21], #1
.Lpa_wf_s:
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'"'
    b.ne    .Lpa_wf_s
    strb    w0, [x21], #1
.Lpa_wf_d:
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    strb    w0, [x21], #1
    cmp     w0, #'"'
    b.ne    .Lpa_wf_d
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #')'
    b.ne    .Lpa_err
    b       .Lpa_ok

.Lpa_do_println:
    mov     w0, #'p'
    strb    w0, [x21], #1
    mov     w0, #' '
    strb    w0, [x21], #1
    b       .Lpa_one_arg_expr

.Lpa_do_http:
    mov     w0, #'Z'
    strb    w0, [x21], #1
    mov     w0, #' '
    strb    w0, [x21], #1
    b       .Lpa_one_arg_expr

.Lpa_do_alloc:
    mov     w0, #'H'
    strb    w0, [x21], #1
    b       .Lpa_one_arg_expr

.Lpa_do_vec:
    // Expect ::with_cap(expr)
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #':'
    b.ne    .Lpa_err
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #':'
    b.ne    .Lpa_err
    bl      read_ident_tmp
    mov     w0, #'V'
    strb    w0, [x21], #1
    b       .Lpa_one_arg_expr

.Lpa_one_arg_expr:
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'('
    b.ne    .Lpa_err
    bl      pack_emit_expr
    cmp     x0, #0
    b.lt    .Lpa_ret
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #')'
    b.ne    .Lpa_err
    b       .Lpa_ok

.Lpa_do_move:
    mov     w0, #'M'
    strb    w0, [x21], #1
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'('
    b.ne    .Lpa_err
    bl      skip_hspace
    bl      read_ident_tmp
    bl      lookup_param_slot
    cmp     x0, #0
    b.lt    .Lpa_err
    add     w0, w0, #'0'
    strb    w0, [x21], #1
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #')'
    b.ne    .Lpa_err
    b       .Lpa_ok

.Lpa_do_enum:
    mov     w0, #'E'
    strb    w0, [x21], #1
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'('
    b.ne    .Lpa_err
    bl      pack_emit_expr
    cmp     x0, #0
    b.lt    .Lpa_ret
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #','
    b.ne    .Lpa_err
    mov     w0, #' '
    strb    w0, [x21], #1
    bl      pack_emit_expr
    cmp     x0, #0
    b.lt    .Lpa_ret
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #')'
    b.ne    .Lpa_err
    b       .Lpa_ok

.Lpa_do_mem:
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'['
    b.ne    .Lpa_err
    mov     x24, x21
    bl      pack_emit_expr
    cmp     x0, #0
    b.lt    .Lpa_ret
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #']'
    b.ne    .Lpa_err
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpa_mem_get
    ldrb    w0, [x19]
    cmp     w0, #'='
    b.ne    .Lpa_mem_get
    add     x1, x19, #1
    cmp     x1, x20
    b.ge    .Lpa_mem_set
    ldrb    w1, [x19, #1]
    cmp     w1, #'='
    b.eq    .Lpa_mem_get
.Lpa_mem_set:
    add     x19, x19, #1
    sub     sp, sp, #16
    mov     w0, #'['
    strb    w0, [sp]
    mov     x0, x24
    mov     x1, sp
    mov     x2, #1
    bl      buf_shift_insert
    add     sp, sp, #16
    mov     w0, #' '
    strb    w0, [x21], #1
    bl      pack_emit_expr
    b       .Lpa_ret
.Lpa_mem_get:
    sub     sp, sp, #16
    mov     w0, #']'
    strb    w0, [sp]
    mov     x0, x24
    mov     x1, sp
    mov     x2, #1
    bl      buf_shift_insert
    add     sp, sp, #16
    b       .Lpa_ok

.Lpa_do_let:
    bl      skip_hspace
    bl      read_ident_tmp
    bl      pack_get_or_alloc_slot
    cmp     x0, #0
    b.lt    .Lpa_err
    mov     x25, x0
    bl      skip_hspace
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'='
    b.ne    .Lpa_err
    mov     w0, #'L'
    strb    w0, [x21], #1
    add     w0, w25, #'0'
    strb    w0, [x21], #1
    mov     w0, #' '
    strb    w0, [x21], #1
    bl      pack_emit_expr
    b       .Lpa_ret

.Lpa_do_while:
    mov     w0, #'W'
    strb    w0, [x21], #1
    mov     w0, #' '
    strb    w0, [x21], #1
    bl      pack_emit_expr
    cmp     x0, #0
    b.lt    .Lpa_ret
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'{'
    b.ne    .Lpa_err
    mov     w0, #' '
    strb    w0, [x21], #1
    bl      pack_emit_seq
    cmp     x0, #0
    b.lt    .Lpa_ret
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'}'
    b.ne    .Lpa_err
    b       .Lpa_ok

.Lpa_do_if:
    mov     w0, #'~'
    strb    w0, [x21], #1
    bl      pack_emit_expr
    cmp     x0, #0
    b.lt    .Lpa_ret
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'{'
    b.ne    .Lpa_err
    mov     w0, #' '
    strb    w0, [x21], #1
    bl      pack_emit_seq
    cmp     x0, #0
    b.lt    .Lpa_ret
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'}'
    b.ne    .Lpa_err
    bl      skip_ws_all
    // skip "else"
    bl      read_ident_tmp
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'{'
    b.ne    .Lpa_err
    mov     w0, #' '
    strb    w0, [x21], #1
    bl      pack_emit_seq
    cmp     x0, #0
    b.lt    .Lpa_ret
    bl      skip_ws_all
    cmp     x19, x20
    b.ge    .Lpa_err
    ldrb    w0, [x19], #1
    cmp     w0, #'}'
    b.ne    .Lpa_err
    b       .Lpa_ok

.Lpa_ok:
    mov     x0, #0
    b       .Lpa_ret
.Lpa_err:
    mov     x0, #-1
.Lpa_ret:
    ldp     x26, xzr, [sp, #32]
    ldp     x24, x25, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret

.Lpk_done:
    adrp    x0, out_buf@PAGE
    add     x0, x0, out_buf@PAGEOFF
    sub     x0, x21, x0
    adrp    x1, map_buf@PAGE
    add     x1, x1, map_buf@PAGEOFF
    sub     x1, x27, x1
    b       .Lpk_ret
.Lpk_err:
    mov     x0, #-1
    mov     x1, #0
.Lpk_ret:
    ldp     x27, x28, [sp, #80]
    ldp     x25, x26, [sp, #64]
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret

pack_rust_type:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    cmp     x19, x20
    b.ge    .Lprt_err
    ldrb    w0, [x19]
    cmp     w0, #'('
    b.ne    .Lprt_ident
    add     x19, x19, #1
    cmp     x19, x20
    b.ge    .Lprt_err
    ldrb    w0, [x19], #1
    cmp     w0, #')'
    b.ne    .Lprt_err
    mov     w0, #'v'
    strb    w0, [x21], #1
    mov     x0, #0
    b       .Lprt_ret
.Lprt_ident:
    bl      read_ident_tmp
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, ty_opt_name@PAGE
    add     x1, x1, ty_opt_name@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lprt_opt
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, ty_res_name@PAGE
    add     x1, x1, ty_res_name@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lprt_res
    bl      pack_base_ident
    b       .Lprt_ret
.Lprt_opt:
    mov     w0, #'?'
    strb    w0, [x21], #1
    cmp     x19, x20
    b.ge    .Lprt_err
    ldrb    w0, [x19], #1
    cmp     w0, #'<'
    b.ne    .Lprt_err
    bl      read_ident_tmp
    bl      pack_base_ident
    cmp     x0, #0
    b.lt    .Lprt_ret
    cmp     x19, x20
    b.ge    .Lprt_err
    ldrb    w0, [x19], #1
    cmp     w0, #'>'
    b.ne    .Lprt_err
    mov     x0, #0
    b       .Lprt_ret
.Lprt_res:
    mov     w0, #'!'
    strb    w0, [x21], #1
    cmp     x19, x20
    b.ge    .Lprt_err
    ldrb    w0, [x19], #1
    cmp     w0, #'<'
    b.ne    .Lprt_err
    bl      read_ident_tmp
    bl      pack_base_ident
    cmp     x0, #0
    b.lt    .Lprt_ret
.Lprt_skip_res:
    cmp     x19, x20
    b.ge    .Lprt_err
    ldrb    w0, [x19], #1
    cmp     w0, #'>'
    b.ne    .Lprt_skip_res
    mov     x0, #0
    b       .Lprt_ret
.Lprt_err:
    mov     x0, #-1
.Lprt_ret:
    ldp     x29, x30, [sp], #16
    ret

pack_base_ident:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, ty_i32@PAGE
    add     x1, x1, ty_i32@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpbi_i
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, ty_i64@PAGE
    add     x1, x1, ty_i64@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpbi_I
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, ty_u32@PAGE
    add     x1, x1, ty_u32@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpbi_u
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, ty_u64@PAGE
    add     x1, x1, ty_u64@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpbi_U
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, ty_bool@PAGE
    add     x1, x1, ty_bool@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpbi_b
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, ty_str@PAGE
    add     x1, x1, ty_str@PAGEOFF
    bl      str_eq
    cbnz    x0, .Lpbi_s
    mov     x0, #-1
    b       .Lpbi_ret
.Lpbi_i:
    mov     w0, #'i'
    b       .Lpbi_emit
.Lpbi_I:
    mov     w0, #'I'
    b       .Lpbi_emit
.Lpbi_u:
    mov     w0, #'u'
    b       .Lpbi_emit
.Lpbi_U:
    mov     w0, #'U'
    b       .Lpbi_emit
.Lpbi_b:
    mov     w0, #'b'
    b       .Lpbi_emit
.Lpbi_s:
    mov     w0, #'s'
.Lpbi_emit:
    strb    w0, [x21], #1
    mov     x0, #0
.Lpbi_ret:
    ldp     x29, x30, [sp], #16
    ret

// ============================================================
// Helpers
// ============================================================
is_base_type:
    cmp     w0, #'i'
    b.eq    .Libt_yes
    cmp     w0, #'I'
    b.eq    .Libt_yes
    cmp     w0, #'u'
    b.eq    .Libt_yes
    cmp     w0, #'U'
    b.eq    .Libt_yes
    cmp     w0, #'b'
    b.eq    .Libt_yes
    cmp     w0, #'s'
    b.eq    .Libt_yes
    cmp     w0, #'v'
    b.eq    .Libt_yes
    mov     w0, #0
    ret
.Libt_yes:
    mov     w0, #1
    ret

clear_fn_tables:
    adrp    x0, fn_exists@PAGE
    add     x0, x0, fn_exists@PAGEOFF
    mov     x1, #0
.Lcft_loop:
    cmp     x1, #64
    b.ge    .Lcft_done
    strb    wzr, [x0, x1]
    add     x1, x1, #1
    b       .Lcft_loop
.Lcft_done:
    ret

parse_i32_dec:
    mov     w0, #0
    mov     w1, #0
    cmp     x19, x20
    b.ge    .Lpid_done
    ldrb    w2, [x19]
    cmp     w2, #'-'
    b.ne    .Lpid_loop
    mov     w1, #1
    add     x19, x19, #1
.Lpid_loop:
    cmp     x19, x20
    b.ge    .Lpid_neg
    ldrb    w2, [x19]
    sub     w3, w2, #'0'
    cmp     w3, #9
    b.hi    .Lpid_neg
    mov     w4, #10
    mul     w0, w0, w4
    add     w0, w0, w3
    add     x19, x19, #1
    b       .Lpid_loop
.Lpid_neg:
    cbz     w1, .Lpid_done
    neg     w0, w0
.Lpid_done:
    ret

emit_i32_dec:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    add     x1, sp, #16
    mov     x2, #0
    mov     x3, #10
.Leid_div:
    udiv    x4, x0, x3
    msub    x5, x4, x3, x0
    add     w5, w5, #'0'
    strb    w5, [x1, x2]
    add     x2, x2, #1
    mov     x0, x4
    cbnz    x0, .Leid_div
.Leid_out:
    sub     x2, x2, #1
    ldrb    w5, [x1, x2]
    strb    w5, [x21], #1
    cbnz    x2, .Leid_out
    ldp     x29, x30, [sp], #32
    ret

read_ident_tmp:
    adrp    x2, tmp_ident@PAGE
    add     x2, x2, tmp_ident@PAGEOFF
    mov     x3, #0
.Lri_loop:
    cmp     x19, x20
    b.ge    .Lri_done
    ldrb    w0, [x19]
    cmp     w0, #'_'
    b.eq    .Lri_take
    sub     w4, w0, #'0'
    cmp     w4, #9
    b.ls    .Lri_take
    sub     w4, w0, #'A'
    cmp     w4, #25
    b.ls    .Lri_take
    sub     w4, w0, #'a'
    cmp     w4, #25
    b.ls    .Lri_take
    b       .Lri_done
.Lri_take:
    cmp     x3, #62
    b.ge    .Lri_adv
    strb    w0, [x2, x3]
    add     x3, x3, #1
.Lri_adv:
    add     x19, x19, #1
    b       .Lri_loop
.Lri_done:
    strb    wzr, [x2, x3]
    ret

lookup_param_slot:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    mov     x4, #0
.Llps_loop:
    cmp     x4, x23
    b.ge    .Llps_none
    adrp    x0, tmp_ident@PAGE
    add     x0, x0, tmp_ident@PAGEOFF
    adrp    x1, param_names@PAGE
    add     x1, x1, param_names@PAGEOFF
    lsl     x5, x4, #6
    add     x1, x1, x5
    bl      str_eq
    cbnz    x0, .Llps_found
    add     x4, x4, #1
    b       .Llps_loop
.Llps_found:
    mov     x0, x4
    ldp     x29, x30, [sp], #16
    ret
.Llps_none:
    mov     x0, #-1
    ldp     x29, x30, [sp], #16
    ret

skip_to_eol:
    cmp     x19, x20
    b.ge    .Lste_done
    ldrb    w0, [x19], #1
    cmp     w0, #'\n'
    b.ne    skip_to_eol
.Lste_done:
    ret

skip_hspace:
    cmp     x19, x20
    b.ge    .Lsh_done
    ldrb    w0, [x19]
    cmp     w0, #' '
    b.eq    .Lsh_adv
    cmp     w0, #'\t'
    b.eq    .Lsh_adv
    ret
.Lsh_adv:
    add     x19, x19, #1
    b       skip_hspace
.Lsh_done:
    ret

skip_ws_all:
    cmp     x19, x20
    b.ge    .Lsw_done
    ldrb    w0, [x19]
    cmp     w0, #' '
    b.eq    .Lsw_adv
    cmp     w0, #'\t'
    b.eq    .Lsw_adv
    cmp     w0, #'\n'
    b.eq    .Lsw_adv
    cmp     w0, #'\r'
    b.eq    .Lsw_adv
    ret
.Lsw_adv:
    add     x19, x19, #1
    b       skip_ws_all
.Lsw_done:
    ret

emit_cstr:
    ldrb    w1, [x0], #1
    cbz     w1, .Lec_done
    strb    w1, [x21], #1
    b       emit_cstr
.Lec_done:
    ret

str_eq:
.Lstr_loop:
    ldrb    w2, [x0], #1
    ldrb    w3, [x1], #1
    cmp     w2, w3
    b.ne    .Lstr_ne
    cbnz    w2, .Lstr_loop
    mov     x0, #1
    ret
.Lstr_ne:
    mov     x0, #0
    ret

read_file:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    mov     x19, x1
    mov     x20, x2
    mov     x1, #0
    mov     x2, #0
    mov     x16, #SYS_OPEN
    svc     #0x80
    b.cs    .Lrf_err
    mov     x2, x20
    mov     x1, x19
    mov     x20, x0
    bl      read_all_fd
    mov     x19, x0
    mov     x0, x20
    mov     x16, #SYS_CLOSE
    svc     #0x80
    mov     x0, x19
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret
.Lrf_err:
    mov     x0, #-1
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret

read_all_fd:
    mov     x3, x0
    mov     x4, x1
    mov     x5, x2
    mov     x6, #0
.Lra_loop:
    cbz     x5, .Lra_done
    mov     x0, x3
    mov     x1, x4
    mov     x2, x5
    mov     x16, #SYS_READ
    svc     #0x80
    b.cs    .Lra_done
    cbz     x0, .Lra_done
    add     x4, x4, x0
    sub     x5, x5, x0
    add     x6, x6, x0
    b       .Lra_loop
.Lra_done:
    mov     x0, x6
    ret

write_file:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    mov     x19, x1
    mov     x20, x2
    mov     x1, #O_WRFLAGS
    mov     x2, #FILE_MODE
    mov     x16, #SYS_OPEN
    svc     #0x80
    b.cs    .Lwf_err
    mov     x2, x20
    mov     x1, x19
    mov     x20, x0
    mov     x16, #SYS_WRITE
    svc     #0x80
    mov     x0, x20
    mov     x16, #SYS_CLOSE
    svc     #0x80
    mov     x0, #0
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret
.Lwf_err:
    mov     x0, #-1
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret

sys_write:
    mov     x16, #SYS_WRITE
    svc     #0x80
    ret

sys_exit:
    mov     x16, #SYS_EXIT
    svc     #0x80
    b       sys_exit

// ============================================================
// Read-only data
// ============================================================
.section __TEXT,__cstring,cstring_literals
cmd_version:    .asciz "version"
cmd_pack:       .asciz "pack"
cmd_render:     .asciz "render"
cmd_check:      .asciz "check"
cmd_map:        .asciz "map"
cmd_compile:    .asciz "compile"
cmd_llvm:       .asciz "llvm"
cmd_test:       .asciz "test"
cmd_show:       .asciz "show"
cmd_guide:      .asciz "guide"
cmd_compact:    .asciz "compact"
cmd_expand:     .asciz "expand"
cmd_help:       .asciz "help"
flag_json:      .asciz "--json"
str_flag_lib:   .asciz "--lib"
flag_map:       .asciz "--map"

str_fn:         .asciz "fn "
str_comma_sp:   .asciz ", "
str_colon_sp:   .asciz ": "
str_arrow:      .asciz ") -> "
str_eff_open:   .asciz " /* @"
str_eff_close:  .asciz " */"
str_println_open: .asciz "println("
str_seq_sep:    .asciz ";\n    "
str_let_open:   .asciz "let "
str_let_eq:     .asciz " = "
str_wh_open:    .asciz "while "
str_open_body:  .asciz " {\n    "
str_close_body: .asciz "\n}\n"

str_if:         .asciz "if "
str_then:       .asciz " { "
str_else:       .asciz " } else { "
str_fi:         .asciz " }"

str_opt_open:   .asciz "Option<"
str_res_open:   .asciz "Result<"
str_res_close:  .asciz ", E>"

ty_opt_name:    .asciz "Option"
ty_res_name:    .asciz "Result"
ty_i32:         .asciz "i32"
ty_i64:         .asciz "i64"
ty_u32:         .asciz "u32"
ty_u64:         .asciz "u64"
ty_bool:        .asciz "bool"
ty_str:         .asciz "String"
ty_unit:        .asciz "()"

str_cadd:       .asciz ".checked_add("
str_csub:       .asciz ".checked_sub("
str_cmul:       .asciz ".checked_mul("
str_cdiv:       .asciz ".checked_div("

str_op_add:     .asciz " + "
str_op_sub:     .asciz " - "
str_op_mul:     .asciz " * "
str_op_div:     .asciz " / "
str_op_eq:      .asciz " == "
str_op_ne:      .asciz " != "
str_op_lt:      .asciz " < "
str_op_gt:      .asciz " > "

m_cadd:         .asciz "checked_add"
m_csub:         .asciz "checked_sub"
m_cmul:         .asciz "checked_mul"
m_cdiv:         .asciz "checked_div"
pk_print:       .asciz "print"
pk_cat:         .asciz "read_print"
pk_stdin:       .asciz "pipe_stdin"
pk_time:        .asciz "time_now"
pk_wf:          .asciz "write_file"
pk_println:     .asciz "println"
pk_tcp:         .asciz "tcp_probe"
pk_alloc:       .asciz "alloc"
pk_move:        .asciz "move"
pk_if:          .asciz "if"
pk_let:         .asciz "let"
pk_while:       .asciz "while"
pk_http:        .asciz "http_serve"
pk_vec:         .asciz "Vec"
pk_enum:        .asciz "Enum"
pk_mem:         .asciz "mem"
pk_push:        .asciz "push"
pk_len:         .asciz "len"
pk_tag:         .asciz "tag"
pk_data:        .asciz "data"

str_ck_ok1:     .asciz "ok: "
str_ck_ok2:     .asciz " functions checked\n"
str_ck_jok1:    .asciz "{\"ok\":true,\"functions\":"
str_ck_jok2:    .asciz ",\"errors\":[]}\n"
str_ck_err1:    .asciz "error[f"
str_ck_err_ln:  .asciz ":L"
str_ck_err2:    .asciz "]: "
str_ck_jerr1:   .asciz "{\"ok\":false,\"error\":\""
str_ck_jerr2:   .asciz "\",\"fn\":"
str_ck_jerr_ln: .asciz ",\"line\":"
str_ck_jerr3:   .asciz "}\n"

e_dup:          .asciz "duplicate function id"
e_type:         .asciz "invalid type code"
e_eff:          .asciz "invalid effect code"
e_no_io:        .asciz "missing required effect @i"
e_no_fs:        .asciz "missing required effect @f"
e_no_time:      .asciz "missing required effect @t"
e_no_net:       .asciz "missing required effect @n"
e_moved:        .asciz "use after move"
e_slot:         .asciz "slot index out of bounds"
e_mm:           .asciz "operand type mismatch"
e_ret:          .asciz "return type mismatch"
e_syn:          .asciz "syntax error"

str_print_open: .asciz "print(\""
str_cat_open:   .asciz "read_print(\""
str_wf_open:    .asciz "write_file(\""
str_wf_mid:     .asciz "\", \""
str_stdin_echo: .asciz "pipe_stdin()"
str_argc:       .asciz "argc()"
str_argv1:      .asciz "println_arg1()"
str_aset_1:     .asciz "mem["
str_aset_2:     .asciz "] = "
str_fld_pfx:    .asciz ".f"
str_alloc_open: .asciz "alloc("
str_vnew_open:  .asciz "Vec::with_cap("
str_vpush_mid:  .asciz ".push("
str_vlen_sfx:   .asciz ".len()"
str_enew_open:  .asciz "Enum("
str_etag_sfx:   .asciz ".tag"
str_edata_sfx:  .asciz ".data"
str_move_open:  .asciz "move("
str_net_probe:  .asciz "tcp_probe()"
str_http_open:  .asciz "http_serve("
str_time_now:   .asciz "time_now()"
str_print_close: .asciz "\")"

str_t_pass:     .asciz "PASS t"
str_t_fail:     .asciz "FAIL t"
str_t_sum1:     .asciz "passed: "
str_t_sum2:     .asciz ", failed: "

cg_header:      .asciz "// Generated by dit compile v0.4 (arm64-apple-darwin)\n.section __TEXT,__text,regular,pure_instructions\n.align 2\n"
cg_fn1:         .asciz "\n.globl _dit_f"
cg_fn2:         .asciz "\n_dit_f"
cg_fn_pro:      .asciz ":\n    stp x29, x30, [sp, #-80]!\n    mov x29, sp\n    stp x19, x20, [sp, #16]\n    stp x21, x22, [sp, #32]\n    stp x23, x24, [sp, #48]\n    stp x25, x26, [sp, #64]\n    mov w19, w0\n    mov w20, w1\n    mov w21, w2\n    mov w22, w3\n"
cg_pop_w:       .asciz "    ldr w"
cg_pop_end:     .asciz ", [sp], #16\n"
cg_bl_f:        .asciz "    bl _dit_f"
cg_fn_epi:      .asciz "    ldp x25, x26, [sp, #64]\n    ldp x23, x24, [sp, #48]\n    ldp x21, x22, [sp, #32]\n    ldp x19, x20, [sp, #16]\n    ldp x29, x30, [sp], #80\n    ret\n"
cg_slot0:       .asciz "    mov w0, w19\n"
cg_slot1:       .asciz "    mov w0, w20\n"
cg_slot2:       .asciz "    mov w0, w21\n"
cg_slot3:       .asciz "    mov w0, w22\n"
cg_slot4:       .asciz "    mov w0, w23\n"
cg_slot5:       .asciz "    mov w0, w24\n"
cg_slot6:       .asciz "    mov w0, w25\n"
cg_slot7:       .asciz "    mov w0, w26\n"
cg_st0:         .asciz "    mov w19, w0\n"
cg_st1:         .asciz "    mov w20, w0\n"
cg_st2:         .asciz "    mov w21, w0\n"
cg_st3:         .asciz "    mov w22, w0\n"
cg_st4:         .asciz "    mov w23, w0\n"
cg_st5:         .asciz "    mov w24, w0\n"
cg_st6:         .asciz "    mov w25, w0\n"
cg_st7:         .asciz "    mov w26, w0\n"
.section __DATA,__const
.align 3
cg_slot_tbl:
    .quad cg_slot0, cg_slot1, cg_slot2, cg_slot3
    .quad cg_slot4, cg_slot5, cg_slot6, cg_slot7
cg_st_tbl:
    .quad cg_st0, cg_st1, cg_st2, cg_st3
    .quad cg_st4, cg_st5, cg_st6, cg_st7
.section __TEXT,__cstring,cstring_literals
cg_wh_s:        .asciz ".Lwh_s_"
cg_wh_cbz:      .asciz "    cbz w0, .Lwh_e_"
cg_wh_b:        .asciz "    b .Lwh_s_"
cg_wh_e:        .asciz "\n.Lwh_e_"
cg_wh_end:      .asciz ":\n    mov w0, #0\n"
cg_movz:        .asciz "    movz w0, #"
cg_movk:        .asciz "    movk w0, #"
cg_lsl16:       .asciz ", lsl #16\n"
cg_push:        .asciz "    str w0, [sp, #-16]!\n"
cg_pop_bin:     .asciz "    ldr w9, [sp], #16\n    mov w10, w0\n"
cg_call_prep:   .asciz "    mov w1, w0\n    ldr w0, [sp], #16\n    bl _dit_f"
cg_tc_lbl:      .asciz ".Ltc_f"
cg_tco_jump:    .asciz "    mov w20, w0\n    ldr w19, [sp], #16\n    b .Ltc_f"
cg_fadd_w:      .asciz "    add w"
cg_fsub_w:      .asciz "    sub w"
cg_comma_w:     .asciz ", w"
cg_b_ge_we:     .asciz "    b.ge .Lwh_e_"
cg_b_le_we:     .asciz "    b.le .Lwh_e_"
cg_b_ne_we:     .asciz "    b.ne .Lwh_e_"
cg_b_eq_we:     .asciz "    b.eq .Lwh_e_"
cg_ld9_w:       .asciz "    mov w9, w"
cg_ld10_w:      .asciz "    mov w10, w"
cg_add_w0_w:    .asciz "    add w0, w"
cg_sub_w0_w:    .asciz "    sub w0, w"
cg_cmp_w:       .asciz "    cmp w"
cg_comma_hash:  .asciz ", #"
cg_comma_w10:   .asciz ", w10"
cg_ld10_imm:    .asciz "    mov w10, #"
cg_eq:          .asciz "    cset w0, eq\n"
cg_ne:          .asciz "    cset w0, ne\n"
cg_lt:          .asciz "    cset w0, lt\n"
cg_gt:          .asciz "    cset w0, gt\n"
cg_ld9_s0:      .asciz "    mov w9, w19\n"
cg_ld9_s1:      .asciz "    mov w9, w20\n"
cg_ld10_s0:     .asciz "    mov w10, w19\n"
cg_ld10_s1:     .asciz "    mov w10, w20\n"
cg_gauss_1:     .asciz "    cmp w19, #1\n    b.lt .Lcf_end_"
cg_gauss_2:     .asciz "\n    sxtw x2, w19\n    add x3, x2, #1\n    mul x2, x2, x3\n    lsr x2, x2, #1\n    add w20, w20, w2\n.Lcf_end_"
cg_gauss_3:     .asciz ":\n    mov w0, w20\n    ldp x25, x26, [sp, #64]\n    ldp x23, x24, [sp, #48]\n    ldp x21, x22, [sp, #32]\n    ldp x19, x20, [sp, #16]\n    ldp x29, x30, [sp], #80\n    ret\n"
cg_main_head:   .asciz "\n.globl _main\n_main:\n    stp x29, x30, [sp, #-16]!\n    mov x29, sp\n    adrp x9, dit_argc@PAGE\n    str x0, [x9, dit_argc@PAGEOFF]\n    adrp x9, dit_argv@PAGE\n    str x1, [x9, dit_argv@PAGEOFF]\n"
cg_main_minit:  .asciz "    bl _dit_mem_init\n"
cg_main_tail:   .asciz "    bl _dit_f0\n    mov x0, #0\n    mov x16, #1\n    svc #0x80\n\n.section __DATA,__bss\n.align 3\ndit_argc: .space 8\ndit_argv: .space 8\n.section __TEXT,__text,regular,pure_instructions\n.align 2\n"
cg_argc:        .asciz "    adrp x9, dit_argc@PAGE\n    ldr w0, [x9, dit_argc@PAGEOFF]\n"
cg_call_argv:   .asciz "    bl _dit_print_arg1\n    mov w0, #0\n"
cg_arg_helper:  .asciz "\n_dit_print_arg1:\n    stp x29, x30, [sp, #-16]!\n    mov x29, sp\n    adrp x9, dit_argc@PAGE\n    ldr x9, [x9, dit_argc@PAGEOFF]\n    cmp x9, #2\n    b.lt .Lpa_done\n    adrp x9, dit_argv@PAGE\n    ldr x9, [x9, dit_argv@PAGEOFF]\n    ldr x1, [x9, #8]\n    mov x2, #0\n.Lpa_len:\n    ldrb w3, [x1, x2]\n    cbz w3, .Lpa_wr\n    add x2, x2, #1\n    b .Lpa_len\n.Lpa_wr:\n    mov x0, #1\n    mov x16, #4\n    svc #0x80\n    sub sp, sp, #16\n    mov w3, #'\n'\n    strb w3, [sp]\n    mov x0, #1\n    mov x1, sp\n    mov x2, #1\n    mov x16, #4\n    svc #0x80\n    add sp, sp, #16\n.Lpa_done:\n    ldp x29, x30, [sp], #16\n    ret\n"
cg_aset:        .asciz "    ldr w9, [sp], #16\n    adrp x10, dit_mem_cap@PAGE\n    ldr x12, [x10, dit_mem_cap@PAGEOFF]\n    cmp x9, x12\n    b.hs _dit_oob\n    adrp x10, dit_mem_ptr@PAGE\n    ldr x10, [x10, dit_mem_ptr@PAGEOFF]\n    str w0, [x10, x9, lsl #2]\n    mov w0, #0\n"
cg_aget:        .asciz "    mov w9, w0\n    adrp x10, dit_mem_cap@PAGE\n    ldr x12, [x10, dit_mem_cap@PAGEOFF]\n    cmp x9, x12\n    b.hs _dit_oob\n    adrp x10, dit_mem_ptr@PAGE\n    ldr x10, [x10, dit_mem_ptr@PAGEOFF]\n    ldr w0, [x10, x9, lsl #2]\n"
cg_add_off:     .asciz "    add w0, w0, #"
cg_alloc:       .asciz "    bl _dit_alloc_n\n"
cg_scope_save:  .asciz "    adrp x10, dit_hp@PAGE\n    ldr x9, [x10, dit_hp@PAGEOFF]\n    str x9, [sp, #-16]!\n"
cg_scope_rest:  .asciz "    ldr x9, [sp], #16\n    adrp x10, dit_hp@PAGE\n    str x9, [x10, dit_hp@PAGEOFF]\n"
cg_muldiv64:    .asciz "    ldr w10, [sp], #16\n    ldr w9, [sp], #16\n    sxtw x9, w9\n    sxtw x10, w10\n    sxtw x11, w0\n    mul x9, x9, x10\n    cbnz x11, .+16\n    mov x0, #2\n    mov x16, #1\n    svc #0x80\n    sdiv x0, x9, x11\n"
cg_vnew:        .asciz "    bl _dit_vnew_n\n"
cg_vpush:       .asciz "    ldr w9, [sp], #16\n    add x12, x9, #2\n    adrp x10, dit_mem_cap@PAGE\n    ldr x14, [x10, dit_mem_cap@PAGEOFF]\n    cmp x12, x14\n    b.hi _dit_oob\n    adrp x10, dit_mem_ptr@PAGE\n    ldr x10, [x10, dit_mem_ptr@PAGEOFF]\n    ldr w11, [x10, x9, lsl #2]\n    add x12, x9, #1\n    ldr w13, [x10, x12, lsl #2]\n    cmp w13, w11\n    b.hs _dit_oob\n    add x14, x9, x13\n    add x14, x14, #2\n    str w0, [x10, x14, lsl #2]\n    add w13, w13, #1\n    str w13, [x10, x12, lsl #2]\n    mov w0, #0\n"
cg_vlen:        .asciz "    mov w9, w0\n    add x9, x9, #1\n    adrp x10, dit_mem_cap@PAGE\n    ldr x12, [x10, dit_mem_cap@PAGEOFF]\n    cmp x9, x12\n    b.hs _dit_oob\n    adrp x10, dit_mem_ptr@PAGE\n    ldr x10, [x10, dit_mem_ptr@PAGEOFF]\n    ldr w0, [x10, x9, lsl #2]\n"
cg_getb:        .asciz "    sub sp, sp, #16\n    mov x0, #0\n    mov x1, sp\n    mov x2, #1\n    mov x16, #3\n    svc #0x80\n    mov w9, #-1\n    ldrb w10, [sp]\n    cmp x0, #1\n    csel w0, w10, w9, eq\n    add sp, sp, #16\n"
cg_putb:        .asciz "    sub sp, sp, #16\n    strb w0, [sp]\n    mov x0, #1\n    mov x1, sp\n    mov x2, #1\n    mov x16, #4\n    svc #0x80\n    add sp, sp, #16\n    mov w0, #0\n"
cg_dnew:        .asciz "    bl _dit_dnew_n\n"
cg_dpush_1:     .asciz "    ldr w9, [sp], #16\n    add x12, x9, #3\n    adrp x10, dit_mem_cap@PAGE\n    ldr x14, [x10, dit_mem_cap@PAGEOFF]\n    cmp x12, x14\n    b.hi _dit_oob\n    adrp x10, dit_mem_ptr@PAGE\n    ldr x10, [x10, dit_mem_ptr@PAGEOFF]\n    ldr w11, [x10, x9, lsl #2]\n    add x12, x9, #1\n    ldr w13, [x10, x12, lsl #2]\n    add x14, x9, #2\n    ldr w15, [x10, x14, lsl #2]\n    cmp w13, w11\n    b.lo .Ldp_ok_"
cg_dpush_2:     .asciz "\n    bl _dit_dgrow\n.Ldp_ok_"
cg_dpush_7:     .asciz ":\n    add x18, x15, x13\n    str w0, [x10, x18, lsl #2]\n    add w13, w13, #1\n    str w13, [x10, x12, lsl #2]\n    mov w0, #0\n"
cg_dget:        .asciz "    ldr w9, [sp], #16\n    add x12, x9, #3\n    adrp x10, dit_mem_cap@PAGE\n    ldr x14, [x10, dit_mem_cap@PAGEOFF]\n    cmp x12, x14\n    b.hi _dit_oob\n    adrp x10, dit_mem_ptr@PAGE\n    ldr x10, [x10, dit_mem_ptr@PAGEOFF]\n    add x12, x9, #1\n    ldr w13, [x10, x12, lsl #2]\n    cmp w0, w13\n    b.hs _dit_oob\n    add x14, x9, #2\n    ldr w15, [x10, x14, lsl #2]\n    mov w0, w0\n    add x15, x15, x0\n    ldr w0, [x10, x15, lsl #2]\n"
cg_enew:        .asciz "    ldr w9, [sp], #16\n    bl _dit_enew_n\n"
cg_mem_helper:  .asciz "\n_dit_oob:\n    mov x0, #2\n    mov x16, #1\n    svc #0x80\n\n_dit_mem_init:\n    stp x29, x30, [sp, #-16]!\n    mov x29, sp\n    mov x0, #65536\n    bl _dit_ensure\n    ldp x29, x30, [sp], #16\n    ret\n\n_dit_ensure:\n    stp x29, x30, [sp, #-144]!\n    mov x29, sp\n    stp x0, x1, [sp, #16]\n    stp x2, x3, [sp, #32]\n    stp x4, x5, [sp, #48]\n    stp x6, x7, [sp, #64]\n    stp x8, x9, [sp, #80]\n    stp x11, x12, [sp, #96]\n    stp x13, x14, [sp, #112]\n    stp x15, x16, [sp, #128]\n    mov x1, #0x40000000\n    cmp x0, x1\n    b.hi _dit_oob\n    adrp x9, dit_mem_cap@PAGE\n    ldr x11, [x9, dit_mem_cap@PAGEOFF]\n    cmp x0, x11\n    b.ls .Lde_ok\n    mov x12, x11\n    cbnz x12, .Lde_grow\n    mov x12, #65536\n.Lde_grow:\n    cmp x12, x0\n    b.hs .Lde_chk_ptr\n    lsl x12, x12, #1\n    cmp x12, x1\n    b.ls .Lde_grow\n    mov x12, x1\n.Lde_chk_ptr:\n    mov x13, x12\n    adrp x9, dit_mem_ptr@PAGE\n    ldr x15, [x9, dit_mem_ptr@PAGEOFF]\n    cbnz x15, .Lde_have_ptr\n    mov x0, #0\n    mov x1, #0x20000000\n    mov x2, #0\n    mov x3, #0x1002\n    mov x4, #-1\n    mov x5, #0\n    mov x16, #197\n    svc #0x80\n    b.cs .Lde_alloc\n    cmp x0, #-1\n    b.eq .Lde_alloc\n    mov x15, x0\n    adrp x9, dit_mem_ptr@PAGE\n    str x15, [x9, dit_mem_ptr@PAGEOFF]\n    adrp x9, dit_mem_res@PAGE\n    mov x14, #0x08000000\n    str x14, [x9, dit_mem_res@PAGEOFF]\n.Lde_have_ptr:\n    adrp x9, dit_mem_res@PAGE\n    ldr x14, [x9, dit_mem_res@PAGEOFF]\n    cmp x13, x14\n    b.hi .Lde_alloc\n    add x0, x15, x11, lsl #2\n    sub x1, x13, x11\n    lsl x1, x1, #2\n    mov x2, #3\n    mov x16, #74\n    svc #0x80\n    b.cs _dit_oob\n    cbnz x0, _dit_oob\n    adrp x9, dit_mem_cap@PAGE\n    str x13, [x9, dit_mem_cap@PAGEOFF]\n    b .Lde_ok\n.Lde_alloc:\n    mov x0, #0\n    lsl x1, x13, #2\n    mov x2, #3\n    mov x3, #0x1002\n    mov x4, #-1\n    mov x5, #0\n    mov x16, #197\n    svc #0x80\n    b.cs _dit_oob\n    cmp x0, #-1\n    b.eq _dit_oob\n    mov x14, x0\n    adrp x9, dit_mem_ptr@PAGE\n    ldr x15, [x9, dit_mem_ptr@PAGEOFF]\n    cbz x15, .Lde_store\n    lsl x16, x11, #2\n    mov x2, #0\n.Lde_cp:\n    cmp x2, x16\n    b.hs .Lde_unmap\n    ldr x3, [x15, x2]\n    str x3, [x14, x2]\n    add x2, x2, #8\n    b .Lde_cp\n.Lde_unmap:\n    adrp x9, dit_mem_res@PAGE\n    ldr x1, [x9, dit_mem_res@PAGEOFF]\n    cmp x1, x11\n    csel x1, x11, x1, lo\n    lsl x1, x1, #2\n    mov x0, x15\n    mov x16, #73\n    svc #0x80\n.Lde_store:\n    adrp x9, dit_mem_ptr@PAGE\n    str x14, [x9, dit_mem_ptr@PAGEOFF]\n    adrp x9, dit_mem_cap@PAGE\n    str x13, [x9, dit_mem_cap@PAGEOFF]\n    adrp x9, dit_mem_res@PAGE\n    str x13, [x9, dit_mem_res@PAGEOFF]\n.Lde_ok:\n    adrp x9, dit_mem_ptr@PAGE\n    ldr x10, [x9, dit_mem_ptr@PAGEOFF]\n    ldp x15, x16, [sp, #128]\n    ldp x13, x14, [sp, #112]\n    ldp x11, x12, [sp, #96]\n    ldp x8, x9, [sp, #80]\n    ldp x6, x7, [sp, #64]\n    ldp x4, x5, [sp, #48]\n    ldp x2, x3, [sp, #32]\n    ldp x0, x1, [sp, #16]\n    ldp x29, x30, [sp], #144\n    ret\n\n_dit_alloc_n:\n    stp x29, x30, [sp, #-16]!\n    mov x29, sp\n    tbnz w0, #31, _dit_oob\n    mov w0, w0\n    adrp x10, dit_hp@PAGE\n    ldr x9, [x10, dit_hp@PAGEOFF]\n    add x11, x9, x0\n    mov x0, x11\n    bl _dit_ensure\n    adrp x10, dit_hp@PAGE\n    str x11, [x10, dit_hp@PAGEOFF]\n    mov w0, w9\n    ldp x29, x30, [sp], #16\n    ret\n\n_dit_vnew_n:\n    stp x29, x30, [sp, #-16]!\n    mov x29, sp\n    tbnz w0, #31, _dit_oob\n    mov w0, w0\n    adrp x10, dit_hp@PAGE\n    ldr x9, [x10, dit_hp@PAGEOFF]\n    add x11, x9, x0\n    add x11, x11, #2\n    mov x12, x0\n    mov x0, x11\n    bl _dit_ensure\n    adrp x13, dit_hp@PAGE\n    str x11, [x13, dit_hp@PAGEOFF]\n    str w12, [x10, x9, lsl #2]\n    add x11, x9, #1\n    str wzr, [x10, x11, lsl #2]\n    mov w0, w9\n    ldp x29, x30, [sp], #16\n    ret\n\n_dit_dnew_n:\n    stp x29, x30, [sp, #-16]!\n    mov x29, sp\n    cmp w0, #1\n    csinc w0, w0, wzr, ge\n    mov w0, w0\n    adrp x10, dit_hp@PAGE\n    ldr x9, [x10, dit_hp@PAGEOFF]\n    add x11, x9, x0\n    add x11, x11, #3\n    mov x12, x0\n    mov x0, x11\n    bl _dit_ensure\n    adrp x13, dit_hp@PAGE\n    str x11, [x13, dit_hp@PAGEOFF]\n    str w12, [x10, x9, lsl #2]\n    add x11, x9, #1\n    str wzr, [x10, x11, lsl #2]\n    add x11, x9, #2\n    add x12, x9, #3\n    str w12, [x10, x11, lsl #2]\n    mov w0, w9\n    ldp x29, x30, [sp], #16\n    ret\n\n_dit_enew_n:\n    stp x29, x30, [sp, #-16]!\n    mov x29, sp\n    mov x12, x0\n    adrp x10, dit_hp@PAGE\n    ldr x11, [x10, dit_hp@PAGEOFF]\n    add x13, x11, #2\n    mov x0, x13\n    bl _dit_ensure\n    adrp x14, dit_hp@PAGE\n    str x13, [x14, dit_hp@PAGEOFF]\n    str w9, [x10, x11, lsl #2]\n    add x13, x11, #1\n    str w12, [x10, x13, lsl #2]\n    mov w0, w11\n    ldp x29, x30, [sp], #16\n    ret\n\n_dit_dgrow:\n    stp x29, x30, [sp, #-32]!\n    mov x29, sp\n    str x0, [sp, #16]\n    mov w16, w11\n    cmp w11, #1\n    csinc w11, w11, wzr, ge\n    mov w11, w11\n    lsl x11, x11, #1\n    adrp x17, dit_hp@PAGE\n    ldr x17, [x17, dit_hp@PAGEOFF]\n    add x8, x15, x16\n    cmp x8, x17\n    b.ne .Ldg_alloc\n    add x18, x15, x11\n    mov x0, x18\n    bl _dit_ensure\n    adrp x16, dit_hp@PAGE\n    str x18, [x16, dit_hp@PAGEOFF]\n    str w11, [x10, x9, lsl #2]\n    ldr x0, [sp, #16]\n    ldp x29, x30, [sp], #32\n    ret\n.Ldg_alloc:\n    add x18, x17, x11\n    mov x0, x18\n    bl _dit_ensure\n    adrp x16, dit_hp@PAGE\n    str x18, [x16, dit_hp@PAGEOFF]\n    mov x16, #0\n    add x8, x10, x15, lsl #2\n    add x18, x10, x17, lsl #2\n.Ldg_cp8:\n    add x0, x16, #8\n    cmp x0, x13, lsl #2\n    b.hi .Ldg_cp1\n    ldr x0, [x8, x16]\n    str x0, [x18, x16]\n    add x16, x16, #8\n    b .Ldg_cp8\n.Ldg_cp1:\n    cmp x16, x13, lsl #2\n    b.hs .Ldg_dn\n    ldr w0, [x8, x16]\n    str w0, [x18, x16]\n.Ldg_dn:\n    str w11, [x10, x9, lsl #2]\n    str w17, [x10, x14, lsl #2]\n    mov x15, x17\n    ldr x0, [sp, #16]\n    ldp x29, x30, [sp], #32\n    ret\n\n_dit_f64_op:\n    adrp x10, dit_mem_cap@PAGE\n    ldr x12, [x10, dit_mem_cap@PAGEOFF]\n    adrp x10, dit_mem_ptr@PAGE\n    ldr x10, [x10, dit_mem_ptr@PAGEOFF]\n    cmp w0, #0\n    b.ne .Lf64_1\n    mov w3, w3\n    add x11, x3, #2\n    cmp x11, x12\n    b.hi _dit_oob\n    scvtf d0, w1\n    add x13, x10, x3, lsl #2\n    str d0, [x13]\n    mov w0, #0\n    ret\n.Lf64_1:\n    mov w1, w1\n    add x11, x1, #2\n    cmp x11, x12\n    b.hi _dit_oob\n    add x13, x10, x1, lsl #2\n    ldr d0, [x13]\n    cmp w0, #1\n    b.ne .Lf64_2\n    fcvtzs w0, d0\n    ret\n.Lf64_2:\n    cmp w0, #6\n    b.ne .Lf64_bin\n    mov w3, w3\n    add x11, x3, #2\n    cmp x11, x12\n    b.hi _dit_oob\n    fsqrt d2, d0\n    add x13, x10, x3, lsl #2\n    str d2, [x13]\n    mov w0, #0\n    ret\n.Lf64_bin:\n    mov w2, w2\n    add x11, x2, #2\n    cmp x11, x12\n    b.hi _dit_oob\n    add x13, x10, x2, lsl #2\n    ldr d1, [x13]\n    cmp w0, #7\n    b.ne .Lf64_arith\n    fcmp d0, d1\n    cset w0, lt\n    ret\n.Lf64_arith:\n    mov w3, w3\n    add x11, x3, #2\n    cmp x11, x12\n    b.hi _dit_oob\n    cmp w0, #2\n    b.ne .Lf64_3\n    fadd d2, d0, d1\n    b .Lf64_st\n.Lf64_3:\n    cmp w0, #3\n    b.ne .Lf64_4\n    fsub d2, d0, d1\n    b .Lf64_st\n.Lf64_4:\n    cmp w0, #4\n    b.ne .Lf64_5\n    fmul d2, d0, d1\n    b .Lf64_st\n.Lf64_5:\n    cmp w0, #5\n    b.ne _dit_oob\n    fdiv d2, d0, d1\n.Lf64_st:\n    add x13, x10, x3, lsl #2\n    str d2, [x13]\n    mov w0, #0\n    ret\n\n_dit_u8_op:\n    tbnz w2, #31, _dit_oob\n    mov w1, w1\n    mov w2, w2\n    adrp x10, dit_mem_cap@PAGE\n    ldr x12, [x10, dit_mem_cap@PAGEOFF]\n    lsl x12, x12, #2\n    lsl x11, x1, #2\n    add x11, x11, x2\n    cmp x11, x12\n    b.hs _dit_oob\n    adrp x10, dit_mem_ptr@PAGE\n    ldr x10, [x10, dit_mem_ptr@PAGEOFF]\n    cbz w0, .Lu8_st\n    ldrb w0, [x10, x11]\n    ret\n.Lu8_st:\n    strb w3, [x10, x11]\n    mov w0, #0\n    ret\n\n_dit_copy_str:\n    mov w0, w0\n    mov w2, w2\n    add x11, x0, x2\n    adrp x12, dit_mem_cap@PAGE\n    ldr x12, [x12, dit_mem_cap@PAGEOFF]\n    cmp x11, x12\n    b.hi _dit_oob\n    adrp x11, dit_mem_ptr@PAGE\n    ldr x11, [x11, dit_mem_ptr@PAGEOFF]\n    add x11, x11, x0, lsl #2\n    mov x13, #0\n.Lcs_lp:\n    cmp x13, x2\n    b.hs .Lcs_dn\n    ldrb w14, [x1, x13]\n    str w14, [x11, x13, lsl #2]\n    add x13, x13, #1\n    b .Lcs_lp\n.Lcs_dn:\n    mov w0, w2\n    ret\n\n.section __DATA,__bss\n.align 3\ndit_mem_ptr: .space 8\ndit_mem_cap: .space 8\ndit_mem_res: .space 8\ndit_hp: .space 8\n.section __TEXT,__text,regular,pure_instructions\n.align 2\n"
cg_call_net:    .asciz "    bl _dit_tcp_probe\n"
cg_net_helper:  .asciz "\n_dit_tcp_probe:\n    mov x0, #2\n    mov x1, #1\n    mov x2, #0\n    mov x16, #97\n    svc #0x80\n    b.cs .Lnp_fail\n    mov x9, x0\n    mov x0, x9\n    mov x16, #6\n    svc #0x80\n    mov w0, #1\n    ret\n.Lnp_fail:\n    mov w0, #0\n    ret\n"
cg_call_http:   .asciz "    bl _dit_http_serve\n    mov w0, #0\n"
cg_http_helper: .asciz "\n_dit_http_serve:\n    stp x29, x30, [sp, #-48]!\n    mov x29, sp\n    stp x19, x20, [sp, #16]\n    mov w19, w0\n    mov x0, #2\n    mov x1, #1\n    mov x2, #0\n    mov x16, #97\n    svc #0x80\n    b.cs .Lhs_done\n    mov x20, x0\n    sub sp, sp, #672\n    mov w1, #1\n    str w1, [sp, #16]\n    mov x0, x20\n    mov x1, #0xffff\n    mov x2, #4\n    add x3, sp, #16\n    mov x4, #4\n    mov x16, #105\n    svc #0x80\n    str xzr, [sp]\n    str xzr, [sp, #8]\n    mov w1, #0x0210\n    strh w1, [sp]\n    rev16 w1, w19\n    strh w1, [sp, #2]\n    mov w1, #0x007f\n    movk w1, #0x0100, lsl #16\n    str w1, [sp, #4]\n    mov x0, x20\n    mov x1, sp\n    mov x2, #16\n    mov x16, #104\n    svc #0x80\n    b.cs .Lhs_cl\n    mov x0, x20\n    mov x1, #16\n    mov x16, #106\n    svc #0x80\n    b.cs .Lhs_cl\n.Lhs_accept:\n    mov x0, x20\n    mov x1, #0\n    mov x2, #0\n    mov x16, #30\n    svc #0x80\n    b.cs .Lhs_cl\n    mov x19, x0\n    add x1, sp, #32\n    mov x2, #512\n    mov x16, #3\n    svc #0x80\n    b.cs .Lhs_404\n    cmp x0, #6\n    b.lt .Lhs_404\n    add x9, sp, #32\n    ldrb w10, [x9, #0]\n    cmp w10, #'G'\n    b.ne .Lhs_404\n    ldrb w10, [x9, #4]\n    cmp w10, #'/'\n    b.ne .Lhs_404\n    ldrb w10, [x9, #5]\n    cmp w10, #' '\n    b.eq .Lhs_root\n    cmp w10, #'h'\n    b.eq .Lhs_health\n    cmp w10, #'t'\n    b.eq .Lhs_time\n    cmp w10, #'c'\n    b.eq .Lhs_counter\n.Lhs_404:\n    adrp x1, dit_http_404@PAGE\n    add x1, x1, dit_http_404@PAGEOFF\n    mov x2, #119\n    b .Lhs_send\n.Lhs_root:\n    adrp x1, dit_http_root@PAGE\n    add x1, x1, dit_http_root@PAGEOFF\n    mov x2, #152\n    b .Lhs_send\n.Lhs_health:\n    adrp x1, dit_http_ok@PAGE\n    add x1, x1, dit_http_ok@PAGEOFF\n    mov x2, #146\n    b .Lhs_send\n.Lhs_time:\n    add x0, sp, #544\n    mov x1, #0\n    mov x16, #116\n    svc #0x80\n    ldr w11, [sp, #544]\n    adrp x12, dit_http_tp@PAGE\n    add x12, x12, dit_http_tp@PAGEOFF\n    mov x13, #8\n    b .Lhs_num\n.Lhs_counter:\n    adrp x12, dit_http_cnt@PAGE\n    ldr w11, [x12, dit_http_cnt@PAGEOFF]\n    add w11, w11, #1\n    str w11, [x12, dit_http_cnt@PAGEOFF]\n    adrp x12, dit_http_cp@PAGE\n    add x12, x12, dit_http_cp@PAGEOFF\n    mov x13, #9\n.Lhs_num:\n    add x14, sp, #656\n    mov w15, #'\n'\n    strb w15, [x14, #-1]!\n    mov w15, #'}'\n    strb w15, [x14, #-1]!\n    mov w16, #2\n    mov w17, #10\n.Lhs_dig:\n    udiv w18, w11, w17\n    msub w15, w18, w17, w11\n    add w15, w15, #'0'\n    strb w15, [x14, #-1]!\n    add w16, w16, #1\n    mov w11, w18\n    cbnz w11, .Lhs_dig\n    mov x15, x13\n.Lhs_pfx:\n    cbz x15, .Lhs_hdr\n    sub x15, x15, #1\n    ldrb w18, [x12, x15]\n    strb w18, [x14, #-1]!\n    add w16, w16, #1\n    b .Lhs_pfx\n.Lhs_hdr:\n    mov w11, w16\n    str x16, [sp, #664]\n    mov x0, x19\n    adrp x1, dit_http_jh@PAGE\n    add x1, x1, dit_http_jh@PAGEOFF\n    mov x2, #84\n    mov x16, #4\n    svc #0x80\n    add x12, sp, #600\n    mov w13, #0\n.Lhs_cl_dig:\n    udiv w18, w11, w17\n    msub w15, w18, w17, w11\n    add w15, w15, #'0'\n    strb w15, [x12, #-1]!\n    add w13, w13, #1\n    mov w11, w18\n    cbnz w11, .Lhs_cl_dig\n    mov x0, x19\n    mov x1, x12\n    mov x2, x13\n    mov x16, #4\n    svc #0x80\n    mov x0, x19\n    adrp x1, dit_http_crlf@PAGE\n    add x1, x1, dit_http_crlf@PAGEOFF\n    mov x2, #4\n    mov x16, #4\n    svc #0x80\n    mov x0, x19\n    mov x1, x14\n    ldr x2, [sp, #664]\n    mov x16, #4\n    svc #0x80\n    b .Lhs_close_c\n.Lhs_send:\n    mov x0, x19\n    mov x16, #4\n    svc #0x80\n.Lhs_close_c:\n    mov x0, x19\n    mov x16, #6\n    svc #0x80\n    b .Lhs_accept\n.Lhs_cl:\n    add sp, sp, #672\n    mov x0, x20\n    mov x16, #6\n    svc #0x80\n.Lhs_done:\n    ldp x19, x20, [sp, #16]\n    ldp x29, x30, [sp], #48\n    ret\n\n.section __DATA,__bss\n.align 2\ndit_http_cnt: .space 4\n.section __TEXT,__const\n.align 2\ndit_http_root: .ascii \"HTTP/1.1 200 OK\\r\\nContent-Type: application/json\\r\\nConnection: close\\r\\nContent-Length: 62\\r\\n\\r\\n{\\\"name\\\":\\\"Dit API\\\",\\\"endpoints\\\":[\\\"/health\\\",\\\"/time\\\",\\\"/counter\\\"]}\\n\"\ndit_http_ok:   .ascii \"HTTP/1.1 200 OK\\r\\nContent-Type: application/json\\r\\nConnection: close\\r\\nContent-Length: 56\\r\\n\\r\\n{\\\"status\\\":\\\"ok\\\",\\\"engine\\\":\\\"dit\\\",\\\"version\\\":\\\"0.13.0-alpha\\\"}\\n\"\ndit_http_404:  .ascii \"HTTP/1.1 404 Not Found\\r\\nContent-Type: application/json\\r\\nConnection: close\\r\\nContent-Length: 22\\r\\n\\r\\n{\\\"error\\\":\\\"not_found\\\"}\\n\"\ndit_http_jh:   .ascii \"HTTP/1.1 200 OK\\r\\nContent-Type: application/json\\r\\nConnection: close\\r\\nContent-Length: \"\ndit_http_crlf: .ascii \"\\r\\n\\r\\n\"\ndit_http_tp:   .ascii \"{\\\"unix\\\":\"\ndit_http_cp:   .ascii \"{\\\"count\\\":\"\n.section __TEXT,__text,regular,pure_instructions\n.align 2\n"
cg_call_f64:    .asciz "    mov w3, w0\n    ldr w2, [sp], #16\n    ldr w1, [sp], #16\n    ldr w0, [sp], #16\n    bl _dit_f64_op\n"
cg_call_u8:     .asciz "    mov w3, w0\n    ldr w2, [sp], #16\n    ldr w1, [sp], #16\n    ldr w0, [sp], #16\n    bl _dit_u8_op\n"
cg_qs_1:        .asciz "    adrp x1, dit_str_"
cg_qs_2:        .asciz "@PAGE\n    add x1, x1, dit_str_"
cg_qs_3:        .asciz "@PAGEOFF\n    mov x2, #"
cg_qs_4:        .asciz "\n    mov x16, #4\n    svc #0x80\n"
cg_bs_1:        .asciz "    adrp x1, dit_str_"
cg_bs_2:        .asciz "@PAGE\n    add x1, x1, dit_str_"
cg_bs_3:        .asciz "@PAGEOFF\n    mov w2, #"
cg_bs_4:        .asciz "\n    bl _dit_copy_str\n"
cg_call_listen: .asciz "    bl _dit_tcp_listen\n"
cg_call_accept: .asciz "    bl _dit_tcp_accept\n"
cg_call_recv:   .asciz "    mov w2, w0\n    ldr w1, [sp], #16\n    ldr w0, [sp], #16\n    bl _dit_tcp_recv\n"
cg_call_send:   .asciz "    mov w2, w0\n    ldr w1, [sp], #16\n    ldr w0, [sp], #16\n    bl _dit_tcp_send\n"
cg_call_close:  .asciz "    bl _dit_fd_close\n"
cg_call_fork:   .asciz "    bl _dit_fork\n"
cg_call_kq:     .asciz "    mov w2, w0\n    ldr w1, [sp], #16\n    ldr w0, [sp], #16\n    bl _dit_kqueue_op\n"
cg_sock_helper: .asciz "\n_dit_tcp_listen:\n    stp x29, x30, [sp, #-32]!\n    mov x29, sp\n    mov w9, w0\n    mov x0, #2\n    mov x1, #1\n    mov x2, #0\n    mov x16, #97\n    svc #0x80\n    b.cs .Ltl_err\n    mov x10, x0\n    mov w1, #1\n    str w1, [sp, #16]\n    mov x0, x10\n    mov x1, #0xffff\n    mov x2, #4\n    add x3, sp, #16\n    mov x4, #4\n    mov x16, #105\n    svc #0x80\n    mov x0, x10\n    mov x1, #6\n    mov x2, #1\n    add x3, sp, #16\n    mov x4, #4\n    mov x16, #105\n    svc #0x80\n    str xzr, [sp, #16]\n    str xzr, [sp, #24]\n    mov w1, #0x0210\n    strh w1, [sp, #16]\n    rev16 w1, w9\n    strh w1, [sp, #18]\n    mov w1, #0x007f\n    movk w1, #0x0100, lsl #16\n    str w1, [sp, #20]\n    mov x0, x10\n    add x1, sp, #16\n    mov x2, #16\n    mov x16, #104\n    svc #0x80\n    b.cs .Ltl_cl\n    mov x0, x10\n    mov x1, #16\n    mov x16, #106\n    svc #0x80\n    b.cs .Ltl_cl\n    mov w0, w10\n    ldp x29, x30, [sp], #32\n    ret\n.Ltl_cl:\n    mov x0, x10\n    mov x16, #6\n    svc #0x80\n.Ltl_err:\n    mov w0, #-1\n    ldp x29, x30, [sp], #32\n    ret\n\n_dit_tcp_accept:\n    mov x1, #0\n    mov x2, #0\n    mov x16, #30\n    svc #0x80\n    b.cs .Lta_err\n    ret\n.Lta_err:\n    mov w0, #-1\n    ret\n\n_dit_tcp_recv:\n    stp x29, x30, [sp, #-32]!\n    mov x29, sp\n    tbnz w2, #31, .Ltr_oob\n    mov w1, w1\n    mov w2, w2\n    add x11, x1, x2\n    adrp x12, dit_mem_cap@PAGE\n    ldr x12, [x12, dit_mem_cap@PAGEOFF]\n    cmp x11, x12\n    b.hi .Ltr_oob\n    adrp x11, dit_mem_ptr@PAGE\n    ldr x11, [x11, dit_mem_ptr@PAGEOFF]\n    add x11, x11, x1, lsl #2\n    mov x9, x0\n    mov x10, x2\n    mov x13, #0\n    sub sp, sp, #512\n.Ltr_loop:\n    cbz x10, .Ltr_done\n    mov x14, #512\n    cmp x10, x14\n    csel x2, x10, x14, lo\n    mov x0, x9\n    mov x1, sp\n    mov x16, #3\n    svc #0x80\n    b.cs .Ltr_err\n    cbz x0, .Ltr_done\n    mov x15, #0\n.Ltr_cp:\n    cmp x15, x0\n    b.hs .Ltr_next\n    ldrb w14, [sp, x15]\n    str w14, [x11, x13, lsl #2]\n    add x13, x13, #1\n    add x15, x15, #1\n    b .Ltr_cp\n.Ltr_next:\n    sub x10, x10, x0\n    cmp x0, #512\n    b.eq .Ltr_loop\n.Ltr_done:\n    mov w0, w13\n    add sp, sp, #512\n    ldp x29, x30, [sp], #32\n    ret\n.Ltr_oob:\n    mov x0, #2\n    mov x16, #1\n    svc #0x80\n.Ltr_err:\n    cbnz x13, .Ltr_done\n    mov w0, #-1\n    add sp, sp, #512\n    ldp x29, x30, [sp], #32\n    ret\n\n_dit_tcp_send:\n    stp x29, x30, [sp, #-32]!\n    mov x29, sp\n    tbnz w2, #31, .Lts_oob\n    mov w1, w1\n    mov w2, w2\n    add x11, x1, x2\n    adrp x12, dit_mem_cap@PAGE\n    ldr x12, [x12, dit_mem_cap@PAGEOFF]\n    cmp x11, x12\n    b.hi .Lts_oob\n    adrp x11, dit_mem_ptr@PAGE\n    ldr x11, [x11, dit_mem_ptr@PAGEOFF]\n    add x11, x11, x1, lsl #2\n    mov x9, x0\n    mov x10, x2\n    mov x13, #0\n    sub sp, sp, #512\n.Lts_loop:\n    cbz x10, .Lts_done\n    mov x14, #512\n    cmp x10, x14\n    csel x14, x10, x14, lo\n    mov x15, #0\n.Lts_cp:\n    cmp x15, x14\n    b.hs .Lts_wr\n    ldr w12, [x11, x13, lsl #2]\n    add x13, x13, #1\n    strb w12, [sp, x15]\n    add x15, x15, #1\n    b .Lts_cp\n.Lts_wr:\n    mov x15, #0\n    mov x17, x14\n.Lts_wloop:\n    cbz x17, .Lts_next\n    mov x0, x9\n    add x1, sp, x15\n    mov x2, x17\n    mov x16, #4\n    svc #0x80\n    b.cs .Lts_err\n    cbz x0, .Lts_err\n    sub x17, x17, x0\n    add x15, x15, x0\n    b .Lts_wloop\n.Lts_next:\n    sub x10, x10, x14\n    b .Lts_loop\n.Lts_done:\n    mov w0, w13\n    add sp, sp, #512\n    ldp x29, x30, [sp], #32\n    ret\n.Lts_oob:\n    mov x0, #2\n    mov x16, #1\n    svc #0x80\n.Lts_err:\n    cbnz x13, .Lts_done\n    mov w0, #-1\n    add sp, sp, #512\n    ldp x29, x30, [sp], #32\n    ret\n\n_dit_fd_close:\n    mov x16, #6\n    svc #0x80\n    b.cs .Lfc_err\n    mov w0, #0\n    ret\n.Lfc_err:\n    mov w0, #-1\n    ret\n\n_dit_fork:\n    mov x16, #2\n    svc #0x80\n    b.cs .Lfk_err\n    cbnz x1, .Lfk_child\n    ret\n.Lfk_child:\n    mov w0, #0\n    ret\n.Lfk_err:\n    mov w0, #-1\n    ret\n\n_dit_kqueue_op:\n    cbnz w0, .Lkq_not0\n    mov x16, #362\n    svc #0x80\n    b.cs .Lkq_err\n    ret\n.Lkq_not0:\n    cmp w0, #3\n    b.eq .Lkq_wait\n    cmp w0, #1\n    b.eq .Lkq_reg_r\n    cmp w0, #2\n    b.eq .Lkq_reg_w\n    cmp w0, #4\n    b.ne .Lkq_err\n    mov w9, #-7\n    mov x10, #1\n    sxtw x11, w2\n    b .Lkq_reg\n.Lkq_reg_r:\n    mov w9, #-1\n    mov w10, w2\n    mov x11, #0\n    b .Lkq_reg\n.Lkq_reg_w:\n    mov w9, #-2\n    mov w10, w2\n    mov x11, #0\n.Lkq_reg:\n    sub sp, sp, #48\n    str x10, [sp, #0]\n    strh w9, [sp, #8]\n    mov w12, #0x21\n    strh w12, [sp, #10]\n    str wzr, [sp, #12]\n    str x11, [sp, #16]\n    str x10, [sp, #24]\n    str xzr, [sp, #32]\n    str xzr, [sp, #40]\n    mov x0, x1\n    mov x1, sp\n    mov x2, #1\n    mov x3, #0\n    mov x4, #0\n    add x5, sp, #32\n    mov x16, #363\n    svc #0x80\n    add sp, sp, #48\n    b.cs .Lkq_err\n    mov w0, #0\n    ret\n.Lkq_wait:\n    sub sp, sp, #48\n    mov x5, #0\n    tbnz w2, #31, .Lkq_wcall\n    sxtw x9, w2\n    mov x10, #1000\n    sdiv x11, x9, x10\n    msub x12, x11, x10, x9\n    mov x10, #0x4240\n    movk x10, #0x000f, lsl #16\n    mul x12, x12, x10\n    str x11, [sp, #32]\n    str x12, [sp, #40]\n    add x5, sp, #32\n.Lkq_wcall:\n    mov x0, x1\n    mov x1, #0\n    mov x2, #0\n    mov x3, sp\n    mov x4, #1\n    mov x16, #363\n    svc #0x80\n    b.cs .Lkq_werr\n    cbz x0, .Lkq_wto\n    ldr w0, [sp, #0]\n    add sp, sp, #48\n    ret\n.Lkq_wto:\n    add sp, sp, #48\n    mov w0, #0\n    ret\n.Lkq_werr:\n    add sp, sp, #48\n.Lkq_err:\n    mov w0, #-1\n    ret\n"
cg_call_pi:     .asciz "    bl _dit_print_i32\n    mov w0, #0\n"
cg_pi_helper:   .asciz "\n_dit_print_i32:\n    stp x29, x30, [sp, #-48]!\n    mov x29, sp\n    add x1, sp, #40\n    mov w6, #'\n'\n    strb w6, [x1, #-1]!\n    mov w2, #1\n    mov w3, #0\n    cmp w0, #0\n    b.ge .Lpi_pos\n    neg w0, w0\n    mov w3, #1\n.Lpi_pos:\n    mov w4, #10\n.Lpi_div:\n    udiv w5, w0, w4\n    msub w6, w5, w4, w0\n    add w6, w6, #'0'\n    strb w6, [x1, #-1]!\n    add w2, w2, #1\n    mov w0, w5\n    cbnz w0, .Lpi_div\n    cbz w3, .Lpi_wr\n    mov w6, #'-'\n    strb w6, [x1, #-1]!\n    add w2, w2, #1\n.Lpi_wr:\n    mov x0, #1\n    mov x16, #4\n    svc #0x80\n    ldp x29, x30, [sp], #48\n    ret\n"
cg_const_hdr:   .asciz "\n.section __TEXT,__const\n.align 2\n"
cg_str_1:       .asciz "dit_str_"
cg_str_2:       .asciz ": .ascii \""
cg_asciz:       .asciz ": .asciz \""
cg_str_3:       .asciz "\"\n"
cg_cat_1:       .asciz "    adrp x0, dit_str_"
cg_cat_2:       .asciz "@PAGE\n    add x0, x0, dit_str_"
cg_cat_3:       .asciz "@PAGEOFF\n    bl _dit_cat_file\n    mov w0, #0\n"
cg_time_now:    .asciz "    sub sp, sp, #16\n    mov x0, sp\n    mov x1, #0\n    mov x16, #116\n    svc #0x80\n    ldr w0, [sp]\n    add sp, sp, #16\n"
cg_wf_1:        .asciz "    adrp x0, dit_str_"
cg_wf_2:        .asciz "@PAGE\n    add x0, x0, dit_str_"
cg_wf_3:        .asciz "@PAGEOFF\n    adrp x1, dit_str_"
cg_wf_4:        .asciz "@PAGE\n    add x1, x1, dit_str_"
cg_wf_5:        .asciz "@PAGEOFF\n    mov x2, #"
cg_wf_6:        .asciz "\n    bl _dit_write_file\n    mov w0, #0\n"
cg_wr_helper:   .asciz "\n_dit_write_file:\n    stp x29, x30, [sp, #-32]!\n    mov x29, sp\n    stp x19, x20, [sp, #16]\n    mov x19, x1\n    mov x20, x2\n    mov x1, #0x0601\n    mov x2, #0x01a4\n    mov x16, #5\n    svc #0x80\n    b.cs .Lwf_hd\n    mov x9, x0\n    mov x1, x19\n    mov x2, x20\n    mov x16, #4\n    svc #0x80\n    mov x0, x9\n    mov x16, #6\n    svc #0x80\n.Lwf_hd:\n    ldp x19, x20, [sp, #16]\n    ldp x29, x30, [sp], #32\n    ret\n"
cg_call_in:     .asciz "    bl _dit_pipe_stdin\n    mov w0, #0\n"
cg_in_helper:   .asciz "\n_dit_pipe_stdin:\n    stp x29, x30, [sp, #-16]!\n    mov x29, sp\n    sub sp, sp, #4096\n.Lin_rd:\n    mov x0, #0\n    mov x1, sp\n    mov x2, #4096\n    mov x16, #3\n    svc #0x80\n    b.cs .Lin_done\n    cbz x0, .Lin_done\n    mov x2, x0\n    mov x0, #1\n    mov x1, sp\n    mov x16, #4\n    svc #0x80\n    b .Lin_rd\n.Lin_done:\n    add sp, sp, #4096\n    ldp x29, x30, [sp], #16\n    ret\n"
cg_cat_helper:  .asciz "\n_dit_cat_file:\n    stp x29, x30, [sp, #-16]!\n    mov x29, sp\n    sub sp, sp, #4096\n    mov x1, #0\n    mov x2, #0\n    mov x16, #5\n    svc #0x80\n    b.cs .Lcf_done\n    mov x9, x0\n.Lcf_rd:\n    mov x0, x9\n    mov x1, sp\n    mov x2, #4096\n    mov x16, #3\n    svc #0x80\n    b.cs .Lcf_cl\n    cbz x0, .Lcf_cl\n    mov x2, x0\n    mov x0, #1\n    mov x1, sp\n    mov x16, #4\n    svc #0x80\n    b .Lcf_rd\n.Lcf_cl:\n    mov x0, x9\n    mov x16, #6\n    svc #0x80\n.Lcf_done:\n    add sp, sp, #4096\n    ldp x29, x30, [sp], #16\n    ret\n"
cg_wr_1:        .asciz "    mov x0, #1\n    adrp x1, dit_str_"
cg_wr_2:        .asciz "@PAGE\n    add x1, x1, dit_str_"
cg_wr_3:        .asciz "@PAGEOFF\n    mov x2, #"
cg_wr_4:        .asciz "\n    mov x16, #4\n    svc #0x80\n    mov w0, #0\n"
cg_cbz_else:    .asciz "    cbz w0, .Lelse_"
cg_b_end:       .asciz "    b .Lend_"
cg_lbl_else:    .asciz "\n.Lelse_"
cg_lbl_end:     .asciz ".Lend_"
cg_colon_nl:    .asciz ":\n"
cg_op_add:      .asciz "    add w0, w9, w10\n"
cg_op_sub:      .asciz "    sub w0, w9, w10\n"
cg_op_mul:      .asciz "    mul w0, w9, w10\n"
cg_op_div:      .asciz "    sdiv w0, w9, w10\n"
cg_op_eq:       .asciz "    cmp w9, w10\n    cset w0, eq\n"
cg_op_ne:       .asciz "    cmp w9, w10\n    cset w0, ne\n"
cg_op_lt:       .asciz "    cmp w9, w10\n    cset w0, lt\n"
cg_op_gt:       .asciz "    cmp w9, w10\n    cset w0, gt\n"
cg_op_cadd:     .asciz "    adds w0, w9, w10\n    cset w1, vc\n"
cg_op_csub:     .asciz "    subs w0, w9, w10\n    cset w1, vc\n"
cg_op_cmul:     .asciz "    smull x0, w9, w10\n    sxtw x2, w0\n    cmp x0, x2\n    cset w1, eq\n"
cg_op_cdiv1:    .asciz "    cbz w10, .Lnone_"
cg_op_cdiv2:    .asciz "\n    mov w2, #0x80000000\n    cmp w9, w2\n    b.ne .Lok_"
cg_op_cdiv3:    .asciz "\n    cmn w10, #1\n    b.eq .Lnone_"
cg_op_cdiv4:    .asciz "\n.Lok_"
cg_op_cdiv5:    .asciz ":\n    sdiv w0, w9, w10\n    mov w1, #1\n    b .Lend_cd_"
cg_op_cdiv6:    .asciz "\n.Lnone_"
.section __TEXT,__cstring,cstring_literals
cg_op_cdiv7:    .asciz ":\n    mov w0, #0\n    mov w1, #0\n.Lend_cd_"

.section __TEXT,__const
.align 2
.section __TEXT,__cstring,cstring_literals
ll_header:      .asciz "; Generated by dit llvm 0.13.0-alpha\n@dit_mem = internal global ptr null\n@dit_cap = internal global i32 0\n@dit_hp = internal global i32 0\ndeclare i32 @getchar()\ndeclare i32 @putchar(i32)\ndeclare ptr @calloc(i64, i64)\ndeclare ptr @realloc(ptr, i64)\ndeclare void @exit(i32)\ndeclare void @llvm.trap()\ndeclare double @llvm.sqrt.f64(double)\ndeclare { i32, i1 } @llvm.sadd.with.overflow.i32(i32, i32)\ndeclare { i32, i1 } @llvm.ssub.with.overflow.i32(i32, i32)\ndeclare { i32, i1 } @llvm.smul.with.overflow.i32(i32, i32)\ndefine internal void @dit_ensure(i32 %need) {\nentry:\n  %neg = icmp slt i32 %need, 0\n  %big = icmp sgt i32 %need, 1073741824\n  %bad = or i1 %neg, %big\n  br i1 %bad, label %oob, label %chk\nchk:\n  %cap = load i32, ptr @dit_cap\n  %ok = icmp ule i32 %need, %cap\n  br i1 %ok, label %ret, label %grow_init\ngrow_init:\n  %z = icmp eq i32 %cap, 0\n  %base = select i1 %z, i32 65536, i32 %cap\n  br label %gloop\ngloop:\n  %nc = phi i32 [ %base, %grow_init ], [ %nc2, %gstep ]\n  %enough = icmp uge i32 %nc, %need\n  br i1 %enough, label %alloc, label %gstep\ngstep:\n  %nc_dbl = shl i32 %nc, 1\n  %over = icmp sgt i32 %nc_dbl, 1073741824\n  %ov_neg = icmp sle i32 %nc_dbl, 0\n  %clamp = or i1 %over, %ov_neg\n  %nc2 = select i1 %clamp, i32 1073741824, i32 %nc_dbl\n  br label %gloop\nalloc:\n  %nc64 = zext i32 %nc to i64\n  %old = load ptr, ptr @dit_mem\n  %isnull = icmp eq ptr %old, null\n  br i1 %isnull, label %do_calloc, label %do_realloc\ndo_calloc:\n  %p1 = call ptr @calloc(i64 %nc64, i64 4)\n  br label %chk_ptr\ndo_realloc:\n  %bytes = shl i64 %nc64, 2\n  %p2 = call ptr @realloc(ptr %old, i64 %bytes)\n  br label %chk_ptr\nchk_ptr:\n  %np = phi ptr [ %p1, %do_calloc ], [ %p2, %do_realloc ]\n  %fail = icmp eq ptr %np, null\n  br i1 %fail, label %oob, label %done\ndone:\n  store ptr %np, ptr @dit_mem\n  store i32 %nc, ptr @dit_cap\n  br label %ret\noob:\n  call void @exit(i32 2)\n  unreachable\nret:\n  ret void\n}\ndefine internal ptr @dit_ptr(i32 %idx) alwaysinline {\nentry:\n  %cap0 = load i32, ptr @dit_cap\n  %z = icmp eq i32 %cap0, 0\n  br i1 %z, label %init, label %chk\ninit:\n  call void @dit_ensure(i32 65536)\n  br label %chk\nchk:\n  %cap = load i32, ptr @dit_cap\n  %oob = icmp uge i32 %idx, %cap\n  br i1 %oob, label %trap, label %ok\ntrap:\n  call void @exit(i32 2)\n  unreachable\nok:\n  %m = load ptr, ptr @dit_mem\n  %p = getelementptr i32, ptr %m, i32 %idx\n  ret ptr %p\n}\ndefine internal i32 @dit_alloc(i32 %n) {\nentry:\n  %neg = icmp slt i32 %n, 0\n  br i1 %neg, label %trap, label %ok\ntrap:\n  call void @exit(i32 2)\n  unreachable\nok:\n  %hp = load i32, ptr @dit_hp\n  %hp64 = zext i32 %hp to i64\n  %n64 = zext i32 %n to i64\n  %need64 = add i64 %hp64, %n64\n  %big = icmp ugt i64 %need64, 1073741824\n  br i1 %big, label %trap, label %grow\ngrow:\n  %need = trunc i64 %need64 to i32\n  call void @dit_ensure(i32 %need)\n  store i32 %need, ptr @dit_hp\n  ret i32 %hp\n}\ndefine internal void @dit_dgrow(i32 %v, i32 %cap, i32 %len, i32 %ptr) noinline cold {\nentry:\n  %zcap = icmp eq i32 %cap, 0\n  %bcap = select i1 %zcap, i32 1, i32 %cap\n  %ncap = shl i32 %bcap, 1\n  %hp = load i32, ptr @dit_hp\n  %end = add i32 %ptr, %cap\n  %attail = icmp eq i32 %end, %hp\n  br i1 %attail, label %tail, label %realloc_copy\ntail:\n  %nhp_t = add i32 %ptr, %ncap\n  call void @dit_ensure(i32 %nhp_t)\n  store i32 %nhp_t, ptr @dit_hp\n  %pc_t = call ptr @dit_ptr(i32 %v)\n  store i32 %ncap, ptr %pc_t\n  ret void\nrealloc_copy:\n  %nptr = call i32 @dit_alloc(i32 %ncap)\n  br label %loop\nloop:\n  %i = phi i32 [ 0, %realloc_copy ], [ %i1, %copy ]\n  %done = icmp uge i32 %i, %len\n  br i1 %done, label %gdone, label %copy\ncopy:\n  %si = add i32 %ptr, %i\n  %sp = call ptr @dit_ptr(i32 %si)\n  %el = load i32, ptr %sp\n  %di = add i32 %nptr, %i\n  %dp = call ptr @dit_ptr(i32 %di)\n  store i32 %el, ptr %dp\n  %i1 = add i32 %i, 1\n  br label %loop\ngdone:\n  %pc2 = call ptr @dit_ptr(i32 %v)\n  store i32 %ncap, ptr %pc2\n  %pi = add i32 %v, 2\n  %pp2 = call ptr @dit_ptr(i32 %pi)\n  store i32 %nptr, ptr %pp2\n  ret void\n}\ndefine internal void @dit_dpush(i32 %v, i32 %val) alwaysinline {\nentry:\n  %pc = call ptr @dit_ptr(i32 %v)\n  %cap = load i32, ptr %pc\n  %li = add i32 %v, 1\n  %pl = call ptr @dit_ptr(i32 %li)\n  %len = load i32, ptr %pl\n  %pi = add i32 %v, 2\n  %pp = call ptr @dit_ptr(i32 %pi)\n  %ptr = load i32, ptr %pp\n  %full = icmp uge i32 %len, %cap\n  br i1 %full, label %grow, label %store\ngrow:\n  call void @dit_dgrow(i32 %v, i32 %cap, i32 %len, i32 %ptr)\n  %pp2 = call ptr @dit_ptr(i32 %pi)\n  %nptr = load i32, ptr %pp2\n  br label %store\nstore:\n  %ap = phi i32 [ %ptr, %entry ], [ %nptr, %grow ]\n  %wi = add i32 %ap, %len\n  %wp = call ptr @dit_ptr(i32 %wi)\n  store i32 %val, ptr %wp\n  %len1 = add i32 %len, 1\n  %pl2 = call ptr @dit_ptr(i32 %li)\n  store i32 %len1, ptr %pl2\n  ret void\n}\ndefine internal i32 @dit_muldiv64(i32 %a, i32 %b, i32 %c) {\n  %z = icmp eq i32 %c, 0\n  br i1 %z, label %trap, label %ok\ntrap:\n  call void @exit(i32 2)\n  unreachable\nok:\n  %la = sext i32 %a to i64\n  %lb = sext i32 %b to i64\n  %lc = sext i32 %c to i64\n  %p = mul i64 %la, %lb\n  %q = sdiv i64 %p, %lc\n  %r = trunc i64 %q to i32\n  ret i32 %r\n}\ndefine internal i32 @dit_f64_op(i32 %op, i32 %a, i32 %b, i32 %dst) {\nentry:\n  %c0 = load i32, ptr @dit_cap\n  %z0 = icmp eq i32 %c0, 0\n  br i1 %z0, label %init, label %go\ninit:\n  call void @dit_ensure(i32 65536)\n  br label %go\ngo:\n  %is0 = icmp eq i32 %op, 0\n  br i1 %is0, label %op0, label %op1_chk\nop0:\n  %pd0 = call ptr @dit_ptr(i32 %dst)\n  %d1_0 = add i32 %dst, 1\n  %pd0b = call ptr @dit_ptr(i32 %d1_0)\n  %fv0 = sitofp i32 %a to double\n  store double %fv0, ptr %pd0, align 4\n  ret i32 0\nop1_chk:\n  %pa = call ptr @dit_ptr(i32 %a)\n  %a1 = add i32 %a, 1\n  %pab = call ptr @dit_ptr(i32 %a1)\n  %d0 = load double, ptr %pa, align 4\n  %is1 = icmp eq i32 %op, 1\n  br i1 %is1, label %op1, label %op6_chk\nop1:\n  %iv = fptosi double %d0 to i32\n  ret i32 %iv\nop6_chk:\n  %is6 = icmp eq i32 %op, 6\n  br i1 %is6, label %op6, label %bin\nop6:\n  %pd6 = call ptr @dit_ptr(i32 %dst)\n  %d1_6 = add i32 %dst, 1\n  %pd6b = call ptr @dit_ptr(i32 %d1_6)\n  %sq = call double @llvm.sqrt.f64(double %d0)\n  store double %sq, ptr %pd6, align 4\n  ret i32 0\nbin:\n  %pb = call ptr @dit_ptr(i32 %b)\n  %b1 = add i32 %b, 1\n  %pbb = call ptr @dit_ptr(i32 %b1)\n  %d1 = load double, ptr %pb, align 4\n  %is7 = icmp eq i32 %op, 7\n  br i1 %is7, label %op7, label %arith\nop7:\n  %lt = fcmp olt double %d0, %d1\n  %lti = zext i1 %lt to i32\n  ret i32 %lti\narith:\n  %pd = call ptr @dit_ptr(i32 %dst)\n  %d1_d = add i32 %dst, 1\n  %pdb = call ptr @dit_ptr(i32 %d1_d)\n  %is2 = icmp eq i32 %op, 2\n  br i1 %is2, label %op2, label %op3_chk\nop2:\n  %r2 = fadd double %d0, %d1\n  store double %r2, ptr %pd, align 4\n  ret i32 0\nop3_chk:\n  %is3 = icmp eq i32 %op, 3\n  br i1 %is3, label %op3, label %op4_chk\nop3:\n  %r3 = fsub double %d0, %d1\n  store double %r3, ptr %pd, align 4\n  ret i32 0\nop4_chk:\n  %is4 = icmp eq i32 %op, 4\n  br i1 %is4, label %op4, label %op5_chk\nop4:\n  %r4 = fmul double %d0, %d1\n  store double %r4, ptr %pd, align 4\n  ret i32 0\nop5_chk:\n  %is5 = icmp eq i32 %op, 5\n  br i1 %is5, label %op5, label %bad\nop5:\n  %r5 = fdiv double %d0, %d1\n  store double %r5, ptr %pd, align 4\n  ret i32 0\nbad:\n  call void @exit(i32 2)\n  unreachable\n}\ndefine internal i32 @dit_u8_op(i32 %op, i32 %base, i32 %off, i32 %val) {\nentry:\n  %neg = icmp slt i32 %off, 0\n  br i1 %neg, label %trap, label %chk_init\nchk_init:\n  %c0 = load i32, ptr @dit_cap\n  %z0 = icmp eq i32 %c0, 0\n  br i1 %z0, label %init, label %chk\ninit:\n  call void @dit_ensure(i32 65536)\n  br label %chk\nchk:\n  %cap = load i32, ptr @dit_cap\n  %cap64 = zext i32 %cap to i64\n  %capb = shl i64 %cap64, 2\n  %base64 = zext i32 %base to i64\n  %off64 = zext i32 %off to i64\n  %b4 = shl i64 %base64, 2\n  %idx = add i64 %b4, %off64\n  %oob = icmp uge i64 %idx, %capb\n  br i1 %oob, label %trap, label %ok\ntrap:\n  call void @exit(i32 2)\n  unreachable\nok:\n  %m = load ptr, ptr @dit_mem\n  %p = getelementptr i8, ptr %m, i64 %idx\n  %isst = icmp eq i32 %op, 0\n  br i1 %isst, label %st, label %ld\nst:\n  %vb = trunc i32 %val to i8\n  store i8 %vb, ptr %p\n  ret i32 0\nld:\n  %rv = load i8, ptr %p\n  %ri = zext i8 %rv to i32\n  ret i32 %ri\n}\n"
ll_getchar:     .asciz " = call i32 @getchar()\n"
ll_putchar:     .asciz "  call i32 @putchar(i32 "
ll_main_fn:     .asciz "\ndefine i32 @main() {\n  call i32 @dit_f0(i32 0, i32 0, i32 0, i32 0)\n  ret i32 0\n}\n"
ll_bb_entry:    .asciz "entry"
ll_we_name:     .asciz "Lwe_"
ll_lok_name:    .asciz "Lok_"
ll_phi_pct:     .asciz ", %"
ll_call_dpush_1: .asciz "  call void @dit_dpush(i32 "
ll_call_kd:     .asciz " = call i32 @dit_muldiv64(i32 "
ll_call_f64:    .asciz " = call i32 @dit_f64_op(i32 "
ll_call_u8:     .asciz " = call i32 @dit_u8_op(i32 "
ll_sadd_ov:     .asciz " = call { i32, i1 } @llvm.sadd.with.overflow.i32(i32 "
ll_ssub_ov:     .asciz " = call { i32, i1 } @llvm.ssub.with.overflow.i32(i32 "
ll_smul_ov:     .asciz " = call { i32, i1 } @llvm.smul.with.overflow.i32(i32 "
ll_ext0:        .asciz " = extractvalue { i32, i1 } %t"
ll_ext0_end:    .asciz ", 0\n"
ll_ext1:        .asciz " = extractvalue { i32, i1 } %t"
ll_ext1_end:    .asciz ", 1\n"
ll_eq0:         .asciz " = icmp eq i32 "
ll_tbr_2:       .asciz ", label %Ltrap_"
ll_tbr_3:       .asciz ", label %Lok_"
ll_trap_lbl:    .asciz "Ltrap_"
ll_trap_body:   .asciz ":\n  tail call void @llvm.trap()\n  unreachable\nLok_"
ll_ld_hp:       .asciz " = load i32, ptr @dit_hp\n"
ll_st_hp_1:     .asciz "  store i32 "
ll_st_hp_2:     .asciz ", ptr @dit_hp\n"
ll_gep:         .asciz " = call ptr @dit_ptr(i32 "
ll_call_alloc:  .asciz " = call i32 @dit_alloc(i32 "
ll_call_ens:    .asciz "  call void @dit_ensure(i32 "
ll_ld_ptr:      .asciz " = load i32, ptr %t"
ll_st_ptr:      .asciz ", ptr %t"
ll_fn_1:        .asciz "\ndefine i32 @dit_f"
ll_fn_2:        .asciz "(i32 %p0, i32 %p1, i32 %p2, i32 %p3) {\nentry:\n"
ll_ret:         .asciz "  ret i32 "
ll_fn_end:      .asciz "\n}\n"
ll_tmp_pfx:     .asciz "  %t"
ll_lit_add:     .asciz " = add i32 0, "
ll_add:         .asciz " = add i32 "
ll_sub:         .asciz " = sub i32 "
ll_mul:         .asciz " = mul i32 "
ll_sdiv:        .asciz " = sdiv i32 "
ll_eq:          .asciz " = icmp eq i32 "
ll_ne:          .asciz " = icmp ne i32 "
ll_lt:          .asciz " = icmp slt i32 "
ll_gt:          .asciz " = icmp sgt i32 "
ll_zext:        .asciz " = zext i1 %t"
ll_zext_end:    .asciz " to i32\n"
ll_call_1:      .asciz " = call i32 @dit_f"
ll_call_2:      .asciz "(i32 "
ll_call_3:      .asciz ", i32 "
ll_call_4:      .asciz ")\n"
ll_ne0:         .asciz " = icmp ne i32 "
ll_ne0_end:     .asciz ", 0\n"
ll_br_1:        .asciz "  br i1 %t"
ll_br_2:        .asciz ", label %Lthen_"
ll_br_3:        .asciz ", label %Lelse_"
ll_l_then:      .asciz "Lthen_"
ll_l_else:      .asciz "Lelse_"
ll_l_end:       .asciz "Lend_"
ll_br_end:      .asciz "  br label %Lend_"
ll_phi_1:       .asciz " = phi i32 [ "
ll_phi_2:       .asciz ", %Lthen_"
ll_phi_3:       .asciz " ], [ "
ll_phi_4:       .asciz ", %Lelse_"
ll_phi_5:       .asciz " ]\n"
ll_allocas:     .asciz "  %s0 = alloca i32\n  store i32 %p0, ptr %s0\n  %s1 = alloca i32\n  store i32 %p1, ptr %s1\n  %s2 = alloca i32\n  store i32 %p2, ptr %s2\n  %s3 = alloca i32\n  store i32 %p3, ptr %s3\n  %s4 = alloca i32\n  %s5 = alloca i32\n  %s6 = alloca i32\n  %s7 = alloca i32\n"
ll_load_s:      .asciz " = load i32, ptr %s"
ll_store_1:     .asciz "  store i32 "
ll_store_2:     .asciz ", ptr %s"
ll_br_wc:       .asciz "  br label %Lwc_"
ll_wc_lbl:      .asciz "\nLwc_"
ll_wbr_2:       .asciz ", label %Lwb_"
ll_wbr_3:       .asciz ", label %Lwe_"
ll_wb_lbl:      .asciz "Lwb_"
ll_we_lbl:      .asciz "\nLwe_"

.section __TEXT,__const
.align 2
msg_version:    .ascii "dit 0.13.0-alpha (arm64-apple-darwin)\n"
.equ msg_version_len, . - msg_version

msg_usage:      .ascii "dit v0.6 — AI-Native Compact Language (ARM64 Assembly Bootstrap)\nusage:\n  dit check   [--json] [file.dt]\n  dit map     [file.dt]\n  dit show    <id> [file.dt]\n  dit compact [file.dt]\n  dit expand  [file.dtu]\n  dit render  [file.dt] [file.dt.map]\n  dit pack    [--map out.dt.map] [file.rs]\n  dit compile [file.dt]\n  dit test    [file.dt]\n  dit guide\n  dit version\n  dit help\n"
.equ msg_usage_len, . - msg_usage

msg_guide:      .ascii "Dit v0.6 AI Guide:\n  fn:    f<id> <ptypes>><ret>[@eff] <expr>\n  ultra: <arity>[?|!|b]<expr> (e.g. 2?+?01 = f0 ii>?i +?01, 2~<0110 = max)\n  type:  i=i32 I=i64 u=u32 U=u64 b=bool s=String v=() ?T=Option !T=Result\n  eff:   @i=stdio @f=fs @n=net @t=clock @m=state (omit=pure)\n  expr:  0..9=slot #<n>=int +?-?*?/?=checked +-*/=arith =!<>=cmp ~=if c<id>=call\n  test:  t<id> <fn> <a0> <a1> <exp|none>\n  cmds:  check [--json] | map | show | compact | expand | render | pack | compile | test\n"
.equ msg_guide_len, . - msg_guide

msg_err_open:   .ascii "dit: cannot open file\n"
.equ msg_err_open_len, . - msg_err_open

msg_err_syntax: .ascii "dit: syntax error\n"
.equ msg_err_syntax_len, . - msg_err_syntax

// ============================================================
// BSS buffers
// ============================================================
.section __DATA,__bss
.align 4
in_buf:         .space IN_CAP
exp_buf:        .space IN_CAP
mod_buf:        .space MAP_CAP
map_buf:        .space MAP_CAP
out_buf:        .space OUT_CAP
param_names:    .space 640
tmp_ident:      .space 64
cur_ptypes:     .space 16
fn_exists:      .space 64               // up to 64 functions (f0..f63)
fn_arity:       .space 64               // arity (0..4) per function
fn_body_ptr:    .space 512              // 64 * 8 bytes
err_in_start:   .space 8
err_has_io:     .space 1
err_has_fs:     .space 1
err_has_time:   .space 1
err_has_net:    .space 1
has_main_flag:  .space 1
need_pi_flag:   .space 1
need_cat_flag:  .space 1
need_wr_flag:   .space 1
need_in_flag:   .space 1
need_arg_flag:  .space 1
need_mem_flag:  .space 1
need_net_flag:  .space 1
need_http_flag: .space 1
need_sock_flag: .space 1
lib_mode_flag:  .space 1
slot_moved:     .space 16
.align 2
ll_last_lit:    .space 4
ll_emit_main:   .space 1
                .balign 8
ll_cur_bb:      .space 32
imp_changed:    .space 1
.align 3
imp_seen_cnt:   .space 8
imp_mod_off:    .space 4
.align 4
str_pool_ptr:   .space 8
str_pool:       .space 65536
