// Talking HTTP with make.network. The example still exits 0 when the machine
// has no route to the internet: the failure is reported, not raised.
import make.network
import make.string

block main(1) {
    setc parts = make.network.parse_url("https://example.com:8443/a/b?x=1&y=2")
    when parts.ok {
        set url = parts.value
        aout("scheme: ", A, url.scheme, " host: ", A, url.host, " port: ", A, url.port)
        aout("path: ", A, url.path, " query: ", A, url.query)
        aout("x is ", A, make.network.query_get(url.query, "x").value)
    }
    aout("encoded: ", A, make.string.url_encode("a b&c=d"))
    aout("decoded: ", A, make.string.url_decode("a%20b%26c"))
    aout("default port for https is ", A, make.network.default_port("https"))

    setc response = make.network.http_get("http://example.com/")
    when response.ok {
        aout("status: ", A, response.value.status, " bytes: ", A, response.value.body.length)
        aout("server: ", A, make.network.header_or(response.value, "server", "unknown"))
    }
    anyelse {
        aout("no response (offline is fine): ", A, response.error)
    }
    aout("done")
}
