// Reading JSON. Most of these are serde_json's own tests.
package json_tests

import "fmt"
import { SortedMap } from "collections"
import "io"
import { Deserialize, DeserializeOwned } from "serial"
import { ByteBuf } from "serial/bytes"
import { Error, Value, fromReader, fromSlice, fromStr, fromValue } from "json"

/// Reads `text` every way there is, and checks that all give `want`.
func reads<T: DeserializeOwned + PartialEq + fmt.Debug>(text: &string, want: T) {
    assertEq(fromStr<T>(text).unwrap(), want)
    assertEq(fromSlice<T>(text.asBytes()).unwrap(), want)
    assertEq(fromReader<&[uint8], T>(text.asBytes()).unwrap(), want)
    let value: Value = fromStr(text).unwrap()
    assertEq(T.deserialize(&value).unwrap(), want)
    assertEq(fromValue<T>(value).unwrap(), want)
}

func errorOf<T>(result: Result<T, Error>) -> Error {
    match result {
        Ok(_) => panic("this should have failed")
        Err(e) => e
    }
}

/// Checks that reading `text` as a `T` fails with this message.
func fails<T: DeserializeOwned>(text: &string, message: &string) { failsAt<T>(text, message, message) }

/// As `fails`, with another message from a reader. As in serde_json, its
/// position can count a byte that was only looked at.
func failsAt<T: DeserializeOwned>(text: &string, message: &string, fromReaders: &string) {
    assertEq(format("{}", errorOf(fromStr<T>(text))), message)
    assertEq(format("{}", errorOf(fromSlice<T>(text.asBytes()))), message)
    assertEq(format("{}", errorOf(fromReader<&[uint8], T>(text.asBytes()))), fromReaders)
}

@test
func scalars() {
    reads("null", ())
    fails<()>("n", "EOF while parsing a value at line 1 column 1")
    fails<()>("nulla", "trailing characters at line 1 column 5")
    reads(" true ", true)
    fails<bool>("truz", "expected ident at line 1 column 4")
    reads("\"n\"", 'n')
    fails<char>("\"ab\"", "invalid value: string \"ab\", expected a character at line 1 column 4")
    reads("-9223372036854775808", int64.MIN)
    reads("18446744073709551615", uint64.MAX)
    reads("18446744073709551616", 18446744073709551616.0)
    reads("0.00000000000000001", 1e-17)
    fails<string>("null", "invalid type: null, expected a string at line 1 column 4")
}

@test
func numberErrors() {
    fails<float64>("+", "expected value at line 1 column 1")
    fails<float64>("-", "EOF while parsing a value at line 1 column 1")
    fails<float64>("00", "invalid number at line 1 column 2")
    fails<float64>("0x80", "trailing characters at line 1 column 2")
    fails<float64>(".0", "expected value at line 1 column 1")
    fails<float64>("0.", "EOF while parsing a value at line 1 column 2")
    fails<float64>("1.a", "invalid number at line 1 column 3")
    fails<float64>("1e+", "EOF while parsing a value at line 1 column 3")
    fails<float64>("100e777777777777777777777777777", "number out of range at line 1 column 14")
    fails<float64>("-100e777777777777777777777777777", "number out of range at line 1 column 15")
    let zeros = "0".repeat(300)
    fails<float64>(&format("1{zeros}000000000"), "number out of range at line 1 column 310")
    fails<float64>(&format("1{zeros}.0e9"), "number out of range at line 1 column 305")
    fails<float64>(&format("1{zeros}e9"), "number out of range at line 1 column 303")
}

@test
func negativeZero() {
    for text in ["-0", "-0.0", "-0e2", "-0.0e2", "-1e-400", "-1e-4000000000000000000000000000000000000000000000000"] {
        assert(fromStr<float32>(text).unwrap().isSignNegative())
        assert(fromStr<float64>(text).unwrap().isSignNegative())
    }
}

@test
func wideIntegers() {
    for n in [int128.MIN, -1, 0, 1, int128.MAX] {
        assertEq(fromStr<int128>(&format("{n}")).unwrap(), n)
    }
    assertEq(fromStr<uint128>(&format("{}", uint128.MAX)).unwrap(), uint128.MAX)
    fails<int128>("-170141183460469231731687303715884105729", "number out of range at line 1 column 40")
    fails<int128>("170141183460469231731687303715884105728", "number out of range at line 1 column 39")
    fails<uint128>("-1", "number out of range at line 1 column 1")
}

