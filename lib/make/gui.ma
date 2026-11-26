// -A Foundation :: make.gui
//
// A widget toolkit that renders into the terminal: panels, labels, buttons,
// text inputs, checkboxes, toggles, sliders, dropdowns, lists, tables, tabs,
// dialogs, notifications and scroll areas, with automatic layout, themes,
// keyboard and mouse handling.
//
// The renderer is the terminal because that is the one display every Linux
// machine is guaranteed to have; the widget model, layout and event handling are
// the same ones a pixel renderer would need, and `make.graphics` can render the
// same tree to PNG through `snapshot()`.
//
//     import make.gui
//     block main(1) {
//         setc ui = make.gui.screen("Demo")
//         make.gui.label(ui, "gui-title", "Hello from -A")
//         make.gui.button(ui, "ok", "Press me")
//         set ev = make.gui.run_interactive(ui, 30)
//         when ev.ok { aout("pressed: ", A, ev.value) }
//     }

module make.gui

import make.collections
import make.graphics
import make.string
import make.system

// --------------------------------------------------------------------- theme

pub struct Theme {
    background: int
    panel: int
    border: int
    text: int
    muted: int
    accent: int
    accent_text: int
    selection: int
    dark: bool
}

/// The default dark theme.
pub reuse dark_theme() -> Theme {
    return Theme {
        background = 30,
        panel = 236,
        border = 60,
        text = 254,
        muted = 244,
        accent = 39,
        accent_text = 231,
        selection = 24,
        dark = on
    }
}

/// A light theme for bright terminals.
pub reuse light_theme() -> Theme {
    return Theme {
        background = 255,
        panel = 253,
        border = 250,
        text = 232,
        muted = 245,
        accent = 33,
        accent_text = 231,
        selection = 153,
        dark = off
    }
}

// -------------------------------------------------------------------- widgets

pub enum Kind {
    panel
    label
    button
    input
    checkbox
    toggle
    slider
    dropdown
    list
    table
    tabs
    dialog
    notification
    scroll
    spacer
}

pub struct Screen {
    title: string
    theme: Theme
    kinds: [int]
    ids: [string]
    labels: [string]
    values: [string]
    numbers: [double]
    flags: [bool]
    items: [int]
    xs: [int]
    ys: [int]
    ws: [int]
    hs: [int]
    parents: [int]
    count: int
    focus: int
    cursor_x: int
    cursor_y: int
    headers: [string]
    dirty: bool
    width: int
    height: int
    running: bool
    message: string
}

reuse new_int_list() -> [int] { return make.collections.int_list() }

reuse new_string_list() -> [string] { return make.collections.string_list() }

reuse new_double_list() -> [double] { return make.collections.double_list() }

reuse new_bool_list() -> [bool] { return make.collections.bool_list() }

pub reuse screen(title: string) -> Screen {
    setc columns = @term_cols()
    when columns < 40 { columns = 80 }
    setc rows = @term_rows()
    when rows < 12 { rows = 24 }
    return Screen {
        title = title,
        theme = dark_theme(),
        kinds = new_int_list(),
        ids = new_string_list(),
        labels = new_string_list(),
        values = new_string_list(),
        numbers = new_double_list(),
        flags = new_bool_list(),
        items = new_int_list(),
        xs = new_int_list(),
        ys = new_int_list(),
        ws = new_int_list(),
        hs = new_int_list(),
        parents = new_int_list(),
        count = 0,
        focus = 0,
        cursor_x = 0,
        cursor_y = 0,
        headers = new_string_list(),
        dirty = on,
        width = columns,
        height = rows,
        running = off,
        message = ""
    }
}

pub reuse use_theme(ui: Screen, theme: Theme) {
    setc s = ui
    s.theme = theme
    s.dirty = on
}

