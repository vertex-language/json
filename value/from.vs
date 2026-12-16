package value

import { Cow } from "borrow"
import { Str } from "str"
import { String } from "string"
import { Map } from "json/map"

// Making values from Vertex types, and comparing with them.

implement From<int8> for Value {
    func from(n: int8) -> Value { Value.Number(Number.from(n)) }
}

implement From<int16> for Value {
    func from(n: int16) -> Value { Value.Number(Number.from(n)) }
}

implement From<int32> for Value {
    func from(n: int32) -> Value { Value.Number(Number.from(n)) }
}

implement From<int64> for Value {
    func from(n: int64) -> Value { Value.Number(Number.from(n)) }
}

implement From<int> for Value {
    func from(n: int) -> Value { Value.Number(Number.from(n)) }
}

implement From<uint8> for Value {
    func from(n: uint8) -> Value { Value.Number(Number.from(n)) }
}

implement From<uint16> for Value {
    func from(n: uint16) -> Value { Value.Number(Number.from(n)) }
}

implement From<uint32> for Value {
    func from(n: uint32) -> Value { Value.Number(Number.from(n)) }
}

implement From<uint64> for Value {
    func from(n: uint64) -> Value { Value.Number(Number.from(n)) }
}

implement From<uint> for Value {
    func from(n: uint) -> Value { Value.Number(Number.from(n)) }
}

/// Infinities and NaN become `null`.
implement From<float32> for Value {
    func from(x: float32) -> Value { Value.from(x as float64) }
}

/// Infinities and NaN become `null`.
implement From<float64> for Value {
    func from(x: float64) -> Value { Number.fromF64(x).mapOr(Value.Null, Value.Number) }
}

implement From<bool> for Value {
    func from(b: bool) -> Value { Value.Bool(b) }
}

implement From<string> for Value {
    func from(s: string) -> Value { Value.String(s) }
}

implement<a> From<&a string> for Value {
    func from(s: &a string) -> Value { Value.String(s.toString()) }
}

implement<a> From<Cow<a, Str>> for Value {
    func from(s: Cow<a, Str>) -> Value { Value.String(s.intoOwned()) }
}

implement From<Number> for Value {
    func from(n: Number) -> Value { Value.Number(n) }
}

implement From<Map<string, Value>> for Value {
    func from(map: Map<string, Value>) -> Value { Value.Object(map) }
}

implement<T: Into<Value>> From<Vec<T>> for Value {
    func from(items: Vec<T>) -> Value { items.intoIter().collect() }
}

implement<T: Into<Value>, const N: uint> From<[T; N]> for Value {
    func from(items: [T; N]) -> Value { items.intoIter().collect() }
}

implement<a, T: Clone + Into<Value>> From<&a [T]> for Value {
    func from(items: &a [T]) -> Value { items.iter().cloned().collect() }
}

implement From<()> for Value {
    func from(unit: ()) -> Value {
        let _ = unit
        Value.Null
    }
}

/// `None` becomes `null`.
implement<T: Into<Value>> From<Option<T>> for Value {
    func from(value: Option<T>) -> Value { value.mapOr(Value.Null, func(v) { v.into() }) }
}

/// An array of the items.
implement<T: Into<Value>> FromIterator<T> for Value {
    func fromIter<I: IntoIterator<Item = T>>(iter: I) -> Value { Value.Array(iter.intoIter().map(func(v) { v.into() }).collect()) }
}

/// An object of the keys and values.
implement<K: Into<string>, V: Into<Value>> FromIterator<(K, V)> for Value {
    func fromIter<I: IntoIterator<Item = (K, V)>>(iter: I) -> Value { Value.Object(iter.intoIter().map(func(e) { (e.0.into(), e.1.into()) }).collect()) }
}

implement PartialEq<Str> for Value {
    func eq(&self, other: &Str) -> bool { self.asStr() == Some(other) }
}

implement<a> PartialEq<&a string> for Value {
    func eq(&self, other: &&a string) -> bool { self.asStr() == Some(*other) }
}

