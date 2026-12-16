package value

import "fmt"
import { Impossible, SerializeMap as SerialMap, SerializeSeq, SerializeStruct, SerializeStructVariant as SerialStructVariant, SerializeTuple, SerializeTupleStruct, SerializeTupleVariant as SerialTupleVariant } from "serial/ser"
import { Serialize, Serializer as SerialSerializer } from "serial"
import { Result as CoreResult } from "result"
import { Error, ErrorCode, Result } from "json/error"
@cfg(feature = "rawValue")
import { fromStr as parse } from "json"
import { floatKeyMustBeFinite, formatF32, formatF64, keyMustBeAString } from "json/ser"
import { Map } from "json/map"

implement Serialize for Value {
    func serialize<S: SerialSerializer>(&self, serializer: S) -> CoreResult<S.Ok, S.Error> {
        match self {
            Value.Null => serializer.serializeUnit()
            Value.Bool(b) => serializer.serializeBool(*b)
            Value.Number(n) => n.serialize(serializer)
            Value.String(s) => serializer.serializeStr(s)
            Value.Array(items) => items.serialize(serializer)
            Value.Object(map) => map.serialize(serializer)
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

    func serializeBool(self, v: bool) -> Result<Value> { Ok(Value.Bool(v)) }
    func serializeI8(self, v: int8) -> Result<Value> { Ok(Value.from(v)) }
    func serializeI16(self, v: int16) -> Result<Value> { Ok(Value.from(v)) }
    func serializeI32(self, v: int32) -> Result<Value> { Ok(Value.from(v)) }
    func serializeI64(self, v: int64) -> Result<Value> { Ok(Value.from(v)) }
    func serializeU8(self, v: uint8) -> Result<Value> { Ok(Value.from(v)) }
    func serializeU16(self, v: uint16) -> Result<Value> { Ok(Value.from(v)) }
    func serializeU32(self, v: uint32) -> Result<Value> { Ok(Value.from(v)) }
    func serializeU64(self, v: uint64) -> Result<Value> { Ok(Value.from(v)) }
    func serializeF32(self, v: float32) -> Result<Value> { Ok(Value.from(v)) }
    func serializeF64(self, v: float64) -> Result<Value> { Ok(Value.from(v)) }
    func serializeI128(self, v: int128) -> Result<Value> { Number.fromI128(v).map(Value.Number).okOrElse(outOfRange) }
    func serializeU128(self, v: uint128) -> Result<Value> { Number.fromU128(v).map(Value.Number).okOrElse(outOfRange) }
    func serializeChar(self, v: char) -> Result<Value> { Ok(Value.String(format("{v}"))) }
    func serializeStr(self, v: &string) -> Result<Value> { Ok(Value.from(v)) }
    func serializeBytes(self, v: &[uint8]) -> Result<Value> { Ok(Value.from(v)) }
    func serializeNone(self) -> Result<Value> { Ok(Value.Null) }
    func serializeSome<T: ?Sized + Serialize>(self, value: &T) -> Result<Value> { value.serialize(self) }
    func serializeUnit(self) -> Result<Value> { Ok(Value.Null) }
    func serializeUnitStruct(self, name: &static string) -> Result<Value> {
        let _ = name
        Ok(Value.Null)
    }
    func serializeUnitVariant(self, name: &static string, variantIndex: uint32, variant: &static string) -> Result<Value> {
        let _ = (name, variantIndex)
        Ok(Value.from(variant))
    }
    func serializeNewtypeStruct<T: ?Sized + Serialize>(self, name: &static string, value: &T) -> Result<Value> {
        let _ = name
        value.serialize(self)
    }
    func serializeNewtypeVariant<T: ?Sized + Serialize>(self, name: &static string, variantIndex: uint32, variant: &static string, value: &T) -> Result<Value> {
        let _ = (name, variantIndex)
        Ok(single(variant.toString(), value.serialize(Serializer)?))
    }
    func serializeSeq(self, len: Option<uint>) -> Result<SerializeVec> { Ok(SerializeVec { items: Vec.withCapacity(len.unwrapOr(0)) }) }
    func serializeTuple(self, len: uint) -> Result<SerializeVec> { self.serializeSeq(Some(len)) }
    func serializeTupleStruct(self, name: &static string, len: uint) -> Result<SerializeVec> {
        let _ = name
        self.serializeSeq(Some(len))
    }
    func serializeTupleVariant(self, name: &static string, variantIndex: uint32, variant: &static string, len: uint) -> Result<SerializeTupleVariant> {
        let _ = (name, variantIndex)
        Ok(SerializeTupleVariant { name: variant.toString(), items: Vec.withCapacity(len) })
    }
    func serializeMap(self, len: Option<uint>) -> Result<SerializeMap> {
        Ok(SerializeMap { map: Map.withCapacity(len.unwrapOr(0)), nextKey: None, rawKind: 0, rawValue: None })
    }
    func serializeStruct(self, name: &static string, len: uint) -> Result<SerializeMap> {
        @cfg(feature = "rawValue")
        if name == "$serde_json::private::RawValue" {
            return Ok(SerializeMap { map: Map.new(), nextKey: None, rawKind: 1, rawValue: None })
        }
        @cfg(feature = "arbitraryPrecision")
        if name == "$serde_json::private::Number" {
            return Ok(SerializeMap { map: Map.new(), nextKey: None, rawKind: 2, rawValue: None })
        }
        let _ = name
        self.serializeMap(Some(len))
    }
    func serializeStructVariant(self, name: &static string, variantIndex: uint32, variant: &static string, len: uint) -> Result<SerializeStructVariant> {
        let _ = (name, variantIndex)
        Ok(SerializeStructVariant { name: variant.toString(), map: Map.withCapacity(len) })
    }
    func collectStr<T: ?Sized + fmt.Display>(self, value: &T) -> Result<Value> { Ok(Value.String(format("{value}"))) }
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
    func serializeElement<T: ?Sized + Serialize>(&mut self, value: &T) -> Result<()> {
        self.items.push(value.serialize(Serializer)?)
        Ok(())
    }
    func end(self) -> Result<Value> { Ok(Value.Array(self.items)) }
}

implement SerializeTuple for SerializeVec {
    type Ok = Value
    type Error = Error
    func serializeElement<T: ?Sized + Serialize>(&mut self, value: &T) -> Result<()> {
        self.items.push(value.serialize(Serializer)?)
        Ok(())
    }
    func end(self) -> Result<Value> { Ok(Value.Array(self.items)) }
}

implement SerializeTupleStruct for SerializeVec {
    type Ok = Value
    type Error = Error
    func serializeField<T: ?Sized + Serialize>(&mut self, value: &T) -> Result<()> {
        self.items.push(value.serialize(Serializer)?)
        Ok(())
    }
    func end(self) -> Result<Value> { Ok(Value.Array(self.items)) }
}

/// A tuple variant being built.
public struct SerializeTupleVariant {
    name: string
    items: Vec<Value>
}

implement SerialTupleVariant for SerializeTupleVariant {
    type Ok = Value
    type Error = Error
    func serializeField<T: ?Sized + Serialize>(&mut self, value: &T) -> Result<()> {
        self.items.push(value.serialize(Serializer)?)
        Ok(())
    }
    func end(self) -> Result<Value> { Ok(single(self.name, Value.Array(self.items))) }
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
    func serializeKey<T: ?Sized + Serialize>(&mut self, key: &T) -> Result<()> {
        self.nextKey = Some(key.serialize(MapKeySerializer)?)
        Ok(())
    }
    func serializeValue<T: ?Sized + Serialize>(&mut self, value: &T) -> Result<()> {
        let key = self.nextKey.take().expect("serializeValue called before serializeKey")
        self.map.insert(key, value.serialize(Serializer)?)
        Ok(())
    }
    func end(self) -> Result<Value> { Ok(Value.Object(self.map)) }
}

implement SerializeStruct for SerializeMap {
    type Ok = Value
    type Error = Error
    func serializeField<T: ?Sized + Serialize>(&mut self, key: &static string, value: &T) -> Result<()> {
        @cfg(feature = "rawValue")
        if self.rawKind == 1 {
            let s = value.serialize(MapKeySerializer)?
            self.rawValue = Some(parse(s.asStr())?)
            return Ok(())
        }
        @cfg(feature = "arbitraryPrecision")
        if self.rawKind == 2 {
            let s = value.serialize(MapKeySerializer)?
            self.rawValue = Some(Value.Number(Number.fromRawString(s)))
            return Ok(())
        }
        self.map.insert(key.toString(), value.serialize(Serializer)?)
        Ok(())
    }
    func end(self) -> Result<Value> {
        if let Some(v) = self.rawValue {
            return Ok(v)
        }
        Ok(Value.Object(self.map))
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
    func serializeField<T: ?Sized + Serialize>(&mut self, key: &static string, value: &T) -> Result<()> {
        self.map.insert(key.toString(), value.serialize(Serializer)?)
        Ok(())
    }
    func end(self) -> Result<Value> { Ok(single(self.name, Value.Object(self.map))) }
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

    func serializeBool(self, v: bool) -> Result<string> { Ok(format("{v}")) }
    func serializeI8(self, v: int8) -> Result<string> { Ok(format("{v}")) }
    func serializeI16(self, v: int16) -> Result<string> { Ok(format("{v}")) }
    func serializeI32(self, v: int32) -> Result<string> { Ok(format("{v}")) }
    func serializeI64(self, v: int64) -> Result<string> { Ok(format("{v}")) }
    func serializeU8(self, v: uint8) -> Result<string> { Ok(format("{v}")) }
    func serializeU16(self, v: uint16) -> Result<string> { Ok(format("{v}")) }
    func serializeU32(self, v: uint32) -> Result<string> { Ok(format("{v}")) }
    func serializeU64(self, v: uint64) -> Result<string> { Ok(format("{v}")) }
    func serializeI128(self, v: int128) -> Result<string> { Ok(format("{v}")) }
    func serializeU128(self, v: uint128) -> Result<string> { Ok(format("{v}")) }
    func serializeChar(self, v: char) -> Result<string> { Ok(format("{v}")) }
    func serializeF32(self, v: float32) -> Result<string> { if v.isFinite() { Ok(formatF32(v).asStr().toString()) } else { Err(floatKeyMustBeFinite()) } }
    func serializeF64(self, v: float64) -> Result<string> { if v.isFinite() { Ok(formatF64(v).asStr().toString()) } else { Err(floatKeyMustBeFinite()) } }
    func serializeStr(self, v: &string) -> Result<string> { Ok(v.toString()) }
    func serializeUnitVariant(self, name: &static string, variantIndex: uint32, variant: &static string) -> Result<string> {
        let _ = (name, variantIndex)
        Ok(variant.toString())
    }
    func serializeNewtypeStruct<T: ?Sized + Serialize>(self, name: &static string, value: &T) -> Result<string> {
        let _ = name
        value.serialize(self)
    }
    func collectStr<T: ?Sized + fmt.Display>(self, value: &T) -> Result<string> { Ok(format("{value}")) }
    func serializeBytes(self, v: &[uint8]) -> Result<string> {
        let _ = v
        Err(keyMustBeAString())
    }
    func serializeNone(self) -> Result<string> { Err(keyMustBeAString()) }
    func serializeSome<T: ?Sized + Serialize>(self, value: &T) -> Result<string> {
        let _ = value
        Err(keyMustBeAString())
    }
    func serializeUnit(self) -> Result<string> { Err(keyMustBeAString()) }
    func serializeUnitStruct(self, name: &static string) -> Result<string> {
        let _ = name
        Err(keyMustBeAString())
    }
    func serializeNewtypeVariant<T: ?Sized + Serialize>(self, name: &static string, variantIndex: uint32, variant: &static string, value: &T) -> Result<string> {
        let _ = (name, variantIndex, variant, value)
        Err(keyMustBeAString())
    }
    func serializeSeq(self, len: Option<uint>) -> Result<Self.SerializeSeq> {
        let _ = len
        Err(keyMustBeAString())
    }
    func serializeTuple(self, len: uint) -> Result<Self.SerializeTuple> {
        let _ = len
        Err(keyMustBeAString())
    }
    func serializeTupleStruct(self, name: &static string, len: uint) -> Result<Self.SerializeTupleStruct> {
        let _ = (name, len)
        Err(keyMustBeAString())
    }
    func serializeTupleVariant(self, name: &static string, variantIndex: uint32, variant: &static string, len: uint) -> Result<Self.SerializeTupleVariant> {
        let _ = (name, variantIndex, variant, len)
        Err(keyMustBeAString())
    }
    func serializeMap(self, len: Option<uint>) -> Result<Self.SerializeMap> {
        let _ = len
        Err(keyMustBeAString())
    }
    func serializeStruct(self, name: &static string, len: uint) -> Result<Self.SerializeStruct> {
        let _ = (name, len)
        Err(keyMustBeAString())
    }
    func serializeStructVariant(self, name: &static string, variantIndex: uint32, variant: &static string, len: uint) -> Result<Self.SerializeStructVariant> {
        let _ = (name, variantIndex, variant, len)
        Err(keyMustBeAString())
    }
}
