//! The -A Foundation runtime layer: the assembly helpers behind the Foundation
//! intrinsics (`@sin`, `@sqrt`, string building, file I/O, clocks, environment,
//! sockets).
//!
//! Everything here follows the same rules as [`crate::runtime`]: System V AMD64
//! calling convention, 16-byte stack alignment at every `call`, `r15` reserved
//! for the output buffer, and no state beyond the globals declared in `.bss`.
//! The layer is written by hand in assembly because a Foundation program must
//! link against nothing but libc, libm and pthread — the same external surface
//! as the Core language, plus libm for the mathematical intrinsics.
//!
//! Strings returned by these helpers are ordinary `__a_alloc` blocks, so they
//! are reclaimed by `@free` and by the shutdown sweep like any other allocation.

/// Assembly helpers for the Foundation intrinsics.
pub const FOUNDATION_HELPERS: &str = r#"
# ================================================================ Foundation
# Math intrinsics: the first argument is in xmm0 (doubles), the second in xmm1;
# the result is returned in xmm0 unless noted. libm does the work.
__a_math_sin:
    jmp sin
__a_math_cos:
    jmp cos
__a_math_tan:
    jmp tan
__a_math_asin:
    jmp asin
__a_math_acos:
    jmp acos
__a_math_atan:
    jmp atan
__a_math_sqrt:
    sqrtsd xmm0, xmm0
    ret
__a_math_cbrt:
    jmp cbrt
__a_math_exp:
    jmp exp
__a_math_log:
    jmp log
__a_math_log2:
    jmp log2
__a_math_log10:
    jmp log10
__a_math_floor:
    jmp floor
__a_math_ceil:
    jmp ceil
__a_math_round:
    jmp round
__a_math_trunc:
    jmp trunc
__a_math_fabs:
    movq rax, xmm0
    mov rcx, 0x7fffffffffffffff
    and rax, rcx
    movq xmm0, rax
    ret
# Two-argument libm calls: (xmm0 = a, xmm1 = b).
__a_math_pow:
    jmp pow
__a_math_atan2:
    jmp atan2
__a_math_fmod:
    jmp fmod
__a_math_hypot:
    jmp hypot

# __a_to_double(int) -> double
__a_to_double:
    cvtsi2sd xmm0, rdi
    ret

# __a_to_int(double) -> int (truncating, saturating like a C cast)
__a_to_int:
    cvttsd2si rax, xmm0
    ret

# ------------------------------------------------------------- string helpers
# __a_str_from_bytes(ptr, len) -> new string (allocated, NUL terminated)
__a_str_from_bytes:
    push rbp
    mov rbp, rsp
    sub rsp, 48
    test rdi, rdi
    je .Lsfb_empty
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    lea rdi, [rsi + 2]
    call __a_alloc
    mov QWORD PTR [rbp - 24], rax
    mov rdi, rax
    mov rsi, QWORD PTR [rbp - 8]
    mov rdx, QWORD PTR [rbp - 16]
    call memcpy
    mov rax, QWORD PTR [rbp - 24]
    mov rcx, QWORD PTR [rbp - 16]
    mov BYTE PTR [rax + rcx], 0
    leave
    ret
.Lsfb_empty:
    mov edi, 2
    call __a_alloc
    mov BYTE PTR [rax], 0
    leave
    ret

# __a_str_byte(s, index) -> int byte value, or -1 past the end
__a_str_byte:
    test rdi, rdi
    je .Lsby_end
    test rsi, rsi
    js .Lsby_end
    xor eax, eax
.Lsby_loop:
    cmp rax, rsi
    je .Lsby_load
    cmp BYTE PTR [rdi + rax], 0
    je .Lsby_end
    inc rax
    jmp .Lsby_loop
.Lsby_load:
    movzx eax, BYTE PTR [rdi + rsi]
    test eax, eax
    je .Lsby_end
    ret
.Lsby_end:
    mov rax, -1
    ret

# __a_str_slice(s, start, len) -> new string, clamped to the source
__a_str_slice:
    push rbp
    mov rbp, rsp
    sub rsp, 48
    test rdi, rdi
    je .Lssl_empty
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov QWORD PTR [rbp - 24], rdx
    call strlen
    mov rcx, QWORD PTR [rbp - 16]
    test rcx, rcx
    jns .Lssl_start_ok
    xor ecx, ecx
.Lssl_start_ok:
    cmp rcx, rax
    jbe .Lssl_len
    mov rcx, rax
.Lssl_len:
    mov rdx, rax
    sub rdx, rcx
    mov r8, QWORD PTR [rbp - 24]
    test r8, r8
    jns .Lssl_len_ok
    xor r8d, r8d