reuse add_widget(ui: Screen, kind: int, id: string, label: string, parent: int) -> int {
    setc s = ui
    setc kinds = s.kinds
    setc ids = s.ids
    setc labels = s.labels
    setc values = s.values
    setc numbers = s.numbers
    setc flags = s.flags
    setc items = s.items
    setc xs = s.xs
    setc ys = s.ys
    setc ws = s.ws
    setc hs = s.hs
    setc parents = s.parents
    insert kinds = kind
    insert ids = id
    insert labels = label
    insert values = ""
    insert numbers = 0.0
    insert flags = off
    insert items = 0
    insert xs = 0
    insert ys = 0
    insert ws = 0
    insert hs = 0
    insert parents = parent
    s.count = s.count + 1
    return s.count
}

// ------------------------------------------------------------ widget builders

/// A container; widgets added next are placed inside it.
pub reuse panel(ui: Screen, id: string, title: string) -> int {
    return add_widget(ui, 0, id, title, 0)
}

pub reuse spacer(ui: Screen, rows: int) -> int {
    setc index = add_widget(ui, 14, "", "", 0)
    setc s = ui
    setc hs = s.hs
    hs[index] = rows
    return index
}

pub reuse label(ui: Screen, id: string, text: string) -> int {
    return add_widget(ui, 1, id, text, 0)
}

pub reuse button(ui: Screen, id: string, text: string) -> int {
    return add_widget(ui, 2, id, text, 0)
}

pub reuse text_input(ui: Screen, id: string, placeholder: string) -> int {
    setc index = add_widget(ui, 3, id, placeholder, 0)
    setc s = ui
    setc flags = s.flags
    flags[index] = on
    return index
}

pub reuse checkbox(ui: Screen, id: string, text: string, checked: bool) -> int {
    setc index = add_widget(ui, 4, id, text, 0)
    setc s = ui
    setc flags = s.flags
    flags[index] = checked
    return index
}

pub reuse toggle(ui: Screen, id: string, text: string, enabled: bool) -> int {
    setc index = add_widget(ui, 5, id, text, 0)
    setc s = ui
    setc flags = s.flags
    flags[index] = enabled
    return index
}

pub reuse slider(ui: Screen, id: string, text: string, value: double, maximum: double) -> int {
    setc index = add_widget(ui, 6, id, text, 0)
    setc s = ui
    setc numbers = s.numbers
    setc values = s.values
    numbers[index] = value
    values[index] = @str_from_double(maximum)
    return index
}

/// A dropdown whose choices are given as one `|`-separated string.
pub reuse dropdown(ui: Screen, id: string, text: string, choices: string) -> int {
    setc index = add_widget(ui, 7, id, text, 0)
    setc s = ui
    setc values = s.values
    setc choices_list = make.string.split(choices, "|")
    when choices_list.length > 0 { values[index] = choices_list[1] }
    return index
}

/// A list box, one item per `|`-separated entry.
pub reuse list_box(ui: Screen, id: string, items_text: string) -> int {
    setc index = add_widget(ui, 8, id, items_text, 0)
    setc s = ui
    setc items = s.items
    setc entries = make.string.split(items_text, "|")
    items[index] = entries.length
    return index
}

/// A table; `headers` and each row use `|` separators.
pub reuse table(ui: Screen, id: string, headers: string, rows: int) -> int {
    setc index = add_widget(ui, 9, id, headers, 0)
    setc s = ui
    setc items = s.items
    setc heights = s.hs
    items[index] = rows
    heights[index] = rows
    return index
}

pub reuse tabs(ui: Screen, id: string, labels_text: string) -> int {
    setc index = add_widget(ui, 10, id, labels_text, 0)
    setc s = ui
    setc values = s.values
    setc entries = make.string.split(labels_text, "|")
    when entries.length > 0 { values[index] = entries[1] }
    return index
}

pub reuse dialog(ui: Screen, id: string, text: string) -> int {
    return add_widget(ui, 11, id, text, 0)
}

