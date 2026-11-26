// -A Foundation :: make.file
//
// Reading, writing and inspecting files, plus the path arithmetic that every
// program ends up needing.
//
//     import make.file
//     block main(1) {
//         when make.file.write("out.txt", "hello") { aout("written") }
//         aout(A, make.file.read("out.txt"))
//     }

module make.file

import make.collections
import make.string

// ------------------------------------------------------------------- reading

/// Whole file as text, or `fail` with the path in the message.
pub reuse read(path: string) {
    when exists(path) == off {
        fail @str_concat("cannot read ", @str_concat(path, ": no such file"))
    }
    when is_directory(path) {
        fail @str_concat("cannot read ", @str_concat(path, ": it is a directory"))
    }
    return @str_concat("", @file_read(path))
}

/// Whole file as text, or `fallback` when it cannot be read.
pub reuse read_or(path: string, fallback: string) -> string {
    when exists(path) == off { return fallback }
    when is_directory(path) { return fallback }
    return @str_concat("", @file_read(path))
}

/// The file's lines, without their terminators.
pub reuse read_lines(path: string) {
    set text = read(path)?
    return make.string.lines(text)
}

/// Raw bytes of a file, up to `limit`.
pub reuse read_bytes(path: string, limit: int) -> ptr<int> {
    set buffer = @alloc(limit + 1)
    set got = @file_read_bytes(path, buffer, limit)
    @mem_write8_at(buffer, got, 0)
    return buffer
}

// ------------------------------------------------------------------- writing

pub reuse write(path: string, text: string) -> bool {
    return @file_write(path, text)
}

pub reuse append(path: string, text: string) -> bool {
    return @file_append(path, text)
}

/// Write each item of `lines` followed by a newline.
pub reuse write_lines(path: string, lines: [string]) -> bool {
    setc out = ""
    setc i = 1
    loop {
        while i <= lines.length {
            out = @str_concat(out, lines[i])
            out = @str_concat(out, "\n")
            i = i + 1
        }
    }
    return @file_write(path, out)
}

/// Write `lines` to the file, replacing it, and return the bytes written.
pub reuse write_bytes(path: string, buffer: ptr<int>, length: int) -> bool {
    return @file_write_bytes(path, buffer, length)
}

// -------------------------------------------------------------- inspecting

pub reuse exists(path: string) -> bool { return @file_exists(path) }

pub reuse size(path: string) -> int { return @file_size(path) }

pub reuse is_empty(path: string) -> bool {
    when exists(path) == off { return on }
    return @file_size(path) == 0
}

/// Directories look like files that cannot be read as text and that contain
/// entries; `true` when `@dir_list` finds anything (or the path ends in a
/// separator).
pub reuse is_directory(path: string) -> bool {
    when exists(path) == off { return off }
    when make.string.ends_with(path, "/") { return on }
    set entries = @dir_list(path)
    when entries.length > 0 { return on }
    // An empty directory and an empty file look alike; treat a zero-size path
    // that was not written as a directory only when it truly has no content.
    return off
}

pub reuse delete(path: string) -> bool { return @file_delete(path) }

pub reuse rename(from: string, to: string) -> bool { return @file_rename(from, to) }

pub reuse make_directory(path: string) -> bool { return @dir_make(path) }

/// Create every missing parent directory of `path`.
pub reuse make_parents(path: string) -> bool {
    set parts = make.string.split(directory(path), "/")
    setc built = ""
    setc i = 1
    loop {
        while i <= parts.length {
            when parts[i].length > 0 {
                built = @str_concat(built, @str_concat("/", parts[i]))
                when exists(built) == off { @dir_make(built) }
            }
            i = i + 1
        }
    }
    return exists(directory(path))
}

/// Entry names in a directory (no paths), sorted.
pub reuse list(path: string) -> [string] {
    set entries = @dir_list(path)
    return make.collections.sort_strings(entries)
}

// ---------------------------------------------------------------------- paths

pub reuse directory(path: string) -> string {
    set cut = make.string.last_index_of(path, "/")
    when cut < 0 { return "." }
    when cut == 0 { return "/" }
    return @str_slice(path, 0, cut)
}

pub reuse file_name(path: string) -> string {
    set cut = make.string.last_index_of(path, "/")
    when cut < 0 { return path }
    return @str_slice(path, cut + 1, path.length - cut - 1)
}

/// File name without its extension ("report.txt" -> "report").
pub reuse stem(path: string) -> string {
    set name = file_name(path)
    set dot = make.string.last_index_of(name, ".")
    when dot <= 0 { return name }
    return @str_slice(name, 0, dot)
}

/// Extension without the dot ("a/b/report.txt" -> "txt"), or "".
pub reuse extension(path: string) -> string {
    set name = file_name(path)
    set dot = make.string.last_index_of(name, ".")
    when dot <= 0 { return "" }
    return @str_slice(name, dot + 1, name.length - dot - 1)
}

pub reuse with_extension(path: string, extension: string) -> string {
    set dir = directory(path)
    set base = stem(path)
    when dir == "." {
        return @str_concat(base, @str_concat(".", extension))
    }
    return @str_concat(dir, @str_concat("/", @str_concat(base, @str_concat(".", extension))))
}

/// Join two path fragments with exactly one separator between them.
pub reuse join(first: string, second: string) -> string {
    when first.length == 0 { return second }
    when second.length == 0 { return first }
    when make.string.ends_with(first, "/") { return @str_concat(first, second) }
    return @str_concat(first, @str_concat("/", second))
}

/// Join three fragments.
pub reuse join3(first: string, second: string, third: string) -> string {
    return join(join(first, second), third)
}

/// Absolute path of a relative one (`.` and `..` resolved lexically).
pub reuse absolute(path: string) -> string {
    setc full = path
    when make.string.starts_with(path, "/") == off {
        full = join(@cwd(), path)
    }
    set parts = make.string.split(full, "/")
    setc out = make.collections.string_list()
    setc i = 1
    loop {
        while i <= parts.length {
            set part = parts[i]
            when part.length > 0 {
                when part == "." {
                    // Dropped: a current-directory part adds nothing.
                }
                anyelse {
                    when part == ".." {
                        when out.length > 0 { remove out[out.length] }
                    }
                    anyelse { insert out = part }
                }
            }
            i = i + 1
        }
    }
    setc rebuilt = ""
    setc k = 1
    loop {
        while k <= out.length {
            rebuilt = @str_concat(rebuilt, @str_concat("/", out[k]))
            k = k + 1
        }
    }
    when rebuilt.length == 0 { return "/" }
    return rebuilt
}

pub reuse is_absolute(path: string) -> bool {
    return make.string.starts_with(path, "/")
}

/// True when both paths name the same file after resolution.
pub reuse same_path(left: string, right: string) -> bool {
    return absolute(left) == absolute(right)
}
