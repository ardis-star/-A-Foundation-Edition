//! The -A Core runtime, written in x86-64 assembly.
//!
//! This is the single place where runtime behaviour lives: allocation and
//! release, the allocation registry, output, arrays, structs, results, strings,
//! random numbers, bit helpers, atomics helpers and fatal error reporting.
//! Code generation only ever calls these entry points, so runtime semantics are
//! not scattered through the backend.
//!
//! Calling conventions (System V AMD64):
//!
//! | helper                     | arguments                        | result |
//! |----------------------------|----------------------------------|--------|
//! | `__a_alloc`                | `rdi` = payload size             | `rax`  |
//! | `__a_release`              | `rdi` = payload pointer          | -      |
//! | `__a_live_allocs`          | -                                | `rax`  |
//! | `__a_array_create`         | -                                | `rax`  |
//! | `__a_array_append`         | `rdi` arr, `rsi` tag, `rdx` value| -      |
//! | `__a_array_get`            | `rdi` arr, `rsi` 1-based index   | `rax` cell |
//! | `__a_array_set`            | `rdi`,`rsi`,`rdx` tag,`rcx` value| -      |
//! | `__a_array_remove`         | `rdi` arr, `rsi` 1-based index   | -      |
//! | `__a_struct_new`           | `rdi` = field count              | `rax`  |
//! | `__a_struct_set`           | `rdi`,`rcx` index,`rsi` tag,`rdx`| -      |
//! | `__a_result_ok`            | `rdi` tag, `rsi` value           | `rax`  |
//! | `__a_result_err`           | `rdi` = error string             | `rax`  |
//! | `__a_out_raw`              | `rdi` bytes, `rsi` length        | -      |
//! | `__a_buf_new`              | -                                | `rax`  |
//! | `__a_buf_flush`            | `rdi` buffer                     | -      |
//! | `__a_print_*`              | see names                        | -      |
//!
//! Output ordering: a parallel-group member runs with `r15` pointing at its own
//! output buffer, so every `aout()` appends to that member's buffer instead of
//! touching stdout. The parent thread flushes the buffers in source declaration
//! order once the whole group has been joined. Sequential blocks run with
//! `r15 == 0` and write straight through, which keeps interactive output live.
//! `r15` is the only register the runtime reserves; generated code never uses
//! it, and it is callee-saved, so it survives calls into reuse bodies.
//!
//! Memory model: every allocation carries a 16-byte header linking it into the
//! runtime registry. `@free` (and automatic release of non-escaping locals)
//! removes the node; `__a_runtime_shutdown` releases whatever remains when the
//! program ends. `@live_allocs()` exposes the registry size, which is how the
//! tests verify that automatic release really happens.

/// Architecture reported by `@arch()`.
pub const ARCH: &str = "x86_64";
/// OS reported by `@os()`.
pub const OS: &str = "linux";

pub const HELPERS: &str = r#"
.text

# ---------------------------------------------------------------- runtime init
__a_init:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    lea rdi, [rbp - 16]
    call pthread_mutexattr_init
    lea rdi, [rbp - 16]
    mov esi, 1
    call pthread_mutexattr_settype
    lea rdi, [rip + __a_print_lock]
    lea rsi, [rbp - 16]
    call pthread_mutex_init
    lea rdi, [rbp - 16]
    call pthread_mutexattr_destroy
    lea rdi, [rip + __a_event_queue_lock]
    xor rsi, rsi
    call pthread_mutex_init
    lea rdi, [rip + __a_event_dispatch_lock]
    xor rsi, rsi
    call pthread_mutex_init
    movabs rax, 0x853c49e6748fea9b
    mov QWORD PTR [rip + __a_random_state], rax
    leave
    ret

# ------------------------------------------------------------- allocator core
# __a_alloc(size) -> payload pointer
# Layout: [next][size][payload...]
__a_alloc:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov QWORD PTR [rbp - 8], rdi
    lea rdi, [rdi + 16]
    call malloc
    test rax, rax
    je __a_error_oom
    mov QWORD PTR [rbp - 16], rax
    mov rcx, QWORD PTR [rip + __a_alloc_head]
    mov QWORD PTR [rax], rcx
    mov rcx, QWORD PTR [rbp - 8]
    mov QWORD PTR [rax + 8], rcx
    mov QWORD PTR [rip + __a_alloc_head], rax
    inc QWORD PTR [rip + __a_alloc_count]
    add rax, 16
    leave
    ret

# __a_release(pointer) -- unlink and free; ignores unknown or null pointers
__a_release:
    push rbp
    mov rbp, rsp
    sub rsp, 48
    test rdi, rdi
    je .Lrel_done
    mov QWORD PTR [rbp - 8], rdi
    mov rax, QWORD PTR [rip + __a_alloc_head]
    xor rcx, rcx
.Lrel_loop:
    test rax, rax
    je .Lrel_done
    lea rdx, [rax + 16]
    cmp rdx, QWORD PTR [rbp - 8]
    je .Lrel_found
    mov rcx, rax
    mov rax, QWORD PTR [rax]
    jmp .Lrel_loop
.Lrel_found:
    mov rdx, QWORD PTR [rax]
    test rcx, rcx
    je .Lrel_head
    mov QWORD PTR [rcx], rdx
    jmp .Lrel_free
.Lrel_head:
    mov QWORD PTR [rip + __a_alloc_head], rdx
.Lrel_free:
    dec QWORD PTR [rip + __a_alloc_count]
    mov rdi, rax
    call free
.Lrel_done:
    leave
    ret

# __a_array_free(array) -- release the element buffer, then the header.
__a_array_free:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    test rdi, rdi
    je .Laf_done
    mov QWORD PTR [rbp - 8], rdi
    mov rdi, QWORD PTR [rdi + 16]
    test rdi, rdi
    je .Laf_header
    call __a_release
.Laf_header:
    mov rdi, QWORD PTR [rbp - 8]
    call __a_release
.Laf_done:
    leave
    ret

__a_live_allocs:
    mov rax, QWORD PTR [rip + __a_alloc_count]
    ret

# Release everything still registered (called once, at program exit).
__a_runtime_shutdown:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    call __a_event_shutdown_cleanup
.Lsh_loop:
    mov rax, QWORD PTR [rip + __a_alloc_head]
    test rax, rax
    je .Lsh_done
    mov rcx, QWORD PTR [rax]
    mov QWORD PTR [rip + __a_alloc_head], rcx
    dec QWORD PTR [rip + __a_alloc_count]
    mov rdi, rax
    call free
    jmp .Lsh_loop
.Lsh_done:
    leave
    ret

# -------------------------------------------------------------------- output
#
# All output goes through __a_out_raw, which either appends to the current
# thread's buffer (r15 != 0, i.e. a parallel-group member) or writes straight to
# stdout (r15 == 0). Formatting happens with snprintf into a small stack buffer,
# so no printer needs to know which mode it is in.

__a_print_lock_acquire:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    lea rdi, [rip + __a_print_lock]
    call pthread_mutex_lock
    inc QWORD PTR [rip + __a_print_lock_held]
    leave
    ret

__a_print_lock_release:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    dec QWORD PTR [rip + __a_print_lock_held]
    lea rdi, [rip + __a_print_lock]
    call pthread_mutex_unlock
    leave
    ret

# __a_out_raw(bytes, length) -- append to the current buffer or write to stdout
__a_out_raw:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    test rsi, rsi
    je .Lraw_done
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    test r15, r15
    je .Lraw_direct
    mov rdi, r15
    mov rsi, QWORD PTR [rbp - 8]
    mov rdx, QWORD PTR [rbp - 16]
    call __a_buf_append
    jmp .Lraw_done
.Lraw_direct:
    mov rdi, QWORD PTR [rbp - 8]
    mov esi, 1
    mov rdx, QWORD PTR [rbp - 16]
    mov rcx, QWORD PTR [rip + stdout]
    call fwrite
.Lraw_done:
    leave
    ret

# __a_buf_new() -> buffer object
#
# A buffer object is three words -- [length][capacity][data] -- and is itself
# stable: growth replaces the data block, never the object, because the owning
# thread keeps the object address in r15 for its whole life.
__a_buf_new:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov edi, 24
    call malloc
    test rax, rax
    je __a_error_oom
    mov QWORD PTR [rbp - 8], rax
    mov edi, 256
    call malloc
    test rax, rax
    je __a_error_oom
    mov rcx, QWORD PTR [rbp - 8]
    mov QWORD PTR [rcx], 0
    mov QWORD PTR [rcx + 8], 256
    mov QWORD PTR [rcx + 16], rax
    mov rax, rcx
    leave
    ret