.Lssl_len_ok:
    cmp r8, rdx
    jbe .Lssl_slice
    mov r8, rdx
.Lssl_slice:
    mov rdi, QWORD PTR [rbp - 8]
    add rdi, rcx
    mov rsi, r8
    call __a_str_from_bytes
    leave
    ret
.Lssl_empty:
    mov edi, 2
    call __a_alloc
    mov BYTE PTR [rax], 0
    leave
    ret

# __a_str_len_or_zero(s) -> strlen, treating null as 0
__a_str_len_or_zero:
    test rdi, rdi
    je .Lslz_zero
    jmp strlen
.Lslz_zero:
    xor eax, eax
    ret

# __a_str_concat(a, b) -> new string
__a_str_concat:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    call __a_str_len_or_zero
    mov QWORD PTR [rbp - 24], rax
    mov rdi, QWORD PTR [rbp - 16]
    call __a_str_len_or_zero
    mov QWORD PTR [rbp - 32], rax
    add rax, QWORD PTR [rbp - 24]
    lea rdi, [rax + 2]
    call __a_alloc
    mov QWORD PTR [rbp - 40], rax
    mov rdi, rax
    mov rsi, QWORD PTR [rbp - 8]
    mov rdx, QWORD PTR [rbp - 24]
    test rdx, rdx
    je .Lsc_second
    call memcpy
.Lsc_second:
    mov rdi, QWORD PTR [rbp - 40]
    add rdi, QWORD PTR [rbp - 24]
    mov rsi, QWORD PTR [rbp - 16]
    mov rdx, QWORD PTR [rbp - 32]
    test rdx, rdx
    je .Lsc_terminate
    call memcpy
.Lsc_terminate:
    mov rax, QWORD PTR [rbp - 40]
    mov rcx, QWORD PTR [rbp - 24]
    add rcx, QWORD PTR [rbp - 32]
    mov BYTE PTR [rax + rcx], 0
    leave
    ret

# __a_str_find(haystack, needle) -> 0-based index or -1
__a_str_find:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    test rdi, rdi
    je .Lfnd_miss
    test rsi, rsi
    je .Lfnd_miss
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    call strstr
    test rax, rax
    je .Lfnd_miss
    sub rax, QWORD PTR [rbp - 8]
    leave
    ret
.Lfnd_miss:
    mov rax, -1
    leave
    ret

# __a_str_from_int(int) -> new string
__a_str_from_int:
    push rbp
    mov rbp, rsp
    sub rsp, 48
    mov rcx, rdi
    lea rdi, [rbp - 40]
    mov esi, 32
    lea rdx, [rip + .La_fmt_i]
    xor eax, eax
    call snprintf
    movsxd rsi, eax
    lea rdi, [rbp - 40]
    call __a_str_from_bytes
    leave
    ret

# __a_str_from_double(double) -> new string
__a_str_from_double:
    push rbp
    mov rbp, rsp
    sub rsp, 48
    lea rdi, [rbp - 40]
    mov esi, 32
    lea rdx, [rip + .La_fmt_d]
    mov eax, 1
    call snprintf
    movsxd rsi, eax
    lea rdi, [rbp - 40]
    call __a_str_from_bytes
    leave
    ret

# __a_str_hash(s) -> 64-bit FNV-1a, used by map/set keys
__a_str_hash:
    test rdi, rdi
    je .Lhash_zero
    mov rax, 0xcbf29ce484222325
    mov rcx, 0x100000001b3
.Lhash_loop:
    movzx rdx, BYTE PTR [rdi]
    test dl, dl
    je .Lhash_done
    xor rax, rdx
    imul rax, rcx
    inc rdi
    jmp .Lhash_loop
.Lhash_done:
    ret
.Lhash_zero:
    xor eax, eax
    ret

# --------------------------------------------------------------- file helpers
# __a_file_read(path) -> contents, or "" when the file cannot be opened
__a_file_read:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    test rdi, rdi
    je .Lfrd_empty
    lea rsi, [rip + .La_mode_rb]
    call fopen
    test rax, rax
    je .Lfrd_empty
    mov QWORD PTR [rbp - 8], rax
    # Size probe: fseek to the end, ftell, rewind.
    mov rdi, rax
    xor esi, esi
    mov edx, 2
    call fseek
    mov rdi, QWORD PTR [rbp - 8]
    call ftell
    test rax, rax
    js .Lfrd_close_empty
    mov QWORD PTR [rbp - 16], rax
    mov rdi, QWORD PTR [rbp - 8]
    xor esi, esi
    xor edx, edx
    call fseek
    mov rdi, QWORD PTR [rbp - 16]
    add rdi, 2
    call __a_alloc
    mov QWORD PTR [rbp - 24], rax
    mov rdi, rax
    mov esi, 1
    mov rdx, QWORD PTR [rbp - 16]
    mov rcx, QWORD PTR [rbp - 8]
    call fread
    mov rdi, QWORD PTR [rbp - 8]
    call fclose
    mov rax, QWORD PTR [rbp - 24]
    mov rcx, QWORD PTR [rbp - 16]
    mov BYTE PTR [rax + rcx], 0
    leave
    ret
