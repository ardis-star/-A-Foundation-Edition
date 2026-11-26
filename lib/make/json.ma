// -A Foundation :: make.json
//
// A JSON reader and writer. Documents are stored as a table of nodes (kind,
// number, flag, text, first child, next sibling) so that nested structures need
// no recursive types and traversing a large document stays cache friendly.
//
//     import make.json
//     block main(1) {
//         set doc = make.json.parse("{\"name\": \"ada\", \"tags\": [\"a\", \"b\"]}")
//         when doc.ok {
//             aout(A, make.json.text_of(doc.value, make.json.pick(doc.value, "name")))
//         }
//     }

module make.json

import make.string

// --------------------------------------------------------------------- kinds

pub enum Kind {
    nothing
    truth
    falsity
    digits
    text
    sequence
    mapping
}

/// A parsed document: node 1 is the root, node 0 is "no node".
pub struct Doc {
    kinds: [int]
    numbers: [double]
    flags: [bool]
    texts: [string]
    keys: [string]
    first: [int]
    next: [int]
    last: [int]
    count: int
    error: string
    valid: bool
}

pub reuse root_of(doc: Doc) -> int { return 1 }

pub reuse node_count(doc: Doc) -> int { return doc.count }

pub reuse kind_of(doc: Doc, node: int) -> int {
    when node < 1 { return 9 }
    when node > doc.count { return 9 }
    return doc.kinds[node]
}

pub reuse is_null(doc: Doc, node: int) -> bool { return kind_of(doc, node) == 0 }

pub reuse is_bool(doc: Doc, node: int) -> bool { return kind_of(doc, node) == 1 }

pub reuse is_number(doc: Doc, node: int) -> bool { return kind_of(doc, node) == 3 }

pub reuse is_text(doc: Doc, node: int) -> bool { return kind_of(doc, node) == 4 }

pub reuse is_array(doc: Doc, node: int) -> bool { return kind_of(doc, node) == 5 }

pub reuse is_object(doc: Doc, node: int) -> bool { return kind_of(doc, node) == 6 }

pub reuse kind_name(doc: Doc, node: int) -> string {
    setc kind = kind_of(doc, node)
    when kind == 0 { return "null" }
    when kind == 1 { return "boolean" }
    when kind == 2 { return "boolean" }
    when kind == 3 { return "number" }
    when kind == 4 { return "string" }
    when kind == 5 { return "array" }
    when kind == 6 { return "object" }
    return "missing"
}

// ---------------------------------------------------------------- traversal

/// Number of children of an array or object node.
pub reuse child_count(doc: Doc, node: int) -> int {
    set kind = kind_of(doc, node)
    when kind != 5 {
        when kind != 6 { return 0 }
    }
    setc total = 0
    setc child = doc.first[node]
    loop {
        while child > 0 {
            total = total + 1
            child = doc.next[child]
        }
    }
    return total
}

/// Child node by 1-based position, or 0 when out of range.
pub reuse child_at(doc: Doc, node: int, index: int) -> int {
    setc seen = 0
    setc child = doc.first[node]
    loop {
        while child > 0 {
            seen = seen + 1
            when seen == index { return child }
            child = doc.next[child]
        }
    }
    return 0
}

/// Object member by key, or 0 when absent.
pub reuse member(doc: Doc, node: int, key: string) -> int {
    when kind_of(doc, node) != 6 { return 0 }
    setc child = doc.first[node]
    setc found = 0
    loop {
        while child > 0 {
            when found == 0 {
                when doc.keys[child] == key { found = child }
            }
            child = doc.next[child]
        }
    }
    return found
}

/// Object key of a member node ("" for anything else).
pub reuse key_of(doc: Doc, node: int) -> string {
    when node < 1 { return "" }
    when node > doc.count { return "" }
    return doc.keys[node]
}

/// Dotted path lookup: "user.address.city" or "items.2.name".
pub reuse pick(doc: Doc, path: string) -> int {
    set parts = make.string.split(path, ".")
    setc node = 1
    setc i = 1
    setc going = on
    loop {
        while going {
            when i > parts.length { going = off }
            anyelse {
                set part = parts[i]
                setc next_node = 0
                when kind_of(doc, node) == 6 { next_node = member(doc, node, part) }
                anyelse {
                    when kind_of(doc, node) == 5 {
                        when make.string.is_digits(part) {
                            next_node = child_at(doc, node, parse_int_plain(part))
                        }
                    }
                }
                when next_node == 0 { return 0 }
                node = next_node
                i = i + 1
            }
        }
    }
    return node
}