# __a_buf_append(buffer, bytes, length)
__a_buf_append:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov QWORD PTR [rbp - 24], rdx
    test rdx, rdx
    je .Lap_done
    mov rax, QWORD PTR [rbp - 8]
    mov rcx, QWORD PTR [rax]
    add rcx, QWORD PTR [rbp - 24]
    mov QWORD PTR [rbp - 32], rcx
    cmp rcx, QWORD PTR [rax + 8]
    jbe .Lap_copy
    mov rdx, QWORD PTR [rax + 8]
    add rdx, rdx
    cmp rdx, QWORD PTR [rbp - 32]
    jae .Lap_grow
    mov rdx, QWORD PTR [rbp - 32]
.Lap_grow:
    mov QWORD PTR [rbp - 40], rdx
    mov rdi, QWORD PTR [rax + 16]
    mov rsi, rdx
    call realloc
    test rax, rax
    je __a_error_oom
    mov rcx, QWORD PTR [rbp - 8]
    mov QWORD PTR [rcx + 16], rax
    mov rdx, QWORD PTR [rbp - 40]
    mov QWORD PTR [rcx + 8], rdx
.Lap_copy:
    mov rax, QWORD PTR [rbp - 8]
    mov rdi, QWORD PTR [rax + 16]
    add rdi, QWORD PTR [rax]
    mov rsi, QWORD PTR [rbp - 16]
    mov rdx, QWORD PTR [rbp - 24]
    call memcpy
    mov rax, QWORD PTR [rbp - 8]
    mov rcx, QWORD PTR [rbp - 32]
    mov QWORD PTR [rax], rcx
.Lap_done:
    leave
    ret

# __a_buf_flush(buffer) -- write the buffered output, then release the buffer
__a_buf_flush:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    test rdi, rdi
    je .Lfl_done
    mov QWORD PTR [rbp - 8], rdi
    mov rax, rdi
    mov rdx, QWORD PTR [rax]
    test rdx, rdx
    je .Lfl_release
    mov rdi, QWORD PTR [rax + 16]
    mov esi, 1
    mov rcx, QWORD PTR [rip + stdout]
    call fwrite
.Lfl_release:
    mov rdi, QWORD PTR [rip + stdout]
    call fflush
    mov rax, QWORD PTR [rbp - 8]
    mov rdi, QWORD PTR [rax + 16]
    call free
    mov rdi, QWORD PTR [rbp - 8]
    call free
.Lfl_done:
    leave
    ret

__a_print_string:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov QWORD PTR [rbp - 8], rdi
    test rdi, rdi
    je .Lps_done
    call strlen
    mov rsi, rax
    mov rdi, QWORD PTR [rbp - 8]
    call __a_out_raw
.Lps_done:
    leave
    ret

__a_print_int:
    push rbp
    mov rbp, rsp
    sub rsp, 96
    mov rcx, rdi
    lea rdi, [rbp - 80]
    mov esi, 64
    lea rdx, [rip + .La_fmt_i]
    xor eax, eax
    call snprintf
    cmp eax, 63
    jle .Lpi_len
    mov eax, 63
.Lpi_len:
    mov esi, eax
    lea rdi, [rbp - 80]
    call __a_out_raw
    leave
    ret

__a_print_double:
    push rbp
    mov rbp, rsp
    sub rsp, 96
    lea rdi, [rbp - 80]
    mov esi, 64
    lea rdx, [rip + .La_fmt_d]
    mov eax, 1
    call snprintf
    cmp eax, 63
    jle .Lpd_len
    mov eax, 63
.Lpd_len:
    mov esi, eax
    lea rdi, [rbp - 80]
    call __a_out_raw
    leave
    ret

__a_print_bool:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    test rdi, rdi
    je .Lpb_off
    lea rdi, [rip + .La_on]
    mov esi, 2
    call __a_out_raw
    leave
    ret
.Lpb_off:
    lea rdi, [rip + .La_off]
    mov esi, 3
    call __a_out_raw
    leave
    ret

__a_print_ptr:
    push rbp
    mov rbp, rsp
    sub rsp, 96
    mov rcx, rdi
    lea rdi, [rbp - 80]
    mov esi, 64
    lea rdx, [rip + .La_fmt_p]
    xor eax, eax
    call snprintf
    cmp eax, 63
    jle .Lpp_len
    mov eax, 63
.Lpp_len:
    mov esi, eax
    lea rdi, [rbp - 80]
    call __a_out_raw
    leave
    ret

__a_print_newline:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    lea rdi, [rip + .La_newline_bytes]
    mov esi, 1
    call __a_out_raw
    leave
    ret

# __a_print_cell(cell) -- print one tagged 16-byte cell
__a_print_cell:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov QWORD PTR [rbp - 8], rdi
    mov rax, QWORD PTR [rdi]
    cmp rax, 0
    je .Lpc_int
    cmp rax, 1
    je .Lpc_double
    cmp rax, 2
    je .Lpc_string
    cmp rax, 3
    je .Lpc_bool
    cmp rax, 4
    je .Lpc_array
    cmp rax, 9
    je .Lpc_event
    lea rdi, [rip + .La_opaque]
    call __a_print_string
    leave
    ret
.Lpc_int:
    mov rdi, QWORD PTR [rbp - 8]
    mov rdi, QWORD PTR [rdi + 8]
    call __a_print_int
    leave
    ret
.Lpc_double:
    mov rax, QWORD PTR [rbp - 8]
    movsd xmm0, QWORD PTR [rax + 8]
    call __a_print_double
    leave
    ret
.Lpc_string:
    mov rdi, QWORD PTR [rbp - 8]
    mov rdi, QWORD PTR [rdi + 8]
    call __a_print_string
    leave
    ret
.Lpc_bool:
    mov rdi, QWORD PTR [rbp - 8]
    mov rdi, QWORD PTR [rdi + 8]
    call __a_print_bool
    leave
    ret
.Lpc_array:
    mov rdi, QWORD PTR [rbp - 8]
    mov rdi, QWORD PTR [rdi + 8]
    call __a_print_array
    leave
    ret
.Lpc_event:
    mov rdi, QWORD PTR [rbp - 8]
    mov rdi, QWORD PTR [rdi + 8]
    call __a_print_event
    leave
    ret

__a_print_event:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    test rdi, rdi
    je .Lpev_null
    mov QWORD PTR [rbp - 8], rdi
    lea rdi, [rip + .La_ev_print_pre]
    call __a_print_string
    mov rax, QWORD PTR [rbp - 8]
    mov rdi, QWORD PTR [rax + 8]
    call __a_print_string
    lea rdi, [rip + .La_ev_print_mid]
    call __a_print_string
    mov rax, QWORD PTR [rbp - 8]
    mov rdi, QWORD PTR [rax + 32]
    call __a_print_string
    lea rdi, [rip + .La_ev_print_end]
    call __a_print_string
    leave
    ret
.Lpev_null:
    lea rdi, [rip + .La_ev_print_null]
    call __a_print_string
    leave
    ret

# __a_print_array(array)
__a_print_array:
    push rbp
    mov rbp, rsp
    sub rsp, 48
    mov QWORD PTR [rbp - 8], rdi
    lea rdi, [rip + .La_lbracket]
    call __a_print_string
    mov QWORD PTR [rbp - 16], 0
.Lpa_loop:
    mov rax, QWORD PTR [rbp - 8]
    mov rcx, QWORD PTR [rbp - 16]
    cmp rcx, QWORD PTR [rax]
    jge .Lpa_done
    test rcx, rcx
    jz .Lpa_first
    lea rdi, [rip + .La_comma]
    call __a_print_string
.Lpa_first:
    mov rax, QWORD PTR [rbp - 8]
    mov rdx, QWORD PTR [rax + 16]
    mov rcx, QWORD PTR [rbp - 16]
    shl rcx, 4
    add rdx, rcx
    mov rdi, rdx
    call __a_print_cell
    inc QWORD PTR [rbp - 16]
    jmp .Lpa_loop
.Lpa_done:
    lea rdi, [rip + .La_rbracket]
    call __a_print_string
    leave
    ret

# __a_print_result(result)
__a_print_result:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov QWORD PTR [rbp - 8], rdi
    mov rax, QWORD PTR [rdi]
    test rax, rax
    jz .Lpr_err
    lea rdi, [rip + .La_ok_prefix]
    call __a_print_string
    jmp .Lpr_value
.Lpr_err:
    lea rdi, [rip + .La_err_prefix]
    call __a_print_string
    mov rax, QWORD PTR [rbp - 8]
    mov rdi, QWORD PTR [rax + 24]
    call __a_print_string
    leave
    ret