.Lfrd_close_empty:
    mov rdi, QWORD PTR [rbp - 8]
    call fclose
.Lfrd_empty:
    mov edi, 2
    call __a_alloc
    mov BYTE PTR [rax], 0
    leave
    ret

# __a_file_write(path, text) -> bool
__a_file_write:
    mov edx, 0
    jmp __a_file_write_mode

# __a_file_append(path, text) -> bool
__a_file_append:
    mov edx, 1

# __a_file_write_mode(path, text, append?)
__a_file_write_mode:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    test rdi, rdi
    je .Lfwr_fail
    test rsi, rsi
    je .Lfwr_fail
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov QWORD PTR [rbp - 24], rdx
    lea rsi, [rip + .La_mode_wb]
    cmp rdx, 0
    je .Lfwr_open
    lea rsi, [rip + .La_mode_ab]
.Lfwr_open:
    mov rdi, QWORD PTR [rbp - 8]
    call fopen
    test rax, rax
    je .Lfwr_fail
    mov QWORD PTR [rbp - 32], rax
    mov rdi, QWORD PTR [rbp - 16]
    call strlen
    mov QWORD PTR [rbp - 40], rax
    mov rdi, QWORD PTR [rbp - 16]
    mov esi, 1
    mov rdx, rax
    mov rcx, QWORD PTR [rbp - 32]
    call fwrite
    mov rdi, QWORD PTR [rbp - 32]
    call fclose
    mov rax, 1
    leave
    ret
.Lfwr_fail:
    xor eax, eax
    leave
    ret

# __a_file_write_bytes(path, pointer, length) -> bool
__a_file_write_bytes:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    test rdi, rdi
    je .Lfwb_fail
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov QWORD PTR [rbp - 24], rdx
    lea rsi, [rip + .La_mode_wb]
    call fopen
    test rax, rax
    je .Lfwb_fail
    mov QWORD PTR [rbp - 32], rax
    mov rdi, QWORD PTR [rbp - 16]
    mov esi, 1
    mov rdx, QWORD PTR [rbp - 24]
    mov rcx, QWORD PTR [rbp - 32]
    call fwrite
    mov rdi, QWORD PTR [rbp - 32]
    call fclose
    mov rax, 1
    leave
    ret
.Lfwb_fail:
    xor eax, eax
    leave
    ret

# __a_file_read_bytes(path, pointer, maxlen) -> bytes read, or -1
__a_file_read_bytes:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    test rdi, rdi
    je .Lfrb_fail
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov QWORD PTR [rbp - 24], rdx
    lea rsi, [rip + .La_mode_rb]
    call fopen
    test rax, rax
    je .Lfrb_fail
    mov QWORD PTR [rbp - 32], rax
    mov rdi, QWORD PTR [rbp - 16]
    mov esi, 1
    mov rdx, QWORD PTR [rbp - 24]
    mov rcx, QWORD PTR [rbp - 32]
    call fread
    mov QWORD PTR [rbp - 40], rax
    mov rdi, QWORD PTR [rbp - 32]
    call fclose
    mov rax, QWORD PTR [rbp - 40]
    leave
    ret
.Lfrb_fail:
    mov rax, -1
    leave
    ret

# __a_file_exists(path) -> bool
__a_file_exists:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    test rdi, rdi
    je .Lfe_no
    xor esi, esi
    call access
    test eax, eax
    jne .Lfe_no
    mov rax, 1
    leave
    ret
.Lfe_no:
    xor eax, eax
    leave
    ret

# __a_file_size(path) -> bytes, or -1
__a_file_size:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    test rdi, rdi
    je .Lfs_neg
    lea rsi, [rip + .La_mode_rb]
    call fopen
    test rax, rax
    je .Lfs_neg
    mov QWORD PTR [rbp - 8], rax
    mov rdi, rax
    xor esi, esi
    mov edx, 2
    call fseek
    mov rdi, QWORD PTR [rbp - 8]
    call ftell
    movsxd rax, eax
    mov QWORD PTR [rbp - 16], rax
    mov rdi, QWORD PTR [rbp - 8]
    call fclose
    mov rax, QWORD PTR [rbp - 16]
    leave
    ret