reuse parse_int_plain(text: string) -> int {
    setc value = 0
    setc i = 0
    loop {
        while i < text.length {
            set c = @str_byte(text, i)
            when c >= 48 {
                when c <= 57 { value = value * 10 + (c - 48) }
            }
            i = i + 1
        }
    }
    return value
}

// ----------------------------------------------------------- typed accessors

/// Text value; `fail` when the node is not a string.
pub reuse text_of(doc: Doc, node: int) -> string {
    when kind_of(doc, node) != 4 {
        fail @str_concat("expected a string, found ", kind_name(doc, node))
    }
    return doc.texts[node]
}

/// Text value, or `fallback` for anything else.
pub reuse text_or(doc: Doc, node: int, fallback: string) -> string {
    when kind_of(doc, node) != 4 { return fallback }
    return doc.texts[node]
}

pub reuse number_of(doc: Doc, node: int) -> double {
    when kind_of(doc, node) == 3 { return doc.numbers[node] }
    when kind_of(doc, node) == 4 {
        fail "expected a number, found a string"
    }
    fail @str_concat("expected a number, found ", kind_name(doc, node))
}

pub reuse number_or(doc: Doc, node: int, fallback: double) -> double {
    when kind_of(doc, node) != 3 { return fallback }
    return doc.numbers[node]
}

pub reuse int_of(doc: Doc, node: int) -> int {
    return @to_int(number_of(doc, node)?)
}

pub reuse int_or(doc: Doc, node: int, fallback: int) -> int {
    when kind_of(doc, node) != 3 { return fallback }
    return @to_int(doc.numbers[node])
}

pub reuse bool_of(doc: Doc, node: int) -> bool {
    set kind = kind_of(doc, node)
    when kind == 1 { return on }
    when kind == 2 { return off }
    fail @str_concat("expected a boolean, found ", kind_name(doc, node))
}

pub reuse bool_or(doc: Doc, node: int, fallback: bool) -> bool {
    set kind = kind_of(doc, node)
    when kind == 1 { return on }
    when kind == 2 { return off }
    return fallback
}

// ------------------------------------------------------------------- parsing

pub reuse empty_doc() -> Doc {
    return Doc {
        kinds = [],
        numbers = [],
        flags = [],
        texts = [],
        keys = [],
        first = [],
        next = [],
        last = [],
        count = 0,
        error = "",
        valid = off
    }
}

reuse new_node(doc: Doc, kind: int) -> int {
    setc d = doc
    setc kinds = d.kinds
    setc numbers = d.numbers
    setc flags = d.flags
    setc texts = d.texts
    setc keys = d.keys
    setc first = d.first
    setc next = d.next
    setc last = d.last
    insert kinds = kind
    insert numbers = 0.0
    insert flags = off
    insert texts = ""
    insert keys = ""
    insert first = 0
    insert next = 0
    insert last = 0
    d.count = d.count + 1
    return d.count
}

reuse attach(doc: Doc, parent: int, child: int) {
    setc d = doc
    setc first = d.first
    setc next = d.next
    setc last = d.last
    when first[parent] == 0 {
        first[parent] = child
    }
    anyelse {
        next[last[parent]] = child
    }
    last[parent] = child
}

/// A cursor over the source text; recursion threads the same object.
pub struct Cursor {
    text: string
    pos: int
    failed: bool
    message: string
}

reuse cursor(text: string) -> Cursor {
    return Cursor { text = text, pos = 0, failed = off, message = "" }
}

reuse fail_at(c: Cursor, message: string) {
    when c.failed == off {
        setc s = c
        s.failed = on
        s.message = @str_concat(@str_concat("at byte ", @str_from_int(s.pos)), @str_concat(": ", message))
    }
}

reuse at_end(c: Cursor) -> bool { return c.pos >= c.text.length }

reuse skip_space(c: Cursor) {
    setc s = c
    setc scanning = on
    loop {
        while scanning {
            when s.pos < s.text.length {
                set byte = @str_byte(s.text, s.pos)
                when byte == 32 { s.pos = s.pos + 1 }
                when byte == 9 { s.pos = s.pos + 1 }
                when byte == 10 { s.pos = s.pos + 1 }
                when byte == 13 { s.pos = s.pos + 1 }
                when byte != 32 {
                    when byte != 9 {
                        when byte != 10 {
                            when byte != 13 { scanning = off }
                        }
                    }
                }
            }
            anyelse { scanning = off }
        }
    }
}