.Lpr_value:
    mov rax, QWORD PTR [rbp - 8]
    mov rcx, QWORD PTR [rax + 8]
    mov QWORD PTR [rbp - 24], rcx
    mov rcx, QWORD PTR [rax + 16]
    mov QWORD PTR [rbp - 16], rcx
    lea rdi, [rbp - 24]
    call __a_print_cell
    leave
    ret

# -------------------------------------------------------------------- arrays
# Layout: [length][capacity][data][pad]
__a_array_create:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov rdi, 32
    call __a_alloc
    mov QWORD PTR [rax], 0
    mov QWORD PTR [rax + 8], 0
    mov QWORD PTR [rax + 16], 0
    mov QWORD PTR [rax + 24], 0
    leave
    ret

__a_array_append:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov QWORD PTR [rbp - 24], rdx
    mov rax, QWORD PTR [rdi]
    cmp rax, QWORD PTR [rdi + 8]
    jl .Laa_space
    mov rcx, QWORD PTR [rdi + 8]
    test rcx, rcx
    jnz .Laa_grow
    mov rcx, 4
    jmp .Laa_alloc
.Laa_grow:
    shl rcx, 1
.Laa_alloc:
    mov QWORD PTR [rbp - 32], rcx
    mov rdi, rcx
    shl rdi, 4
    call __a_alloc
    mov QWORD PTR [rbp - 40], rax
    mov r8, QWORD PTR [rbp - 8]
    mov rsi, QWORD PTR [r8 + 16]
    test rsi, rsi
    jz .Laa_no_old
    mov rdi, rax
    mov rdx, QWORD PTR [r8]
    shl rdx, 4
    call memcpy
    mov r8, QWORD PTR [rbp - 8]
    mov rdi, QWORD PTR [r8 + 16]
    call __a_release
.Laa_no_old:
    mov r8, QWORD PTR [rbp - 8]
    mov rax, QWORD PTR [rbp - 40]
    mov QWORD PTR [r8 + 16], rax
    mov rcx, QWORD PTR [rbp - 32]
    mov QWORD PTR [r8 + 8], rcx
.Laa_space:
    mov r8, QWORD PTR [rbp - 8]
    mov rcx, QWORD PTR [r8]
    mov rdx, QWORD PTR [r8 + 16]
    mov rsi, rcx
    shl rsi, 4
    add rdx, rsi
    mov rsi, QWORD PTR [rbp - 16]
    mov QWORD PTR [rdx], rsi
    mov rsi, QWORD PTR [rbp - 24]
    mov QWORD PTR [rdx + 8], rsi
    inc QWORD PTR [r8]
    # Append returns the array so appends can chain in a literal.
    mov rax, r8
    leave
    ret

__a_array_get:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    cmp rsi, 1
    jl __a_error_index
    cmp rsi, QWORD PTR [rdi]
    jg __a_error_index
    dec rsi
    shl rsi, 4
    mov rax, QWORD PTR [rdi + 16]
    add rax, rsi
    leave
    ret

__a_array_set:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov QWORD PTR [rbp - 8], rdx
    mov QWORD PTR [rbp - 16], rcx
    call __a_array_get
    mov rcx, QWORD PTR [rbp - 8]
    mov QWORD PTR [rax], rcx
    mov rcx, QWORD PTR [rbp - 16]
    mov QWORD PTR [rax + 8], rcx
    leave
    ret

__a_array_remove:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    cmp rsi, 1
    jl __a_error_index
    cmp rsi, QWORD PTR [rdi]
    jg __a_error_index
    dec rsi
    shl rsi, 4
    mov rdi, QWORD PTR [rdi + 16]
    add rdi, rsi
    lea rsi, [rdi + 16]
    mov rax, QWORD PTR [rbp - 8]
    mov rdx, QWORD PTR [rax]
    sub rdx, QWORD PTR [rbp - 16]
    shl rdx, 4
    test rdx, rdx
    jz .Lar_done
    call memmove
.Lar_done:
    mov rax, QWORD PTR [rbp - 8]
    dec QWORD PTR [rax]
    leave
    ret

# ------------------------------------------------------------------- structs
# Layout: [field count][pad][tag,value]*
__a_struct_new:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov QWORD PTR [rbp - 8], rdi
    shl rdi, 4
    add rdi, 16
    call __a_alloc
    mov QWORD PTR [rbp - 16], rax
    mov rcx, QWORD PTR [rbp - 8]
    mov QWORD PTR [rax], rcx
    lea rdi, [rax + 16]
    xor esi, esi
    mov rdx, QWORD PTR [rbp - 8]
    shl rdx, 4
    call memset
    mov rax, QWORD PTR [rbp - 16]
    leave
    ret

__a_struct_set:
    shl rcx, 4
    lea rax, [rdi + rcx + 16]
    mov QWORD PTR [rax], rsi
    mov QWORD PTR [rax + 8], rdx
    ret

# ------------------------------------------------------------------- results
# Layout: [ok][tag][value][error]
__a_result_ok:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov rdi, 32
    call __a_alloc
    mov QWORD PTR [rax], 1
    mov rcx, QWORD PTR [rbp - 8]
    mov QWORD PTR [rax + 8], rcx
    mov rcx, QWORD PTR [rbp - 16]
    mov QWORD PTR [rax + 16], rcx
    mov QWORD PTR [rax + 24], 0
    leave
    ret

__a_result_err:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov QWORD PTR [rbp - 8], rdi
    mov rdi, 32
    call __a_alloc
    mov QWORD PTR [rax], 0
    mov QWORD PTR [rax + 8], 0
    mov QWORD PTR [rax + 16], 0
    mov rcx, QWORD PTR [rbp - 8]
    mov QWORD PTR [rax + 24], rcx
    leave
    ret

# ------------------------------------------------------------------- strings
__a_str_eq:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    call strcmp
    test eax, eax
    sete al
    movzx rax, al
    leave
    ret

__a_str_len:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    call strlen
    leave
    ret

# __a_int_to_string(int) -> string (shared buffer; used only for messages)
__a_int_to_string:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov rsi, rdi
    lea rdi, [rip + __a_int_buf]
    lea rdx, [rip + .La_fmt_i]
    xchg rsi, rdx
    xor eax, eax
    call sprintf
    lea rax, [rip + __a_int_buf]
    leave
    ret

# -------------------------------------------------------------------- random
__a_random_range:
    push rbp
    mov rbp, rsp
    sub rsp, 48
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    cmp rsi, rdi
    jl __a_error_random
    mov rax, 1
    lock xadd QWORD PTR [rip + __a_random_state], rax
    mov rcx, rax
    shr rcx, 30
    xor rax, rcx
    movabs rcx, 0xBF58476D1CE4E5B9
    imul rax, rcx
    mov rcx, rax
    shr rcx, 27
    xor rax, rcx
    movabs rcx, 0x94D049BB133111EB
    imul rax, rcx
    mov rcx, rax
    shr rcx, 31
    xor rax, rcx
    mov rcx, QWORD PTR [rbp - 16]
    sub rcx, QWORD PTR [rbp - 8]
    inc rcx
    xor rdx, rdx
    div rcx
    mov rax, rdx
    add rax, QWORD PTR [rbp - 8]
    leave
    ret

# ---------------------------------------------------------------- bit helpers
__a_clz:
    mov rax, rdi
    test rax, rax
    jz .Lclz_zero
    bsr rcx, rax
    mov rax, 63
    sub rax, rcx
    ret
.Lclz_zero:
    mov rax, 64
    ret

__a_ctz:
    mov rax, rdi
    test rax, rax
    jz .Lctz_zero
    bsf rcx, rax
    mov rax, rcx
    ret
.Lctz_zero:
    mov rax, 64
    ret

# ----------------------------------------------------------- event subsystem
#
# Event object layout (128 bytes via __a_alloc):
#   +0   kind_id     (1=press,2=release,3=click,4=key,5=change,6=submit,7=close,8=resize)
#   +8   type_str    (char*)
#   +16  target_tag  (TAG_*)
#   +24  target_val  (64-bit value/pointer)
#   +32  target_str  (char*)
#   +40  key_str     (char*)
#   +48  x           (i64)
#   +56  y           (i64)
#   +64  button      (i64)
#   +72  value_str   (char*)
#   +80  number      (f64 bits)
#   +88  checked     (i64: 0/1)
#   +96  width       (i64)
#   +104 height      (i64)
#   +112 timestamp   (i64 ms)
#
# Handler entry layout (64 bytes via malloc/realloc):
#   +0   kind_id
#   +8   target_fn   (fn() -> rax=val, rdx=tag)
#   +16  handler_fn  (fn(rdi=ev_ptr))
#   +24  decl_label  (char*)
#   +32  cache_state (0=dynamic, 1=once_pending, 2=once_cached)
#   +40  cached_tag
#   +48  cached_val
#   +56  reserved

