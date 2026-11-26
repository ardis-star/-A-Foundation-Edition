// -A Foundation :: make.string
//
// Strings are NUL-terminated UTF-8 byte sequences. Everything here works on
// bytes, which is exactly right for ASCII and safe for UTF-8 as long as you
// slice on character boundaries.
//
//     import make.string
//     block main(1) {
//         aout(make.string.upper("hello"), " ", make.string.pad_start("7", 3, "0"))
//     }

module make.string

// Byte helpers. `@str_byte` returns -1 past the end, which makes the loops below
// terminate on the terminator without a separate length check.

reuse bytes_of(s: string, index: int) -> int { return @str_byte(s, index) }

reuse is_blank(c: int) -> bool {
    when c == 32 { return on }
    when c == 9 { return on }
    when c == 10 { return on }
    when c == 13 { return on }
    return off
}

reuse build(buf: ptr<int>, n: int) -> string { return @str_from_bytes(buf, n) }

// ------------------------------------------------------------------ structure

pub reuse len(s: string) -> int { return s.length }

pub reuse is_empty(s: string) -> bool { return s.length == 0 }

pub reuse is_blank_string(s: string) -> bool {
    setc i = 0
    setc found = off
    loop {
        while i < s.length {
            when is_blank(@str_byte(s, i)) { found = on }
            i = i + 1
        }
    }
    when s.length == 0 { return on }
    return found
}

pub reuse byte_at(s: string, index: int) -> int { return @str_byte(s, index) }

/// The character at a 0-based index as a one-character string ("" past the end).
pub reuse char_at(s: string, index: int) -> string {
    when index < 0 { return "" }
    when index >= s.length { return "" }
    return @str_slice(s, index, 1)
}

pub reuse substring(s: string, start: int, length: int) -> string {
    when start < 0 { return @str_slice(s, 0, length) }
    return @str_slice(s, start, length)
}

pub reuse slice_from(s: string, start: int) -> string {
    when start <= 0 { return s }
    when start >= s.length { return "" }
    return @str_slice(s, start, s.length - start)
}

pub reuse slice_to(s: string, end: int) -> string {
    when end <= 0 { return "" }
    when end >= s.length { return s }
    return @str_slice(s, 0, end)
}

/// Everything after the first `separator` (the whole string when absent).
pub reuse after(s: string, separator: string) -> string {
    set index = @str_find(s, separator)
    when index < 0 { return s }
    return slice_from(s, index + separator.length)
}

pub reuse before(s: string, separator: string) -> string {
    set index = @str_find(s, separator)
    when index < 0 { return s }
    return slice_to(s, index)
}

pub reuse after_last(s: string, separator: string) -> string {
    set index = last_index_of(s, separator)
    when index < 0 { return s }
    return slice_from(s, index + separator.length)
}

pub reuse before_last(s: string, separator: string) -> string {
    set index = last_index_of(s, separator)
    when index < 0 { return s }
    return slice_to(s, index)
}

// ------------------------------------------------------------------ searching

pub reuse index_of(s: string, part: string) -> int { return @str_find(s, part) }

pub reuse contains(s: string, part: string) -> bool { return @str_find(s, part) >= 0 }

pub reuse starts_with(s: string, prefix: string) -> bool {
    when prefix.length > s.length { return off }
    return @str_slice(s, 0, prefix.length) == prefix
}

pub reuse ends_with(s: string, suffix: string) -> bool {
    when suffix.length > s.length { return off }
    return @str_slice(s, s.length - suffix.length, suffix.length) == suffix
}

/// 0-based index of the last occurrence, or -1.
pub reuse last_index_of(s: string, part: string) -> int {
    when part.length == 0 { return s.length }
    setc found = -1
    setc i = 0
    loop {
        while i + part.length <= s.length {
            when @str_slice(s, i, part.length) == part { found = i }
            i = i + 1
        }
    }
    return found
}

pub reuse count(s: string, part: string) -> int {
    when part.length == 0 { return 0 }
    setc total = 0
    setc i = 0
    loop {
        while i + part.length <= s.length {
            when @str_slice(s, i, part.length) == part {
                total = total + 1
                i = i + part.length
            }
            anyelse { i = i + 1 }
        }
    }
    return total
}