reuse expect_byte(c: Cursor, byte: int, what: string) {
    when at_end(c) { fail_at(c, "unexpected end of input") }
    anyelse {
        when @str_byte(c.text, c.pos) != byte {
            fail_at(c, @str_concat(@str_concat("expected ", what), @str_concat(" but found '", @str_concat(@str_slice(c.text, c.pos, 1), "'"))))
        }
        anyelse {
            setc s = c
            s.pos = s.pos + 1
        }
    }
}

/// Parse text as a JSON document.
pub reuse parse(text: string) {
    set doc = empty_doc()
    setc d = doc
    setc kinds = d.kinds
    insert kinds = 9
    setc numbers = d.numbers
    insert numbers = 0.0
    setc flags = d.flags
    insert flags = off
    setc texts = d.texts
    insert texts = ""
    setc keys = d.keys
    insert keys = ""
    setc first = d.first
    insert first = 0
    setc next = d.next
    insert next = 0
    setc last = d.last
    insert last = 0
    // Node 1 is the root placeholder; the parsed value replaces it.
    d.count = 1
    set c = cursor(text)
    set node = parse_value(c, doc)
    when c.failed {
        fail @str_concat("invalid JSON ", c.message)
    }
    skip_space(c)
    when at_end(c) == off {
        fail @str_concat("invalid JSON", @str_concat(@str_concat(" at byte ", @str_from_int(c.pos)), ": trailing content"))
    }
    // Copy the parsed root onto node 1 so the root is always node 1.
    setc k = d.kinds
    setc n = d.numbers
    setc f = d.flags
    setc t = d.texts
    setc ky = d.keys
    setc fc = d.first
    setc nx = d.next
    setc ls = d.last
    k[1] = k[node]
    n[1] = n[node]
    f[1] = f[node]
    t[1] = t[node]
    ky[1] = ky[node]
    fc[1] = fc[node]
    nx[1] = nx[node]
    ls[1] = ls[node]
    d.valid = on
    return doc
}

reuse parse_value(c: Cursor, doc: Doc) -> int {
    skip_space(c)
    when c.failed { return 0 }
    when at_end(c) {
        fail_at(c, "unexpected end of input")
        return 0
    }
    set byte = @str_byte(c.text, c.pos)
    when byte == 123 { return parse_object(c, doc) }
    when byte == 91 { return parse_array(c, doc) }
    when byte == 34 { return parse_text_node(c, doc) }
    when byte == 116 { return parse_literal(c, doc, "true", 1) }
    when byte == 102 { return parse_literal(c, doc, "false", 2) }
    when byte == 110 { return parse_literal(c, doc, "null", 0) }
    when byte == 45 { return parse_number(c, doc) }
    when byte >= 48 {
        when byte <= 57 { return parse_number(c, doc) }
    }
    fail_at(c, "expected a value")
    return 0
}

reuse parse_literal(c: Cursor, doc: Doc, word: string, kind: int) -> int {
    when @str_slice(c.text, c.pos, word.length) != word {
        fail_at(c, @str_concat("expected '", @str_concat(word, "'")))
        return 0
    }
    setc s = c
    s.pos = s.pos + word.length
    set node = new_node(doc, kind)
    return node
}

reuse parse_number(c: Cursor, doc: Doc) -> int {
    set start = c.pos
    setc s = c
    setc scanning = on
    loop {
        while scanning {
            when s.pos < s.text.length {
                set byte = @str_byte(s.text, s.pos)
                when byte >= 48 {
                    when byte <= 57 { s.pos = s.pos + 1 }
                }
                when byte == 43 { s.pos = s.pos + 1 }
                when byte == 45 {
                    when s.pos == start { s.pos = s.pos + 1 }
                    anyelse { scanning = off }
                }
                when byte == 46 { s.pos = s.pos + 1 }
                when byte == 101 { s.pos = s.pos + 1 }
                when byte == 69 { s.pos = s.pos + 1 }
                when byte < 48 {
                    when byte != 43 {
                        when byte != 45 {
                            when byte != 46 {
                                when byte != 101 {
                                    when byte != 69 { scanning = off }
                                }
                            }
                        }
                    }
                }
                when byte > 57 {
                    when byte != 101 {
                        when byte != 69 { scanning = off }
                    }
                }
            }
            anyelse { scanning = off }
        }
    }
    set digits = @str_slice(c.text, start, s.pos - start)
    set parsed = make.string.parse_double(digits)
    when parsed.ok == off {
        fail_at(c, @str_concat("bad number '", @str_concat(digits, "'")))
        return 0
    }
    set node = new_node(doc, 3)
    setc n = doc.numbers
    n[node] = parsed.value
    return node
}

