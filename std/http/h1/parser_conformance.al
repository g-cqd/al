/// RFC 9112 request-head conformance tests for `al.std.http.h1.parser`.
///
/// ```al
/// var h = Span<u64>(stack: 32)
/// let req: Span<u8> = "GET /ok HTTP/1.1\r\nHost: a\r\nContent-Length: 5\r\n\r\n"
/// let res: HTTP1RequestHead = HTTP1Parser.parseRequest(req, length: req.count, limits: HTTPLimits.defaults, &h)
/// expect(res.status == HTTPError.ok && res.contentLength == 5)
/// ```
proven mod al.std.http.h1.parser_conformance

use al.std.http.h1.parser
use al.std.http.types

test "regression: request-head conformance (RFC 9112 §2.2/§2.3/§3.2, RFC 9110 §5.6.1.2/§7.2/§8.6/§9.1)" {
    var h = Span<u64>(stack: 32)
    let lim = HTTPLimits.defaults
    let propfind: Span<u8> = "PROPFIND /x HTTP/1.1\r\nHost: a\r\n\r\n"
    let lower: Span<u8> = "get / HTTP/1.1\r\nHost: a\r\n\r\n"
    let longMethod: Span<u8> = "ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMNOPQRSTUV / HTTP/1.1\r\nHost: a\r\n\r\n"
    let badMethod: Span<u8> = "G(T / HTTP/1.1\r\nHost: a\r\n\r\n"
    let v12: Span<u8> = "GET / HTTP/1.2\r\nHost: a\r\n\r\n"
    let v12NoHost: Span<u8> = "GET / HTTP/1.9\r\n\r\n"
    let v20: Span<u8> = "GET / HTTP/2.0\r\nHost: a\r\n\r\n"
    let v11x: Span<u8> = "GET / HTTP/1.x\r\nHost: a\r\n\r\n"
    let emptyHost: Span<u8> = "GET / HTTP/1.1\r\nHost:\r\n\r\n"
    let fragment: Span<u8> = "GET /a#b HTTP/1.1\r\nHost: a\r\n\r\n"
    let leading: Span<u8> = "\r\nGET /p HTTP/1.1\r\nHost: a\r\nX-A: b\r\n\r\n"
    let twoLeading: Span<u8> = "\r\n\r\nGET / HTTP/1.1\r\nHost: a\r\n\r\n"
    let teComma: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked,\r\n\r\n"
    let teLeadingComma: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: , Chunked\r\n\r\n"
    let teGzip: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: gzip, chunked\r\n\r\n"
    let teTwice: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked, chunked\r\n\r\n"
    let clSame: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 5, 5\r\n\r\n"
    let clDiff: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 5, 6\r\n\r\n"
    let clEmptyElement: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 5,\r\n\r\n"
    let rPropfind: HTTP1RequestHead = HTTP1Parser.parseRequest(propfind, length: propfind.count, limits: lim, &h)
    let rLower: HTTP1RequestHead = HTTP1Parser.parseRequest(lower, length: lower.count, limits: lim, &h)
    let rLong: HTTP1RequestHead = HTTP1Parser.parseRequest(longMethod, length: longMethod.count, limits: lim, &h)
    let rBad: HTTP1RequestHead = HTTP1Parser.parseRequest(badMethod, length: badMethod.count, limits: lim, &h)
    let r12: HTTP1RequestHead = HTTP1Parser.parseRequest(v12, length: v12.count, limits: lim, &h)
    let r12NoHost: HTTP1RequestHead = HTTP1Parser.parseRequest(v12NoHost, length: v12NoHost.count, limits: lim, &h)
    let r20: HTTP1RequestHead = HTTP1Parser.parseRequest(v20, length: v20.count, limits: lim, &h)
    let r11x: HTTP1RequestHead = HTTP1Parser.parseRequest(v11x, length: v11x.count, limits: lim, &h)
    let rEmptyHost: HTTP1RequestHead = HTTP1Parser.parseRequest(emptyHost, length: emptyHost.count, limits: lim, &h)
    let rFragment: HTTP1RequestHead = HTTP1Parser.parseRequest(fragment, length: fragment.count, limits: lim, &h)
    let rLeading: HTTP1RequestHead = HTTP1Parser.parseRequest(leading, length: leading.count, limits: lim, &h)
    let leadingNameOffset = (h[0] & 0xF_FFFF) as usize
    let leadingValueOffset = ((h[1] >> 32) & 0xF_FFFF) as usize
    let rTwo: HTTP1RequestHead = HTTP1Parser.parseRequest(twoLeading, length: twoLeading.count, limits: lim, &h)
    let rTeComma: HTTP1RequestHead = HTTP1Parser.parseRequest(teComma, length: teComma.count, limits: lim, &h)
    let rTeLead: HTTP1RequestHead = HTTP1Parser.parseRequest(teLeadingComma, length: teLeadingComma.count, limits: lim, &h)
    let rTeGzip: HTTP1RequestHead = HTTP1Parser.parseRequest(teGzip, length: teGzip.count, limits: lim, &h)
    let rTeTwice: HTTP1RequestHead = HTTP1Parser.parseRequest(teTwice, length: teTwice.count, limits: lim, &h)
    let dupHost10: Span<u8> = "GET / HTTP/1.0\r\nHost: a\r\nHost: a\r\n\r\n"
    let rDup10: HTTP1RequestHead = HTTP1Parser.parseRequest(dupHost10, length: dupHost10.count, limits: lim, &h)
    let rClSame: HTTP1RequestHead = HTTP1Parser.parseRequest(clSame, length: clSame.count, limits: lim, &h)
    let rClDiff: HTTP1RequestHead = HTTP1Parser.parseRequest(clDiff, length: clDiff.count, limits: lim, &h)
    let rClEmpty: HTTP1RequestHead = HTTP1Parser.parseRequest(clEmptyElement, length: clEmptyElement.count, limits: lim, &h)
    var forms = true
    let goodForms: Span<u8> = "GET /x HTTP/1.1\r\nHost: a\r\n\r\n"
    let absolute: Span<u8> = "GET ftp://a/x HTTP/1.1\r\nHost: a\r\n\r\n"
    let optionsStar: Span<u8> = "OPTIONS * HTTP/1.1\r\nHost: a\r\n\r\n"
    let connect: Span<u8> = "CONNECT a:443 HTTP/1.1\r\nHost: a\r\n\r\n"
    let emptyAuthority: Span<u8> = "GET file:///etc/passwd HTTP/1.1\r\nHost:\r\n\r\n"
    let noSlash: Span<u8> = "GET evil HTTP/1.1\r\nHost: a\r\n\r\n"
    let getStar: Span<u8> = "GET * HTTP/1.1\r\nHost: a\r\n\r\n"
    let getAuthority: Span<u8> = "GET a:80 HTTP/1.1\r\nHost: a\r\n\r\n"
    let connectPath: Span<u8> = "CONNECT /x HTTP/1.1\r\nHost: a\r\n\r\n"
    let connectNoPort: Span<u8> = "CONNECT a HTTP/1.1\r\nHost: a\r\n\r\n"
    let connectAbsolute: Span<u8> = "CONNECT http://a:80/ HTTP/1.1\r\nHost: a\r\n\r\n"
    let badScheme: Span<u8> = "GET htt%p://a/x HTTP/1.1\r\nHost: a\r\n\r\n"
    let digitScheme: Span<u8> = "GET 1tp://a/x HTTP/1.1\r\nHost: a\r\n\r\n"
    let mismatchFtp: Span<u8> = "GET ftp://evil/x HTTP/1.1\r\nHost: a\r\n\r\n"
    forms = forms && HTTP1Parser.parseRequest(goodForms, length: goodForms.count, limits: lim, &h).status == HTTPError.ok
    forms = forms && HTTP1Parser.parseRequest(absolute, length: absolute.count, limits: lim, &h).status == HTTPError.ok
    forms = forms && HTTP1Parser.parseRequest(optionsStar, length: optionsStar.count, limits: lim, &h).status == HTTPError.ok
    forms = forms && HTTP1Parser.parseRequest(connect, length: connect.count, limits: lim, &h).status == HTTPError.ok
    forms = forms && HTTP1Parser.parseRequest(emptyAuthority, length: emptyAuthority.count, limits: lim, &h).status == HTTPError.ok
    forms = forms && HTTP1Parser.parseRequest(noSlash, length: noSlash.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(getStar, length: getStar.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(getAuthority, length: getAuthority.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(connectPath, length: connectPath.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(connectNoPort, length: connectNoPort.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(connectAbsolute, length: connectAbsolute.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(badScheme, length: badScheme.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(digitScheme, length: digitScheme.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(mismatchFtp, length: mismatchFtp.count, limits: lim, &h).status == HTTPError.invalidHost
    var ok: bool = rPropfind.status == HTTPError.ok && rPropfind.method == HTTPMethod.unknown && rLower.status == HTTPError.ok && rLower.method == HTTPMethod.unknown
    ok = ok && rLong.status == HTTPError.ok && rLong.method == HTTPMethod.unknown && rBad.status == HTTPError.invalidRequestLine
    ok = ok && r12.status == HTTPError.ok && r12.version == HTTPVersion.http11 && r12NoHost.status == HTTPError.invalidHost
    ok = ok && r20.status == HTTPError.unsupportedVersion && r11x.status == HTTPError.unsupportedVersion
    ok = ok && rEmptyHost.status == HTTPError.ok && rFragment.status == HTTPError.invalidTarget
    ok = ok && rLeading.status == HTTPError.ok && rLeading.pathOffset == 6 && rLeading.pathLength == 2 && rLeading.consumed == leading.count
    ok = ok && leadingNameOffset == 19 && leading[leadingNameOffset] == 72 && leadingValueOffset == 33 && leading[leadingValueOffset] == 98
    ok = ok && rTwo.status == HTTPError.invalidRequestLine
    ok = ok && rTeComma.status == HTTPError.ok && rTeComma.framing == BodyFraming.chunked
    ok = ok && rTeLead.status == HTTPError.ok && rTeLead.framing == BodyFraming.chunked
    ok = ok && rTeGzip.status == HTTPError.unsupportedTransferEncoding
    ok = ok && rTeTwice.status == HTTPError.unsupportedTransferEncoding
    ok = ok && rDup10.status == HTTPError.invalidHost
    ok = ok && rClSame.status == HTTPError.ok && rClSame.contentLength == 5
    ok = ok && rClDiff.status == HTTPError.invalidContentLength
    ok = ok && rClEmpty.status == HTTPError.invalidContentLength
    expect(ok)
    expect(forms)
}
