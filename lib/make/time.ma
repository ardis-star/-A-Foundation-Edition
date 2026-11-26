// -A Foundation :: make.time
//
// Clocks, sleeping, stopwatches and the calendar arithmetic needed to turn a
// timestamp into something a human can read.
//
//     import make.time
//     block main(1) {
//         set started = make.time.now_ms()
//         @sleep_ms(5)
//         aout("waited ", A, make.time.since_ms(started), " ms")
//     }

module make.time

import make.string

// ------------------------------------------------------------------- clocks

/// Milliseconds since the Unix epoch (wall clock).
pub reuse now_ms() -> int { return @time_ms() }

/// Nanoseconds since the Unix epoch.
pub reuse now_ns() -> int { return @time_ns() }

/// Monotonic nanoseconds, for measuring durations (never goes backwards).
pub reuse mono_ns() -> int { return @mono_ns() }

/// Milliseconds since an earlier `mono_ns()` or `now_ms()` reading.
pub reuse since_ms(started_ms: int) -> int { return now_ms() - started_ms }

pub reuse sleep_ms(milliseconds: int) {
    when milliseconds > 0 { @sleep_ms(milliseconds) }
}

pub reuse sleep_seconds(seconds: int) { sleep_ms(seconds * 1000) }

/// Seconds since the epoch.
pub reuse now_seconds() -> int { return now_ms() / 1000 }

// -------------------------------------------------------------- stopwatches

pub struct Stopwatch {
    started: int
    last: int
    was_started: bool
}

pub reuse stopwatch() -> Stopwatch {
    return Stopwatch { started = mono_ns(), last = mono_ns(), was_started = on }
}

impl Stopwatch {
    /// Start (or restart) the watch.
    reuse start(self) {
        setc s = self
        s.started = mono_ns()
        s.last = s.started
        s.was_started = on
    }

    /// Milliseconds recorded since `start()` or the last `lap()`.
    reuse elapsed_ms(self) -> int {
        when self.was_started == off { return 0 }
        return (mono_ns() - self.started) / 1000000
    }

    /// Milliseconds since the last lap, and restart the lap.
    reuse lap_ms(self) -> int {
        setc s = self
        when s.was_started == off { return 0 }
        set current = mono_ns()
        set span = (current - s.last) / 1000000
        s.last = current
        return span
    }

    /// Milliseconds elapsed as a double, for sub-millisecond measurements.
    reuse elapsed_exact_ms(self) -> double {
        when self.was_started == off { return 0.0 }
        return @to_double(mono_ns() - self.started) / 1000000.0
    }
}

// ---------------------------------------------------------------- formatting

/// "350ms", "1.25s", "2m 5s", "3h 4m".
pub reuse format_duration(milliseconds: int) -> string {
    setc ms = milliseconds
    when ms < 0 { ms = -ms }
    when ms < 1000 {
        return @str_concat(@str_from_int(ms), "ms")
    }
    when ms < 60000 {
        set seconds = @to_double(ms) / 1000.0
        return @str_concat(make.string.from_double_fixed(seconds, 2), "s")
    }
    set total_seconds = ms / 1000
    when total_seconds < 3600 {
        set minutes = total_seconds / 60
        set seconds = total_seconds - minutes * 60
        setc out = @str_from_int(minutes)
        out = @str_concat(out, "m ")
        out = @str_concat(out, @str_from_int(seconds))
        out = @str_concat(out, "s")
        return out
    }
    set hours = total_seconds / 3600
    set minutes = (total_seconds - hours * 3600) / 60
    setc out = @str_from_int(hours)
    out = @str_concat(out, "h ")
    out = @str_concat(out, @str_from_int(minutes))
    out = @str_concat(out, "m")
    return out
}

/// Days since the epoch for a wall-clock millisecond value.
pub reuse days_from_ms(milliseconds: int) -> int {
    set seconds = milliseconds / 1000
    when seconds >= 0 { return seconds / 86400 }
    return (seconds - 86399) / 86400
}

/// Civil date for a day number, using Howard Hinnant's algorithm.
/// Returns `[year, month, day]`.
pub reuse civil_from_days(days: int) -> [int] {
    setc z = days + 719468
    setc era = z / 146097
    when z < 0 { era = (z - 146096) / 146097 }
    set doe = z - era * 146097
    set yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
    setc year = yoe + era * 400
    set doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
    set mp = (5 * doy + 2) / 153
    set day = doy - (153 * mp + 2) / 5 + 1
    setc month = mp + 3
    when month > 12 { month = month - 12 }
    when month <= 2 { year = year + 1 }
    return [year, month, day]
}

/// `[hour, minute, second]` of a wall-clock millisecond value, UTC.
pub reuse clock_from_ms(milliseconds: int) -> [int] {
    set seconds = milliseconds / 1000
    setc rest = seconds % 86400
    when rest < 0 { rest = rest + 86400 }
    return [rest / 3600, (rest % 3600) / 60, rest % 60]
}

/// "2026-11-24 13:54:12" in UTC.
pub reuse format_utc(milliseconds: int) -> string {
    set date = civil_from_days(days_from_ms(milliseconds))
    set clock = clock_from_ms(milliseconds)
    setc out = pad4(date[1])
    out = @str_concat(out, "-")
    out = @str_concat(out, pad2(date[2]))
    out = @str_concat(out, "-")
    out = @str_concat(out, pad2(date[3]))
    out = @str_concat(out, " ")
    out = @str_concat(out, pad2(clock[1]))
    out = @str_concat(out, ":")
    out = @str_concat(out, pad2(clock[2]))
    out = @str_concat(out, ":")
    out = @str_concat(out, pad2(clock[3]))
    return out
}

/// "2026-11-24" in UTC.
pub reuse format_date_utc(milliseconds: int) -> string {
    set date = civil_from_days(days_from_ms(milliseconds))
    setc out = pad4(date[1])
    out = @str_concat(out, "-")
    out = @str_concat(out, pad2(date[2]))
    out = @str_concat(out, "-")
    out = @str_concat(out, pad2(date[3]))
    return out
}

/// "13:54:12" in UTC.
pub reuse format_clock_utc(milliseconds: int) -> string {
    set clock = clock_from_ms(milliseconds)
    setc out = pad2(clock[1])
    out = @str_concat(out, ":")
    out = @str_concat(out, pad2(clock[2]))
    out = @str_concat(out, ":")
    out = @str_concat(out, pad2(clock[3]))
    return out
}

reuse pad2(value: int) -> string {
    when value < 10 {
        return @str_concat("0", @str_from_int(value))
    }
    return @str_from_int(value)
}

reuse pad4(value: int) -> string {
    setc text = @str_from_int(value)
    setc out = text
    loop {
        while out.length < 4 {
            out = @str_concat("0", out)
        }
    }
    return out
}

/// ISO-8601-ish timestamp for the current instant.
pub reuse stamp() -> string { return format_utc(now_ms()) }

/// A file-name-safe timestamp: "20261124-135412".
pub reuse stamp_compact() -> string {
    set now = now_ms()
    set date = civil_from_days(days_from_ms(now))
    set clock = clock_from_ms(now)
    setc out = pad4(date[1])
    out = @str_concat(out, pad2(date[2]))
    out = @str_concat(out, pad2(date[3]))
    out = @str_concat(out, "-")
    out = @str_concat(out, pad2(clock[1]))
    out = @str_concat(out, pad2(clock[2]))
    out = @str_concat(out, pad2(clock[3]))
    return out
}