@test
func strings() {
    reads("\"\"", "".toString())
    reads(" \"foo\" ", "foo".toString())
    reads("\"\\\"\\b\\n\\r\\t\"", "\"\u{8}\n\r\t".toString())
    reads("\"\\u12ab\\uAB12\"", "\u{12ab}\u{AB12}".toString())
    reads("\"\\uD83C\\uDF95\"", "\u{1F395}".toString())
    fails<string>("\"lol", "EOF while parsing a string at line 1 column 4")
    fails<string>("\"lol\"a", "trailing characters at line 1 column 6")
    fails<string>("\"\\uD83C\\uFFFF\"", "lone leading surrogate in hex escape at line 1 column 13")
    assertEq(format("{}", errorOf(fromSlice<string>(&[b'"', 159, 146, 150, b'"']))), "invalid unicode code point at line 1 column 2")
    assertEq(format("{}", errorOf(fromSlice<string>(&[b'"', b'\\', b'u', 250, 48, 51, 48, b'"']))), "invalid escape at line 1 column 7")
}

/// The search for the end of a string looks at several bytes at a time, so
/// a control character has to be found wherever it is.
@test
func controlCharacters() {
    for n in 0..16 {
        for m in 0..16 {
            let text = format("\"{}\n{}\"", " ".repeat(n), " ".repeat(m))
            fails<string>(&text, "control character (\\u0000-\\u001F) found while parsing a string at line 2 column 0")
        }
    }
}

@test
func listsAndObjects() {
    reads("[]", Vec<int32>.new())
    reads("[1, 3 , 2]", [1, 3, 2].toVec())
    fails<Vec<float64>>("[1,", "EOF while parsing a value at line 1 column 3")
    fails<Vec<float64>>("[1 a", "expected `,` or `]` at line 1 column 4")
    fails<Vec<float64>>("[1,]", "trailing comma at line 1 column 4")
    var map = SortedMap.new()
    map.insert("a".toString(), 3)
    map.insert("b".toString(), 4)
    reads("{ \"a\" : 3, \"b\" : 4 }", map)
    fails<SortedMap<string, uint32>>("{1", "key must be a string at line 1 column 2")
    fails<SortedMap<string, uint32>>("{\"a\"", "EOF while parsing an object at line 1 column 4")
    fails<SortedMap<string, uint32>>("{\"a\":1,}", "trailing comma at line 1 column 8")
    fails<SortedMap<string, string>>("{\n  \"foo\":\n \"bar\"", "EOF while parsing an object at line 3 column 6")
}

@test
func structsAndEnums() {
    reads("{\"rfilename\":\"x\",\"size\":3,\"other\":[{}]}", Sibling { rfilename: "x".toString(), size: Some(3) })
    reads("{\"rfilename\":\"x\"}", Sibling { rfilename: "x".toString(), size: None })
    reads("[\"x\",null]", Sibling { rfilename: "x".toString(), size: None })
    fails<Sibling>("{}", "missing field `rfilename` at line 1 column 2")
    fails<Sibling>("[\"x\",3,4]", "trailing characters at line 1 column 8")
    reads("\"Unit\"", Shape.Unit)
    reads("{\"Newtype\":5}", Shape.Newtype(5))
    reads("{\"Tuple\":[1,\"a\"]}", Shape.Tuple(1, "a".toString()))
    reads("{\"Struct\":{\"a\":1}}", Shape.Struct { a: 1 })
    fails<Shape>("\"unknown\"", "unknown variant `unknown`, expected one of `Unit`, `Newtype`, `Tuple`, `Struct` at line 1 column 9")
    failsAt<Shape>("{\"Unit\":null,\"Newtype\":1}", "expected value at line 1 column 12", "expected value at line 1 column 13")
}

@test
func numericKeys() {
    var map = SortedMap.new()
    map.insert(-1, true)
    map.insert(1, false)
    reads("{\"-1\":true,\"1\":false}", map)
    failsAt<SortedMap<int32, ()>>("{\"x\":null}", "invalid value: expected key to be a number in quotes at line 1 column 2", "invalid value: expected key to be a number in quotes at line 1 column 3")
    failsAt<SortedMap<int32, ()>>("{\" 123\":null}", "invalid value: expected key to be a number in quotes at line 1 column 2", "invalid value: expected key to be a number in quotes at line 1 column 3")
    fails<SortedMap<int32, ()>>("{\"123 \":null}", "expected `\"` at line 1 column 6")
    let value: Value = fromStr("{\"123 \":null}").unwrap()
    let e = errorOf(fromValue<SortedMap<int32, ()>>(value))
    assertEq(format("{e}"), "invalid value: expected key to be a number in quotes")
}