.Lfs_neg:
    mov rax, -1
    leave
    ret

# __a_file_delete(path) -> bool
__a_file_delete:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    test rdi, rdi
    je .Lfd_no
    call remove
    test eax, eax
    jne .Lfd_no
    mov rax, 1
    leave
    ret
.Lfd_no:
    xor eax, eax
    leave
    ret

# __a_file_rename(from, to) -> bool
__a_file_rename:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    test rdi, rdi
    je .Lfrn_no
    test rsi, rsi
    je .Lfrn_no
    call rename
    test eax, eax
    jne .Lfrn_no
    mov rax, 1
    leave
    ret
.Lfrn_no:
    xor eax, eax
    leave
    ret

# __a_dir_make(path) -> bool (success, or already a directory)
__a_dir_make:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    test rdi, rdi
    je .Ldm_no
    mov QWORD PTR [rbp - 8], rdi
    mov esi, 493
    call mkdir
    test eax, eax
    je .Ldm_yes
    mov rdi, QWORD PTR [rbp - 8]
    mov esi, 2
    call access
    test eax, eax
    jne .Ldm_no
.Ldm_yes:
    mov rax, 1
    leave
    ret
.Ldm_no:
    xor eax, eax
    leave
    ret

# __a_dir_list(path) -> array of entry names (".", ".." excluded)
__a_dir_list:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    mov QWORD PTR [rbp - 8], rdi
    call __a_array_create
    mov QWORD PTR [rbp - 16], rax
    mov rdi, QWORD PTR [rbp - 8]
    test rdi, rdi
    je .Ldl_done
    call opendir
    test rax, rax
    je .Ldl_done
    mov QWORD PTR [rbp - 24], rax
.Ldl_loop:
    mov rdi, QWORD PTR [rbp - 24]
    call readdir
    test rax, rax
    je .Ldl_close
    mov QWORD PTR [rbp - 32], rax
    # struct dirent { d_ino; d_off; d_reclen; d_type; d_name[256]; } on x86-64
    lea rdi, [rax + 19]
    cmp BYTE PTR [rdi], 46
    jne .Ldl_add
    cmp BYTE PTR [rdi + 1], 0
    je .Ldl_loop
    cmp BYTE PTR [rdi + 1], 46
    jne .Ldl_add
    cmp BYTE PTR [rdi + 2], 0
    je .Ldl_loop
.Ldl_add:
    call strlen
    mov rsi, rax
    mov rdi, QWORD PTR [rbp - 32]
    add rdi, 19
    call __a_str_from_bytes
    mov rdx, rax
    mov rdi, QWORD PTR [rbp - 16]
    mov esi, 2
    call __a_array_append
    jmp .Ldl_loop
.Ldl_close:
    mov rdi, QWORD PTR [rbp - 24]
    call closedir
.Ldl_done:
    mov rax, QWORD PTR [rbp - 16]
    leave
    ret

# ---------------------------------------------------------------- clock helpers
# __a_time_ns() -> wall clock nanoseconds since the epoch
__a_time_ns:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov edi, 0
    lea rsi, [rbp - 16]
    call clock_gettime
    mov rax, QWORD PTR [rbp - 16]
    mov rcx, 1000000000
    imul rax, rcx
    add rax, QWORD PTR [rbp - 8]
    leave
    ret

# __a_mono_ns() -> monotonic nanoseconds
__a_mono_ns:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov edi, 1
    lea rsi, [rbp - 16]
    call clock_gettime
    mov rax, QWORD PTR [rbp - 16]
    mov rcx, 1000000000
    imul rax, rcx
    add rax, QWORD PTR [rbp - 8]
    leave
    ret

# __a_time_ms() -> wall clock milliseconds
__a_time_ms:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    call __a_time_ns
    xor edx, edx
    mov rcx, 1000000
    div rcx
    leave
    ret

# __a_sleep_ms(int)
__a_sleep_ms:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    test rdi, rdi
    jle .Lslp_done
    mov rax, rdi
    xor edx, edx
    mov rcx, 1000
    div rcx
    mov QWORD PTR [rbp - 16], rax
    mov rax, rdx
    mov rcx, 1000000
    imul rax, rcx
    mov QWORD PTR [rbp - 8], rax
    lea rdi, [rbp - 16]
    lea rsi, [rbp - 16]
    call nanosleep
.Lslp_done:
    leave
    ret