reuse parse_text_node(c: Cursor, doc: Doc) -> int {
    set value = parse_string_value(c)
    when c.failed { return 0 }
    set node = new_node(doc, 4)
    setc t = doc.texts
    t[node] = value
    return node
}

/// A quoted JSON string, with its escapes resolved.
reuse parse_string_value(c: Cursor) -> string {
    expect_byte(c, 34, "a string")
    when c.failed { return "" }
    set buffer = @alloc(c.text.length + 2)
    setc out = 0
    setc scanning = on
    loop {
        while scanning {
            when c.pos >= c.text.length {
                fail_at(c, "unterminated string")
                scanning = off
            }
            anyelse {
                set byte = @str_byte(c.text, c.pos)
                when byte == 34 {
                    advance(c, 1)
                    scanning = off
                }
                anyelse {
                    when byte == 92 {
                        out = read_escape(c, buffer, out)
                    }
                    anyelse {
                        @mem_write8_at(buffer, out, byte)
                        out = out + 1
                        advance(c, 1)
                    }
                }
            }
        }
    }
    @mem_write8_at(buffer, out, 0)
    return @str_from_bytes(buffer, out)
}

reuse advance(c: Cursor, count: int) {
    setc s = c
    s.pos = s.pos + count
}

/// Decode one backslash escape, writing the result into `buffer` at `out`.
reuse read_escape(c: Cursor, buffer: ptr<int>, out: int) -> int {
    advance(c, 1)
    when c.pos >= c.text.length {
        fail_at(c, "unterminated escape")
        return out
    }
    set code = @str_byte(c.text, c.pos)
    setc at = out
    when code == 110 {
        @mem_write8_at(buffer, at, 10)
        advance(c, 1)
        return at + 1
    }
    when code == 116 {
        @mem_write8_at(buffer, at, 9)
        advance(c, 1)
        return at + 1
    }
    when code == 114 {
        @mem_write8_at(buffer, at, 13)
        advance(c, 1)
        return at + 1
    }
    when code == 98 {
        @mem_write8_at(buffer, at, 8)
        advance(c, 1)
        return at + 1
    }
    when code == 102 {
        @mem_write8_at(buffer, at, 12)
        advance(c, 1)
        return at + 1
    }
    when code == 117 {
        set codepoint = parse_hex4(c.text, c.pos + 1)
        advance(c, 5)
        return write_codepoint(buffer, at, codepoint)
    }
    // Everything else stands for itself: " \ / and any stray escape.
    @mem_write8_at(buffer, at, code)
    advance(c, 1)
    return at + 1
}

reuse parse_hex4(text: string, start: int) -> int {
    setc value = 0
    setc i = 0
    loop {
        while i < 4 {
            when start + i < text.length {
                setc c = @str_byte(text, start + i)
                setc d = 0
                when c >= 48 {
                    when c <= 57 { d = c - 48 }
                }
                when c >= 65 {
                    when c <= 70 { d = c - 55 }
                }
                when c >= 97 {
                    when c <= 102 { d = c - 87 }
                }
                value = value * 16 + d
            }
            i = i + 1
        }
    }
    return value
}

/// UTF-8 encode a code point; returns the new write position.
reuse write_codepoint(buffer: ptr<int>, at: int, codepoint: int) -> int {
    setc out = at
    when codepoint < 128 {
        @mem_write8_at(buffer, out, codepoint)
        return out + 1
    }
    when codepoint < 2048 {
        @mem_write8_at(buffer, out, 192 + codepoint / 64)
        @mem_write8_at(buffer, out + 1, 128 + codepoint % 64)
        return out + 2
    }
    @mem_write8_at(buffer, out, 224 + codepoint / 4096)
    @mem_write8_at(buffer, out + 1, 128 + (codepoint / 64) % 64)
    @mem_write8_at(buffer, out + 2, 128 + codepoint % 64)
    return out + 3
}