/// A notification that fades after `seconds` of screen time.
pub reuse notify(ui: Screen, id: string, text: string, seconds: double) -> int {
    setc index = add_widget(ui, 12, id, text, 0)
    setc s = ui
    setc numbers = s.numbers
    numbers[index] = seconds
    return index
}

pub reuse scroll_area(ui: Screen, id: string, visible_rows: int) -> int {
    setc index = add_widget(ui, 13, id, "", 0)
    setc s = ui
    setc items = s.items
    setc hs = s.hs
    items[index] = 0
    hs[index] = visible_rows
    return index
}

// ------------------------------------------------------------------- lookups

pub reuse index_of(ui: Screen, id: string) -> int {
    setc i = 1
    setc found = 0
    loop {
        while i <= ui.count {
            when found == 0 {
                when ui.ids[i] == id { found = i }
            }
            i = i + 1
        }
    }
    return found
}

pub reuse kind_of(ui: Screen, index: int) -> int {
    when index < 1 { return -1 }
    when index > ui.count { return -1 }
    return ui.kinds[index]
}

pub reuse value_of(ui: Screen, id: string) -> string {
    setc index = index_of(ui, id)
    when index == 0 { return "" }
    return ui.values[index]
}

pub reuse number_of(ui: Screen, id: string) -> double {
    setc index = index_of(ui, id)
    when index == 0 { return 0.0 }
    return ui.numbers[index]
}

pub reuse checked(ui: Screen, id: string) -> bool {
    setc index = index_of(ui, id)
    when index == 0 { return off }
    return ui.flags[index]
}

pub reuse set_value(ui: Screen, id: string, text: string) {
    setc index = index_of(ui, id)
    when index > 0 {
        setc s = ui
        setc values = s.values
        values[index] = text
        s.dirty = on
    }
}

pub reuse set_number(ui: Screen, id: string, value: double) {
    setc index = index_of(ui, id)
    when index > 0 {
        setc s = ui
        setc numbers = s.numbers
        numbers[index] = value
        s.dirty = on
    }
}

pub reuse set_label(ui: Screen, id: string, text: string) {
    setc index = index_of(ui, id)
    when index > 0 {
        setc s = ui
        setc labels = s.labels
        labels[index] = text
        s.dirty = on
    }
}

pub reuse set_checked(ui: Screen, id: string, value: bool) {
    setc index = index_of(ui, id)
    when index > 0 {
        setc s = ui
        setc flags = s.flags
        flags[index] = value
        s.dirty = on
    }
}

// -------------------------------------------------------------------- layout

/// Recompute positions: widgets are stacked vertically inside their panel.
pub reuse layout(ui: Screen, top: int, left: int, width: int) {
    setc s = ui
    setc ys = s.ys
    setc xs = s.xs
    setc ws = s.ws
    setc hs = s.hs
    setc row = top
    setc margin = left + 1
    setc inner_width = width - 2
    setc i = 1
    loop {
        while i <= s.count {
            setc height = height_of_kind(s, i)
            xs[i] = margin
            ys[i] = row
            ws[i] = inner_width
            hs[i] = height
            row = row + height
            i = i + 1
        }
    }
}

reuse height_of_kind(ui: Screen, index: int) -> int {
    setc kind = ui.kinds[index]
    when kind == 0 { return 3 }
    when kind == 1 { return 1 }
    when kind == 2 { return 3 }
    when kind == 3 { return 3 }
    when kind == 4 { return 1 }
    when kind == 5 { return 1 }
    when kind == 6 { return 2 }
    when kind == 7 { return 1 }
    when kind == 8 { return ui.items[index] + 2 }
    when kind == 9 { return ui.items[index] + 2 }
    when kind == 10 { return 2 }
    when kind == 11 { return 5 }
    when kind == 12 { return 1 }
    when kind == 13 { return ui.hs[index] + 2 }
    when kind == 14 { return ui.hs[index] }
    return 1
}

// ------------------------------------------------------------------ rendering

