// -A Foundation :: make.system
//
// Environment, platform facts and process helpers.
//
//     import make.system
//     block main(1) {
//         aout(make.system.platform(), " ", A, make.system.cpu_count())
//     }

module make.system

import make.string

// ------------------------------------------------------------------ platform

/// "linux" on the platforms Foundation supports.
pub reuse platform() -> string { return "linux" }

/// "x86_64" when running on the 64-bit x86 backend.
pub reuse arch() -> string { return "x86_64" }

pub reuse is_linux() -> bool { return on }

pub reuse path_separator() -> string { return "/" }

pub reuse line_ending() -> string { return "\n" }

/// "linux-x86_64".
pub reuse triple() -> string { return "linux-x86_64" }

// --------------------------------------------------------------- environment

/// Value of an environment variable, or "" when unset.
pub reuse env(name: string) -> string { return @env(name) }

pub reuse env_or(name: string, fallback: string) -> string {
    set value = @env(name)
    when value.length == 0 { return fallback }
    return value
}

pub reuse has_env(name: string) -> bool { return @env(name).length > 0 }

/// Home directory from `$HOME`, or "." when unset.
pub reuse home() -> string { return env_or("HOME", ".") }

/// The system temporary directory, honouring `$TMPDIR`.
pub reuse temp_dir() -> string {
    set dir = env_or("TMPDIR", "")
    when dir.length > 0 {
        when make.string.ends_with(dir, "/") { return @str_slice(dir, 0, dir.length - 1) }
        return dir
    }
    return "/tmp"
}

/// Every `KEY=VALUE` entry of the environment.
pub reuse environment() -> [string] {
    return make.string.lines(@shell_read("env"))
}

/// Standard output of a shell command, without its trailing newline.
pub reuse command_output(command: string) -> string {
    return @shell_read(command)
}

// ------------------------------------------------------------------- process

pub reuse cwd() -> string { return @cwd() }

pub reuse pid() -> int { return @pid() }

pub reuse cpu_count() -> int { return @cpu_count() }

/// Exit status of a shell command (`sh -c`), 127 when it cannot be run.
pub reuse command_status(command: string) -> int { return @shell_status(command) }

pub reuse command_ok(command: string) -> bool {
    return @shell_status(command) == 0
}

/// Absolute path of an executable found on `$PATH`, or "" when missing.
pub reuse which(program: string) -> string {
    when program.length == 0 { return "" }
    when make.string.contains(program, "/") { return program }
    set direct = @shell_read(@str_concat("command -v ", program))
    when direct.length > 0 { return direct }
    set path = @env("PATH")
    when path.length == 0 { return "" }
    set parts = make.string.split(path, ":")
    setc i = 1
    setc found = ""
    loop {
        while i <= parts.length {
            when found.length == 0 {
                set candidate = @str_concat(parts[i], @str_concat("/", program))
                when @file_exists(candidate) { found = candidate }
            }
            i = i + 1
        }
    }
    return found
}

/// True when the executable is available.
pub reuse has_program(program: string) -> bool { return which(program).length > 0 }

/// Interactive-ish summary used by `minus-a doctor` output and examples.
pub reuse summary() -> [string] {
    setc out = []
    insert out = @str_concat("platform: ", triple())
    insert out = @str_concat("cpus: ", @str_from_int(cpu_count()))
    insert out = @str_concat("cwd: ", cwd())
    insert out = @str_concat("pid: ", @str_from_int(pid()))
    insert out = @str_concat("home: ", home())
    return out
}
