package value

import "fmt"
import { Impossible, SerializeMap as SerialMap, SerializeSeq, SerializeStruct, SerializeStructVariant as SerialStructVariant, SerializeTuple, SerializeTupleStruct, SerializeTupleVariant as SerialTupleVariant } from "serial/ser"
import { Serialize, Serializer as SerialSerializer } from "serial"
import { Error, ErrorCode } from "json/error"
@cfg(feature = "rawValue")
import { fromStr as parse } from "json"
import { floatKeyMustBeFinite, formatF32, formatF64, keyMustBeAString } from "json/ser"
import { Map } from "json/map"

implement Serialize for Value {
    func serialize<S: SerialSerializer>(&self, serializer: S) raises S.Error -> S.Ok {
        match self {
            Value.Null => serializer.serializeUnit()?
            Value.Bool(b) => serializer.serializeBool(*b)?
            Value.Number(n) => n.serialize(serializer)?
            Value.String(s) => serializer.serializeStr(s)?
            Value.Array(items) => items.serialize(serializer)?
            Value.Object(map) => map.serialize(serializer)?
        }
    }
}

/// Turns any value into a `Value`. `json.toValue` uses it.
public struct Serializer

func outOfRange() -> Error { Error.syntax(ErrorCode.NumberOutOfRange, 0, 0) }

implement SerialSerializer for Serializer {
    type Ok = Value
    type Error = Error
    type SerializeSeq = SerializeVec
    type SerializeTuple = SerializeVec
    type SerializeTupleStruct = SerializeVec
    type SerializeTupleVariant = SerializeTupleVariant
    type SerializeMap = SerializeMap
    type SerializeStruct = SerializeMap
    type SerializeStructVariant = SerializeStructVariant

    func serializeBool(self, v: bool) raises Error -> Value { Value.Bool(v) }
    func serializeI8(self, v: int8) raises Error -> Value { Value.from(v) }
    func serializeI16(self, v: int16) raises Error -> Value { Value.from(v) }
    func serializeI32(self, v: int32) raises Error -> Value { Value.from(v) }
    func serializeI64(self, v: int64) raises Error -> Value { Value.from(v) }
    func serializeU8(self, v: uint8) raises Error -> Value { Value.from(v) }
    func serializeU16(self, v: uint16) raises Error -> Value { Value.from(v) }
    func serializeU32(self, v: uint32) raises Error -> Value { Value.from(v) }
    func serializeU64(self, v: uint64) raises Error -> Value { Value.from(v) }
    func serializeF32(self, v: float32) raises Error -> Value { Value.from(v) }
    func serializeF64(self, v: float64) raises Error -> Value { Value.from(v) }
    func serializeI128(self, v: int128) raises Error -> Value { Number.fromI128(v).map(Value.Number).okOrElse(outOfRange)? }
    func serializeU128(self, v: uint128) raises Error -> Value { Number.fromU128(v).map(Value.Number).okOrElse(outOfRange)? }
    func serializeChar(self, v: char) raises Error -> Value { Value.String(format("{v}")) }
    func serializeStr(self, v: &string) raises Error -> Value { Value.from(v) }
    func serializeBytes(self, v: &[uint8]) raises Error -> Value { Value.from(v) }
    func serializeNone(self) raises Error -> Value { Value.Null }
    func serializeSome<T: ?Sized + Serialize>(self, value: &T) raises Error -> Value { value.serialize(self)? }
    func serializeUnit(self) raises Error -> Value { Value.Null }
    func serializeUnitStruct(self, name: &static string) raises Error -> Value {
        let _ = name
        Value.Null
    }
    func serializeUnitVariant(self, name: &static string, variantIndex: uint32, variant: &static string) raises Error -> Value {
        let _ = (name, variantIndex)
        Value.from(variant)
    }
    func serializeNewtypeStruct<T: ?Sized + Serialize>(self, name: &static string, value: &T) raises Error -> Value {
        let _ = name
        value.serialize(self)?
    }
    func serializeNewtypeVariant<T: ?Sized + Serialize>(self, name: &static string, variantIndex: uint32, variant: &static string, value: &T) raises Error -> Value {
        let _ = (name, variantIndex)
        single(variant.toString(), value.serialize(Serializer)?)
    }
    func serializeSeq(self, len: Option<uint>) raises Error -> SerializeVec { SerializeVec { items: Vec.withCapacity(len.unwrapOr(0)) } }
    func serializeTuple(self, len: uint) raises Error -> SerializeVec { self.serializeSeq(Some(len))? }
    func serializeTupleStruct(self, name: &static string, len: uint) raises Error -> SerializeVec {
        let _ = name
        self.serializeSeq(Some(len))?
    }
    func serializeTupleVariant(self, name: &static string, variantIndex: uint32, variant: &static string, len: uint) raises Error -> SerializeTupleVariant {
        let _ = (name, variantIndex)
        SerializeTupleVariant { name: variant.toString(), items: Vec.withCapacity(len) }
    }
    func serializeMap(self, len: Option<uint>) raises Error -> SerializeMap {
        SerializeMap { map: Map.withCapacity(len.unwrapOr(0)), nextKey: None, rawKind: 0, rawValue: None }
    }
    func serializeStruct(self, name: &static string, len: uint) raises Error -> SerializeMap {
        @cfg(feature = "rawValue")
        if name == "$serde_json::private::RawValue" {
            return SerializeMap { map: Map.new(), nextKey: None, rawKind: 1, rawValue: None }
        }
        @cfg(feature = "arbitraryPrecision")
        if name == "$serde_json::private::Number" {
            return SerializeMap { map: Map.new(), nextKey: None, rawKind: 2, rawValue: None }
        }
        let _ = name
        self.serializeMap(Some(len))?
    }
    func serializeStructVariant(self, name: &static string, variantIndex: uint32, variant: &static string, len: uint) raises Error -> SerializeStructVariant {
        let _ = (name, variantIndex)
        SerializeStructVariant { name: variant.toString(), map: Map.withCapacity(len) }
    }
    func collectStr<T: ?Sized + fmt.Display>(self, value: &T) raises Error -> Value { Value.String(format("{value}")) }
}