__a_event_kind_from_str:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    test rdi, rdi
    je .Lekfs_zero
    mov QWORD PTR [rbp - 8], rdi
    lea rsi, [rip + .La_ev_press]
    call strcmp
    test eax, eax
    je .Lekfs_1
    mov rdi, QWORD PTR [rbp - 8]
    lea rsi, [rip + .La_ev_release]
    call strcmp
    test eax, eax
    je .Lekfs_2
    mov rdi, QWORD PTR [rbp - 8]
    lea rsi, [rip + .La_ev_click]
    call strcmp
    test eax, eax
    je .Lekfs_3
    mov rdi, QWORD PTR [rbp - 8]
    lea rsi, [rip + .La_ev_key]
    call strcmp
    test eax, eax
    je .Lekfs_4
    mov rdi, QWORD PTR [rbp - 8]
    lea rsi, [rip + .La_ev_change]
    call strcmp
    test eax, eax
    je .Lekfs_5
    mov rdi, QWORD PTR [rbp - 8]
    lea rsi, [rip + .La_ev_submit]
    call strcmp
    test eax, eax
    je .Lekfs_6
    mov rdi, QWORD PTR [rbp - 8]
    lea rsi, [rip + .La_ev_close]
    call strcmp
    test eax, eax
    je .Lekfs_7
    mov rdi, QWORD PTR [rbp - 8]
    lea rsi, [rip + .La_ev_resize]
    call strcmp
    test eax, eax
    je .Lekfs_8
.Lekfs_zero:
    xor eax, eax
    leave
    ret
.Lekfs_1:
    mov eax, 1
    leave
    ret
.Lekfs_2:
    mov eax, 2
    leave
    ret
.Lekfs_3:
    mov eax, 3
    leave
    ret
.Lekfs_4:
    mov eax, 4
    leave
    ret
.Lekfs_5:
    mov eax, 5
    leave
    ret
.Lekfs_6:
    mov eax, 6
    leave
    ret
.Lekfs_7:
    mov eax, 7
    leave
    ret
.Lekfs_8:
    mov eax, 8
    leave
    ret

__a_event_kind_to_str:
    cmp rdi, 1
    je .Lekts_1
    cmp rdi, 2
    je .Lekts_2
    cmp rdi, 3
    je .Lekts_3
    cmp rdi, 4
    je .Lekts_4
    cmp rdi, 5
    je .Lekts_5
    cmp rdi, 6
    je .Lekts_6
    cmp rdi, 7
    je .Lekts_7
    cmp rdi, 8
    je .Lekts_8
    lea rax, [rip + .La_empty_str]
    ret
.Lekts_1:
    lea rax, [rip + .La_ev_press]
    ret
.Lekts_2:
    lea rax, [rip + .La_ev_release]
    ret
.Lekts_3:
    lea rax, [rip + .La_ev_click]
    ret
.Lekts_4:
    lea rax, [rip + .La_ev_key]
    ret
.Lekts_5:
    lea rax, [rip + .La_ev_change]
    ret
.Lekts_6:
    lea rax, [rip + .La_ev_submit]
    ret
.Lekts_7:
    lea rax, [rip + .La_ev_close]
    ret
.Lekts_8:
    lea rax, [rip + .La_ev_resize]
    ret

# __a_event_register(kind_id, target_fn, handler_fn, decl_label, cache_state)
__a_event_register:
    push rbp
    mov rbp, rsp
    sub rsp, 48
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov QWORD PTR [rbp - 24], rdx
    mov QWORD PTR [rbp - 32], rcx
    mov QWORD PTR [rbp - 40], r8
    mov rax, QWORD PTR [rip + __a_ev_handler_total]
    mov rcx, QWORD PTR [rip + __a_event_handler_cap]
    cmp rax, rcx
    jl .Lereg_store
    test rcx, rcx
    jne .Lereg_double
    mov rcx, 8
    jmp .Lereg_realloc
.Lereg_double:
    shl rcx, 1
.Lereg_realloc:
    mov QWORD PTR [rbp - 48], rcx
    mov rdi, QWORD PTR [rip + __a_event_handlers]
    mov rsi, rcx
    shl rsi, 6
    call realloc
    test rax, rax
    je __a_error_oom
    mov QWORD PTR [rip + __a_event_handlers], rax
    mov rcx, QWORD PTR [rbp - 48]
    mov QWORD PTR [rip + __a_event_handler_cap], rcx
.Lereg_store:
    mov rax, QWORD PTR [rip + __a_ev_handler_total]
    shl rax, 6
    add rax, QWORD PTR [rip + __a_event_handlers]
    mov rcx, QWORD PTR [rbp - 8]
    mov QWORD PTR [rax + 0], rcx
    mov rcx, QWORD PTR [rbp - 16]
    mov QWORD PTR [rax + 8], rcx
    mov rcx, QWORD PTR [rbp - 24]
    mov QWORD PTR [rax + 16], rcx
    mov rcx, QWORD PTR [rbp - 32]
    mov QWORD PTR [rax + 24], rcx
    mov rcx, QWORD PTR [rbp - 40]
    mov QWORD PTR [rax + 32], rcx
    mov QWORD PTR [rax + 40], 0
    mov QWORD PTR [rax + 48], 0
    mov QWORD PTR [rax + 56], 0
    inc QWORD PTR [rip + __a_ev_handler_total]
    leave
    ret

__a_event_handler_count:
    mov rax, QWORD PTR [rip + __a_ev_handler_total]
    ret

__a_event_error_count:
    mov rax, QWORD PTR [rip + __a_ev_error_total]
    ret

__a_event_last_error:
    mov rax, QWORD PTR [rip + __a_event_last_error_buf]
    test rax, rax
    jne .Lele_done
    lea rax, [rip + .La_empty_str]
.Lele_done:
    ret

# __a_event_record_error(msg_ptr, strip_trailing_nl)
__a_event_record_error:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    inc QWORD PTR [rip + __a_ev_error_total]
    mov rax, QWORD PTR [rip + __a_event_last_error_buf]
    test rax, rax
    jne .Lere_have_buf
    mov edi, 256
    call malloc
    test rax, rax
    je .Lere_done
    mov QWORD PTR [rip + __a_event_last_error_buf], rax
.Lere_have_buf:
    mov rdi, rax
    mov esi, 255
    lea rdx, [rip + .La_fmt_s]
    mov rcx, QWORD PTR [rbp - 8]
    test rcx, rcx
    jne .Lere_copy
    lea rcx, [rip + .La_empty_str]
.Lere_copy:
    xor eax, eax
    call snprintf
    cmp QWORD PTR [rbp - 16], 0
    je .Lere_done
    mov rdi, QWORD PTR [rip + __a_event_last_error_buf]
    call strlen
    test rax, rax
    je .Lere_done
    mov rcx, QWORD PTR [rip + __a_event_last_error_buf]
    cmp BYTE PTR [rcx + rax - 1], 10
    jne .Lere_done
    mov BYTE PTR [rcx + rax - 1], 0
.Lere_done:
    leave
    ret

# __a_event_new(kind_str, target_tag, target_val, label_hint) -> ev_ptr
__a_event_new:
    push rbp
    mov rbp, rsp
    sub rsp, 48
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov QWORD PTR [rbp - 24], rdx
    mov QWORD PTR [rbp - 32], rcx
    mov edi, 128
    call __a_alloc
    mov QWORD PTR [rbp - 40], rax
    mov rdi, rax
    xor esi, esi
    mov edx, 128
    call memset
    mov rdi, QWORD PTR [rbp - 8]
    call __a_event_kind_from_str
    mov rcx, QWORD PTR [rbp - 40]
    mov QWORD PTR [rcx + 0], rax
    test rax, rax
    je .Lenew_raw_kind
    mov rdi, rax
    call __a_event_kind_to_str
    mov rcx, QWORD PTR [rbp - 40]
    mov QWORD PTR [rcx + 8], rax
    jmp .Lenew_fields
.Lenew_raw_kind:
    mov rax, QWORD PTR [rbp - 8]
    test rax, rax
    jne .Lenew_set_raw_kind
    lea rax, [rip + .La_empty_str]
