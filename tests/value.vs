// `Value`, `Number`, `Map` and streams. Most of these are serde_json's own
// tests.
package json_tests

import "fmt"
import { SortedMap } from "collections"
import { DefaultHasher, Hash, Hasher } from "hash"
import { replace } from "mem"
import { Deserialize } from "serial"
import { IntoDeserializer } from "serial/de"
import { Deserializer, Error, Map, Number, Value, fromStr, toString, toStringPretty, toValue } from "json"

func value(text: &string) -> Value { fromStr(text).unwrap() }

@test
func pointers() {
    // From RFC 6901.
    var data = value("{\"foo\":[\"bar\",\"baz\"],\"\":0,\"a/b\":1,\"c%d\":2,\"e^f\":3,\"g|h\":4,\"i\\\\j\":5,\"k\\\"l\":6,\" \":7,\"m~n\":8}")
    assertEq(data.pointer("").unwrap(), &data)
    assertEq(data.pointer("/foo").unwrap(), &value("[\"bar\",\"baz\"]"))
    assertEq(*data.pointer("/foo/0").unwrap(), "bar")
    for (path, n) in [("/", 0), ("/a~1b", 1), ("/c%d", 2), ("/e^f", 3), ("/g|h", 4), ("/i\\j", 5), ("/k\"l", 6), ("/ ", 7), ("/m~0n", 8)] {
        assertEq(*data.pointer(path).unwrap(), n)
        assertEq(*data.pointerMut(path).unwrap(), n)
    }
    for path in ["/unknown", "/e^f/ertz", "/foo/00", "/foo/01", "foo"] {
        assert(data.pointer(path).isNone())
        assert(data.pointerMut(path).isNone())
    }
    *data.pointerMut("/").unwrap() = 100.into()
    assertEq(*data.pointer("/").unwrap(), 100)
    *data.pointerMut("/foo/0").unwrap() = "buzz".into()
    assertEq(data["foo"][0], "buzz")
    assertEq(data.pointerMut("/a~1b").unwrap().take(), 1)
    assert(data["a/b"].isNull())
}

@test
func indexing() {
    var data = value("{\"a\":[1,{\"b\":2}]}")
    assertEq(data["a"][1]["b"], 2)
    assert(data["x"]["y"][3].isNull())
    assert(data.get("x").isNone())
    assertEq(data.get("a").unwrap().get(0).unwrap().asI64(), Some(1))
    data["a"][0] = "new".into()
    data["added"]["deep"] = true.into()
    assertEq(format("{data}"), "{\"a\":[\"new\",{\"b\":2}],\"added\":{\"deep\":true}}")
    let key = "a".toString()
    assert(data[&key].isArray())
    if let Some(items) = data.getMut("a").andThen(func(v) { v.asArrayMut() }) {
        items.push(Value.Null)
    }
    assertEq(data["a"].asArray().unwrap().len(), 3)
}

@test
func conversions() {
    assertEq(Value.from("x"), "x")
    assertEq(Value.from(string.from("x")), string.from("x"))
    assertEq(Value.from([1, 2].toVec()), value("[1,2]"))
    assertEq(Value.from([1, 2]), value("[1,2]"))
    assertEq(Value.from(Some(1.5)), 1.5)
    assert(Value.from(None<bool>).isNull())
    assert(Value.from(float64.NAN).isNull())
    let object: Value = [("a", 1), ("b", 2)].intoIter().collect()
    assertEq(object, value("{\"a\":1,\"b\":2}"))
    let list: Value = [1, 2].intoIter().collect()
    assertEq(list, value("[1,2]"))
}

@test
func comparisons() {
    let v = Value.from(42)
    assertEq(v, 42 as int8)
    assertEq(v, 42 as uint64)
    assert(v != 42.5)
    assert(v != "42")
    assert(v != true)
    assert(42 as uint8 == v)
    let s = Value.from("42")
    assertEq(s, "42")
    assert("42" == s)
    assert(s != 42)
    assert(Value.from(true) == true)
    assert(Value.from(float32.MAX) == float32.MAX)
    // Out of range isn't infinite.
    assert(value("1e300") != float32.INFINITY)
    assert(value("-1e39") != float32.NEG_INFINITY)
    assertEq(value("3.4028235e38"), float32.MAX)
}

@test
func numbers() {
    assertEq(format("{:?} {:?}", Number.from(1), Number.from(-1)), "Number(1) Number(-1)")
    assertEq(format("{:?}", Number.fromF64(1.0).unwrap()), "Number(1.0)")
    assertEq(format("{}", Number.fromF64(12e40).unwrap()), "1.2e+41")
    assert(Number.fromF64(float64.INFINITY).isNone())
    assertEq(Number.fromI128(-1), Some(Number.from(-1)))
    if !cfg(feature = "arbitraryPrecision") {
        assert(Number.fromU128(uint128.MAX).isNone())
    }
    assert("1x".parse<Number>().isErr() && " 1".parse<Number>().isErr() && "".parse<Number>().isErr())
    assertEq("-12".parse<Number>().unwrap().asI64(), Some(-12))
    func hashed(n: &Number) -> uint64 {
        var h = DefaultHasher.new()
        n.hash(&mut h)
        h.finish()
    }
    if !cfg(feature = "arbitraryPrecision") {
        let (a, b): (Number, Number) = (fromStr("0.0").unwrap(), fromStr("-0.0").unwrap())
        assertEq(a, b)
        assertEq(hashed(&a), hashed(&b))
    }
}