// --------------------------------------------------------------- transforming

pub reuse upper(s: string) -> string {
    set n = s.length
    set buf = @alloc(n + 1)
    setc i = 0
    loop {
        while i < n {
            setc c = @str_byte(s, i)
            when c >= 97 {
                when c <= 122 { c = c - 32 }
            }
            @mem_write8_at(buf, i, c)
            i = i + 1
        }
    }
    @mem_write8_at(buf, n, 0)
    return build(buf, n)
}

pub reuse lower(s: string) -> string {
    set n = s.length
    set buf = @alloc(n + 1)
    setc i = 0
    loop {
        while i < n {
            setc c = @str_byte(s, i)
            when c >= 65 {
                when c <= 90 { c = c + 32 }
            }
            @mem_write8_at(buf, i, c)
            i = i + 1
        }
    }
    @mem_write8_at(buf, n, 0)
    return build(buf, n)
}

pub reuse capitalize(s: string) -> string {
    when s.length == 0 { return s }
    return @str_concat(upper(char_at(s, 0)), lower(slice_from(s, 1)))
}

pub reuse reverse(s: string) -> string {
    set n = s.length
    set buf = @alloc(n + 1)
    setc i = 0
    loop {
        while i < n {
            @mem_write8_at(buf, i, @str_byte(s, n - 1 - i))
            i = i + 1
        }
    }
    @mem_write8_at(buf, n, 0)
    return build(buf, n)
}

pub reuse trim_start(s: string) -> string {
    setc i = 0
    setc scanning = on
    loop {
        while scanning {
            when i < s.length {
                when is_blank(@str_byte(s, i)) { i = i + 1 }
                anyelse { scanning = off }
            }
            anyelse { scanning = off }
        }
    }
    return slice_from(s, i)
}

pub reuse trim_end(s: string) -> string {
    setc end = s.length
    setc scanning = on
    loop {
        while scanning {
            when end > 0 {
                when is_blank(@str_byte(s, end - 1)) { end = end - 1 }
                anyelse { scanning = off }
            }
            anyelse { scanning = off }
        }
    }
    return @str_slice(s, 0, end)
}

pub reuse trim(s: string) -> string { return trim_end(trim_start(s)) }

pub reuse repeat(s: string, times: int) -> string {
    when times <= 0 { return "" }
    set n = s.length * times
    set buf = @alloc(n + 1)
    setc i = 0
    loop {
        while i < n {
            @mem_write8_at(buf, i, @str_byte(s, i % s.length))
            i = i + 1
        }
    }
    @mem_write8_at(buf, n, 0)
    return build(buf, n)
}

pub reuse pad_start(s: string, width: int, fill: string) -> string {
    when s.length >= width { return s }
    when fill.length == 0 { return s }
    set need = width - s.length
    setc padding = ""
    when need <= fill.length { padding = @str_slice(fill, 0, need) }
    anyelse { padding = repeat(@str_slice(fill, 0, 1), need) }
    return @str_concat(padding, s)
}

pub reuse pad_end(s: string, width: int, fill: string) -> string {
    when s.length >= width { return s }
    when fill.length == 0 { return s }
    set need = width - s.length
    setc padding = ""
    when need <= fill.length { padding = @str_slice(fill, 0, need) }
    anyelse { padding = repeat(@str_slice(fill, 0, 1), need) }
    return @str_concat(s, padding)
}

/// Shorten to `width`, ending with `ellipsis` when it had to be cut.
pub reuse truncate(s: string, width: int, ellipsis: string) -> string {
    when s.length <= width { return s }
    when width <= ellipsis.length { return @str_slice(s, 0, width) }
    return @str_concat(@str_slice(s, 0, width - ellipsis.length), ellipsis)
}

/// Replace every occurrence of `from` with `to`.
pub reuse replace(s: string, from: string, to: string) -> string {
    when from.length == 0 { return s }
    when contains(s, from) == off { return s }
    set buf = @alloc(s.length * (to.length + 1) + 1)
    setc n = 0
    setc i = 0
    loop {
        while i < s.length {
            when @str_slice(s, i, from.length) == from {
                setc k = 0
                loop {
                    while k < to.length {
                        @mem_write8_at(buf, n, @str_byte(to, k))
                        n = n + 1
                        k = k + 1
                    }
                }
                i = i + from.length
            }
            anyelse {
                @mem_write8_at(buf, n, @str_byte(s, i))
                n = n + 1
                i = i + 1
            }
        }
    }
    @mem_write8_at(buf, n, 0)
    return build(buf, n)
}