/// An object with one entry, how a variant with data is written.
func single(key: string, value: Value) -> Value {
    var map = Map.new()
    map.insert(key, value)
    Value.Object(map)
}

/// An array being built.
public struct SerializeVec {
    items: Vec<Value>
}

implement SerializeSeq for SerializeVec {
    type Ok = Value
    type Error = Error
    func serializeElement<T: ?Sized + Serialize>(&mut self, value: &T) raises Error {
        self.items.push(value.serialize(Serializer)?)
    }
    func end(self) raises Error -> Value { Value.Array(self.items) }
}

implement SerializeTuple for SerializeVec {
    type Ok = Value
    type Error = Error
    func serializeElement<T: ?Sized + Serialize>(&mut self, value: &T) raises Error {
        self.items.push(value.serialize(Serializer)?)
    }
    func end(self) raises Error -> Value { Value.Array(self.items) }
}

implement SerializeTupleStruct for SerializeVec {
    type Ok = Value
    type Error = Error
    func serializeField<T: ?Sized + Serialize>(&mut self, value: &T) raises Error {
        self.items.push(value.serialize(Serializer)?)
    }
    func end(self) raises Error -> Value { Value.Array(self.items) }
}

/// A tuple variant being built.
public struct SerializeTupleVariant {
    name: string
    items: Vec<Value>
}

implement SerialTupleVariant for SerializeTupleVariant {
    type Ok = Value
    type Error = Error
    func serializeField<T: ?Sized + Serialize>(&mut self, value: &T) raises Error {
        self.items.push(value.serialize(Serializer)?)
    }
    func end(self) raises Error -> Value { single(self.name, Value.Array(self.items)) }
}

/// An object being built.
public struct SerializeMap {
    map: Map<string, Value>
    nextKey: Option<string>
    /// 0 = normal object, 1 = RawValue, 2 = arbitraryPrecision Number
    rawKind: uint8
    rawValue: Option<Value>
}

implement SerialMap for SerializeMap {
    type Ok = Value
    type Error = Error
    func serializeKey<T: ?Sized + Serialize>(&mut self, key: &T) raises Error {
        self.nextKey = Some(key.serialize(MapKeySerializer)?)
    }
    func serializeValue<T: ?Sized + Serialize>(&mut self, value: &T) raises Error {
        let key = self.nextKey.take().expect("serializeValue called before serializeKey")
        self.map.insert(key, value.serialize(Serializer)?)
    }
    func end(self) raises Error -> Value { Value.Object(self.map) }
}

implement SerializeStruct for SerializeMap {
    type Ok = Value
    type Error = Error
    func serializeField<T: ?Sized + Serialize>(&mut self, key: &static string, value: &T) raises Error {
        @cfg(feature = "rawValue")
        if self.rawKind == 1 {
            let s = value.serialize(MapKeySerializer)?
            self.rawValue = Some(parse(s.asStr())?)
            return
        }
        @cfg(feature = "arbitraryPrecision")
        if self.rawKind == 2 {
            let s = value.serialize(MapKeySerializer)?
            self.rawValue = Some(Value.Number(Number.fromRawString(s)))
            return
        }
        self.map.insert(key.toString(), value.serialize(Serializer)?)
    }
    func end(self) raises Error -> Value {
        if let Some(v) = self.rawValue {
            return v
        }
        Value.Object(self.map)
    }
}

/// A struct variant being built.
public struct SerializeStructVariant {
    name: string
    map: Map<string, Value>
}