.Lenew_set_raw_kind:
    mov rcx, QWORD PTR [rbp - 40]
    mov QWORD PTR [rcx + 8], rax
.Lenew_fields:
    mov rcx, QWORD PTR [rbp - 40]
    mov rax, QWORD PTR [rbp - 16]
    mov QWORD PTR [rcx + 16], rax
    mov rax, QWORD PTR [rbp - 24]
    mov QWORD PTR [rcx + 24], rax
    lea rax, [rip + .La_empty_str]
    mov QWORD PTR [rcx + 32], rax
    mov QWORD PTR [rcx + 40], rax
    mov QWORD PTR [rcx + 72], rax
    mov rdx, QWORD PTR [rbp - 16]
    cmp rdx, 2
    je .Lenew_t_str
    cmp rdx, 6
    je .Lenew_t_enum
    mov rax, QWORD PTR [rbp - 32]
    test rax, rax
    je .Lenew_t_fallback
    cmp BYTE PTR [rax], 0
    je .Lenew_t_fallback
    mov QWORD PTR [rcx + 32], rax
    jmp .Lenew_key_check
.Lenew_t_fallback:
    cmp rdx, 0
    jne .Lenew_key_check
    mov rdi, QWORD PTR [rbp - 24]
    call __a_str_from_int
    mov rcx, QWORD PTR [rbp - 40]
    mov QWORD PTR [rcx + 32], rax
    jmp .Lenew_key_check
.Lenew_t_str:
    mov rax, QWORD PTR [rbp - 24]
    test rax, rax
    je .Lenew_key_check
    mov QWORD PTR [rcx + 32], rax
    jmp .Lenew_key_check
.Lenew_t_enum:
    mov rax, QWORD PTR [rbp - 24]
    test rax, rax
    je .Lenew_key_check
    mov rax, QWORD PTR [rax + 8]
    mov QWORD PTR [rcx + 32], rax
.Lenew_key_check:
    mov rcx, QWORD PTR [rbp - 40]
    cmp QWORD PTR [rcx + 0], 4
    jne .Lenew_ts
    cmp QWORD PTR [rcx + 16], 2
    jne .Lenew_ts
    mov rax, QWORD PTR [rcx + 24]
    test rax, rax
    je .Lenew_ts
    mov QWORD PTR [rcx + 40], rax
.Lenew_ts:
    call __a_mono_ns
    xor edx, edx
    mov rcx, 1000000
    div rcx
    mov rcx, QWORD PTR [rbp - 40]
    mov QWORD PTR [rcx + 112], rax
    mov rax, rcx
    leave
    ret

__a_event_set_key:
    test rdi, rdi
    je .Lesk_done
    test rsi, rsi
    jne .Lesk_store
    lea rsi, [rip + .La_empty_str]
.Lesk_store:
    mov QWORD PTR [rdi + 40], rsi
.Lesk_done:
    mov rax, rdi
    ret

__a_event_set_pointer:
    test rdi, rdi
    je .Lesp_done
    mov QWORD PTR [rdi + 48], rsi
    mov QWORD PTR [rdi + 56], rdx
    mov QWORD PTR [rdi + 64], rcx
.Lesp_done:
    mov rax, rdi
    ret

__a_event_set_value:
    test rdi, rdi
    je .Lesv_done
    test rsi, rsi
    jne .Lesv_store
    lea rsi, [rip + .La_empty_str]
.Lesv_store:
    mov QWORD PTR [rdi + 72], rsi
.Lesv_done:
    mov rax, rdi
    ret

__a_event_set_number:
    test rdi, rdi
    je .Lesn_done
    movsd QWORD PTR [rdi + 80], xmm0
.Lesn_done:
    mov rax, rdi
    ret

__a_event_set_checked:
    test rdi, rdi
    je .Lesc_done
    test rsi, rsi
    setne cl
    movzx rcx, cl
    mov QWORD PTR [rdi + 88], rcx
.Lesc_done:
    mov rax, rdi
    ret

__a_event_set_size:
    test rdi, rdi
    je .Less_done
    mov QWORD PTR [rdi + 96], rsi
    mov QWORD PTR [rdi + 104], rdx
.Less_done:
    mov rax, rdi
    ret

# __a_event_target_eq(tag_a, val_a, tag_b, val_b) -> 0/1
__a_event_target_eq:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    cmp rdi, rdx
    jne .Leteq_no
    cmp rdi, 2
    je .Leteq_str
    cmp rsi, rcx
    sete al
    movzx eax, al
    leave
    ret
.Leteq_str:
    cmp rsi, rcx
    je .Leteq_yes
    test rsi, rsi
    je .Leteq_no
    test rcx, rcx
    je .Leteq_no
    mov rdi, rsi
    mov rsi, rcx
    call strcmp
    test eax, eax
    sete al
    movzx eax, al
    leave
    ret
.Leteq_yes:
    mov eax, 1
    leave
    ret
.Leteq_no:
    xor eax, eax
    leave
    ret

# __a_event_eval_target(entry_ptr, out_tag_ptr, out_val_ptr) -> 1 ok, 0 errored
__a_event_eval_target:
    push rbp
    mov rbp, rsp
    sub rsp, 288
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov QWORD PTR [rbp - 24], rdx
    mov QWORD PTR [rbp - 32], r15
    mov rax, QWORD PTR [rip + __a_in_event_handler]
    mov QWORD PTR [rbp - 40], rax
    mov rax, QWORD PTR [rip + __a_handler_jmpbuf]
    mov QWORD PTR [rbp - 48], rax
    mov rax, QWORD PTR [rip + __a_handler_label]
    mov QWORD PTR [rbp - 56], rax
    mov rax, QWORD PTR [rip + __a_handler_lock_base]
    mov QWORD PTR [rbp - 64], rax
    mov rax, QWORD PTR [rip + __a_print_lock_held]
    mov QWORD PTR [rip + __a_handler_lock_base], rax
    lea rax, [rbp - 288]
    mov QWORD PTR [rip + __a_handler_jmpbuf], rax
    mov rcx, QWORD PTR [rbp - 8]
    mov rax, QWORD PTR [rcx + 24]
    mov QWORD PTR [rip + __a_handler_label], rax
    mov QWORD PTR [rip + __a_in_event_handler], 1
    lea rdi, [rbp - 288]
    call _setjmp
    test eax, eax
    jne .Leet_failed
    mov rcx, QWORD PTR [rbp - 8]
    mov rax, QWORD PTR [rcx + 8]
    call rax
    mov rcx, QWORD PTR [rbp - 16]
    mov QWORD PTR [rcx], rdx
    mov rcx, QWORD PTR [rbp - 24]
    mov QWORD PTR [rcx], rax
    mov r15, QWORD PTR [rbp - 32]
    mov rax, QWORD PTR [rbp - 40]
    mov QWORD PTR [rip + __a_in_event_handler], rax
    mov rax, QWORD PTR [rbp - 48]
    mov QWORD PTR [rip + __a_handler_jmpbuf], rax
    mov rax, QWORD PTR [rbp - 56]
    mov QWORD PTR [rip + __a_handler_label], rax
    mov rax, QWORD PTR [rbp - 64]
    mov QWORD PTR [rip + __a_handler_lock_base], rax
    mov eax, 1
    leave
    ret
.Leet_failed:
    mov r15, QWORD PTR [rbp - 32]
    mov rax, QWORD PTR [rbp - 40]
    mov QWORD PTR [rip + __a_in_event_handler], rax
    mov rax, QWORD PTR [rbp - 48]
    mov QWORD PTR [rip + __a_handler_jmpbuf], rax
    mov rax, QWORD PTR [rbp - 56]
    mov QWORD PTR [rip + __a_handler_label], rax
    mov rax, QWORD PTR [rbp - 64]
    mov QWORD PTR [rip + __a_handler_lock_base], rax
    xor eax, eax
    leave
    ret