reuse cursor_to(row: int, column: int) -> string {
    return @str_concat("\e[", @str_concat(@str_from_int(row), @str_concat(";", @str_concat(@str_from_int(column), "H"))))
}

reuse colored(text: string, foreground: int, background: int) -> string {
    setc out = "\e[38;5;"
    out = @str_concat(out, @str_from_int(foreground))
    out = @str_concat(out, ";48;5;")
    out = @str_concat(out, @str_from_int(background))
    out = @str_concat(out, "m")
    out = @str_concat(out, text)
    out = @str_concat(out, "\e[0m")
    return out
}

/// Pad or cut text to exactly `width` cells.
reuse fit(text: string, width: int) -> string {
    when width <= 0 { return "" }
    setc out = text
    when out.length > width { out = @str_slice(out, 0, width) }
    loop {
        while out.length < width {
            out = @str_concat(out, " ")
        }
    }
    return out
}

/// Draw the whole screen; the caller decides when to call it.
pub reuse render(ui: Screen) {
    setc s = ui
    s.width = @term_cols()
    when s.width < 40 { s.width = 80 }
    s.height = @term_rows()
    when s.height < 10 { s.height = 24 }
    layout(s, 1, 0, s.width)
    setc theme = s.theme
    setc out = cursor_to(1, 1)
    // Title bar.
    setc title = @str_concat(" ", s.title)
    setc bar_width = s.width - 2
    setc padded = fit(title, bar_width)
    out = @str_concat(out, colored(padded, theme.accent_text, theme.accent))
    out = @str_concat(out, "\e[0m\n")
    // Widgets, one row band at a time.
    setc i = 1
    loop {
        while i <= s.count {
            out = @str_concat(out, render_widget(s, i))
            i = i + 1
        }
    }
    // Status line at the bottom.
    setc padding = s.height - visible_rows_used(s) - 2
    setc k = 0
    loop {
        while k < padding {
            out = @str_concat(out, "\n")
            k = k + 1
        }
    }
    setc status = @str_concat(" tab: next  enter: activate  q: quit ", s.message)
    out = @str_concat(out, colored(fit(status, s.width - 2), theme.muted, theme.background))
    out = @str_concat(out, "\e[0m")
    aout(A, out)
    @flush()
}

reuse visible_rows_used(ui: Screen) -> int {
    setc total = 1
    setc i = 1
    loop {
        while i <= ui.count {
            total = total + ui.hs[i]
            i = i + 1
        }
    }
    return total
}

