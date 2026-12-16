// Writing JSON. Most of these are serde_json's own tests.
package json_tests

import { SortedMap } from "collections"
import "io"
import { Serialize, Serializer as SerialSerializer } from "serial"
import { SerializeMap, SerializeSeq } from "serial/ser"
import { Bytes, ByteBuf } from "serial/bytes"
import { Value, toString, toStringPretty, toValue, toVec, toWriter } from "json"
import { PrettyFormatter, Serializer } from "json/ser"

/// Checks the text of `value`, by way of a `Value` too.
func writes<T: Serialize>(value: T, text: &string) {
    assertEq(toString(&value).unwrap(), text)
    assertEq(toString(&toValue(&value).unwrap()).unwrap(), text)
}

func writesPretty<T: Serialize>(value: T, text: &string) {
    assertEq(toStringPretty(&value).unwrap(), text)
    assertEq(format("{:#}", toValue(&value).unwrap()), text)
}

@test
func scalarsToText() {
    writes((), "null")
    writes(uint64.MAX, "18446744073709551615")
    writes(int64.MIN, "-9223372036854775808")
    writes(3.0, "3.0")
    writes(-1.5, "-1.5")
    writes(float64.MIN, "-1.7976931348623157e+308")
    writes(float64.EPSILON, "2.220446049250313e-16")
    assertEq(toString(&(0.1 as float32)).unwrap(), "0.1")
    // A `Value` holds a `float64`, which has more digits to show.
    assertEq(format("{}", toValue(0.1 as float32).unwrap()), "0.10000000149011612")
    writes(true, "true")
    writes("foo", "\"foo\"")
    for (c, text) in [('"', "\"\\\"\""), ('\\', "\"\\\\\""), ('/', "\"/\""), ('\u{8}', "\"\\b\""), ('\u{c}', "\"\\f\""), ('\u{b}', "\"\\u000b\""), ('\u{3a3}', "\"\u{3a3}\"")] {
        writes(c, text)
    }
    writes(Some("jodhpurs"), "\"jodhpurs\"")
    writes(None<int32>, "null")
    assertEq(toString(&uint128.MAX).unwrap(), "340282366920938463463374607431768211455")
    assertEq(toString(&int128.MIN).unwrap(), "-170141183460469231731687303715884105728")
}

@test
func nonFiniteFloatsAreNull() {
    for x in [float64.NAN, float64.INFINITY, float64.NEG_INFINITY] {
        assert(toValue(x).unwrap().isNull())
        assert(toValue(x as float32).unwrap().isNull())
        assertEq(toString(&x).unwrap(), "null")
    }
}

@test
func listsToText() {
    writes([[1, 2, 3].toVec(), Vec.new()].toVec(), "[[1,2,3],[]]")
    writes((5, (6, "abc")), "[5,[6,\"abc\"]]")
    writesPretty(Vec<bool>.new(), "[]")
    writesPretty([[1, 2].toVec(), Vec.new()].toVec(), "[\n  [\n    1,\n    2\n  ],\n  []\n]")
}

@test
func objectsToText() {
    var inner = SortedMap.new()
    inner.insert("a", [1].toVec())
    var map = SortedMap.new()
    map.insert("x", inner)
    map.insert("y", SortedMap.new())
    writes(map.clone(), "{\"x\":{\"a\":[1]},\"y\":{}}")
    writesPretty(map, "{\n  \"x\": {\n    \"a\": [\n      1\n    ]\n  },\n  \"y\": {}\n}")
    writes(Sibling { rfilename: "x".toString(), size: None }, "{\"rfilename\":\"x\",\"size\":null}")
}

@test
func enumsToText() {
    writes(Shape.Unit, "\"Unit\"")
    writes(Shape.Newtype(5), "{\"Newtype\":5}")
    writes(Shape.Tuple(1, "a".toString()), "{\"Tuple\":[1,\"a\"]}")
    writes(Shape.Struct { a: 1 }, "{\"Struct\":{\"a\":1}}")
    writesPretty(Shape.Tuple(1, "a".toString()), "{\n  \"Tuple\": [\n    1,\n    \"a\"\n  ]\n}")
}

/// A list and a map that don't say how long they are.
struct Unsized