reuse parse_array(c: Cursor, doc: Doc) -> int {
    expect_byte(c, 91, "'['")
    when c.failed { return 0 }
    set node = new_node(doc, 5)
    skip_space(c)
    when at_end(c) {
        fail_at(c, "unterminated array")
        return node
    }
    when @str_byte(c.text, c.pos) == 93 {
        setc s = c
        s.pos = s.pos + 1
        return node
    }
    setc scanning = on
    loop {
        while scanning {
            set child = parse_value(c, doc)
            when c.failed { return node }
            attach(doc, node, child)
            skip_space(c)
            when at_end(c) {
                fail_at(c, "unterminated array")
                scanning = off
            }
            anyelse {
                set byte = @str_byte(c.text, c.pos)
                when byte == 44 {
                    setc s2 = c
                    s2.pos = s2.pos + 1
                }
                anyelse {
                    when byte == 93 {
                        setc s3 = c
                        s3.pos = s3.pos + 1
                        scanning = off
                    }
                    anyelse {
                        fail_at(c, "expected ',' or ']'")
                        scanning = off
                    }
                }
            }
        }
    }
    return node
}

reuse parse_object(c: Cursor, doc: Doc) -> int {
    expect_byte(c, 123, "'{'")
    when c.failed { return 0 }
    set node = new_node(doc, 6)
    skip_space(c)
    when at_end(c) {
        fail_at(c, "unterminated object")
        return node
    }
    when @str_byte(c.text, c.pos) == 125 {
        setc s = c
        s.pos = s.pos + 1
        return node
    }
    setc scanning = on
    loop {
        while scanning {
            skip_space(c)
            when at_end(c) {
                fail_at(c, "unterminated object")
                scanning = off
            }
            anyelse {
                when @str_byte(c.text, c.pos) != 34 {
                    fail_at(c, "expected a quoted key")
                    scanning = off
                }
                anyelse {
                    set key = parse_string_value(c)
                    when c.failed { return node }
                    skip_space(c)
                    expect_byte(c, 58, "':' after the key")
                    when c.failed { return node }
                    set child = parse_value(c, doc)
                    when c.failed { return node }
                    setc ky = doc.keys
                    ky[child] = key
                    attach(doc, node, child)
                    skip_space(c)
                    when at_end(c) {
                        fail_at(c, "unterminated object")
                        scanning = off
                    }
                    anyelse {
                        set byte = @str_byte(c.text, c.pos)
                        when byte == 44 {
                            setc s2 = c
                            s2.pos = s2.pos + 1
                        }
                        anyelse {
                            when byte == 125 {
                                setc s3 = c
                                s3.pos = s3.pos + 1
                                scanning = off
                            }
                            anyelse {
                                fail_at(c, "expected ',' or '}'")
                                scanning = off
                            }
                        }
                    }
                }
            }
        }
    }
    return node
}

// ------------------------------------------------------------------ writing

/// Quote and escape text for JSON output.
pub reuse quote(text: string) -> string {
    setc out = "\""
    setc i = 0
    loop {
        while i < text.length {
            set byte = @str_byte(text, i)
            when byte == 34 {
                out = @str_concat(out, "\\\"")
            }
            anyelse {
                when byte == 92 {
                    out = @str_concat(out, "\\\\")
                }
                anyelse {
                    when byte == 10 {
                        out = @str_concat(out, "\\n")
                    }
                    anyelse {
                        when byte == 9 {
                            out = @str_concat(out, "\\t")
                        }
                        anyelse {
                            when byte == 13 {
                                out = @str_concat(out, "\\r")
                            }
                            anyelse {
                                when byte < 32 {
                                    out = @str_concat(out, "\\u")
                                    out = @str_concat(out, make.string.pad_start(make.string.to_hex(byte), 4, "0"))
                                }
                                anyelse { out = @str_concat(out, @str_slice(text, i, 1)) }
                            }
                        }
                    }
                }
            }
            i = i + 1
        }
    }
    return @str_concat(out, "\"")
}