# __a_event_invoke_one(entry_ptr, ev_ptr) -> 1 ok, 0 errored
__a_event_invoke_one:
    push rbp
    mov rbp, rsp
    sub rsp, 288
    mov QWORD PTR [rbp - 8], rdi
    mov QWORD PTR [rbp - 16], rsi
    mov QWORD PTR [rbp - 24], r15
    mov rax, QWORD PTR [rip + __a_in_event_handler]
    mov QWORD PTR [rbp - 32], rax
    mov rax, QWORD PTR [rip + __a_handler_jmpbuf]
    mov QWORD PTR [rbp - 40], rax
    mov rax, QWORD PTR [rip + __a_handler_label]
    mov QWORD PTR [rbp - 48], rax
    mov rax, QWORD PTR [rip + __a_handler_lock_base]
    mov QWORD PTR [rbp - 56], rax
    mov rax, QWORD PTR [rip + __a_print_lock_held]
    mov QWORD PTR [rip + __a_handler_lock_base], rax
    lea rax, [rbp - 288]
    mov QWORD PTR [rip + __a_handler_jmpbuf], rax
    mov rcx, QWORD PTR [rbp - 8]
    mov rax, QWORD PTR [rcx + 24]
    mov QWORD PTR [rip + __a_handler_label], rax
    mov QWORD PTR [rip + __a_in_event_handler], 1
    lea rdi, [rbp - 288]
    call _setjmp
    test eax, eax
    jne .Leinv_failed
    mov rdi, QWORD PTR [rbp - 16]
    mov rcx, QWORD PTR [rbp - 8]
    mov rax, QWORD PTR [rcx + 16]
    call rax
    mov r15, QWORD PTR [rbp - 24]
    mov rax, QWORD PTR [rbp - 32]
    mov QWORD PTR [rip + __a_in_event_handler], rax
    mov rax, QWORD PTR [rbp - 40]
    mov QWORD PTR [rip + __a_handler_jmpbuf], rax
    mov rax, QWORD PTR [rbp - 48]
    mov QWORD PTR [rip + __a_handler_label], rax
    mov rax, QWORD PTR [rbp - 56]
    mov QWORD PTR [rip + __a_handler_lock_base], rax
    mov eax, 1
    leave
    ret
.Leinv_failed:
    mov r15, QWORD PTR [rbp - 24]
    mov rax, QWORD PTR [rbp - 32]
    mov QWORD PTR [rip + __a_in_event_handler], rax
    mov rax, QWORD PTR [rbp - 40]
    mov QWORD PTR [rip + __a_handler_jmpbuf], rax
    mov rax, QWORD PTR [rbp - 48]
    mov QWORD PTR [rip + __a_handler_label], rax
    mov rax, QWORD PTR [rbp - 56]
    mov QWORD PTR [rip + __a_handler_lock_base], rax
    xor eax, eax
    leave
    ret

# __a_event_dispatch_single(ev_ptr) -> matched handler count
__a_event_dispatch_single:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    test rdi, rdi
    je .Leds_zero
    mov QWORD PTR [rbp - 8], rdi
    mov rax, QWORD PTR [rdi + 0]
    cmp rax, 1
    jl .Leds_bad_kind
    cmp rax, 8
    jg .Leds_bad_kind
    mov QWORD PTR [rbp - 16], 0
    mov QWORD PTR [rbp - 24], 0
    mov rax, QWORD PTR [rip + __a_ev_handler_total]
    mov QWORD PTR [rbp - 32], rax
.Leds_loop:
    mov rax, QWORD PTR [rbp - 16]
    cmp rax, QWORD PTR [rbp - 32]
    jge .Leds_done
    shl rax, 6
    add rax, QWORD PTR [rip + __a_event_handlers]
    mov QWORD PTR [rbp - 40], rax
    mov rcx, QWORD PTR [rbp - 8]
    mov rdx, QWORD PTR [rcx + 0]
    cmp QWORD PTR [rax + 0], rdx
    jne .Leds_next
    mov rdx, QWORD PTR [rax + 32]
    cmp rdx, 2
    je .Leds_use_cached
    mov rdi, rax
    lea rsi, [rbp - 48]
    lea rdx, [rbp - 56]
    call __a_event_eval_target
    test eax, eax
    je .Leds_next
    mov rax, QWORD PTR [rbp - 16]
    shl rax, 6
    add rax, QWORD PTR [rip + __a_event_handlers]
    mov QWORD PTR [rbp - 40], rax
    cmp QWORD PTR [rax + 32], 1
    jne .Leds_compare
    mov rcx, QWORD PTR [rbp - 48]
    mov QWORD PTR [rax + 40], rcx
    mov rcx, QWORD PTR [rbp - 56]
    mov QWORD PTR [rax + 48], rcx
    mov QWORD PTR [rax + 32], 2
    jmp .Leds_compare
.Leds_use_cached:
    mov rcx, QWORD PTR [rax + 40]
    mov QWORD PTR [rbp - 48], rcx
    mov rcx, QWORD PTR [rax + 48]
    mov QWORD PTR [rbp - 56], rcx
.Leds_compare:
    mov rcx, QWORD PTR [rbp - 8]
    cmp QWORD PTR [rcx + 0], 4
    je .Leds_key_ev
    mov rdx, QWORD PTR [rcx + 16]
    mov rcx, QWORD PTR [rcx + 24]
    jmp .Leds_do_eq
.Leds_key_ev:
    mov edx, 2
    mov rcx, QWORD PTR [rcx + 40]
.Leds_do_eq:
    mov rdi, QWORD PTR [rbp - 48]
    mov rsi, QWORD PTR [rbp - 56]
    call __a_event_target_eq
    test eax, eax
    je .Leds_next
    inc QWORD PTR [rbp - 24]
    mov rax, QWORD PTR [rbp - 16]
    shl rax, 6
    add rax, QWORD PTR [rip + __a_event_handlers]
    mov rdi, rax
    mov rsi, QWORD PTR [rbp - 8]
    call __a_event_invoke_one
.Leds_next:
    inc QWORD PTR [rbp - 16]
    jmp .Leds_loop
.Leds_done:
    mov rax, QWORD PTR [rbp - 24]
    leave
    ret
.Leds_bad_kind:
    mov rcx, QWORD PTR [rbp - 8]
    mov rdx, QWORD PTR [rcx + 8]
    mov QWORD PTR [rbp - 48], rdx
    mov rdi, QWORD PTR [rip + stderr]
    lea rsi, [rip + .La_fmt_bad_ev]
    xor eax, eax
    call fprintf
    mov rdi, QWORD PTR [rip + stderr]
    call fflush
    mov rdi, QWORD PTR [rbp - 48]
    xor esi, esi
    call __a_event_record_error
.Leds_zero:
    xor eax, eax
    leave
    ret

# Re-entrant deferred queue (owner thread only, protected by dispatch lock)
__a_event_reentrant_push:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov QWORD PTR [rbp - 8], rdi
    cmp QWORD PTR [rip + __a_event_reentrant_len], 1024
    jge .Lerp_overflow
    mov edi, 16
    call malloc
    test rax, rax
    je __a_error_oom
    mov QWORD PTR [rax + 0], 0
    mov rcx, QWORD PTR [rbp - 8]
    mov QWORD PTR [rax + 8], rcx
    mov rdx, QWORD PTR [rip + __a_event_reentrant_tail]
    test rdx, rdx
    je .Lerp_empty
    mov QWORD PTR [rdx + 0], rax
    mov QWORD PTR [rip + __a_event_reentrant_tail], rax
    inc QWORD PTR [rip + __a_event_reentrant_len]
    leave
    ret
.Lerp_empty:
    mov QWORD PTR [rip + __a_event_reentrant_head], rax
    mov QWORD PTR [rip + __a_event_reentrant_tail], rax
    mov QWORD PTR [rip + __a_event_reentrant_len], 1
    leave
    ret
.Lerp_overflow:
    cmp QWORD PTR [rip + __a_event_reentrant_warned], 0
    jne .Lerp_done
    mov QWORD PTR [rip + __a_event_reentrant_warned], 1
    mov rdi, QWORD PTR [rip + stderr]
    lea rsi, [rip + .La_msg_reentrant_limit]
    xor eax, eax
    call fprintf
    mov rdi, QWORD PTR [rip + stderr]
    call fflush
    lea rdi, [rip + .La_msg_reentrant_short]
    xor esi, esi
    call __a_event_record_error
.Lerp_done:
    leave
    ret

__a_event_reentrant_pop:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov rax, QWORD PTR [rip + __a_event_reentrant_head]
    test rax, rax
    je .Lerpop_empty
    mov rcx, QWORD PTR [rax + 0]
    mov rdx, QWORD PTR [rax + 8]
    mov QWORD PTR [rbp - 8], rdx
    mov QWORD PTR [rip + __a_event_reentrant_head], rcx
    test rcx, rcx
    jne .Lerpop_free
    mov QWORD PTR [rip + __a_event_reentrant_tail], 0
.Lerpop_free:
    dec QWORD PTR [rip + __a_event_reentrant_len]
    mov rdi, rax
    call free
    mov rax, QWORD PTR [rbp - 8]
    leave
    ret
.Lerpop_empty:
    xor eax, eax
    leave
    ret

__a_event_reentrant_clear:
    push rbp
    mov rbp, rsp
    sub rsp, 16