implement SerialStructVariant for SerializeStructVariant {
    type Ok = Value
    type Error = Error
    func serializeField<T: ?Sized + Serialize>(&mut self, key: &static string, value: &T) raises Error {
        self.map.insert(key.toString(), value.serialize(Serializer)?)
    }
    func end(self) raises Error -> Value { single(self.name, Value.Object(self.map)) }
}

/// Turns keys into strings. Numbers and booleans become their text;
/// anything else fails.
struct MapKeySerializer

implement SerialSerializer for MapKeySerializer {
    type Ok = string
    type Error = Error
    type SerializeSeq = Impossible<string, Error>
    type SerializeTuple = Impossible<string, Error>
    type SerializeTupleStruct = Impossible<string, Error>
    type SerializeTupleVariant = Impossible<string, Error>
    type SerializeMap = Impossible<string, Error>
    type SerializeStruct = Impossible<string, Error>
    type SerializeStructVariant = Impossible<string, Error>

    func serializeBool(self, v: bool) raises Error -> string { format("{v}") }
    func serializeI8(self, v: int8) raises Error -> string { format("{v}") }
    func serializeI16(self, v: int16) raises Error -> string { format("{v}") }
    func serializeI32(self, v: int32) raises Error -> string { format("{v}") }
    func serializeI64(self, v: int64) raises Error -> string { format("{v}") }
    func serializeU8(self, v: uint8) raises Error -> string { format("{v}") }
    func serializeU16(self, v: uint16) raises Error -> string { format("{v}") }
    func serializeU32(self, v: uint32) raises Error -> string { format("{v}") }
    func serializeU64(self, v: uint64) raises Error -> string { format("{v}") }
    func serializeI128(self, v: int128) raises Error -> string { format("{v}") }
    func serializeU128(self, v: uint128) raises Error -> string { format("{v}") }
    func serializeChar(self, v: char) raises Error -> string { format("{v}") }
    func serializeF32(self, v: float32) raises Error -> string { if v.isFinite() { formatF32(v).asStr().toString() } else { raise floatKeyMustBeFinite() } }
    func serializeF64(self, v: float64) raises Error -> string { if v.isFinite() { formatF64(v).asStr().toString() } else { raise floatKeyMustBeFinite() } }
    func serializeStr(self, v: &string) raises Error -> string { v.toString() }
    func serializeUnitVariant(self, name: &static string, variantIndex: uint32, variant: &static string) raises Error -> string {
        let _ = (name, variantIndex)
        variant.toString()
    }
    func serializeNewtypeStruct<T: ?Sized + Serialize>(self, name: &static string, value: &T) raises Error -> string {
        let _ = name
        value.serialize(self)?
    }
    func collectStr<T: ?Sized + fmt.Display>(self, value: &T) raises Error -> string { format("{value}") }
    func serializeBytes(self, v: &[uint8]) raises Error -> string {
        let _ = v
        raise keyMustBeAString()
    }
    func serializeNone(self) raises Error -> string { raise keyMustBeAString() }
    func serializeSome<T: ?Sized + Serialize>(self, value: &T) raises Error -> string {
        let _ = value
        raise keyMustBeAString()
    }
    func serializeUnit(self) raises Error -> string { raise keyMustBeAString() }
    func serializeUnitStruct(self, name: &static string) raises Error -> string {
        let _ = name
        raise keyMustBeAString()
    }
    func serializeNewtypeVariant<T: ?Sized + Serialize>(self, name: &static string, variantIndex: uint32, variant: &static string, value: &T) raises Error -> string {
        let _ = (name, variantIndex, variant, value)
        raise keyMustBeAString()
    }
    func serializeSeq(self, len: Option<uint>) raises Error -> Self.SerializeSeq {
        let _ = len
        raise keyMustBeAString()
    }
    func serializeTuple(self, len: uint) raises Error -> Self.SerializeTuple {
        let _ = len
        raise keyMustBeAString()
    }
    func serializeTupleStruct(self, name: &static string, len: uint) raises Error -> Self.SerializeTupleStruct {
        let _ = (name, len)
        raise keyMustBeAString()
    }
    func serializeTupleVariant(self, name: &static string, variantIndex: uint32, variant: &static string, len: uint) raises Error -> Self.SerializeTupleVariant {
        let _ = (name, variantIndex, variant, len)
        raise keyMustBeAString()
    }
    func serializeMap(self, len: Option<uint>) raises Error -> Self.SerializeMap {
        let _ = len
        raise keyMustBeAString()
    }
    func serializeStruct(self, name: &static string, len: uint) raises Error -> Self.SerializeStruct {
        let _ = (name, len)
        raise keyMustBeAString()
    }
    func serializeStructVariant(self, name: &static string, variantIndex: uint32, variant: &static string, len: uint) raises Error -> Self.SerializeStructVariant {
        let _ = (name, variantIndex, variant, len)
        raise keyMustBeAString()
    }
}
