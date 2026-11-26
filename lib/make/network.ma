// -A Foundation :: make.network
//
// URLs, query strings, HTTP requests, and raw TCP/UDP sockets.
//
// Foundation speaks plain HTTP over its own sockets, and HTTPS through `curl`
// when it is installed: name resolution and TLS are the two things a
// dependency-free runtime cannot do by itself, so the choice is documented
// rather than hidden (see `tls_available()`).
//
//     import make.network
//     block main(1) {
//         set r = make.network.http_get("http://example.com/")
//         when r.ok { aout("status ", A, r.value.status) }
//     }

module make.network

import make.collections
import make.json
import make.string

// ----------------------------------------------------------------------- URLs

pub struct Url {
    scheme: string
    host: string
    port: int
    path: string
    query: string
    fragment: string
}

pub reuse default_port(scheme: string) -> int {
    when scheme == "https" { return 443 }
    when scheme == "http" { return 80 }
    when scheme == "ftp" { return 21 }
    return 0
}

/// Split a URL into scheme, host, port, path, query and fragment.
pub reuse parse_url(url: string) {
    setc rest = url
    setc scheme = "http"
    set mark = make.string.index_of(rest, "://")
    when mark >= 0 {
        scheme = make.string.lower(@str_slice(rest, 0, mark))
        rest = make.string.slice_from(rest, mark + 3)
    }
    setc fragment = ""
    set hash = make.string.index_of(rest, "#")
    when hash >= 0 {
        fragment = make.string.slice_from(rest, hash + 1)
        rest = @str_slice(rest, 0, hash)
    }
    setc query = ""
    set question = make.string.index_of(rest, "?")
    when question >= 0 {
        query = make.string.slice_from(rest, question + 1)
        rest = @str_slice(rest, 0, question)
    }
    setc path = "/"
    set slash = make.string.index_of(rest, "/")
    when slash >= 0 {
        path = make.string.slice_from(rest, slash)
        rest = @str_slice(rest, 0, slash)
    }
    setc host = rest
    setc port = default_port(scheme)
    set colon = make.string.last_index_of(rest, ":")
    when colon >= 0 {
        set digits = make.string.slice_from(rest, colon + 1)
        when digits.length > 0 {
            when make.string.is_digits(digits) {
                port = make.string.parse_int(digits)?
                host = @str_slice(rest, 0, colon)
            }
        }
    }
    when host.length == 0 { fail @str_concat("not a URL: '", @str_concat(url, "'")) }
    when path.length == 0 { path = "/" }
    return Url {
        scheme = scheme,
        host = host,
        port = port,
        path = path,
        query = query,
        fragment = fragment
    }
}

pub reuse to_text(url: Url) -> string {
    setc out = @str_concat(url.scheme, "://")
    out = @str_concat(out, url.host)
    when url.port != default_port(url.scheme) {
        out = @str_concat(out, ":")
        out = @str_concat(out, @str_from_int(url.port))
    }
    out = @str_concat(out, url.path)
    when url.query.length > 0 {
        out = @str_concat(out, "?")
        out = @str_concat(out, url.query)
    }
    when url.fragment.length > 0 {
        out = @str_concat(out, "#")
        out = @str_concat(out, url.fragment)
    }
    return out
}

/// True when the URL can be fetched over TLS.
pub reuse is_secure(url: string) -> bool {
    return make.string.starts_with(make.string.lower(url), "https://")
}

/// True when `curl` is on `$PATH`: Foundation uses it for HTTPS.
pub reuse tls_available() -> bool {
    return @shell_status("command -v curl >/dev/null 2>&1") == 0
}

// ------------------------------------------------------------ query strings

/// Value of `key` in a query string ("a=1&b=2"), or `fail`.
pub reuse query_get(query: string, key: string) {
    set pairs = make.string.split(query, "&")
    setc i = 1
    loop {
        while i <= pairs.length {
            set pair = pairs[i]
            set at = make.string.index_of(pair, "=")
            when at < 0 {
                when make.string.url_decode(pair) == key { return "" }
            }
            anyelse {
                when make.string.url_decode(@str_slice(pair, 0, at)) == key {
                    return make.string.url_decode(make.string.slice_from(pair, at + 1))
                }
            }
            i = i + 1
        }
    }
    fail @str_concat("no query parameter '", @str_concat(key, "'"))
}

/// Value of `key`, or `fallback`.
pub reuse query_or(query: string, key: string, fallback: string) -> string {
    set found = query_get(query, key)
    when found.ok { return found.value }
    return fallback
}

/// Append `key=value` to a query string, encoded.
pub reuse query_add(query: string, key: string, value: string) -> string {
    setc piece = @str_concat(make.string.url_encode(key), "=")
    piece = @str_concat(piece, make.string.url_encode(value))
    when query.length == 0 { return piece }
    return @str_concat(query, @str_concat("&", piece))
}