implement Serialize for Unsized {
    func serialize<S: SerialSerializer>(&self, serializer: S) -> Result<S.Ok, S.Error> {
        var map = serializer.serializeMap(None)?
        map.serializeEntry("empty", &UnsizedSeq(0))?
        map.serializeEntry("two", &UnsizedSeq(2))?
        map.end()
    }
}

struct UnsizedSeq(int32)

implement Serialize for UnsizedSeq {
    func serialize<S: SerialSerializer>(&self, serializer: S) -> Result<S.Ok, S.Error> {
        var seq = serializer.serializeSeq(None)?
        for i in 0..self.0 {
            seq.serializeElement(&i)?
        }
        seq.end()
    }
}

@test
func withoutLengths() {
    writes(Unsized, "{\"empty\":[],\"two\":[0,1]}")
    writesPretty(Unsized, "{\n  \"empty\": [],\n  \"two\": [\n    0,\n    1\n  ]\n}")
}

@test
func keysToText() {
    func map<K: Ord>(key: K) -> SortedMap<K, int32> {
        var m = SortedMap.new()
        m.insert(key, 1)
        m
    }
    writes(map(-1), "{\"-1\":1}")
    writes(map(true), "{\"true\":1}")
    writes(map('c'), "{\"c\":1}")
    assertEq(toString(&map(uint128.MAX)).unwrap(), "{\"340282366920938463463374607431768211455\":1}")
    assertEq(format("{}", toVec(&map((1, 2))).unwrapErr()), "key must be a string")
    assertEq(format("{}", toValue(&map((1, 2))).unwrapErr()), "key must be a string")
    assertEq(format("{}", toVec(&map(None<int32>)).unwrapErr()), "key must be a string")
}

struct FloatKey(float64)

implement Serialize for FloatKey {
    func serialize<S: SerialSerializer>(&self, serializer: S) -> Result<S.Ok, S.Error> {
        var map = serializer.serializeMap(Some(1))?
        map.serializeEntry(&self.0, "x")?
        map.end()
    }
}

@test
func floatKeys() {
    writes(FloatKey(1.23), "{\"1.23\":\"x\"}")
    for x in [float64.NAN, float64.INFINITY] {
        assert(toString(&FloatKey(x)).isErr())
        assert(toValue(&FloatKey(x)).isErr())
    }
}

@test
func bytesToText() {
    writes(Bytes(&[]), "[]")
    writes(Bytes(&[1, 2, 3]), "[1,2,3]")
    writes(ByteBuf.from([1, 2, 3].toVec()), "[1,2,3]")
}

@test
func customIndent() {
    var out: Vec<uint8> = Vec.new()
    var serializer = Serializer.withFormatter(&mut out, PrettyFormatter.withIndent(b"\t"))
    [1].serialize(&mut serializer).unwrap()
    assertEq(out, b"[\n\t1\n]")
}

/// A writer that holds a few bytes and then fails.
struct SmallWriter(uint)

implement io.BlockingWriter for SmallWriter {
    func writeBlocking(&mut self, buf: &[uint8]) -> io.Result<uint> {
        if self.0 == 0 {
            return Err(io.Error.from(io.ErrorKind.WriteZero))
        }
        let n = buf.len().min(self.0)
        self.0 -= n
        Ok(n)
    }
    func flushBlocking(&mut self) -> io.Result<()> { Ok(()) }
}

@test
func failingWriters() {
    for room in 0..9 {
        assert(toWriter(SmallWriter(room), &[1, 2, 3, 4]).unwrapErr().isIo())
    }
    assert(toWriter(SmallWriter(9), &[1, 2, 3, 4]).isOk())
}

@test
func values128() {
    assertEq(format("{}", toValue(uint64.MAX as uint128).unwrap()), "18446744073709551615")
    assertEq(format("{}", toValue(int64.MIN as int128).unwrap()), "-9223372036854775808")
    if cfg(feature = "arbitraryPrecision") {
        assertEq(format("{}", toValue(uint64.MAX as uint128 + 1).unwrap()), "18446744073709551616")
    } else {
        assertEq(format("{}", toValue(uint64.MAX as uint128 + 1).unwrapErr()), "number out of range")
    }
    let _: Value = toValue(()).unwrap()
}