implement PartialEq<Value> for Str {
    func eq(&self, other: &Value) -> bool { other.asStr() == Some(self) }
}

implement<a> PartialEq<Value> for &a string {
    func eq(&self, other: &Value) -> bool { other.asStr() == Some(*self) }
}

implement PartialEq<string> for Value {
    func eq(&self, other: &String) -> bool { self.asStr() == Some(other.asStr()) }
}

implement PartialEq<Value> for string {
    func eq(&self, other: &Value) -> bool { other.asStr() == Some(self.asStr()) }
}

implement PartialEq<int8> for Value {
    func eq(&self, other: &int8) -> bool { self.asI64() == Some(*other as int64) }
}

implement PartialEq<Value> for int8 {
    func eq(&self, other: &Value) -> bool { other.asI64() == Some(*self as int64) }
}

implement<a> PartialEq<int8> for &a Value {
    func eq(&self, other: &int8) -> bool { self.asI64() == Some(*other as int64) }
}

implement<a> PartialEq<int8> for &a mut Value {
    func eq(&self, other: &int8) -> bool { self.asI64() == Some(*other as int64) }
}

implement PartialEq<int16> for Value {
    func eq(&self, other: &int16) -> bool { self.asI64() == Some(*other as int64) }
}

implement PartialEq<Value> for int16 {
    func eq(&self, other: &Value) -> bool { other.asI64() == Some(*self as int64) }
}

implement<a> PartialEq<int16> for &a Value {
    func eq(&self, other: &int16) -> bool { self.asI64() == Some(*other as int64) }
}

implement<a> PartialEq<int16> for &a mut Value {
    func eq(&self, other: &int16) -> bool { self.asI64() == Some(*other as int64) }
}

implement PartialEq<int32> for Value {
    func eq(&self, other: &int32) -> bool { self.asI64() == Some(*other as int64) }
}

implement PartialEq<Value> for int32 {
    func eq(&self, other: &Value) -> bool { other.asI64() == Some(*self as int64) }
}

implement<a> PartialEq<int32> for &a Value {
    func eq(&self, other: &int32) -> bool { self.asI64() == Some(*other as int64) }
}

implement<a> PartialEq<int32> for &a mut Value {
    func eq(&self, other: &int32) -> bool { self.asI64() == Some(*other as int64) }
}

implement PartialEq<int64> for Value {
    func eq(&self, other: &int64) -> bool { self.asI64() == Some(*other) }
}

implement PartialEq<Value> for int64 {
    func eq(&self, other: &Value) -> bool { other.asI64() == Some(*self) }
}

implement<a> PartialEq<int64> for &a Value {
    func eq(&self, other: &int64) -> bool { self.asI64() == Some(*other) }
}

implement<a> PartialEq<int64> for &a mut Value {
    func eq(&self, other: &int64) -> bool { self.asI64() == Some(*other) }
}

implement PartialEq<int> for Value {
    func eq(&self, other: &int) -> bool { self.asI64() == Some(*other as int64) }
}

implement PartialEq<Value> for int {
    func eq(&self, other: &Value) -> bool { other.asI64() == Some(*self as int64) }
}

implement<a> PartialEq<int> for &a Value {
    func eq(&self, other: &int) -> bool { self.asI64() == Some(*other as int64) }
}

implement<a> PartialEq<int> for &a mut Value {
    func eq(&self, other: &int) -> bool { self.asI64() == Some(*other as int64) }
}

implement PartialEq<uint8> for Value {
    func eq(&self, other: &uint8) -> bool { self.asU64() == Some(*other as uint64) }
}

implement PartialEq<Value> for uint8 {
    func eq(&self, other: &Value) -> bool { other.asU64() == Some(*self as uint64) }
}

implement<a> PartialEq<uint8> for &a Value {
    func eq(&self, other: &uint8) -> bool { self.asU64() == Some(*other as uint64) }
}

implement<a> PartialEq<uint8> for &a mut Value {
    func eq(&self, other: &uint8) -> bool { self.asU64() == Some(*other as uint64) }
}

