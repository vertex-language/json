package value

import "fmt"
import { FromStr } from "str"
import { Result as CoreResult } from "result"
import { DeserializeSeed, EnumAccess, Error as DeError, Expected, IntoDeserializer, MapAccess, SeqAccess, Unexpected, VariantAccess, Visitor } from "serial/de"
import { Deserialize, Deserializer as SerialDeserializer } from "serial"
import { Iter as SliceIter } from "slice"
import { IntoIter as VecIntoIter } from "vec"
import { fromStr as parse } from "json"
@cfg(feature = "rawValue")
import { toString as valueToString } from "json"
import { Deserializer, NUMBER_TOKEN, RAW_VALUE_TOKEN } from "json/de"
@cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
import { RawMapAccess } from "json/de"
import { Error, ErrorCode, Result } from "json/error"
import { IntoIter, Iter, Map, readEntries } from "json/map"

struct ValueVisitor

implement<de> Visitor<de> for ValueVisitor {
    type Value = Value
    func expecting(&self, f: &mut fmt.Formatter) -> fmt.Result { f.writeStr("any valid JSON value") }
    func visitBool<E: DeError>(self, v: bool) -> CoreResult<Value, E> { Ok(Value.Bool(v)) }
    func visitI64<E: DeError>(self, v: int64) -> CoreResult<Value, E> { Ok(Value.from(v)) }
    func visitU64<E: DeError>(self, v: uint64) -> CoreResult<Value, E> { Ok(Value.from(v)) }
    func visitI128<E: DeError>(self, v: int128) -> CoreResult<Value, E> { Ok(Value.Number((NumberVisitor).visitI128(v)?)) }
    func visitU128<E: DeError>(self, v: uint128) -> CoreResult<Value, E> { Ok(Value.Number((NumberVisitor).visitU128(v)?)) }
    func visitF64<E: DeError>(self, v: float64) -> CoreResult<Value, E> { Ok(Value.from(v)) }
    func visitStr<E: DeError>(self, v: &string) -> CoreResult<Value, E> { Ok(Value.from(v)) }
    func visitString<E: DeError>(self, v: string) -> CoreResult<Value, E> { Ok(Value.String(v)) }
    func visitNone<E: DeError>(self) -> CoreResult<Value, E> { Ok(Value.Null) }
    func visitSome<D: SerialDeserializer<de>>(self, deserializer: D) -> CoreResult<Value, D.Error> { Value.deserialize(deserializer) }
    func visitUnit<E: DeError>(self) -> CoreResult<Value, E> { Ok(Value.Null) }
    func visitSeq<A: SeqAccess<de>>(self, seq: A) -> CoreResult<Value, A.Error> {
        var seq = seq
        var items = Vec.new()
        while let Some(item) = seq.nextElement()? {
            items.push(item)
        }
        Ok(Value.Array(items))
    }
    @cfg(not(feature = "arbitraryPrecision"))
    func visitMap<A: MapAccess<de>>(self, map: A) -> CoreResult<Value, A.Error> { Ok(Value.Object(readEntries(map)?)) }

    @cfg(feature = "arbitraryPrecision")
    func visitMap<A: MapAccess<de>>(self, var map: A) -> CoreResult<Value, A.Error> {
        let firstKey: Option<string> = map.nextKey()?
        match firstKey {
            None => Ok(Value.Object(Map.new()))
            Some(k) if k.asStr() == NUMBER_TOKEN => {
                let s: String = map.nextValue()?
                Ok(Value.Number(Number.fromRawString(s)))
            }
            Some(k) => {
                var out: Map<string, Value> = Map.new()
                let v: Value = map.nextValue()?
                out.insert(k, v)
                while let Some((ek, ev)) = map.nextEntry()? {
                    out.insert(ek, ev)
                }
                Ok(Value.Object(out))
            }
        }
    }
}

implement<de> Deserialize<de> for Value {
    func deserialize<D: SerialDeserializer<de>>(deserializer: D) -> CoreResult<Value, D.Error> { deserializer.deserializeAny(ValueVisitor) }
}

