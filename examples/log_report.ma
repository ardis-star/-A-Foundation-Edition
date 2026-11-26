// Files, strings and maps: read an access log, aggregate, print a report.
import make.collections
import make.file
import make.string

block main(1) {
    set log = "GET /index.html 200 512\nGET /pricing 200 240\nPOST /checkout 500 120\nGET /index.html 200 501\nGET /faq 404 30\nGET /pricing 200 260"
    set written = make.file.write("access.log", @str_concat(log, "\n"))
    setc lines = make.file.read_lines("access.log").value
    aout("log written: ", A, written, " lines: ", A, lines.length)

    setc hits = make.collections.string_map()
    setc errors = 0
    setc served = 0
    setc i = 1
    loop {
        while i <= lines.length {
            set fields = make.string.split(lines[i], " ")
            when fields.length >= 4 {
                set path = fields[2]
                set status = make.string.parse_int(fields[3])
                set size = make.string.parse_int(fields[4])
                when status.ok {
                    when status.value >= 400 { errors = errors + 1 }
                    when status.value < 400 {
                        when size.ok { served = served + size.value }
                    }
                }
                set current = hits.get_or(path, "0")
                set counted = make.string.parse_int(current)
                when counted.ok { hits.put(path, @str_from_int(counted.value + 1)) }
            }
            i = i + 1
        }
    }

    aout("distinct paths: ", A, hits.size())
    setc j = 1
    loop {
        while j <= hits.size() {
            aout("  ", A, make.string.pad_end(hits.key_at(j), 14, " "), A, hits.value_at(j), " hits")
            j = j + 1
        }
    }
    aout("client errors: ", A, errors)
    aout("bytes served: ", A, served)
    aout("has /pricing: ", A, hits.has("/pricing"), " has /admin: ", A, hits.has("/admin"))
    set removed = make.file.delete("access.log")
    aout("cleaned up: ", A, removed)
}
