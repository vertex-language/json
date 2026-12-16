// Tests for json 1.0 optional features: `preserveOrder`, `rawValue`,
// `arbitraryPrecision`, `unboundedDepth`, and `floatRoundtrip`.
package json_tests

@cfg(feature = "rawValue")
import { Box } from "boxed"
import { Deserialize } from "serial"
import { Deserializer, Map, Number, Value, fromReader, fromSlice, fromStr, fromValue, toString, toValue } from "json"
@cfg(feature = "rawValue")
import { RawValue, toRawValue } from "json"

@cfg(feature = "preserveOrder")
@test
func preserveOrderKeepsInputOrder() {
    let v: Value = fromStr("{\"z\":1,\"a\":2,\"m\":3}").unwrap()
    assertEq(toString(&v).unwrap(), "{\"z\":1,\"a\":2,\"m\":3}")
    var m: Map<string, Value> = fromStr("{\"c\":3,\"a\":1,\"b\":2}").unwrap()
    let ks: Vec<&string> = m.keys().map(func(k) { k.asStr() }).collect()
    assertEq(ks, vec["c", "a", "b"])
    m.sortKeys()
    let sorted: Vec<&string> = m.keys().map(func(k) { k.asStr() }).collect()
    assertEq(sorted, vec["a", "b", "c"])
}

@cfg(feature = "rawValue")
@test
func rawValueBorrowedAndBoxed() {
    let input = "{\"a\": [1, 2, 3], \"b\": \"hi\"}"
    let borrowed: &RawValue = fromStr(input).unwrap()
    assertEq(borrowed.get(), input)
    assertEq(toString(borrowed).unwrap(), input)

    let boxed: Box<RawValue> = fromStr("  [true, null, 42]  ").unwrap()
    assertEq(boxed.get(), "[true, null, 42]")
    assertEq(toString(&boxed).unwrap(), "[true, null, 42]")

    let fromR: Box<RawValue> = fromReader("{\"k\":123}".asBytes()).unwrap()
    assertEq(fromR.get(), "{\"k\":123}")

    let made = toRawValue(&vec[1 as int32, 2, 3]).unwrap()
    assertEq(made.get(), "[1,2,3]")

    let v = toValue(&made).unwrap()
    assertEq(toString(&v).unwrap(), "[1,2,3]")

    let back: Box<RawValue> = fromValue(v).unwrap()
    assertEq(back.get(), "[1,2,3]")

    assert(RawValue.fromString("{\"ok\":1}".toString()).isOk())
    assert(RawValue.fromString("{bad".toString()).isErr())
    assert(RawValue.fromString("1 2".toString()).isErr())
}

@cfg(feature = "arbitraryPrecision")
@test
func arbitraryPrecisionNumbers() {
    let big = "1234567890123456789012345678901234567890.000100"
    let n: Number = fromStr(big).unwrap()
    assertEq(n.asStr(), big)
    assertEq(toString(&n).unwrap(), big)
    assert(n.isF64())
    assert(!n.isU64())
    assert(!n.isI64())

    let v: Value = fromStr("{\"exact\": 1.000000000000000000000000000001, \"huge\": 99999999999999999999999999999999}").unwrap()
    assertEq(v["exact"].asNumber().unwrap().asStr(), "1.000000000000000000000000000001")
    assertEq(v["huge"].asNumber().unwrap().asStr(), "99999999999999999999999999999999")
    let out = toString(&v).unwrap()
    assert(out.contains("1.000000000000000000000000000001"))
    assert(out.contains("99999999999999999999999999999999"))
}

@cfg(feature = "unboundedDepth")
@test
func unboundedDepthParsesDeepNesting() {
    var deep = String.new()
    var i: uint = 0
    while i < 200 {
        deep.push('[')
        i += 1
    }
    i = 0
    while i < 200 {
        deep.push(']')
        i += 1
    }
    // Still fails by default (128 limit).
    assert(fromStr<Value>(deep.asStr()).isErr())
    // Succeeds when recursion limit is disabled.
    var de = Deserializer.fromStr(deep.asStr())
    de.disableRecursionLimit()
    let v: Value = Value.deserialize(&mut de).unwrap()
    de.end().unwrap()
    assert(v.isArray())
}