# ------------------------------------------------------------ system helpers
# __a_env(name) -> value or ""
__a_env:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    test rdi, rdi
    je .Lenv_empty
    call getenv
    test rax, rax
    je .Lenv_empty
    mov QWORD PTR [rbp - 8], rax
    mov rdi, rax
    call strlen
    mov rsi, rax
    mov rdi, QWORD PTR [rbp - 8]
    call __a_str_from_bytes
    leave
    ret
.Lenv_empty:
    mov edi, 2
    call __a_alloc
    mov BYTE PTR [rax], 0
    leave
    ret

# __a_cwd() -> current working directory
__a_cwd:
    push rbp
    mov rbp, rsp
    sub rsp, 4128
    lea rdi, [rbp - 4096]
    mov esi, 4096
    call getcwd
    test rax, rax
    je .Lcwd_empty
    lea rdi, [rbp - 4096]
    call strlen
    mov rsi, rax
    lea rdi, [rbp - 4096]
    call __a_str_from_bytes
    leave
    ret
.Lcwd_empty:
    mov edi, 2
    call __a_alloc
    mov BYTE PTR [rax], 0
    leave
    ret

# __a_pid() -> process id
__a_pid:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    call getpid
    movsxd rax, eax
    leave
    ret

# __a_cpu_count() -> online processors
__a_cpu_count:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov edi, 84
    call sysconf
    leave
    ret

# __a_shell_status(command) -> exit status of `/bin/sh -c command`
__a_shell_status:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    test rdi, rdi
    je .Lshz_none
    call system
    movsxd rax, eax
    leave
    ret
.Lshz_none:
    mov rax, -1
    leave
    ret

# __a_shell_read(command) -> stdout of `/bin/sh -c command` as a string
# ("" when the command cannot be run). A single trailing newline is dropped so
# `@shell_read("uname -s")` compares equal to "Linux".
__a_shell_read:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    test rdi, rdi
    je .Lshread_empty
    lea rsi, [rip + .Lshread_mode]
    call popen
    test rax, rax
    je .Lshread_empty
    mov QWORD PTR [rbp - 8], rax
    mov edi, 65537
    call __a_alloc
    mov QWORD PTR [rbp - 16], rax
    mov rdi, rax
    mov esi, 1
    mov edx, 65536
    mov rcx, QWORD PTR [rbp - 8]
    call fread
    mov QWORD PTR [rbp - 24], rax
    mov rcx, QWORD PTR [rbp - 16]
    mov BYTE PTR [rcx + rax], 0
    mov rdi, QWORD PTR [rbp - 8]
    call pclose
    mov rax, QWORD PTR [rbp - 24]
    mov rcx, QWORD PTR [rbp - 16]
    test rax, rax
    je .Lshread_build
    mov dl, BYTE PTR [rcx + rax - 1]
    cmp dl, 10
    jne .Lshread_build
    dec rax
    mov QWORD PTR [rbp - 24], rax
    mov BYTE PTR [rcx + rax], 0
.Lshread_build:
    mov rdi, QWORD PTR [rbp - 16]
    mov rsi, QWORD PTR [rbp - 24]
    call __a_str_from_bytes
    leave
    ret
.Lshread_empty:
    xor edi, edi
    xor esi, esi
    call __a_str_from_bytes
    leave
    ret

# ------------------------------------------------------- terminal and stdio
# __a_flush() - flush stdio so interactive programs see their own output.
__a_flush:
    xor edi, edi
    jmp fflush

# __a_is_tty() -> 1 when stdout is a terminal
__a_is_tty:
    mov edi, 1
    jmp isatty

# __a_stdin_poll(timeout_ms) -> 1 when a byte is waiting, 0 on timeout
__a_stdin_poll:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    push rdi
    xor edi, edi
    call fflush
    pop rdi
    mov DWORD PTR [rbp - 24], 0
    mov WORD PTR [rbp - 24], 0
    mov WORD PTR [rbp - 22], 1
    mov WORD PTR [rbp - 20], 0
    lea rsi, [rbp - 24]
    mov edx, edi
    mov edi, 1
    call poll
    cmp rax, 0
    jle .Lpoll_none
    movzx eax, WORD PTR [rbp - 20]
    test eax, 1
    je .Lpoll_none
    mov eax, 1
    leave
    ret
.Lpoll_none:
    xor eax, eax
    leave
    ret

# __a_stdin_read(max_bytes) -> string with up to max_bytes from stdin
__a_stdin_read:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    test edi, edi
    jle .Lsir_empty
    movsxd rax, edi
    mov QWORD PTR [rbp - 8], rax
    lea rdi, [rax + 8]
    call __a_alloc
    mov QWORD PTR [rbp - 16], rax