// ------------------------------------------------------------------ splitting

/// Split on `separator`; the separator itself never appears in the result.
pub reuse split(s: string, separator: string) -> [string] {
    setc out = []
    when separator.length == 0 {
        setc k = 0
        loop {
            while k < s.length {
                insert out = char_at(s, k)
                k = k + 1
            }
        }
        return out
    }
    setc start = 0
    setc i = 0
    loop {
        while i + separator.length <= s.length {
            when @str_slice(s, i, separator.length) == separator {
                insert out = @str_slice(s, start, i - start)
                i = i + separator.length
                start = i
            }
            anyelse { i = i + 1 }
        }
    }
    insert out = slice_from(s, start)
    return out
}

/// Split on runs of whitespace, dropping empty pieces.
pub reuse words(s: string) -> [string] {
    setc out = []
    setc start = 0
    setc i = 0
    setc inside = off
    loop {
        while i < s.length {
            set c = @str_byte(s, i)
            when is_blank(c) {
                when inside {
                    insert out = @str_slice(s, start, i - start)
                    inside = off
                }
            }
            anyelse {
                when inside == off {
                    start = i
                    inside = on
                }
            }
            i = i + 1
        }
    }
    when inside { insert out = @str_slice(s, start, i - start) }
    return out
}

/// Split into lines on `\n`, dropping one trailing `\r` from each line.
pub reuse lines(s: string) -> [string] {
    setc raw = split(s, "\n")
    setc out = []
    setc i = 1
    loop {
        while i <= raw.length {
            setc piece = raw[i]
            when ends_with(piece, "\r") {
                piece = @str_slice(piece, 0, piece.length - 1)
            }
            when i < raw.length { insert out = piece }
            anyelse {
                when piece.length > 0 { insert out = piece }
            }
            i = i + 1
        }
    }
    return out
}

pub reuse join(parts: [string], separator: string) -> string {
    setc out = ""
    setc i = 1
    loop {
        while i <= parts.length {
            when i > 1 { out = @str_concat(out, separator) }
            out = @str_concat(out, parts[i])
            i = i + 1
        }
    }
    return out
}

// ------------------------------------------------------------------ converting

pub reuse from_int(value: int) -> string { return @str_from_int(value) }

pub reuse from_double(value: double) -> string { return @str_from_double(value) }

pub reuse from_bool(value: bool) -> string {
    when value { return "on" }
    return "off"
}

/// Format a double with a fixed number of decimals ("2.50").
pub reuse from_double_fixed(value: double, decimals: int) -> string {
    when decimals <= 0 { return @str_from_int(@to_int(@round(value))) }
    set factor = @pow(10.0, @to_double(decimals))
    set rounded = @round(value * factor) / factor
    set s = @str_from_double(rounded)
    set at = @str_find(s, ".")
    when at < 0 { return @str_concat(s, @str_concat(".", repeat("0", decimals))) }
    set have = s.length - at - 1
    when have >= decimals { return s }
    return @str_concat(s, repeat("0", decimals - have))
}

/// Parse an int, or `fail` with a message the caller can propagate with `?`.
pub reuse parse_int(text: string) {
    set t = trim(text)
    when t.length == 0 { fail "empty string is not a number" }
    setc sign = 1
    setc i = 0
    setc value = 0
    when @str_byte(t, 0) == 45 {
        sign = -1
        i = 1
    }
    anyelse {
        when @str_byte(t, 0) == 43 { i = 1 }
    }
    when t.length <= i { fail @str_concat("not an integer: '", @str_concat(t, "'")) }
    setc ok = on
    loop {
        while i < t.length {
            set c = @str_byte(t, i)
            when c < 48 { ok = off }
            when c > 57 { ok = off }
            when ok {
                value = value * 10 + (c - 48)
                i = i + 1
            }
            anyelse { i = t.length }
        }
    }
    when ok == off { fail @str_concat("not an integer: '", @str_concat(t, "'")) }
    return value * sign
}