implement FromStr for Value {
    type Err = Error
    func fromStr(s: &string) -> Result<Value> { parse(s) }
}

implement FromStr for Map<string, Value> {
    type Err = Error
    func fromStr(s: &string) -> Result<Map<string, Value>> { parse(s) }
}

implement Value {
    func invalidType(&self, exp: &dyn Expected) -> Error { DeError.invalidType(self.unexpected(), exp) }

    func unexpected(&self) -> Unexpected {
        match self {
            Value.Null => Unexpected.Unit
            Value.Bool(b) => Unexpected.Bool(*b)
            Value.Number(n) => n.unexpected()
            Value.String(s) => Unexpected.Str(s)
            Value.Array(_) => Unexpected.Seq
            Value.Object(_) => Unexpected.Map
        }
    }
}

/// How many are left. Every iterator here knows.
func left(hint: (uint, Option<uint>)) -> uint { hint.0 }

func visitArray<de, V: Visitor<de>>(items: Vec<Value>, visitor: V) -> Result<V.Value> {
    let len = items.len()
    var access = Items { iter: items.intoIter() }
    let value = visitor.visitSeq(&mut access)?
    if left(access.iter.sizeHint()) != 0 {
        return Err(DeError.invalidLength(len, &"fewer elements in array"))
    }
    Ok(value)
}

func visitMap<de, V: Visitor<de>>(map: Map<string, Value>, visitor: V) -> Result<V.Value> {
    let len = map.len()
    var access = Entries { iter: map.intoIter(), value: None }
    let value = visitor.visitMap(&mut access)?
    if left(access.iter.sizeHint()) != 0 {
        return Err(DeError.invalidLength(len, &"fewer elements in map"))
    }
    Ok(value)
}

struct Items {
    iter: VecIntoIter<Value>
}

implement<de> SeqAccess<de> for Items {
    type Error = Error
    func nextElementSeed<T: DeserializeSeed<de>>(&mut self, seed: T) -> Result<Option<T.Value>> {
        match self.iter.next() {
            Some(value) => Ok(Some(seed.deserialize(value)?))
            None => Ok(None)
        }
    }
    func sizeHint(&self) -> Option<uint> { Some(left(self.iter.sizeHint())) }
}

struct Entries {
    iter: IntoIter<string, Value>
    value: Option<Value>
}

implement<de> MapAccess<de> for Entries {
    type Error = Error
    func nextKeySeed<K: DeserializeSeed<de>>(&mut self, seed: K) -> Result<Option<K.Value>> {
        match self.iter.next() {
            Some((key, value)) => {
                self.value = Some(value)
                Ok(Some(seed.deserialize(Key { key: key })?))
            }
            None => Ok(None)
        }
    }
    func nextValueSeed<V: DeserializeSeed<de>>(&mut self, seed: V) -> Result<V.Value> {
        match self.value.take() {
            Some(value) => seed.deserialize(value)
            None => Err(DeError.custom("value is missing"))
        }
    }
    func sizeHint(&self) -> Option<uint> { Some(left(self.iter.sizeHint())) }
}

/// An object's key. Numbers and booleans are read from its text.
struct Key {
    key: string
}