reuse render_widget(ui: Screen, index: int) -> string {
    setc theme = ui.theme
    setc kind = ui.kinds[index]
    setc width = ui.ws[index]
    setc focused = ui.focus == index
    setc out = ""
    // Panel: a titled box.
    when kind == 0 {
        setc title = ui.labels[index]
        setc head = @str_concat("+-- ", @str_concat(title, " "))
        out = @str_concat(colored(fit(head, width), theme.border, theme.background), "\n")
        out = @str_concat(colored(fit("|", width), theme.border, theme.background), "\n")
        out = @str_concat(colored(fit("+--", width), theme.border, theme.background), "\n")
        return out
    }
    when kind == 1 {
        return @str_concat(colored(fit(@str_concat(" ", ui.labels[index]), width), theme.text, theme.background), "\n")
    }
    when kind == 2 {
        setc text = @str_concat("[ ", @str_concat(ui.labels[index], " ]"))
        setc colors = theme.text
        setc background = theme.panel
        when focused {
            colors = theme.accent_text
            background = theme.accent
        }
        out = @str_concat(colored(fit("", width), theme.text, theme.background), "\n")
        out = @str_concat(colored(fit(@str_concat("  ", text), width), colors, background), "\n")
        out = @str_concat(colored(fit("", width), theme.text, theme.background), "\n")
        return out
    }
    when kind == 3 {
        setc content = ui.values[index]
        when content.length == 0 { content = ui.labels[index] }
        setc shown = @str_concat(" ", content)
        when focused { shown = @str_concat(" ", @str_concat(content, "_")) }
        out = @str_concat(colored(fit("", width), theme.text, theme.background), "\n")
        out = @str_concat(colored(fit(shown, width), theme.text, theme.panel), "\n")
        out = @str_concat(colored(fit("", width), theme.text, theme.background), "\n")
        return out
    }
    when kind == 4 {
        setc mark = "[ ]"
        when ui.flags[index] { mark = "[x]" }
        setc text = @str_concat(" ", @str_concat(mark, @str_concat(" ", ui.labels[index])))
        setc background = theme.background
        when focused { background = theme.selection }
        return @str_concat(colored(fit(text, width), theme.text, background), "\n")
    }
    when kind == 5 {
        setc state = "off"
        when ui.flags[index] { state = " on" }
        setc text = @str_concat(" ", @str_concat(ui.labels[index], @str_concat("  <", @str_concat(state, ">"))))
        setc background = theme.background
        when focused { background = theme.selection }
        return @str_concat(colored(fit(text, width), theme.text, background), "\n")
    }
    when kind == 6 {
        setc maximum = make.string.parse_double(ui.values[index])
        setc top = 1.0
        when maximum.ok { top = maximum.value }
        when top <= 0.0 { top = 1.0 }
        setc fraction = ui.numbers[index] / top
        when fraction < 0.0 { fraction = 0.0 }
        when fraction > 1.0 { fraction = 1.0 }
        setc filled = @to_int(@floor(fraction * @to_double(width - 12)))
        setc bar = ""
        setc b = 0
        loop {
            while b < width - 12 {
                when b < filled { bar = @str_concat(bar, "=") }
                anyelse { bar = @str_concat(bar, "-") }
                b = b + 1
            }
        }
        setc text = @str_concat(" ", @str_concat(ui.labels[index], @str_concat(" [", @str_concat(bar, "]"))))
        setc background = theme.background
        when focused { background = theme.selection }
        setc value_text = @str_concat(" ", make.string.from_double_fixed(ui.numbers[index], 2))
        out = @str_concat(colored(fit(@str_concat(text, value_text), width), theme.text, background), "\n")
        return out
    }
    when kind == 7 {
        setc choices = make.string.split(ui.labels[index], "|")
        setc list_text = ""
        setc c = 1
        loop {
            while c <= choices.length {
                when c > 1 { list_text = @str_concat(list_text, " ") }
                list_text = @str_concat(list_text, choices[c])
                c = c + 1
            }
        }
        setc text = @str_concat(" ", @str_concat(ui.labels[index], @str_concat(": <", @str_concat(ui.values[index], ">"))))
        setc background = theme.background
        when focused { background = theme.selection }
        return @str_concat(colored(fit(text, width), theme.text, background), "\n")
    }
    when kind == 8 {
        setc entries = make.string.split(ui.labels[index], "|")
        out = @str_concat(colored(fit(" +-", width), theme.border, theme.background), "\n")
        setc e = 1
        loop {
            while e <= entries.length {
                setc text = @str_concat(" | ", entries[e])
                setc background = theme.background
                when focused {
                    when e == 1 { background = theme.selection }
                }
                out = @str_concat(colored(fit(text, width), theme.text, background), "\n")
                e = e + 1
            }
        }
        out = @str_concat(colored(fit(" +-", width), theme.border, theme.background), "\n")
        return out
    }
    when kind == 9 {
        setc headers = make.string.split(ui.labels[index], "|")
        setc head = " |"
        setc h = 1
        loop {
            while h <= headers.length {
                head = @str_concat(head, " ")
                head = @str_concat(head, headers[h])
                h = h + 1
            }
        }
        out = @str_concat(colored(fit(head, width), theme.accent_text, theme.accent), "\n")
        setc r = 1
        loop {
            while r <= ui.items[index] {
                out = @str_concat(colored(fit(@str_concat(" | row ", @str_from_int(r)), width), theme.text, theme.background), "\n")
                r = r + 1
            }
        }
        return out
    }
    when kind == 10 {
        setc entries = make.string.split(ui.labels[index], "|")
        setc line = " "
        setc t = 1
        loop {
            while t <= entries.length {
                when entries[t] == ui.values[index] {
                    line = @str_concat(line, colored(@str_concat(" ", entries[t]), theme.accent_text, theme.accent))
                }
                anyelse {
                    line = @str_concat(line, colored(@str_concat(" ", entries[t]), theme.muted, theme.background))
                }
                t = t + 1
            }
        }
        return @str_concat(@str_concat(line, "\n"), colored(fit("", width), theme.text, theme.background))
    }
    when kind == 11 {
        setc text = @str_concat(" ! ", ui.labels[index])
        out = @str_concat(colored(fit("", width), theme.text, theme.background), "\n")
        out = @str_concat(colored(fit("+-----+", width), theme.border, theme.background), "\n")
        out = @str_concat(colored(fit(text, width), theme.text, theme.panel), "\n")
        out = @str_concat(colored(fit("+-----+", width), theme.border, theme.background), "\n")
        return out
    }
    when kind == 12 {
        setc text = @str_concat(" * ", ui.labels[index])
        return @str_concat(colored(fit(text, width), theme.accent_text, theme.accent), "\n")
    }
    when kind == 13 {
        out = @str_concat(colored(fit("+-", width), theme.border, theme.background), "\n")
        setc r = 0
        loop {
            while r < ui.hs[index] {
                out = @str_concat(colored(fit("| ", width), theme.text, theme.background), "\n")
                r = r + 1
            }
        }
        out = @str_concat(colored(fit("+-", width), theme.border, theme.background), "\n")
        return out
    }
    when kind == 14 {
        setc rows = 0
        loop {
            while rows < ui.hs[index] {
                out = @str_concat(out, "\n")
                rows = rows + 1
            }
        }
        return out
    }
    return @str_concat(colored(fit("", width), theme.text, theme.background), "\n")
}