.Lerc_loop:
    call __a_event_reentrant_pop
    test rax, rax
    jne .Lerc_loop
    mov QWORD PTR [rip + __a_event_reentrant_warned], 0
    leave
    ret

# __a_event_dispatch(ev_ptr) -> matched handler count
__a_event_dispatch:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    test rdi, rdi
    je .Led_zero
    mov QWORD PTR [rbp - 8], rdi
    cmp QWORD PTR [rip + __a_event_dispatching], 0
    je .Led_acquire
    call pthread_self
    mov rdi, rax
    mov rsi, QWORD PTR [rip + __a_event_dispatch_owner]
    call pthread_equal
    test eax, eax
    je .Led_acquire
    mov rdi, QWORD PTR [rbp - 8]
    call __a_event_reentrant_push
    xor eax, eax
    leave
    ret
.Led_acquire:
    lea rdi, [rip + __a_event_dispatch_lock]
    call pthread_mutex_lock
    call pthread_self
    mov QWORD PTR [rip + __a_event_dispatch_owner], rax
    mov QWORD PTR [rip + __a_event_dispatching], 1
    mov QWORD PTR [rip + __a_event_reentrant_warned], 0
    mov rdi, QWORD PTR [rbp - 8]
    call __a_event_dispatch_single
    mov QWORD PTR [rbp - 16], rax
    mov QWORD PTR [rbp - 24], 0
.Led_drain:
    cmp QWORD PTR [rbp - 24], 1024
    jge .Led_limit
    call __a_event_reentrant_pop
    test rax, rax
    je .Led_finish
    inc QWORD PTR [rbp - 24]
    mov rdi, rax
    call __a_event_dispatch_single
    jmp .Led_drain
.Led_limit:
    cmp QWORD PTR [rip + __a_event_reentrant_head], 0
    je .Led_finish
    cmp QWORD PTR [rip + __a_event_reentrant_warned], 0
    jne .Led_clear
    mov rdi, QWORD PTR [rip + stderr]
    lea rsi, [rip + .La_msg_reentrant_limit]
    xor eax, eax
    call fprintf
    mov rdi, QWORD PTR [rip + stderr]
    call fflush
    lea rdi, [rip + .La_msg_reentrant_short]
    xor esi, esi
    call __a_event_record_error
.Led_clear:
    call __a_event_reentrant_clear
.Led_finish:
    mov QWORD PTR [rip + __a_event_dispatching], 0
    mov QWORD PTR [rip + __a_event_dispatch_owner], 0
    lea rdi, [rip + __a_event_dispatch_lock]
    call pthread_mutex_unlock
    mov rax, QWORD PTR [rbp - 16]
    leave
    ret
.Led_zero:
    xor eax, eax
    leave
    ret

# __a_event_emit(kind_str, target_tag, target_val, label_hint) -> matched count
__a_event_emit:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    call __a_event_new
    mov rdi, rax
    call __a_event_dispatch
    leave
    ret

# Application FIFO event queue (thread-safe via __a_event_queue_lock)
__a_event_post:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    test rdi, rdi
    je .Lep_done
    mov QWORD PTR [rbp - 8], rdi
    lea rdi, [rip + __a_event_queue_lock]
    call pthread_mutex_lock
    cmp QWORD PTR [rip + __a_event_queue_len], 4096
    jge .Lep_overflow
    mov edi, 16
    call malloc
    test rax, rax
    je __a_error_oom
    mov QWORD PTR [rax + 0], 0
    mov rcx, QWORD PTR [rbp - 8]
    mov QWORD PTR [rax + 8], rcx
    mov rdx, QWORD PTR [rip + __a_event_queue_tail]
    test rdx, rdx
    je .Lep_empty
    mov QWORD PTR [rdx + 0], rax
    mov QWORD PTR [rip + __a_event_queue_tail], rax
    inc QWORD PTR [rip + __a_event_queue_len]
    jmp .Lep_unlock
.Lep_empty:
    mov QWORD PTR [rip + __a_event_queue_head], rax
    mov QWORD PTR [rip + __a_event_queue_tail], rax
    mov QWORD PTR [rip + __a_event_queue_len], 1
.Lep_unlock:
    lea rdi, [rip + __a_event_queue_lock]
    call pthread_mutex_unlock
.Lep_done:
    leave
    ret
.Lep_overflow:
    lea rdi, [rip + __a_event_queue_lock]
    call pthread_mutex_unlock
    mov rdi, QWORD PTR [rip + stderr]
    lea rsi, [rip + .La_msg_queue_limit]
    xor eax, eax
    call fprintf
    mov rdi, QWORD PTR [rip + stderr]
    call fflush
    lea rdi, [rip + .La_msg_queue_short]
    xor esi, esi
    call __a_event_record_error
    leave
    ret

__a_event_pop_internal:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    lea rdi, [rip + __a_event_queue_lock]
    call pthread_mutex_lock
    mov rax, QWORD PTR [rip + __a_event_queue_head]
    test rax, rax
    je .Lepop_empty
    mov rcx, QWORD PTR [rax + 0]
    mov rdx, QWORD PTR [rax + 8]
    mov QWORD PTR [rbp - 8], rdx
    mov QWORD PTR [rip + __a_event_queue_head], rcx
    test rcx, rcx
    jne .Lepop_free
    mov QWORD PTR [rip + __a_event_queue_tail], 0
.Lepop_free:
    dec QWORD PTR [rip + __a_event_queue_len]
    mov rdi, rax
    call free
    lea rdi, [rip + __a_event_queue_lock]
    call pthread_mutex_unlock
    mov rax, QWORD PTR [rbp - 8]
    leave
    ret
.Lepop_empty:
    lea rdi, [rip + __a_event_queue_lock]
    call pthread_mutex_unlock
    xor eax, eax
    leave
    ret

__a_event_pending:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    lea rdi, [rip + __a_event_queue_lock]
    call pthread_mutex_lock
    mov rax, QWORD PTR [rip + __a_event_queue_len]
    mov QWORD PTR [rbp - 8], rax
    lea rdi, [rip + __a_event_queue_lock]
    call pthread_mutex_unlock
    mov rax, QWORD PTR [rbp - 8]
    leave
    ret

__a_event_step:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    call __a_event_pop_internal
    test rax, rax
    je .Lestep_none
    mov rdi, rax
    call __a_event_dispatch
    mov eax, 1
    leave
    ret
.Lestep_none:
    xor eax, eax
    leave
    ret

__a_event_loop:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov QWORD PTR [rip + __a_event_quit_flag], 0
    mov QWORD PTR [rbp - 8], 0
.Leloop_iter:
    cmp QWORD PTR [rip + __a_event_quit_flag], 0
    jne .Leloop_done
    cmp QWORD PTR [rbp - 8], 65536
    jge .Leloop_limit
    call __a_event_pop_internal
    test rax, rax
    je .Leloop_done
    inc QWORD PTR [rbp - 8]
    mov rdi, rax
    call __a_event_dispatch
    jmp .Leloop_iter
.Leloop_limit:
    call __a_event_pending
    test rax, rax
    je .Leloop_done
    mov rdi, QWORD PTR [rip + stderr]
    lea rsi, [rip + .La_msg_loop_limit]
    xor eax, eax
    call fprintf
    mov rdi, QWORD PTR [rip + stderr]
    call fflush
    lea rdi, [rip + .La_msg_loop_short]
    xor esi, esi
    call __a_event_record_error
.Leloop_done:
    mov rax, QWORD PTR [rbp - 8]
    leave
    ret

__a_event_quit:
    mov QWORD PTR [rip + __a_event_quit_flag], 1
    ret

__a_event_should_quit:
    cmp QWORD PTR [rip + __a_event_quit_flag], 0
    setne al
    movzx eax, al
    ret

__a_event_reset:
    push rbp
    mov rbp, rsp
    sub rsp, 16
.Leres_q:
    call __a_event_pop_internal
    test rax, rax
    jne .Leres_q
    mov QWORD PTR [rip + __a_event_quit_flag], 0
    mov QWORD PTR [rip + __a_ev_error_total], 0
    mov rax, QWORD PTR [rip + __a_event_last_error_buf]
    test rax, rax
    je .Leres_done
    mov BYTE PTR [rax], 0
.Leres_done:
    leave
    ret

__a_event_shutdown_cleanup:
    push rbp
    mov rbp, rsp
    sub rsp, 16