implement<de> SerialDeserializer<de> for Key {
    type Error = Error

    func deserializeAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { visitor.visitString(self.key) }

    func deserializeI8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeI16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeI32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeI64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeU8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeU16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeU32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeU64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeF32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.readF32(visitor) }) }

    func deserializeF64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeI128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.readI128(visitor) }) }

    func deserializeU128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.readU128(visitor) }) }

    func deserializeBool<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self.key.asStr() {
            "true" => visitor.visitBool(true)
            "false" => visitor.visitBool(false)
            other => Err(DeError.invalidType(Unexpected.Str(other), &visitor))
        }
    }

    func deserializeOption<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { visitor.visitSome(self) }

    func deserializeNewtypeStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        visitor.visitNewtypeStruct(self)
    }

    func deserializeEnum<V: Visitor<de>>(self, name: &static string, variants: &static [&static string], visitor: V) -> Result<V.Value> {
        let _ = (name, variants)
        visitor.visitEnum(VariantKey { variant: self.key, value: None })
    }

    func deserializeChar<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeStr<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeString<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeBytes<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeByteBuf<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeUnit<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeUnitStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        self.deserializeAny(visitor)
    }
    func deserializeSeq<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeTuple<V: Visitor<de>>(self, len: uint, visitor: V) -> Result<V.Value> {
        let _ = len
        self.deserializeAny(visitor)
    }
    func deserializeTupleStruct<V: Visitor<de>>(self, name: &static string, len: uint, visitor: V) -> Result<V.Value> {
        let _ = (name, len)
        self.deserializeAny(visitor)
    }
    func deserializeMap<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeStruct<V: Visitor<de>>(self, name: &static string, fields: &static [&static string], visitor: V) -> Result<V.Value> {
        let _ = (name, fields)
        self.deserializeAny(visitor)
    }
    func deserializeIdentifier<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeIgnoredAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
}

struct VariantKey {
    variant: string
    value: Option<Value>
}

implement<de> EnumAccess<de> for VariantKey {
    type Error = Error
    type Variant = VariantData
    func variantSeed<V: DeserializeSeed<de>>(self, seed: V) -> Result<(V.Value, VariantData)> {
        let name = seed.deserialize(Key { key: self.variant })?
        Ok((name, VariantData { value: self.value }))
    }
}

struct VariantData {
    value: Option<Value>
}

implement<de> VariantAccess<de> for VariantData {
    type Error = Error
    func unitVariant(self) -> Result<()> {
        match self.value {
            Some(value) => Deserialize.deserialize(value)
            None => Ok(())
        }
    }
    func newtypeVariantSeed<T: DeserializeSeed<de>>(self, seed: T) -> Result<T.Value> {
        match self.value {
            Some(value) => seed.deserialize(value)
            None => Err(DeError.invalidType(Unexpected.UnitVariant, &"newtype variant"))
        }
    }
    func tupleVariant<V: Visitor<de>>(self, len: uint, visitor: V) -> Result<V.Value> {
        let _ = len
        match self.value {
            Some(Value.Array(items)) => if items.isEmpty() { visitor.visitUnit() } else { visitArray(items, visitor) }
            Some(other) => Err(DeError.invalidType(other.unexpected(), &"tuple variant"))
            None => Err(DeError.invalidType(Unexpected.UnitVariant, &"tuple variant"))
        }
    }
    func structVariant<V: Visitor<de>>(self, fields: &static [&static string], visitor: V) -> Result<V.Value> {
        let _ = fields
        match self.value {
            Some(Value.Object(map)) => visitMap(map, visitor)
            Some(other) => Err(DeError.invalidType(other.unexpected(), &"struct variant"))
            None => Err(DeError.invalidType(Unexpected.UnitVariant, &"struct variant"))
        }
    }
}

implement<de> SerialDeserializer<de> for Map<string, Value> {
    type Error = Error

    func deserializeAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { visitMap(self, visitor) }

    func deserializeEnum<V: Visitor<de>>(self, name: &static string, variants: &static [&static string], visitor: V) -> Result<V.Value> {
        let _ = (name, variants)
        var entries = self.intoIter()
        match (entries.next(), entries.next()) {
            (Some((variant, value)), None) => visitor.visitEnum(VariantKey { variant: variant, value: Some(value) })
            _ => Err(DeError.invalidValue(Unexpected.Map, &"map with a single key"))
        }
    }

    func deserializeIgnoredAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { visitor.visitUnit() }

    func deserializeBool<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeI8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeI16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeI32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeI64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeU8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeU16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeU32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeU64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeF32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeF64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeI128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeU128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeChar<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeStr<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeString<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeBytes<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeByteBuf<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeOption<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeUnit<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeUnitStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        self.deserializeAny(visitor)
    }
    func deserializeNewtypeStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        self.deserializeAny(visitor)
    }
    func deserializeSeq<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeTuple<V: Visitor<de>>(self, len: uint, visitor: V) -> Result<V.Value> {
        let _ = len
        self.deserializeAny(visitor)
    }
    func deserializeTupleStruct<V: Visitor<de>>(self, name: &static string, len: uint, visitor: V) -> Result<V.Value> {
        let _ = (name, len)
        self.deserializeAny(visitor)
    }
    func deserializeMap<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeStruct<V: Visitor<de>>(self, name: &static string, fields: &static [&static string], visitor: V) -> Result<V.Value> {
        let _ = (name, fields)
        self.deserializeAny(visitor)
    }
    func deserializeIdentifier<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
}