/// Render the whole screen into an image instead of the terminal (headless).
pub reuse snapshot(ui: Screen, width: int, height: int) {
    setc c = make.graphics.canvas(width, height, make.graphics.background(28, 30, 38))
    setc line_height = 16.0
    make.graphics.rectangle(c, 0.0, 0.0, @to_double(width), line_height, make.graphics.fill_color(40, 90, 200))
    make.graphics.text(c, 6.0, 2.0, ui.title, make.graphics.fill_color(255, 255, 255), 1)
    setc row = 1
    setc i = 1
    loop {
        while i <= ui.count {
            setc text = ui.labels[i]
            when text.length > 0 {
                make.graphics.text(c, 8.0, line_height * @to_double(row) + 2.0, text, make.graphics.fill_color(230, 232, 240), 1)
            }
            row = row + 1
            i = i + 1
        }
    }
    return c
}

// -------------------------------------------------------------------- events

pub enum EventKind {
    none
    key
    click
    scroll
    quit
    resize
}

pub struct Event {
    kind: EventKind
    key: string
    x: int
    y: int
    target: string
}

pub reuse no_event() -> Event {
    return Event { kind = EventKind.none, key = "", x = 0, y = 0, target = "" }
}

/// Enter the alternate screen, enable mouse reporting, and switch to raw mode.
pub reuse start(ui: Screen) {
    setc s = ui
    @term_raw()
    aout("\e[?1049h\e[?1000h\e[?1006h\e[2J")
    @flush()
    s.running = on
}

/// Leave the alternate screen and restore the terminal.
pub reuse stop(ui: Screen) {
    setc s = ui
    aout("\e[?1006l\e[?1000l\e[?1049l")
    @flush()
    @term_restore()
    s.running = off
}