.Lsir_retry:
    xor edi, edi
    mov rsi, QWORD PTR [rbp - 16]
    mov rdx, QWORD PTR [rbp - 8]
    call read
    cmp rax, -4
    je .Lsir_retry
    test rax, rax
    jle .Lsir_empty
    mov rcx, QWORD PTR [rbp - 16]
    mov BYTE PTR [rcx + rax], 0
    mov rdi, QWORD PTR [rbp - 16]
    mov rsi, rax
    call __a_str_from_bytes
    leave
    ret
.Lsir_empty:
    xor edi, edi
    xor esi, esi
    call __a_str_from_bytes
    leave
    ret

# __a_term_raw() - put stdin into raw mode (saved state kept for restore)
__a_term_raw:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov rax, QWORD PTR [rip + __a_term_is_raw]
    test rax, rax
    jne .Ltr_done
    xor edi, edi
    lea rsi, [rip + __a_termios_saved]
    call tcgetattr
    test eax, eax
    js .Ltr_done
    lea rdi, [rip + __a_termios_raw]
    lea rsi, [rip + __a_termios_saved]
    mov edx, 60
    call memcpy
    lea rax, [rip + __a_termios_raw]
    mov ecx, DWORD PTR [rax]
    and ecx, 0xFFFFFAFF
    mov DWORD PTR [rax], ecx
    mov ecx, DWORD PTR [rax + 12]
    and ecx, 0xFFFF7FF4
    mov DWORD PTR [rax + 12], ecx
    mov BYTE PTR [rax + 22], 0
    mov BYTE PTR [rax + 23], 1
    xor edi, edi
    xor esi, esi
    lea rdx, [rip + __a_termios_raw]
    call tcsetattr
    mov QWORD PTR [rip + __a_term_is_raw], 1
.Ltr_done:
    leave
    ret

# __a_term_restore() - undo a previous __a_term_raw
__a_term_restore:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov rax, QWORD PTR [rip + __a_term_is_raw]
    test rax, rax
    je .Ltrr_done
    xor edi, edi
    xor esi, esi
    lea rdx, [rip + __a_termios_saved]
    call tcsetattr
    mov QWORD PTR [rip + __a_term_is_raw], 0
.Ltrr_done:
    leave
    ret

# __a_term_cols() / __a_term_rows() -> terminal size (0 when not a terminal)
__a_term_cols:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov QWORD PTR [rbp - 16], 0
    mov edi, 1
    mov esi, 0x5413
    lea rdx, [rbp - 16]
    call ioctl
    test eax, eax
    js .Ltc_zero
    movzx eax, WORD PTR [rbp - 14]
    leave
    ret
.Ltc_zero:
    xor eax, eax
    leave
    ret

__a_term_rows:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov QWORD PTR [rbp - 16], 0
    mov edi, 1
    mov esi, 0x5413
    lea rdx, [rbp - 16]
    call ioctl
    test eax, eax
    js .Ltr_zero
    movzx eax, WORD PTR [rbp - 16]
    leave
    ret
.Ltr_zero:
    xor eax, eax
    leave
    ret

# ------------------------------------------------------------ socket helpers
# getaddrinfo hints on the stack: 48 bytes, zeroed, AF_INET + SOCK_STREAM.
# __a_tcp_connect(host, port, timeout_ms) -> fd, or -1
__a_tcp_connect:
    push rbp
    mov rbp, rsp
    sub rsp, 192
    test rdi, rdi
    je .Ltc_fail
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov QWORD PTR [rbp - 24], rdx
    # hints at [rbp - 96], res at [rbp - 104], port text at [rbp - 136]
    lea rdi, [rbp - 96]
    xor esi, esi
    mov edx, 48
    call memset
    mov DWORD PTR [rbp - 96], 0
    mov DWORD PTR [rbp - 92], 2
    mov DWORD PTR [rbp - 88], 1
    lea rdi, [rbp - 136]
    mov esi, 24
    lea rdx, [rip + .La_fmt_i]
    mov rcx, QWORD PTR [rbp - 16]
    xor eax, eax
    call snprintf
    mov QWORD PTR [rbp - 104], 0
    mov rdi, QWORD PTR [rbp - 8]
    lea rsi, [rbp - 136]
    lea rdx, [rbp - 96]
    lea rcx, [rbp - 104]
    call getaddrinfo
    test eax, eax
    jne .Ltc_fail
    mov rax, QWORD PTR [rbp - 104]
    mov QWORD PTR [rbp - 32], rax