/// Parse a double ("-1.5", "2e3", "+.5"), or `fail`.
pub reuse parse_double(text: string) {
    set t = trim(text)
    when t.length == 0 { fail "empty string is not a number" }
    setc i = 0
    setc negative = off
    set first = @str_byte(t, 0)
    when first == 45 {
        negative = on
        i = 1
    }
    anyelse {
        when first == 43 { i = 1 }
    }
    setc whole = 0.0
    setc fraction = 0.0
    setc digits = 0
    // Integer part.
    setc scanning = on
    loop {
        while scanning {
            when i < t.length {
                when is_digit_char(@str_byte(t, i)) {
                    whole = whole * 10.0 + @to_double(@str_byte(t, i) - 48)
                    digits = digits + 1
                    i = i + 1
                }
                anyelse { scanning = off }
            }
            anyelse { scanning = off }
        }
    }
    // Fractional part.
    when i < t.length {
        when @str_byte(t, i) == 46 {
            i = i + 1
            setc scale = 0.1
            setc frac_digits = 0
            scanning = on
            loop {
                while scanning {
                    when i < t.length {
                        when is_digit_char(@str_byte(t, i)) {
                            fraction = fraction + @to_double(@str_byte(t, i) - 48) * scale
                            scale = scale / 10.0
                            frac_digits = frac_digits + 1
                            i = i + 1
                        }
                        anyelse { scanning = off }
                    }
                    anyelse { scanning = off }
                }
            }
            digits = digits + frac_digits
        }
    }
    when digits == 0 { fail @str_concat("not a number: '", @str_concat(t, "'")) }
    // Optional exponent.
    setc exponent = 0
    when i < t.length {
        set mark = @str_byte(t, i)
        when mark == 101 { scanning = on }
        when mark == 69 { scanning = on }
        when scanning {
            i = i + 1
            setc exp_negative = off
            when i < t.length {
                when @str_byte(t, i) == 45 {
                    exp_negative = on
                    i = i + 1
                }
                anyelse {
                    when @str_byte(t, i) == 43 { i = i + 1 }
                }
            }
            setc exp_digits = 0
            setc exp_value = 0
            scanning = on
            loop {
                while scanning {
                    when i < t.length {
                        when is_digit_char(@str_byte(t, i)) {
                            exp_value = exp_value * 10 + (@str_byte(t, i) - 48)
                            exp_digits = exp_digits + 1
                            i = i + 1
                        }
                        anyelse { scanning = off }
                    }
                    anyelse { scanning = off }
                }
            }
            when exp_digits == 0 { fail @str_concat("not a number: '", @str_concat(t, "'")) }
            when exp_negative { exponent = -exp_value }
            anyelse { exponent = exp_value }
        }
    }
    when i != t.length { fail @str_concat("not a number: '", @str_concat(t, "'")) }
    setc value = whole + fraction
    when negative { value = -value }
    when exponent != 0 { value = value * @pow(10.0, @to_double(exponent)) }
    return value
}

pub reuse parse_bool(text: string) -> bool {
    set t = lower(trim(text))
    when t == "on" { return on }
    when t == "true" { return on }
    when t == "yes" { return on }
    when t == "1" { return on }
    return off
}

/// `255` -> `"ff"`.
pub reuse to_hex(value: int) -> string {
    set digits = "0123456789abcdef"
    setc v = value
    when v < 0 { v = -v }
    when v == 0 { return "0" }
    set buf = @alloc(24)
    setc n = 0
    loop {
        while v > 0 {
            set d = v % 16
            @mem_write8_at(buf, n, @str_byte(digits, d))
            n = n + 1
            v = v / 16
        }
    }
    // The digits were produced least-significant first: reverse them.
    setc i = 0
    setc out = @alloc(24)
    loop {
        while i < n {
            @mem_write8_at(out, i, @mem_read8_at(buf, n - 1 - i))
            i = i + 1
        }
    }
    @mem_write8_at(out, n, 0)
    return build(out, n)
}