@test
func debugText() {
    let v = value("{\"Array\":[true],\"Empty\":[],\"Null\":null,\"Object\":{},\"String\":\"...\"}")
    assertEq(format("{v:#?}"), "Object {\n    \"Array\": Array [\n        Bool(true),\n    ],\n    \"Empty\": Array [],\n    \"Null\": Null,\n    \"Object\": Object {},\n    \"String\": String(\"...\"),\n}")
    assertEq(format("{:?}", fromStr<Value>("{0}").unwrapErr()), "Error(\"key must be a string\", line: 1, column: 2)")
}

struct Fail

implement fmt.Write for Fail {
    func writeStr(&mut self, s: &string) raises fmt.Error {
        let _ = s
        raise fmt.Error
    }
}

@test
func displayText() {
    for n in [0, 1, 63, 64, 128, 1000] {
        let v = value(&format("{{\"a\":\"{}\",\"b\":[1,null]}}", "x".repeat(n)))
        assertEq(format("{v}"), toString(&v).unwrap())
        assertEq(format("{v:#}"), toStringPretty(&v).unwrap())
        assert(write(&mut Fail, "{v}").isErr())
    }
}

@test
func maps() {
    var v = value("{\"b\":null,\"a\":null,\"c\":null}")
    let object = v.asObjectMut().unwrap()
    let wantKeys = if cfg(feature = "preserveOrder") { ["b", "a", "c"] } else { ["a", "b", "c"] }
    assertEq(object.keys().cloned().collect<Vec<string>>(), wantKeys)
    object.retain(func(k, _) { k.asStr() != "b" })
    assertEq(object.len(), 2)
    var m: Map<string, Value> = Map.new()
    m.append(object)
    assert(object.isEmpty() && m.containsKey("a") && !m.containsKey("b"))
    m.entry("n").orInsert(1.into())
    assertEq(m["n"], 1)
    assertEq(m.insert("n".toString(), 2.into()), Some(Value.from(1)))
    assertEq(m.remove("n"), Some(Value.from(2)))
    // The last of two wins.
    assertEq(value("{\"a\":1,\"a\":2}")["a"], 2)
    let parsed: Map<string, Value> = "{\"z\":1}".parse().unwrap()
    assertEq(parsed["z"], 1)
}

@test
func mapsOfValuesAsInput() {
    var map = SortedMap.new()
    map.insert("rfilename", Value.from("x"))
    map.insert("size", Value.from(4))
    let s = Sibling.deserialize(map.intoDeserializer()).unwrap()
    assertEq(s, Sibling { rfilename: "x".toString(), size: Some(4) })
}

/// Reads `text` as a stream of values, with each one's text and where it
/// ends.
func stream(text: &string) -> string {
    func run<I: Iterator<Item = Result<Value, Error>>, F: for<a> Fn(&a I) -> uint>(values: I, offset: F) -> string {
        var values = values
        var out = format("{}", offset(&values))
        while let Some(v) = values.next() {
            let text = match v {
                Ok(v) => format("{v}")
                Err(e) => if e.isEof() { "eof".toString() } else { format("{e}") }
            }
            out.pushStr(&format(" {text}@{}", offset(&values)))
            if text == "eof" {
                return out
            }
        }
        format("{out} end@{}", offset(&values))
    }
    let a = run(Deserializer.fromStr(text).intoIter<Value>(), func(s) { s.byteOffset() })
    let b = run(Deserializer.fromSlice(text.asBytes()).intoIter<Value>(), func(s) { s.byteOffset() })
    let c = run(Deserializer.fromReader(text.asBytes()).intoIter<Value>(), func(s) { s.byteOffset() })
    assertEq(a, b)
    assertEq(a, c)
    a
}

@test
func streams() {
    assertEq(stream("{\"x\":39} {\"x\":40}\n[1]"), "0 {\"x\":39}@8 {\"x\":40}@17 [1]@21 end@21")
    assertEq(stream("1 \t\n"), "0 1@1 end@4")
    assertEq(stream("{\"x\":40}\n{\"x\":"), "0 {\"x\":40}@8 eof@9")
    for text in ["{\"x\":4.", "{\"x\":-", "{\"x\":4e"] {
        assertEq(stream(text), "0 eof@0")
    }
    assertEq(stream(""), "0 end@0")
    assertEq(stream("{} true{}1[]\nfalse\"hey\"2 "), "0 {}@2 true@7 {}@9 1@10 []@12 false@18 \"hey\"@23 2@24 end@25")
    assertEq(stream("truefalse"), "0 trailing characters at line 1 column 5@4 false@9 end@9")
    assertEq(stream("true wrong false"), "0 true@4 expected value at line 1 column 6@5 end@5")
}

@test
func takingAndReplacing() {
    var v = value("{\"a\":{\"b\":1}}")
    assertEq(v["a"].take(), value("{\"b\":1}"))
    assertEq(v, value("{\"a\":null}"))
    assertEq(replace(&mut v, Value.default()), value("{\"a\":null}"))
    assert(v.isNull())
    assertEq(toValue(&v).unwrap(), Value.Null)
}