/// Replace (or add) `key=value` in a query string.
pub reuse query_set(query: string, key: string, value: string) -> string {
    set pairs = make.string.split(query, "&")
    setc out = ""
    setc replaced = off
    setc i = 1
    loop {
        while i <= pairs.length {
            set pair = pairs[i]
            when pair.length > 0 {
                set at = make.string.index_of(pair, "=")
                setc name = pair
                when at >= 0 { name = @str_slice(pair, 0, at) }
                when make.string.url_decode(name) == key {
                    out = query_add(out, key, value)
                    replaced = on
                }
                anyelse {
                    when out.length > 0 { out = @str_concat(out, "&") }
                    out = @str_concat(out, pair)
                }
            }
            i = i + 1
        }
    }
    when replaced == off { out = query_add(out, key, value) }
    return out
}

// --------------------------------------------------------------------- HTTP

pub struct Response {
    status: int
    reason: string
    headers: [string]
    body: string
    elapsed_ms: int
}

/// Header value by name (case-insensitive), or `fail`.
pub reuse header_of(response: Response, name: string) -> string {
    set wanted = make.string.lower(name)
    setc i = 1
    loop {
        while i <= response.headers.length {
            set line = response.headers[i]
            set at = make.string.index_of(line, ":")
            when at > 0 {
                when make.string.lower(@str_slice(line, 0, at)) == wanted {
                    return make.string.trim(make.string.slice_from(line, at + 1))
                }
            }
            i = i + 1
        }
    }
    fail @str_concat("no header '", @str_concat(name, "'"))
}

pub reuse header_or(response: Response, name: string, fallback: string) -> string {
    set found = header_of(response, name)
    when found.ok { return found.value }
    return fallback
}

pub reuse describe(response: Response) -> string {
    setc out = @str_from_int(response.status)
    out = @str_concat(out, " ")
    out = @str_concat(out, response.reason)
    out = @str_concat(out, " (")
    out = @str_concat(out, @str_from_int(response.body.length))
    out = @str_concat(out, " bytes)")
    return out
}

/// Split a raw HTTP response into a `Response`.
pub reuse parse_response(raw: string) -> Response {
    set split = make.string.index_of(raw, "\r\n\r\n")
    setc head = raw
    setc body = ""
    when split >= 0 {
        head = @str_slice(raw, 0, split)
        body = make.string.slice_from(raw, split + 4)
    }
    set lines = make.string.lines(head)
    when lines.length == 0 { fail "empty HTTP response" }
    set status_line = lines[1]
    set parts = make.string.split(status_line, " ")
    setc status = 0
    when parts.length >= 2 { status = make.string.parse_int(parts[2])? }
    setc reason = ""
    when parts.length > 2 {
        setc piece = 3
        loop {
            while piece <= parts.length {
                when piece > 3 { reason = @str_concat(reason, " ") }
                reason = @str_concat(reason, parts[piece])
                piece = piece + 1
            }
        }
    }
    setc header_list = make.collections.string_list()
    setc i = 2
    loop {
        while i <= lines.length {
            insert header_list = lines[i]
            i = i + 1
        }
    }
    return Response {
        status = status,
        reason = reason,
        headers = header_list,
        body = body,
        elapsed_ms = 0
    }
}

/// Fetch a URL. HTTPS needs `curl`; plain HTTP uses Foundation's own sockets.
pub reuse http_get(url: string) {
    return request("GET", url, "", "")
}

pub reuse http_post(url: string, body: string, content_type: string) {
    return request("POST", url, body, content_type)
}

pub reuse http_put(url: string, body: string, content_type: string) {
    return request("PUT", url, body, content_type)
}

pub reuse http_delete(url: string) -> Response {
    return request("DELETE", url, "", "")?
}

/// GET a URL and parse the response body as JSON.
pub reuse http_json(url: string) {
    set response = http_get(url)
    when response.ok == off { fail response.error }
    set doc = make.json.parse(response.value.body)
    when doc.ok == off {
        fail @str_concat("body is not JSON: ", doc.error)
    }
    return doc.value
}

reuse request(method: string, url: string, body: string, content_type: string) {
    set started = @mono_ns()
    setc response = Response { status = 0, reason = "", headers = [], body = "", elapsed_ms = 0 }
    set secured = is_secure(url)
    when secured {
        when tls_available() == off {
            fail "HTTPS needs curl: install curl or use an http:// URL"
        }
    }
    when secured {
        response = curl_request(method, url, body, content_type)?
    }
    anyelse {
        response = socket_request(method, url, body, content_type)?
    }
    setc final = response
    final.elapsed_ms = (@mono_ns() - started) / 1000000
    return final
}

reuse shell_quote(text: string) -> string {
    return @str_concat("'", @str_concat(make.string.replace(text, "'", "'\\''"), "'"))
}

reuse curl_request(method: string, url: string, body: string, content_type: string) -> Response {
    setc command = "curl -sS -i --max-time 30 -X "
    command = @str_concat(command, shell_quote(method))
    when content_type.length > 0 {
        command = @str_concat(command, " -H ")
        command = @str_concat(command, shell_quote(@str_concat("Content-Type: ", content_type)))
    }
    when body.length > 0 {
        command = @str_concat(command, " --data-binary ")
        command = @str_concat(command, shell_quote(body))
    }
    command = @str_concat(command, " ")
    command = @str_concat(command, shell_quote(url))
    set raw = @shell_read(command)
    when raw.length == 0 { fail "curl returned nothing (is the host reachable?)" }
    return parse_response(raw)?
}