implement PartialEq<uint16> for Value {
    func eq(&self, other: &uint16) -> bool { self.asU64() == Some(*other as uint64) }
}

implement PartialEq<Value> for uint16 {
    func eq(&self, other: &Value) -> bool { other.asU64() == Some(*self as uint64) }
}

implement<a> PartialEq<uint16> for &a Value {
    func eq(&self, other: &uint16) -> bool { self.asU64() == Some(*other as uint64) }
}

implement<a> PartialEq<uint16> for &a mut Value {
    func eq(&self, other: &uint16) -> bool { self.asU64() == Some(*other as uint64) }
}

implement PartialEq<uint32> for Value {
    func eq(&self, other: &uint32) -> bool { self.asU64() == Some(*other as uint64) }
}

implement PartialEq<Value> for uint32 {
    func eq(&self, other: &Value) -> bool { other.asU64() == Some(*self as uint64) }
}

implement<a> PartialEq<uint32> for &a Value {
    func eq(&self, other: &uint32) -> bool { self.asU64() == Some(*other as uint64) }
}

implement<a> PartialEq<uint32> for &a mut Value {
    func eq(&self, other: &uint32) -> bool { self.asU64() == Some(*other as uint64) }
}

implement PartialEq<uint64> for Value {
    func eq(&self, other: &uint64) -> bool { self.asU64() == Some(*other) }
}

implement PartialEq<Value> for uint64 {
    func eq(&self, other: &Value) -> bool { other.asU64() == Some(*self) }
}

implement<a> PartialEq<uint64> for &a Value {
    func eq(&self, other: &uint64) -> bool { self.asU64() == Some(*other) }
}

implement<a> PartialEq<uint64> for &a mut Value {
    func eq(&self, other: &uint64) -> bool { self.asU64() == Some(*other) }
}

implement PartialEq<uint> for Value {
    func eq(&self, other: &uint) -> bool { self.asU64() == Some(*other as uint64) }
}

implement PartialEq<Value> for uint {
    func eq(&self, other: &Value) -> bool { other.asU64() == Some(*self as uint64) }
}

implement<a> PartialEq<uint> for &a Value {
    func eq(&self, other: &uint) -> bool { self.asU64() == Some(*other as uint64) }
}

implement<a> PartialEq<uint> for &a mut Value {
    func eq(&self, other: &uint) -> bool { self.asU64() == Some(*other as uint64) }
}

implement PartialEq<float32> for Value {
    func eq(&self, other: &float32) -> bool { self.asF32() == Some(*other) }
}

implement PartialEq<Value> for float32 {
    func eq(&self, other: &Value) -> bool { other.asF32() == Some(*self) }
}

implement<a> PartialEq<float32> for &a Value {
    func eq(&self, other: &float32) -> bool { self.asF32() == Some(*other) }
}

implement<a> PartialEq<float32> for &a mut Value {
    func eq(&self, other: &float32) -> bool { self.asF32() == Some(*other) }
}

implement PartialEq<float64> for Value {
    func eq(&self, other: &float64) -> bool { self.asF64() == Some(*other) }
}

implement PartialEq<Value> for float64 {
    func eq(&self, other: &Value) -> bool { other.asF64() == Some(*self) }
}

implement<a> PartialEq<float64> for &a Value {
    func eq(&self, other: &float64) -> bool { self.asF64() == Some(*other) }
}

implement<a> PartialEq<float64> for &a mut Value {
    func eq(&self, other: &float64) -> bool { self.asF64() == Some(*other) }
}

implement PartialEq<bool> for Value {
    func eq(&self, other: &bool) -> bool { self.asBool() == Some(*other) }
}

implement PartialEq<Value> for bool {
    func eq(&self, other: &Value) -> bool { other.asBool() == Some(*self) }
}

implement<a> PartialEq<bool> for &a Value {
    func eq(&self, other: &bool) -> bool { self.asBool() == Some(*other) }
}

implement<a> PartialEq<bool> for &a mut Value {
    func eq(&self, other: &bool) -> bool { self.asBool() == Some(*other) }
}