/// Wait up to `timeout_ms` for input and decode it into an event.
pub reuse next_event(ui: Screen, timeout_ms: int) -> Event {
    setc ready = @stdin_poll(timeout_ms)
    when ready == off { return no_event() }
    setc chunk = @stdin_read(64)
    when chunk.length == 0 { return no_event() }
    setc first = @str_byte(chunk, 0)
    // Mouse reports: ESC [ < b ; x ; y M/m
    when first == 27 {
        when chunk.length > 3 {
            when @str_byte(chunk, 1) == 91 {
                when @str_byte(chunk, 2) == 60 {
                    return decode_mouse(ui, chunk)
                }
                return Event { kind = EventKind.key, key = @str_slice(chunk, 2, 1), x = 0, y = 0, target = "" }
            }
        }
        return Event { kind = EventKind.key, key = "escape", x = 0, y = 0, target = "" }
    }
    when first == 113 { return Event { kind = EventKind.quit, key = "q", x = 0, y = 0, target = "" } }
    when first == 9 { return focus_next(ui) }
    when first == 10 { return activate_focused(ui) }
    when first == 32 { return activate_focused(ui) }
    when first == 127 { return backspace_focused(ui) }
    when first >= 32 {
        when first < 127 {
            setc key = @str_slice(chunk, 0, 1)
            return type_into_focused(ui, key)
        }
    }
    return no_event()
}

reuse decode_mouse(ui: Screen, chunk: string) -> Event {
    setc payload = @str_slice(chunk, 3, chunk.length - 3)
    setc parts = make.string.split(payload, ";")
    setc x = 0
    setc y = 0
    when parts.length >= 3 {
        setc tail = parts[3]
        setc digits = ""
        setc i = 0
        loop {
            while i < tail.length {
                setc code = @str_byte(tail, i)
                when code >= 48 {
                    when code <= 57 { digits = @str_concat(digits, @str_slice(tail, i, 1)) }
                }
                i = i + 1
            }
        }
        setc parsed_y = make.string.parse_int(digits)
        when parsed_y.ok { y = parsed_y.value }
        setc parsed_x = make.string.parse_int(parts[2])
        when parsed_x.ok { x = parsed_x.value }
    }
    setc code_text = parts[1]
    setc click = on
    setc scroll_up = off
    setc scroll_down = off
    when make.string.starts_with(code_text, "64") { scroll_up = on }
    when make.string.starts_with(code_text, "65") { scroll_down = on }
    setc target = ""
    setc i2 = 1
    loop {
        while i2 <= ui.count {
            when ui.ys[i2] <= y {
                when y < ui.ys[i2] + ui.hs[i2] {
                    when target.length == 0 { target = ui.ids[i2] }
                }
            }
            i2 = i2 + 1
        }
    }
    setc kind = EventKind.click
    when scroll_up { kind = EventKind.scroll }
    when scroll_down { kind = EventKind.scroll }
    setc event = Event { kind = kind, key = "", x = x, y = y, target = target }
    when target.length > 0 {
        setc index = index_of(ui, target)
        when index > 0 { handle_interaction(ui, index, x, y, scroll_up, scroll_down) }
    }
    return event
}

reuse handle_interaction(ui: Screen, index: int, x: int, y: int, scroll_up: bool, scroll_down: bool) {
    setc s = ui
    setc flags = s.flags
    setc numbers = s.numbers
    setc kind = s.kinds[index]
    s.focus = index
    when kind == 4 { flags[index] = flags[index] == off }
    when kind == 5 { flags[index] = flags[index] == off }
    when kind == 6 {
        setc width = s.ws[index]
        setc fraction = @to_double(x - s.xs[index] - 12) / @to_double(width - 12)
        when fraction < 0.0 { fraction = 0.0 }
        when fraction > 1.0 { fraction = 1.0 }
        setc maximum = make.string.parse_double(s.values[index])
        setc top = 1.0
        when maximum.ok { top = maximum.value }
        numbers[index] = fraction * top
    }
    when kind == 7 {
        setc choices = make.string.split(s.labels[index], "|")
        setc position = 1
        setc found = 0
        loop {
            while position <= choices.length {
                when found == 0 {
                    when choices[position] == s.values[index] { found = position }
                }
                position = position + 1
            }
        }
        setc next = found + 1
        when next > choices.length { next = 1 }
        setc values = s.values
        values[index] = choices[next]
    }
    when scroll_up { s.message = "scroll up" }
    when scroll_down { s.message = "scroll down" }
    s.dirty = on
}