implement<de> SerialDeserializer<de> for Value {
    type Error = Error

    func deserializeAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Null => visitor.visitUnit()
            Value.Bool(b) => visitor.visitBool(b)
            Value.Number(n) => n.visit(visitor)
            Value.String(s) => visitor.visitString(s)
            Value.Array(items) => visitArray(items, visitor)
            Value.Object(map) => visitMap(map, visitor)
        }
    }

    func deserializeI8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeI16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeI32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeI64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeU8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeU16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeU32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeU64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeF32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeF64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeI128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeU128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeOption<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Null => visitor.visitNone()
            other => visitor.visitSome(other)
        }
    }

    func deserializeEnum<V: Visitor<de>>(self, name: &static string, variants: &static [&static string], visitor: V) -> Result<V.Value> {
        match self {
            Value.Object(map) => map.deserializeEnum(name, variants, visitor)
            Value.String(variant) => visitor.visitEnum(VariantKey { variant: variant, value: None })
            other => Err(DeError.invalidType(other.unexpected(), &"string or map"))
        }
    }

    func deserializeNewtypeStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        visitor.visitNewtypeStruct(self)
    }

    func deserializeBool<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Bool(b) => visitor.visitBool(b)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeString<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.String(s) => visitor.visitString(s)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeChar<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeString(visitor) }
    func deserializeStr<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeString(visitor) }
    func deserializeIdentifier<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeString(visitor) }

    func deserializeByteBuf<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.String(s) => visitor.visitString(s)
            Value.Array(items) => visitArray(items, visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeBytes<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeByteBuf(visitor) }

    func deserializeUnit<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Null => visitor.visitUnit()
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeUnitStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        self.deserializeUnit(visitor)
    }

    func deserializeSeq<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Array(items) => visitArray(items, visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeTuple<V: Visitor<de>>(self, len: uint, visitor: V) -> Result<V.Value> {
        let _ = len
        self.deserializeSeq(visitor)
    }
    func deserializeTupleStruct<V: Visitor<de>>(self, name: &static string, len: uint, visitor: V) -> Result<V.Value> {
        let _ = (name, len)
        self.deserializeSeq(visitor)
    }

    func deserializeMap<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Object(map) => visitMap(map, visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeStruct<V: Visitor<de>>(self, name: &static string, fields: &static [&static string], visitor: V) -> Result<V.Value> {
        @cfg(feature = "rawValue")
        if name == RAW_VALUE_TOKEN {
            let text = valueToString(&self)?
            return visitor.visitMap(RawMapAccess.owned(RAW_VALUE_TOKEN, text))
        }
        @cfg(feature = "arbitraryPrecision")
        if name == NUMBER_TOKEN {
            if let Value.Number(n) = self {
                return visitor.visitMap(RawMapAccess.owned(NUMBER_TOKEN, n.asStr().toString()))
            }
        }
        let _ = (name, fields)
        match self {
            Value.Array(items) => visitArray(items, visitor)
            Value.Object(map) => visitMap(map, visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeIgnoredAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { visitor.visitUnit() }
}

implement<de> IntoDeserializer<de, Error> for Value {
    type Deserializer = Value
    func intoDeserializer(self) -> Value { self }
}

implement<de> IntoDeserializer<de, Error> for Map<string, Value> {
    type Deserializer = Map<string, Value>
    func intoDeserializer(self) -> Map<string, Value> { self }
}

func visitArrayRef<de, V: Visitor<de>>(items: &de [Value], visitor: V) -> Result<V.Value> {
    let len = items.len()
    var access = ItemsRef { iter: items.iter() }
    let value = visitor.visitSeq(&mut access)?
    if left(access.iter.sizeHint()) != 0 {
        return Err(DeError.invalidLength(len, &"fewer elements in array"))
    }
    Ok(value)
}

func visitMapRef<de, V: Visitor<de>>(map: &de Map<string, Value>, visitor: V) -> Result<V.Value> {
    let len = map.len()
    var access = EntriesRef { iter: map.iter(), value: None }
    let value = visitor.visitMap(&mut access)?
    if left(access.iter.sizeHint()) != 0 {
        return Err(DeError.invalidLength(len, &"fewer elements in map"))
    }
    Ok(value)
}

struct ItemsRef<de> {
    iter: SliceIter<de, Value>
}

implement<de> SeqAccess<de> for ItemsRef<de> {
    type Error = Error
    func nextElementSeed<T: DeserializeSeed<de>>(&mut self, seed: T) -> Result<Option<T.Value>> {
        match self.iter.next() {
            Some(value) => Ok(Some(seed.deserialize(value)?))
            None => Ok(None)
        }
    }
    func sizeHint(&self) -> Option<uint> { Some(left(self.iter.sizeHint())) }
}

struct EntriesRef<de> {
    iter: Iter<de, string, Value>
    value: Option<&de Value>
}

implement<de> MapAccess<de> for EntriesRef<de> {
    type Error = Error
    func nextKeySeed<K: DeserializeSeed<de>>(&mut self, seed: K) -> Result<Option<K.Value>> {
        match self.iter.next() {
            Some((key, value)) => {
                self.value = Some(value)
                Ok(Some(seed.deserialize(KeyRef { key: key })?))
            }
            None => Ok(None)
        }
    }
    func nextValueSeed<V: DeserializeSeed<de>>(&mut self, seed: V) -> Result<V.Value> {
        match self.value.take() {
            Some(value) => seed.deserialize(value)
            None => Err(DeError.custom("value is missing"))
        }
    }
    func sizeHint(&self) -> Option<uint> { Some(left(self.iter.sizeHint())) }
}

/// An object's key. Numbers and booleans are read from its text.
struct KeyRef<de> {
    key: &de string
}

implement<de> SerialDeserializer<de> for KeyRef<de> {
    type Error = Error

    func deserializeAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { visitor.visitBorrowedStr(self.key) }

    func deserializeI8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeI16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeI32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeI64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeU8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeU16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeU32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeU64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeF32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.readF32(visitor) }) }

    func deserializeF64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.deserializeNumber(visitor) }) }

    func deserializeI128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.readI128(visitor) }) }

    func deserializeU128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { Deserializer.fromStr(&self.key).wholeKey(func(de) { de.readU128(visitor) }) }

    func deserializeBool<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self.key {
            "true" => visitor.visitBool(true)
            "false" => visitor.visitBool(false)
            other => Err(DeError.invalidType(Unexpected.Str(other), &visitor))
        }
    }

    func deserializeOption<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { visitor.visitSome(self) }

    func deserializeNewtypeStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        visitor.visitNewtypeStruct(self)
    }

    func deserializeEnum<V: Visitor<de>>(self, name: &static string, variants: &static [&static string], visitor: V) -> Result<V.Value> {
        let _ = (name, variants)
        visitor.visitEnum(VariantKeyRef { variant: self.key, value: None })
    }

    func deserializeChar<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeStr<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeString<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeBytes<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeByteBuf<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeUnit<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeUnitStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        self.deserializeAny(visitor)
    }
    func deserializeSeq<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeTuple<V: Visitor<de>>(self, len: uint, visitor: V) -> Result<V.Value> {
        let _ = len
        self.deserializeAny(visitor)
    }
    func deserializeTupleStruct<V: Visitor<de>>(self, name: &static string, len: uint, visitor: V) -> Result<V.Value> {
        let _ = (name, len)
        self.deserializeAny(visitor)
    }
    func deserializeMap<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeStruct<V: Visitor<de>>(self, name: &static string, fields: &static [&static string], visitor: V) -> Result<V.Value> {
        let _ = (name, fields)
        self.deserializeAny(visitor)
    }
    func deserializeIdentifier<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeIgnoredAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
}