/// Serialise a node; `indent` of 0 writes one compact line.
pub reuse write(doc: Doc, node: int, indent: int) -> string {
    setc out = ""
    set kind = kind_of(doc, node)
    when kind == 0 { return "null" }
    when kind == 1 { return "true" }
    when kind == 2 { return "false" }
    when kind == 3 { return format_number(doc.numbers[node]) }
    when kind == 4 { return quote(doc.texts[node]) }
    when kind == 5 {
        when child_count(doc, node) == 0 { return "[]" }
        setc items = ""
        setc child = doc.first[node]
        setc index = 0
        loop {
            while child > 0 {
                when index > 0 { items = @str_concat(items, ",") }
                when indent > 0 { items = @str_concat(items, "\n") }
                when indent > 0 { items = @str_concat(items, spaces(indent)) }
                items = @str_concat(items, write(doc, child, step(indent)))
                index = index + 1
                child = doc.next[child]
            }
        }
        when indent > 0 {
            return @str_concat("[", @str_concat(items, @str_concat("\n", @str_concat(spaces(indent - 2), "]"))))
        }
        return @str_concat("[", @str_concat(items, "]"))
    }
    when kind == 6 {
        when child_count(doc, node) == 0 { return "{}" }
        setc members = ""
        setc child = doc.first[node]
        setc index = 0
        loop {
            while child > 0 {
                when index > 0 { members = @str_concat(members, ",") }
                when indent > 0 { members = @str_concat(members, "\n") }
                when indent > 0 { members = @str_concat(members, spaces(indent)) }
                members = @str_concat(members, quote(doc.keys[child]))
                when indent > 0 { members = @str_concat(members, ": ") }
                anyelse { members = @str_concat(members, ":") }
                members = @str_concat(members, write(doc, child, step(indent)))
                index = index + 1
                child = doc.next[child]
            }
        }
        when indent > 0 {
            return @str_concat("{", @str_concat(members, @str_concat("\n", @str_concat(spaces(indent - 2), "}"))))
        }
        return @str_concat("{", @str_concat(members, "}"))
    }
    return "null"
}

/// Pretty-print with two-space indentation.
pub reuse to_pretty(doc: Doc) -> string { return write(doc, 1, 2) }

/// One compact line.
pub reuse to_compact(doc: Doc) -> string { return write(doc, 1, 0) }

/// Indentation for children: pretty mode adds two columns, compact keeps zero.
reuse step(indent: int) -> int {
    when indent > 0 { return indent + 2 }
    return 0
}

reuse spaces(count: int) -> string {
    when count <= 0 { return "" }
    return make.string.repeat(" ", count)
}

/// Shortest round-trippable text for a number: integral values print as ints.
reuse format_number(value: double) -> string {
    set rounded = @round(value)
    when @fabs(value - rounded) < 1.0e-12 {
        when @fabs(value) < 9.0e15 {
            return @str_from_int(@to_int(rounded))
        }
    }
    return @str_from_double(value)
}

// ------------------------------------------------------------------ building

/// Start an empty document you can add nodes to.
pub reuse builder() -> Doc {
    set doc = empty_doc()
    setc d = doc
    setc kinds = d.kinds
    insert kinds = 6
    setc numbers = d.numbers
    insert numbers = 0.0
    setc flags = d.flags
    insert flags = off
    setc texts = d.texts
    insert texts = ""
    setc keys = d.keys
    insert keys = ""
    setc first = d.first
    insert first = 0
    setc next = d.next
    insert next = 0
    setc last = d.last
    insert last = 0
    d.count = 1
    d.valid = on
    return doc
}

reuse name_child(doc: Doc, node: int, key: string) {
    when key.length > 0 {
        setc ky = doc.keys
        ky[node] = key
    }
}

pub reuse add_text(doc: Doc, parent: int, key: string, value: string) -> int {
    set node = new_node(doc, 4)
    setc t = doc.texts
    t[node] = value
    attach(doc, parent, node)
    name_child(doc, node, key)
    return node
}

pub reuse add_number(doc: Doc, parent: int, key: string, value: double) -> int {
    set node = new_node(doc, 3)
    setc n = doc.numbers
    n[node] = value
    attach(doc, parent, node)
    name_child(doc, node, key)
    return node
}

pub reuse add_bool(doc: Doc, parent: int, key: string, value: bool) -> int {
    set node = new_node(doc, 1)
    when value == off {
        setc k = doc.kinds
        k[node] = 2
    }
    attach(doc, parent, node)
    name_child(doc, node, key)
    return node
}

pub reuse add_null(doc: Doc, parent: int, key: string) -> int {
    set node = new_node(doc, 0)
    attach(doc, parent, node)
    name_child(doc, node, key)
    return node
}

pub reuse add_array(doc: Doc, parent: int, key: string) -> int {
    set node = new_node(doc, 5)
    attach(doc, parent, node)
    name_child(doc, node, key)
    return node
}

pub reuse add_object(doc: Doc, parent: int, key: string) -> int {
    set node = new_node(doc, 6)
    attach(doc, parent, node)
    name_child(doc, node, key)
    return node
}