.Ltc_try:
    mov rax, QWORD PTR [rbp - 32]
    test rax, rax
    je .Ltc_fail
    mov edi, DWORD PTR [rax + 4]
    mov esi, DWORD PTR [rax + 8]
    mov edx, DWORD PTR [rax + 12]
    call socket
    test eax, eax
    js .Ltc_next
    movsxd rax, eax
    mov QWORD PTR [rbp - 40], rax
    # Optional I/O timeouts (SO_RCVTIMEO = 20, SO_SNDTIMEO = 21).
    cmp QWORD PTR [rbp - 24], 0
    jle .Ltc_connect
    mov rax, QWORD PTR [rbp - 24]
    xor edx, edx
    mov rcx, 1000
    div rcx
    test rax, rax
    jne .Ltc_tv
    mov rax, 1
.Ltc_tv:
    mov QWORD PTR [rbp - 56], rax
    mov QWORD PTR [rbp - 48], 0
    mov rdi, QWORD PTR [rbp - 40]
    mov esi, 1
    mov edx, 20
    lea rcx, [rbp - 56]
    mov r8d, 16
    call setsockopt
    mov rdi, QWORD PTR [rbp - 40]
    mov esi, 1
    mov edx, 21
    lea rcx, [rbp - 56]
    mov r8d, 16
    call setsockopt
.Ltc_connect:
    mov rax, QWORD PTR [rbp - 32]
    mov rdi, QWORD PTR [rbp - 40]
    mov rsi, QWORD PTR [rax + 24]
    mov edx, DWORD PTR [rax + 16]
    call connect
    test eax, eax
    je .Ltc_ok
    mov rdi, QWORD PTR [rbp - 40]
    call close
.Ltc_next:
    mov rax, QWORD PTR [rbp - 32]
    mov rax, QWORD PTR [rax + 40]
    mov QWORD PTR [rbp - 32], rax
    jmp .Ltc_try
.Ltc_ok:
    mov rax, QWORD PTR [rbp - 40]
    leave
    ret
.Ltc_fail:
    mov rax, -1
    leave
    ret

# __a_tcp_send(fd, text) -> bytes written, or -1
__a_tcp_send:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    test rdi, rdi
    js .Lts_fail
    test rsi, rsi
    je .Lts_zero
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov rdi, rsi
    call strlen
    test rax, rax
    je .Lts_zero
    mov rdx, rax
    mov rdi, QWORD PTR [rbp - 8]
    mov rsi, QWORD PTR [rbp - 16]
    call write
    movsxd rax, eax
    leave
    ret
.Lts_zero:
    xor eax, eax
    leave
    ret
.Lts_fail:
    mov rax, -1
    leave
    ret

# __a_tcp_recv(fd, maxlen) -> string ("" at end of stream or on error)
__a_tcp_recv:
    push rbp
    mov rbp, rsp
    sub rsp, 48
    test rdi, rdi
    js .Ltr_empty
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    test rsi, rsi
    jg .Ltr_size
    mov QWORD PTR [rbp - 16], 65536
.Ltr_size:
    mov rdi, QWORD PTR [rbp - 16]
    add rdi, 2
    call __a_alloc
    mov QWORD PTR [rbp - 24], rax
    mov rdi, QWORD PTR [rbp - 8]
    mov rsi, rax
    mov rdx, QWORD PTR [rbp - 16]
    call read
    test rax, rax
    jle .Ltr_empty
    mov QWORD PTR [rbp - 32], rax
    mov rcx, QWORD PTR [rbp - 24]
    mov BYTE PTR [rcx + rax], 0
    mov rdi, QWORD PTR [rbp - 24]
    mov rsi, QWORD PTR [rbp - 32]
    call __a_str_from_bytes
    leave
    ret
.Ltr_empty:
    mov edi, 2
    call __a_alloc
    mov BYTE PTR [rax], 0
    leave
    ret

# __a_tcp_close(fd)
__a_tcp_close:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    test rdi, rdi
    js .Ltcl_done
    call close
.Ltcl_done:
    leave
    ret