reuse socket_request(method: string, url: string, body: string, content_type: string) -> Response {
    set parsed = parse_url(url)?
    when parsed.scheme != "http" {
        fail @str_concat("only http:// and https:// are supported, not ", parsed.scheme)
    }
    set socket = connect(parsed.host, parsed.port, 10000)?
    setc text = @str_concat(method, " ")
    text = @str_concat(text, parsed.path)
    when parsed.query.length > 0 {
        text = @str_concat(text, "?")
        text = @str_concat(text, parsed.query)
    }
    text = @str_concat(text, " HTTP/1.1\r\nHost: ")
    text = @str_concat(text, parsed.host)
    text = @str_concat(text, "\r\nUser-Agent: -A-Foundation/1.0\r\nAccept: */*\r\nConnection: close\r\n")
    when body.length > 0 {
        text = @str_concat(text, "Content-Length: ")
        text = @str_concat(text, @str_from_int(body.length))
        text = @str_concat(text, "\r\nContent-Type: ")
        when content_type.length > 0 { text = @str_concat(text, content_type) }
        anyelse { text = @str_concat(text, "text/plain") }
        text = @str_concat(text, "\r\n")
    }
    text = @str_concat(text, "\r\n")
    when body.length > 0 { text = @str_concat(text, body) }
    set sent = socket.send(text)
    when sent.ok == off {
        socket.close()
        fail sent.error
    }
    set raw = socket.receive_all()
    socket.close()
    when raw.length == 0 { fail "the server closed the connection without a response" }
    return parse_response(raw)?
}

// --------------------------------------------------------------------- TCP

pub struct TcpSocket {
    fd: int
    is_open: bool
}

/// Open a TCP connection; `fail` with the reason when it cannot connect.
pub reuse connect(host: string, port: int, timeout_ms: int) {
    when host.length == 0 { fail "empty host name" }
    when port <= 0 { fail "port must be positive" }
    set fd = @tcp_connect(host, port, timeout_ms)
    when fd < 0 {
        fail @str_concat(@str_concat("cannot connect to ", host), @str_concat(":", @str_from_int(port)))
    }
    return TcpSocket { fd = fd, is_open = on }
}

impl TcpSocket {
    /// Send all of `text`; `fail` when the socket is closed or the write fails.
    reuse send(self, text: string) {
        when self.is_open == off { fail "socket is closed" }
        set sent = @tcp_send(self.fd, text)
        when sent < 0 { fail "send failed" }
        return sent
    }

    /// Read at most `max_bytes`; returns "" at end of stream.
    reuse receive(self, max_bytes: int) -> string {
        when self.is_open == off { return "" }
        return @tcp_recv(self.fd, max_bytes)
    }

    /// Read until the peer closes the connection.
    reuse receive_all(self) {
        setc out = ""
        setc reading = on
        setc rounds = 0
        loop {
            while reading {
                set chunk = @tcp_recv(self.fd, 65536)
                when chunk.length == 0 { reading = off }
                anyelse {
                    out = @str_concat(out, chunk)
                    rounds = rounds + 1
                    when rounds > 100000 { reading = off }
                }
            }
        }
        return out
    }

    /// Read until `marker` appears in the stream, or `fail` on timeout.
    reuse receive_until(self, marker: string) {
        setc out = ""
        setc reading = on
        loop {
            while reading {
                set chunk = @tcp_recv(self.fd, 4096)
                when chunk.length == 0 { reading = off }
                anyelse {
                    out = @str_concat(out, chunk)
                    when make.string.contains(out, marker) { reading = off }
                }
            }
        }
        when out.length == 0 { fail "connection closed before the marker arrived" }
        return out
    }

    reuse close(self) {
        when self.is_open {
            @tcp_close(self.fd)
            setc s = self
            s.is_open = off
        }
    }
}

/// Resolve a host name to an IPv4 address, or `fail`.
pub reuse resolve(host: string) {
    set address = @net_resolve(host)
    when address.length == 0 {
        fail @str_concat("cannot resolve '", @str_concat(host, "'"))
    }
    return address
}

// --------------------------------------------------------------------- UDP

pub struct UdpSocket {
    fd: int
    is_open: bool
}

pub reuse udp_socket() -> UdpSocket {
    return UdpSocket { fd = @udp_open(), is_open = on }
}

impl UdpSocket {
    reuse send_to(self, host: string, port: int, text: string) {
        when self.is_open == off { fail "socket is closed" }
        set sent = @udp_send_to(self.fd, host, port, text)
        when sent < 0 { fail "udp send failed" }
        return sent
    }

    /// Receive up to `max_bytes`, waiting at most `timeout_ms`.
    reuse receive_from(self, max_bytes: int, timeout_ms: int) -> string {
        when self.is_open == off { return "" }
        return @udp_recv_from(self.fd, max_bytes, timeout_ms)
    }

    reuse close(self) {
        when self.is_open {
            @tcp_close(self.fd)
            setc s = self
            s.is_open = off
        }
    }
}
