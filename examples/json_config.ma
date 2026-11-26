// Configuration files with make.json: parse, read, change, write back.
import make.file
import make.json

block main(1) {
    set text = "{\"name\":\"api\",\"port\":8080,\"debug\":false,\"hosts\":[\"a.local\",\"b.local\"],\"limits\":{\"rate\":120,\"burst\":240}}"
    setc config = make.json.parse(text)
    aout("valid: ", A, config.ok)
    setc doc = config.value
    aout("nodes: ", A, make.json.node_count(doc), " root is ", A, make.json.kind_name(doc, 1))

    aout("name: ", A, make.json.text_or(doc, make.json.pick(doc, "name"), "?"))
    aout("port: ", A, make.json.int_or(doc, make.json.pick(doc, "port"), 0))
    aout("debug: ", A, make.json.bool_or(doc, make.json.pick(doc, "debug"), on))
    aout("rate limit: ", A, make.json.int_or(doc, make.json.pick(doc, "limits.rate"), 0))
    setc hosts = make.json.pick(doc, "hosts")
    aout("hosts: ", A, make.json.child_count(doc, hosts), " entries")
    setc h = 1
    loop {
        while h <= make.json.child_count(doc, hosts) {
            aout("  host ", A, make.json.text_or(doc, make.json.child_at(doc, hosts, h), "?"))
            h = h + 1
        }
    }

    // Rebuild the document with a different worker count and port.
    setc built = make.json.builder()
    make.json.add_text(built, 1, "name", "worker")
    make.json.add_number(built, 1, "port", 9091.0)
    make.json.add_bool(built, 1, "verbose", on)
    setc regions = make.json.add_array(built, 1, "regions")
    make.json.add_text(built, regions, "", "eu-central")
    make.json.add_text(built, regions, "", "eu-west")
    make.json.add_null(built, 1, "comment")

    set compact = make.json.to_compact(built)
    aout("built: ", A, compact)
    setc reparsed = make.json.parse(compact)
    aout("reparsed ok: ", A, reparsed.ok, " port: ", A, make.json.int_or(reparsed.value,
        make.json.pick(reparsed.value, "port"), 0))

    set written = make.file.write("config.json", make.json.to_pretty(built))
    aout("written: ", A, written, " bytes: ", A, make.file.size("config.json"))
    set removed = make.file.delete("config.json")
    aout("cleaned up: ", A, removed)
}