# __a_net_resolve(host) -> first IPv4 address as text, or ""
__a_net_resolve:
    push rbp
    mov rbp, rsp
    sub rsp, 128
    test rdi, rdi
    je .Lnr_empty
    mov QWORD PTR [rbp - 8], rdi
    lea rdi, [rbp - 80]
    xor esi, esi
    mov edx, 48
    call memset
    mov DWORD PTR [rbp - 80], 0
    mov DWORD PTR [rbp - 76], 2
    mov DWORD PTR [rbp - 72], 1
    mov QWORD PTR [rbp - 88], 0
    mov rdi, QWORD PTR [rbp - 8]
    xor esi, esi
    lea rdx, [rbp - 80]
    lea rcx, [rbp - 88]
    call getaddrinfo
    test eax, eax
    jne .Lnr_empty
    mov rax, QWORD PTR [rbp - 88]
    test rax, rax
    je .Lnr_empty
    mov rax, QWORD PTR [rax + 24]
    test rax, rax
    je .Lnr_empty
    lea rsi, [rax + 4]
    mov edi, 2
    lea rdx, [rbp - 48]
    mov ecx, 32
    call inet_ntop
    test rax, rax
    je .Lnr_empty
    lea rdi, [rbp - 48]
    call strlen
    mov rsi, rax
    lea rdi, [rbp - 48]
    call __a_str_from_bytes
    leave
    ret
.Lnr_empty:
    mov edi, 2
    call __a_alloc
    mov BYTE PTR [rax], 0
    leave
    ret

# __a_udp_open() -> fd, or -1
__a_udp_open:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov edi, 2
    mov esi, 2
    xor edx, edx
    call socket
    movsxd rax, eax
    leave
    ret

# __a_udp_send_to(fd, host, port, text) -> bytes sent, or -1
__a_udp_send_to:
    push rbp
    mov rbp, rsp
    sub rsp, 128
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov QWORD PTR [rbp - 24], rdx
    mov QWORD PTR [rbp - 32], rcx
    lea rdi, [rbp - 96]
    xor esi, esi
    mov edx, 16
    call memset
    mov WORD PTR [rbp - 96], 2
    mov rdi, QWORD PTR [rbp - 16]
    call __a_net_resolve
    mov QWORD PTR [rbp - 40], rax
    mov edi, 2
    mov rsi, QWORD PTR [rbp - 40]
    lea rdx, [rbp - 92]
    call inet_pton
    mov rax, QWORD PTR [rbp - 24]
    rol ax, 8
    mov WORD PTR [rbp - 94], ax
    mov rdi, QWORD PTR [rbp - 32]
    call strlen
    mov QWORD PTR [rbp - 48], rax
    mov rdi, QWORD PTR [rbp - 8]
    mov rsi, QWORD PTR [rbp - 32]
    mov rdx, QWORD PTR [rbp - 48]
    lea r10, [rbp - 96]
    mov r8d, 16
    call sendto
    movsxd rax, eax
    leave
    ret

# __a_udp_recv_from(fd, maxlen, timeout_ms) -> string
__a_udp_recv_from:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    test rdx, rdx
    jle .Lur_buf
    mov rax, rdx
    xor edx, edx
    mov rcx, 1000
    div rcx
    test rax, rax
    jne .Lur_tv
    mov rax, 1
.Lur_tv:
    mov QWORD PTR [rbp - 32], rax
    mov QWORD PTR [rbp - 24], 0
    mov rdi, QWORD PTR [rbp - 8]
    mov esi, 1
    mov edx, 20
    lea rcx, [rbp - 32]
    mov r8d, 16
    call setsockopt
.Lur_buf:
    mov rdi, QWORD PTR [rbp - 16]
    add rdi, 2
    call __a_alloc
    mov QWORD PTR [rbp - 40], rax
    mov rdi, QWORD PTR [rbp - 8]
    mov rsi, rax
    mov rdx, QWORD PTR [rbp - 16]
    xor ecx, ecx
    xor r8d, r8d
    call recvfrom
    test rax, rax
    jle .Lur_empty
    mov QWORD PTR [rbp - 48], rax
    mov rcx, QWORD PTR [rbp - 40]
    mov BYTE PTR [rcx + rax], 0
    mov rdi, QWORD PTR [rbp - 40]
    mov rsi, QWORD PTR [rbp - 48]
    call __a_str_from_bytes
    leave
    ret
.Lur_empty:
    mov edi, 2
    call __a_alloc
    mov BYTE PTR [rax], 0
    leave
    ret
"#;

/// Extra `.rodata` used by the Foundation helpers.
pub const FOUNDATION_RODATA: &str = r#"
.Lshread_mode: .asciz "r"
.La_mode_rb: .asciz "rb"
.La_mode_wb: .asciz "wb"
.La_mode_ab: .asciz "ab"
"#;

/// Mutable statics used by the terminal helpers.
pub const FOUNDATION_BSS: &str = r#"
.balign 8
__a_termios_saved: .skip 64
__a_termios_raw: .skip 64
__a_term_is_raw: .skip 8
"#;