struct VariantKeyRef<de> {
    variant: &de string
    value: Option<&de Value>
}

implement<de> EnumAccess<de> for VariantKeyRef<de> {
    type Error = Error
    type Variant = VariantDataRef<de>
    func variantSeed<V: DeserializeSeed<de>>(self, seed: V) -> Result<(V.Value, VariantDataRef<de>)> {
        let name = seed.deserialize(KeyRef { key: self.variant })?
        Ok((name, VariantDataRef { value: self.value }))
    }
}

struct VariantDataRef<de> {
    value: Option<&de Value>
}

implement<de> VariantAccess<de> for VariantDataRef<de> {
    type Error = Error
    func unitVariant(self) -> Result<()> {
        match self.value {
            Some(value) => Deserialize.deserialize(value)
            None => Ok(())
        }
    }
    func newtypeVariantSeed<T: DeserializeSeed<de>>(self, seed: T) -> Result<T.Value> {
        match self.value {
            Some(value) => seed.deserialize(value)
            None => Err(DeError.invalidType(Unexpected.UnitVariant, &"newtype variant"))
        }
    }
    func tupleVariant<V: Visitor<de>>(self, len: uint, visitor: V) -> Result<V.Value> {
        let _ = len
        match self.value {
            Some(Value.Array(items)) => if items.isEmpty() { visitor.visitUnit() } else { visitArrayRef(items, visitor) }
            Some(other) => Err(DeError.invalidType(other.unexpected(), &"tuple variant"))
            None => Err(DeError.invalidType(Unexpected.UnitVariant, &"tuple variant"))
        }
    }
    func structVariant<V: Visitor<de>>(self, fields: &static [&static string], visitor: V) -> Result<V.Value> {
        let _ = fields
        match self.value {
            Some(Value.Object(map)) => visitMapRef(map, visitor)
            Some(other) => Err(DeError.invalidType(other.unexpected(), &"struct variant"))
            None => Err(DeError.invalidType(Unexpected.UnitVariant, &"struct variant"))
        }
    }
}