/// Strings with no escapes are borrowed from the input.
@test
func borrowing() {
    let s: &string = fromStr("\"borrowed\"").unwrap()
    assertEq(s, "borrowed")
    let map: SortedMap<&string, ()> = fromSlice(b"{\"borrowed\":null}").unwrap()
    assert(map.containsKey("borrowed"))
    let value: Value = fromStr("[\"a\"]").unwrap()
    let borrowed: Vec<&string> = Deserialize.deserialize(&value).unwrap()
    assertEq(borrowed, ["a"])
    assert(fromStr<&string>("\"\\n\"").isErr())
}

/// Bytes can be what a string can't: lone surrogates become three bytes.
@test
func bytes() {
    func check(text: &string, want: &[uint8]) { assertEq(fromStr<ByteBuf>(text).unwrap().intoVec(), want) }
    check("[]", &[])
    check("[1, 2, 3]", &[1, 2, 3])
    check("\"\\ud83c\"", &[237, 160, 188])
    check("\"\\ud83c\\n\"", &[237, 160, 188, 10])
    check("\"\\ud83c \"", &[237, 160, 188, 32])
    check("\"\\udc01\"", &[237, 176, 129])
    check("\"\\ud83c\\ud83c\"", &[237, 160, 188, 237, 160, 188])
    check("\"\\ud83c\\u0061\"", &[237, 160, 188, 97])
    check("\"\\ud83c\\u0080\"", &[237, 160, 188, 194, 128])
    check("\"\\ud83c\\uffff\"", &[237, 160, 188, 239, 191, 191])
    check("\"\\ud83c\\udc00\"", &[240, 159, 128, 128])
    check("\"\\ud83c\\ud83c\\udc00\"", &[237, 160, 188, 240, 159, 128, 128])
    assert(fromStr<ByteBuf>("\"\\ud83c\\!\"").isErr())
    assert(fromStr<ByteBuf>("\"\\ud83c\\u\"").isErr())
}

@test
func depth() {
    assert(fromStr<Value>(&format("{}{}", "[".repeat(127), "]".repeat(127))).isOk())
    fails<Value>(&"[".repeat(129), "recursion limit exceeded at line 1 column 128")
    // Skipping doesn't recurse, so it has no limit.
    let deep = format("{{\"rfilename\":\"x\",\"other\":{}{}}}", "[".repeat(5000), "]".repeat(5000))
    assert(fromStr<Sibling>(&deep).isOk())
}

/// A reader that always fails.
struct FailReader(io.ErrorKind)

implement io.BlockingReader for FailReader {
    func readBlocking(&mut self, buf: &mut [uint8]) raises io.Error -> uint {
        let _ = buf
        raise io.Error.from(self.0)
    }
}

@test
func categories() {
    assert(errorOf(fromStr<string>("123")).isData())
    assert(errorOf(fromStr<string>("]")).isSyntax())
    for text in ["", "\"", "\"\\", "\"\\u", "\"\\u0", "\"\\u000"] {
        assert(errorOf(fromStr<string>(text)).isEof())
    }
    for text in ["[", "[0", "[0,"] {
        assert(errorOf(fromStr<Vec<uint>>(text)).isEof())
    }
    for text in ["{", "{\"k\"", "{\"k\":", "{\"k\":0", "{\"k\":0,"] {
        assert(errorOf(fromStr<SortedMap<string, uint>>(text)).isEof())
    }
    let e = errorOf(fromReader<FailReader, string>(FailReader(io.ErrorKind.NotConnected)))
    assert(e.isIo())
    assertEq(e.ioErrorKind(), Some(io.ErrorKind.NotConnected))
}

@test
func intoIoErrors() {
    func kind(e: Error) -> io.ErrorKind { io.Error.from(e).kind() }
    assertEq(kind(errorOf(fromStr<string>("\"\\u"))), io.ErrorKind.UnexpectedEof)
    assertEq(kind(errorOf(fromStr<string>("0"))), io.ErrorKind.InvalidData)
    assertEq(kind(errorOf(fromStr<string>("]"))), io.ErrorKind.InvalidData)
    assertEq(kind(errorOf(fromReader<FailReader, uint8>(FailReader(io.ErrorKind.NotConnected)))), io.ErrorKind.NotConnected)
}