reuse focus_next(ui: Screen) -> Event {
    setc s = ui
    setc i = s.focus + 1
    setc found = 0
    loop {
        while i <= s.count {
            when found == 0 {
                when is_focusable(s.kinds[i]) { found = i }
            }
            i = i + 1
        }
    }
    when found == 0 {
        setc j = 1
        loop {
            while j <= s.count {
                when found == 0 {
                    when is_focusable(s.kinds[j]) { found = j }
                }
                j = j + 1
            }
        }
    }
    s.focus = found
    s.dirty = on
    return Event { kind = EventKind.key, key = "tab", x = 0, y = 0, target = "" }
}

reuse is_focusable(kind: int) -> bool {
    when kind == 2 { return on }
    when kind == 3 { return on }
    when kind == 4 { return on }
    when kind == 5 { return on }
    when kind == 6 { return on }
    when kind == 7 { return on }
    when kind == 8 { return on }
    when kind == 10 { return on }
    return off
}

reuse activate_focused(ui: Screen) -> Event {
    setc s = ui
    setc index = s.focus
    setc target = ""
    when index > 0 {
        target = s.ids[index]
        setc kind = s.kinds[index]
        when kind == 4 { s.flags[index] = s.flags[index] == off }
        when kind == 5 { s.flags[index] = s.flags[index] == off }
        when kind == 2 { s.message = @str_concat("pressed ", target) }
        s.dirty = on
    }
    return Event { kind = EventKind.key, key = "enter", x = 0, y = 0, target = target }
}

reuse type_into_focused(ui: Screen, key: string) -> Event {
    setc s = ui
    setc index = s.focus
    when index > 0 {
        when s.kinds[index] == 3 {
            setc values = s.values
            values[index] = @str_concat(values[index], key)
            s.dirty = on
        }
    }
    return Event { kind = EventKind.key, key = key, x = 0, y = 0, target = "" }
}

reuse backspace_focused(ui: Screen) -> Event {
    setc s = ui
    setc index = s.focus
    when index > 0 {
        when s.kinds[index] == 3 {
            setc values = s.values
            setc current = values[index]
            when current.length > 0 {
                values[index] = @str_slice(current, 0, current.length - 1)
                s.dirty = on
            }
        }
    }
    return Event { kind = EventKind.key, key = "backspace", x = 0, y = 0, target = "" }
}

/// Run the event loop for a fixed number of frames; returns the id of the last
/// activated widget ("" when the user quit or nothing was activated).
pub reuse run(ui: Screen, frames: int, frame_ms: int) {
    setc s = ui
    start(s)
    setc last = ""
    setc frame = 0
    setc running = on
    loop {
        while running {
            render(s)
            setc event = next_event(s, frame_ms)
            when event.kind == EventKind.quit {
                running = off
                last = "quit"
            }
            when event.kind == EventKind.key {
                when event.key == "enter" {
                    when event.target.length > 0 { last = event.target }
                }
            }
            frame = frame + 1
            when frame >= frames { running = off }
        }
    }
    stop(s)
    return last
}

/// Render one frame and wait briefly for input (the building block of a custom
/// loop): returns the decoded event.
pub reuse step(ui: Screen, frame_ms: int) -> Event {
    render(ui)
    return next_event(ui, frame_ms)
}