implement<de> SerialDeserializer<de> for &de Map<string, Value> {
    type Error = Error

    func deserializeAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { visitMapRef(self, visitor) }

    func deserializeEnum<V: Visitor<de>>(self, name: &static string, variants: &static [&static string], visitor: V) -> Result<V.Value> {
        let _ = (name, variants)
        var entries = self.intoIter()
        match (entries.next(), entries.next()) {
            (Some((variant, value)), None) => visitor.visitEnum(VariantKeyRef { variant: variant, value: Some(value) })
            _ => Err(DeError.invalidValue(Unexpected.Map, &"map with a single key"))
        }
    }

    func deserializeIgnoredAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { visitor.visitUnit() }

    func deserializeBool<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeI8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeI16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeI32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeI64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeU8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeU16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeU32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeU64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeF32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeF64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeI128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeU128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeChar<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeStr<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeString<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeBytes<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeByteBuf<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeOption<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeUnit<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeUnitStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        self.deserializeAny(visitor)
    }
    func deserializeNewtypeStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        self.deserializeAny(visitor)
    }
    func deserializeSeq<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeTuple<V: Visitor<de>>(self, len: uint, visitor: V) -> Result<V.Value> {
        let _ = len
        self.deserializeAny(visitor)
    }
    func deserializeTupleStruct<V: Visitor<de>>(self, name: &static string, len: uint, visitor: V) -> Result<V.Value> {
        let _ = (name, len)
        self.deserializeAny(visitor)
    }
    func deserializeMap<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
    func deserializeStruct<V: Visitor<de>>(self, name: &static string, fields: &static [&static string], visitor: V) -> Result<V.Value> {
        let _ = (name, fields)
        self.deserializeAny(visitor)
    }
    func deserializeIdentifier<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }
}