/// Hex text to an int, or `fail`.
pub reuse from_hex(text: string) {
    set t = lower(trim(text))
    when t.length == 0 { fail "empty hex string" }
    setc i = 0
    setc value = 0
    setc bad = off
    when @str_byte(t, 0) == 35 { i = 1 }
    loop {
        while i < t.length {
            set d = hex_value(@str_byte(t, i))
            when d < 0 { bad = on }
            when d >= 0 { value = value * 16 + d }
            i = i + 1
        }
    }
    when bad { fail @str_concat("not a hex number: '", @str_concat(t, "'")) }
    return value
}

reuse hex_value(c: int) -> int {
    when c >= 48 {
        when c <= 57 { return c - 48 }
    }
    when c >= 65 {
        when c <= 70 { return c - 55 }
    }
    when c >= 97 {
        when c <= 102 { return c - 87 }
    }
    return -1
}

// ------------------------------------------------------------------ predicates

pub reuse is_digit_char(c: int) -> bool {
    when c < 48 { return off }
    when c > 57 { return off }
    return on
}

pub reuse is_alpha_char(c: int) -> bool {
    when c >= 65 {
        when c <= 90 { return on }
    }
    when c >= 97 {
        when c <= 122 { return on }
    }
    return off
}

pub reuse is_alnum_char(c: int) -> bool {
    when is_alpha_char(c) { return on }
    return is_digit_char(c)
}

/// Lexicographic comparison: -1 when `left` sorts before `right`, 0 when they
/// are equal, 1 when it sorts after. Note that the `<` and `>` operators compare
/// string *addresses* in -A Core, so use this for ordering.
pub reuse compare(left: string, right: string) -> int {
    setc n = left.length
    when right.length < n { n = right.length }
    setc i = 0
    setc verdict = 0
    setc scanning = on
    loop {
        while scanning {
            when i < n {
                set a = @str_byte(left, i)
                set b = @str_byte(right, i)
                when a < b {
                    verdict = -1
                    scanning = off
                }
                when a > b {
                    verdict = 1
                    scanning = off
                }
                i = i + 1
            }
            anyelse { scanning = off }
        }
    }
    when verdict != 0 { return verdict }
    when left.length < right.length { return -1 }
    when left.length > right.length { return 1 }
    return 0
}

pub reuse equals_ignore_case(left: string, right: string) -> bool {
    return lower(left) == lower(right)
}

pub reuse is_digits(s: string) -> bool {
    when s.length == 0 { return off }
    setc ok = on
    setc i = 0
    loop {
        while i < s.length {
            when is_digit_char(@str_byte(s, i)) == off { ok = off }
            i = i + 1
        }
    }
    return ok
}

// -------------------------------------------------------------------- encoding

/// Percent-encode everything except unreserved URL characters.
pub reuse url_encode(s: string) -> string {
    set digits = "0123456789ABCDEF"
    setc out = ""
    setc i = 0
    loop {
        while i < s.length {
            set c = @str_byte(s, i)
            setc plain = off
            when is_alnum_char(c) { plain = on }
            when c == 45 { plain = on }
            when c == 46 { plain = on }
            when c == 95 { plain = on }
            when c == 126 { plain = on }
            when plain { out = @str_concat(out, char_at(s, i)) }
            anyelse {
                set hi = char_at(digits, c / 16)
                set lo = char_at(digits, c % 16)
                out = @str_concat(out, @str_concat("%", @str_concat(hi, lo)))
            }
            i = i + 1
        }
    }
    return out
}

/// Decode percent escapes and `+`.
pub reuse url_decode(s: string) -> string {
    set n = s.length
    set buf = @alloc(n + 1)
    setc i = 0
    setc out = 0
    loop {
        while i < n {
            setc c = @str_byte(s, i)
            setc step = 1
            when c == 37 {
                when i + 2 < n {
                    set hi = hex_value(@str_byte(s, i + 1))
                    set lo = hex_value(@str_byte(s, i + 2))
                    when hi >= 0 {
                        when lo >= 0 {
                            c = hi * 16 + lo
                            step = 3
                        }
                    }
                }
            }
            when c == 43 { c = 32 }
            @mem_write8_at(buf, out, c)
            out = out + 1
            i = i + step
        }
    }
    @mem_write8_at(buf, out, 0)
    return build(buf, out)
}