.Lesc_q:
    call __a_event_pop_internal
    test rax, rax
    jne .Lesc_q
    call __a_event_reentrant_clear
    mov rdi, QWORD PTR [rip + __a_event_handlers]
    test rdi, rdi
    je .Lesc_errbuf
    call free
    mov QWORD PTR [rip + __a_event_handlers], 0
    mov QWORD PTR [rip + __a_ev_handler_total], 0
    mov QWORD PTR [rip + __a_event_handler_cap], 0
.Lesc_errbuf:
    mov rdi, QWORD PTR [rip + __a_event_last_error_buf]
    test rdi, rdi
    je .Lesc_fin
    call free
    mov QWORD PTR [rip + __a_event_last_error_buf], 0
.Lesc_fin:
    leave
    ret

# __a_event_handler_fail(msg_ptr, is_raw): report handler error and longjmp
# Note: may be reached via jmp from __a_fail_raw (which itself may be reached via
# conditional jump from __a_error_*), so force 16-byte stack alignment explicitly.
__a_event_handler_fail:
    and rsp, -16
    sub rsp, 32
    mov QWORD PTR [rsp + 0], rdi
    mov QWORD PTR [rsp + 8], rsi
.Lehf_unlock_loop:
    mov rax, QWORD PTR [rip + __a_print_lock_held]
    cmp rax, QWORD PTR [rip + __a_handler_lock_base]
    jle .Lehf_unlocked
    dec QWORD PTR [rip + __a_print_lock_held]
    lea rdi, [rip + __a_print_lock]
    call pthread_mutex_unlock
    jmp .Lehf_unlock_loop
.Lehf_unlocked:
    mov rdx, QWORD PTR [rip + __a_handler_label]
    test rdx, rdx
    jne .Lehf_have_label
    lea rdx, [rip + .La_ev_unknown]
.Lehf_have_label:
    mov QWORD PTR [rsp + 16], rdx
    cmp QWORD PTR [rsp + 8], 0
    jne .Lehf_raw
    mov rdi, QWORD PTR [rip + stderr]
    lea rsi, [rip + .La_fmt_ev_fail]
    mov rcx, QWORD PTR [rsp + 0]
    xor eax, eax
    call fprintf
    mov rdi, QWORD PTR [rip + stderr]
    call fflush
    mov rdi, QWORD PTR [rsp + 0]
    xor esi, esi
    call __a_event_record_error
    jmp .Lehf_jump
.Lehf_raw:
    mov rcx, QWORD PTR [rsp + 0]
    add rcx, 7
    mov QWORD PTR [rsp + 24], rcx
    mov rdi, QWORD PTR [rip + stderr]
    lea rsi, [rip + .La_fmt_ev_raw]
    mov rdx, QWORD PTR [rsp + 16]
    xor eax, eax
    call fprintf
    mov rdi, QWORD PTR [rip + stderr]
    call fflush
    mov rdi, QWORD PTR [rsp + 24]
    mov esi, 1
    call __a_event_record_error
.Lehf_jump:
    mov rdi, QWORD PTR [rip + __a_handler_jmpbuf]
    mov esi, 1
    call longjmp

# --------------------------------------------------------- fatal diagnostics
# __a_fail_raw(message): print to stderr, exit 1 (or isolate inside handler)
__a_fail_raw:
    cmp QWORD PTR [rip + __a_in_event_handler], 0
    jne .Lfail_raw_handler
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov QWORD PTR [rbp - 8], rdi
    mov rdi, r15
    call __a_buf_flush
    mov rdi, QWORD PTR [rbp - 8]
    mov rdx, rdi
    mov rax, QWORD PTR [rip + stderr]
    mov rdi, rax
    lea rsi, [rip + .La_fmt_err]
    xor eax, eax
    call fprintf
    mov edi, 1
    call exit
.Lfail_raw_handler:
    mov esi, 1
    jmp __a_event_handler_fail

# __a_fail_exit(message): print "error: <message>", exit 1 (or isolate inside handler)
__a_fail_exit:
    cmp QWORD PTR [rip + __a_in_event_handler], 0
    jne .Lfail_exit_handler
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov QWORD PTR [rbp - 8], rdi
    mov rdi, r15
    call __a_buf_flush
    mov rdi, QWORD PTR [rbp - 8]
    mov rdx, rdi
    mov rax, QWORD PTR [rip + stderr]
    mov rdi, rax
    lea rsi, [rip + .La_fmt_fail]
    xor eax, eax
    call fprintf
    mov edi, 1
    call exit
.Lfail_exit_handler:
    xor esi, esi
    jmp __a_event_handler_fail

__a_error_index:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    lea rdi, [rip + .La_msg_index]
    call __a_fail_raw
    leave
    ret

__a_error_div_zero:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    lea rdi, [rip + .La_msg_div]
    call __a_fail_raw
    leave
    ret

__a_error_type:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    lea rdi, [rip + .La_msg_type]
    call __a_fail_raw
    leave
    ret

__a_error_random:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    lea rdi, [rip + .La_msg_random]
    call __a_fail_raw
    leave
    ret

__a_error_oom:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov QWORD PTR [rip + __a_in_event_handler], 0
    lea rdi, [rip + .La_msg_oom]
    call __a_fail_raw
    leave
    ret
"#;

pub const RODATA: &str = r#"
.La_empty_str: .asciz ""
.La_fmt_s: .asciz "%s"
.La_fmt_i: .asciz "%lld"
.La_fmt_d: .asciz "%.15g"
.La_fmt_p: .asciz "0x%llx"
.La_fmt_nl: .asciz "\n"
.La_newline_bytes: .ascii "\n"
.La_fmt_err: .asciz "%s"
.La_fmt_fail: .asciz "error: %s\n"
.La_fmt_ev_fail: .asciz "error: [event %s] %s\n"
.La_fmt_ev_raw: .asciz "error: [event %s] %s"
.La_fmt_bad_ev: .asciz "error: unsupported runtime event type '%s'\n"
.La_on: .asciz "on"
.La_off: .asciz "off"
.La_lbracket: .asciz "["
.La_rbracket: .asciz "]"
.La_comma: .asciz ", "
.La_opaque: .asciz "<value>"
.La_ok_prefix: .asciz "ok "
.La_err_prefix: .asciz "failed: "
.La_ev_print_pre: .asciz "event("
.La_ev_print_mid: .asciz ", target="
.La_ev_print_end: .asciz ")"
.La_ev_print_null: .asciz "event(none)"
.La_ev_press: .asciz "press"
.La_ev_release: .asciz "release"
.La_ev_click: .asciz "click"
.La_ev_key: .asciz "key"
.La_ev_change: .asciz "change"
.La_ev_submit: .asciz "submit"
.La_ev_close: .asciz "close"
.La_ev_resize: .asciz "resize"
.La_ev_unknown: .asciz "<handler>"
.La_neg_zero: .quad 0x8000000000000000
.La_msg_index: .asciz "error: array index out of bounds\n"
.La_msg_div: .asciz "error: division by zero\n"
.La_msg_type: .asciz "error: array element type mismatch\n"
.La_msg_random: .asciz "error: random range invalid (min > max)\n"
.La_msg_oom: .asciz "error: out of memory\n"
.La_msg_reentrant_limit: .asciz "error: maximum re-entrant event dispatch depth (1024) exceeded\n"
.La_msg_reentrant_short: .asciz "maximum re-entrant event dispatch depth (1024) exceeded"
.La_msg_queue_limit: .asciz "error: event queue limit (4096) exceeded\n"
.La_msg_queue_short: .asciz "event queue limit (4096) exceeded"
.La_msg_loop_limit: .asciz "error: event loop step limit (65536) exceeded\n"
.La_msg_loop_short: .asciz "event loop step limit (65536) exceeded"
"#;

pub const BSS: &str = r#"
__a_print_lock_held: .skip 8
__a_event_handlers: .skip 8
__a_ev_handler_total: .skip 8
__a_event_handler_cap: .skip 8
__a_event_queue_head: .skip 8
__a_event_queue_tail: .skip 8
__a_event_queue_len: .skip 8
__a_event_reentrant_head: .skip 8
__a_event_reentrant_tail: .skip 8
__a_event_reentrant_len: .skip 8
__a_event_reentrant_warned: .skip 8
__a_event_dispatching: .skip 8
__a_event_dispatch_owner: .skip 8
__a_event_quit_flag: .skip 8
__a_ev_error_total: .skip 8
__a_event_last_error_buf: .skip 8
__a_in_event_handler: .skip 8
__a_handler_jmpbuf: .skip 8
__a_handler_label: .skip 8
__a_handler_lock_base: .skip 8
.balign 16
__a_event_queue_lock: .skip 40
__a_event_dispatch_lock: .skip 40
"#;