implement<de> SerialDeserializer<de> for &de Value {
    type Error = Error

    func deserializeAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Null => visitor.visitUnit()
            Value.Bool(b) => visitor.visitBool(*b)
            Value.Number(n) => n.visit(visitor)
            Value.String(s) => visitor.visitBorrowedStr(s)
            Value.Array(items) => visitArrayRef(items, visitor)
            Value.Object(map) => visitMapRef(map, visitor)
        }
    }

    func deserializeI8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeI16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeI32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeI64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeU8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeU16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeU32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeU64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeF32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeF64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeI128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeU128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Number(n) => n.visit(visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeOption<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Null => visitor.visitNone()
            other => visitor.visitSome(other)
        }
    }

    func deserializeEnum<V: Visitor<de>>(self, name: &static string, variants: &static [&static string], visitor: V) -> Result<V.Value> {
        match self {
            Value.Object(map) => map.deserializeEnum(name, variants, visitor)
            Value.String(variant) => visitor.visitEnum(VariantKeyRef { variant: variant, value: None })
            other => Err(DeError.invalidType(other.unexpected(), &"string or map"))
        }
    }

    func deserializeNewtypeStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        visitor.visitNewtypeStruct(self)
    }

    func deserializeBool<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Bool(b) => visitor.visitBool(*b)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeString<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.String(s) => visitor.visitBorrowedStr(s)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeChar<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeString(visitor) }
    func deserializeStr<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeString(visitor) }
    func deserializeIdentifier<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeString(visitor) }

    func deserializeByteBuf<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.String(s) => visitor.visitBorrowedStr(s)
            Value.Array(items) => visitArrayRef(items, visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeBytes<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeByteBuf(visitor) }

    func deserializeUnit<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Null => visitor.visitUnit()
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeUnitStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        self.deserializeUnit(visitor)
    }

    func deserializeSeq<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Array(items) => visitArrayRef(items, visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeTuple<V: Visitor<de>>(self, len: uint, visitor: V) -> Result<V.Value> {
        let _ = len
        self.deserializeSeq(visitor)
    }
    func deserializeTupleStruct<V: Visitor<de>>(self, name: &static string, len: uint, visitor: V) -> Result<V.Value> {
        let _ = (name, len)
        self.deserializeSeq(visitor)
    }

    func deserializeMap<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            Value.Object(map) => visitMapRef(map, visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeStruct<V: Visitor<de>>(self, name: &static string, fields: &static [&static string], visitor: V) -> Result<V.Value> {
        @cfg(feature = "rawValue")
        if name == RAW_VALUE_TOKEN {
            let text = valueToString(self)?
            return visitor.visitMap(RawMapAccess.owned(RAW_VALUE_TOKEN, text))
        }
        @cfg(feature = "arbitraryPrecision")
        if name == NUMBER_TOKEN {
            if let Value.Number(n) = self {
                return visitor.visitMap(RawMapAccess.owned(NUMBER_TOKEN, n.asStr().toString()))
            }
        }
        let _ = (name, fields)
        match self {
            Value.Array(items) => visitArrayRef(items, visitor)
            Value.Object(map) => visitMapRef(map, visitor)
            other => Err(other.invalidType(&visitor))
        }
    }

    func deserializeIgnoredAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { visitor.visitUnit() }
}

implement<de> IntoDeserializer<de, Error> for &de Value {
    type Deserializer = &de Value
    func intoDeserializer(self) -> &de Value { self }
}

implement<de> IntoDeserializer<de, Error> for &de Map<string, Value> {
    type Deserializer = &de Map<string, Value>
    func intoDeserializer(self) -> &de Map<string, Value> { self }
}
