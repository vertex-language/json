package value

import "fmt"
import { Hash, Hasher } from "hash"
import { FromStr } from "str"
import { Error as DeError, MapAccess, Unexpected, Visitor } from "serial/de"
import { SerializeStruct } from "serial/ser"
import { Deserialize, Deserializer as SerialDeserializer, Serialize, Serializer as SerialSerializer } from "serial"
import { Deserializer, NUMBER_TOKEN, ParserNumber } from "json/de"
@cfg(feature = "arbitraryPrecision")
import { RawMapAccess } from "json/de"
import { Error } from "json/error"
import { formatF64 } from "json/ser"

/// A JSON number: an integer, or a finite float (or exact source text with
/// `features arbitraryPrecision`).
@derive(Clone)
public struct Number {
    @cfg(not(feature = "arbitraryPrecision"))
    n: N
    @cfg(feature = "arbitraryPrecision")
    n: String
}

@cfg(not(feature = "arbitraryPrecision"))
@derive(Clone, Copy)
enum N {
    PosInt(uint64)
    /// Always below zero.
    NegInt(int64)
    /// Always finite.
    Float(float64)
}

@cfg(not(feature = "arbitraryPrecision"))
implement Number {
    /// Whether it's an integer that fits `int64`.
    public func isI64(&self) -> bool { self.asI64().isSome() }

    /// Whether it's an integer that fits `uint64`.
    public func isU64(&self) -> bool { self.asU64().isSome() }

    /// Whether it's a float: `1.0` is, `1` isn't.
    public func isF64(&self) -> bool {
        match self.n {
            N.Float(_) => true
            _ => false
        }
    }

    /// The number, if it's an integer that fits.
    public func asI64(&self) -> Option<int64> {
        match self.n {
            N.PosInt(n) if n <= int64.MAX as uint64 => Some(n as int64)
            N.NegInt(n) => Some(n)
            _ => None
        }
    }

    /// The number, if it's an integer that fits.
    public func asU64(&self) -> Option<uint64> {
        match self.n {
            N.PosInt(n) => Some(n)
            _ => None
        }
    }

    /// The number as a float. Big integers are rounded.
    public func asF64(&self) -> Option<float64> {
        Some(match self.n {
            N.PosInt(n) => n as float64
            N.NegInt(n) => n as float64
            N.Float(x) => x
        })
    }

    /// The number, if it's an integer.
    public func asI128(&self) -> Option<int128> {
        match self.n {
            N.PosInt(n) => Some(n as int128)
            N.NegInt(n) => Some(n as int128)
            N.Float(_) => None
        }
    }

    /// The number, if it's an integer that fits.
    public func asU128(&self) -> Option<uint128> { self.asU64().map(func(n) { n as uint128 }) }

    /// `x` as a JSON number. Infinities and NaN aren't.
    public func fromF64(x: float64) -> Option<Number> { if x.isFinite() { Some(Number { n: N.Float(x) }) } else { None } }

    /// `n` as a JSON number, if it fits `int64` or `uint64`.
    public func fromI128(n: int128) -> Option<Number> {
        if n >= 0 {
            return Number.fromU128(n as uint128)
        }
        if n < int64.MIN as int128 { None } else { Some(Number { n: N.NegInt(n as int64) }) }
    }

    /// `n` as a JSON number, if it fits `uint64`.
    public func fromU128(n: uint128) -> Option<Number> {
        if n > uint64.MAX as uint128 { None } else { Some(Number { n: N.PosInt(n as uint64) }) }
    }

    func asF32(&self) -> Option<float32> {
        let x = match self.n {
            N.PosInt(n) => n as float32
            N.NegInt(n) => n as float32
            N.Float(x) => x as float32
        }
        if x.isFinite() { Some(x) } else { None }
    }

    func visit<de, V: Visitor<de>>(&self, visitor: V) raises Error -> V.Value {
        match self.n {
            N.PosInt(n) => visitor.visitU64(n)?
            N.NegInt(n) => visitor.visitI64(n)?
            N.Float(x) => visitor.visitF64(x)?
        }
    }

    func unexpected(&self) -> Unexpected {
        match self.n {
            N.PosInt(n) => Unexpected.Unsigned(n)
            N.NegInt(n) => Unexpected.Signed(n)
            N.Float(x) => Unexpected.Float(x)
        }
    }
}

@cfg(feature = "arbitraryPrecision")
implement Number {
    internal func fromRawString(s: String) -> Number { Number { n: s } }

    /// The exact JSON text of this number.
    public func asStr(&self) -> &string { self.n.asStr() }

    public func isI64(&self) -> bool { self.asI64().isSome() }
    public func isU64(&self) -> bool { self.asU64().isSome() }

    public func isF64(&self) -> bool {
        var hasFloatChar = false
        for b in self.n.asBytes() {
            if *b == b'.' || *b == b'e' || *b == b'E' {
                hasFloatChar = true
                break
            }
        }
        hasFloatChar && self.asF64().isSome()
    }

    public func asI64(&self) -> Option<int64> {
        self.n.asStr().parse<int64>().ok()
    }

    public func asU64(&self) -> Option<uint64> {
        self.n.asStr().parse<uint64>().ok()
    }

    public func asF64(&self) -> Option<float64> {
        match Deserializer.fromStr(self.n.asStr()).parseWholeNumber() {
            Ok(ParserNumber.U64(n)) => Some(n as float64)
            Ok(ParserNumber.I64(n)) => Some(n as float64)
            Ok(ParserNumber.F64(x)) if x.isFinite() => Some(x)
            _ => None
        }
    }

    public func asI128(&self) -> Option<int128> {
        self.n.asStr().parse<int128>().ok()
    }

    public func asU128(&self) -> Option<uint128> {
        self.n.asStr().parse<uint128>().ok()
    }

    public func fromF64(x: float64) -> Option<Number> {
        if x.isFinite() { Some(Number { n: formatF64(x).asStr().toString() }) } else { None }
    }

    public func fromI128(n: int128) -> Option<Number> { Some(Number { n: n.toString() }) }
    public func fromU128(n: uint128) -> Option<Number> { Some(Number { n: n.toString() }) }

    func asF32(&self) -> Option<float32> {
        match self.asF64() {
            Some(x) => {
                let f = x as float32
                if f.isFinite() { Some(f) } else { None }
            }
            None => None
        }
    }

    func visit<de, V: Visitor<de>>(&self, visitor: V) raises Error -> V.Value {
        if let Some(u) = self.asU64() {
            return visitor.visitU64(u)?
        }
        if let Some(i) = self.asI64() {
            return visitor.visitI64(i)?
        }
        match self.asF64() {
            Some(f) => visitor.visitF64(f)?
            None => visitor.visitMap(RawMapAccess.owned(NUMBER_TOKEN, self.n.clone()))?
        }
    }

    func unexpected(&self) -> Unexpected {
        if let Some(u) = self.asU64() { return Unexpected.Unsigned(u) }
        if let Some(i) = self.asI64() { return Unexpected.Signed(i) }
        if let Some(f) = self.asF64() { return Unexpected.Float(f) }
        Unexpected.Other("number")
    }
}

@cfg(not(feature = "arbitraryPrecision"))
implement PartialEq for Number {
    func eq(&self, other: &Number) -> bool {
        match (self.n, other.n) {
            (N.PosInt(a), N.PosInt(b)) => a == b
            (N.NegInt(a), N.NegInt(b)) => a == b
            (N.Float(a), N.Float(b)) => a == b
            _ => false
        }
    }
}

@cfg(feature = "arbitraryPrecision")
implement PartialEq for Number {
    func eq(&self, other: &Number) -> bool { self.n == other.n }
}

implement Eq for Number {}

@cfg(not(feature = "arbitraryPrecision"))
implement Hash for Number {
    func hash<H: Hasher>(&self, state: &mut H) {
        match self.n {
            N.PosInt(n) => n.hash(state)
            N.NegInt(n) => n.hash(state)
            // The two zeros are equal, so they hash the same.
            N.Float(x) => (if x == 0.0 { 0.0 } else { x }).toBits().hash(state)
        }
    }
}

@cfg(feature = "arbitraryPrecision")
implement Hash for Number {
    func hash<H: Hasher>(&self, state: &mut H) { self.n.hash(state) }
}

@cfg(not(feature = "arbitraryPrecision"))
implement fmt.Display for Number {
    func fmt(&self, f: &mut fmt.Formatter) raises fmt.Error {
        match self.n {
            N.PosInt(n) => fmt.Display.fmt(&n, f)?
            N.NegInt(n) => fmt.Display.fmt(&n, f)?
            N.Float(x) => f.writeStr(formatF64(x).asStr())?
        }
    }
}

@cfg(feature = "arbitraryPrecision")
implement fmt.Display for Number {
    func fmt(&self, f: &mut fmt.Formatter) raises fmt.Error { f.writeStr(self.n.asStr())? }
}

implement fmt.Debug for Number {
    func fmt(&self, f: &mut fmt.Formatter) raises fmt.Error { write(f, "Number({self})")? }
}

@cfg(not(feature = "arbitraryPrecision"))
implement FromStr for Number {
    type Err = Error
    func fromStr(s: &string) raises Error -> Number {
        Number { n: match Deserializer.fromStr(s).parseWholeNumber()? {
            ParserNumber.F64(x) => N.Float(x)
            ParserNumber.U64(n) => N.PosInt(n)
            ParserNumber.I64(n) => N.NegInt(n)
        } }
    }
}

@cfg(feature = "arbitraryPrecision")
implement FromStr for Number {
    type Err = Error
    func fromStr(s: &string) raises Error -> Number {
        Number { n: Deserializer.fromStr(s).parseRawWholeNumber()? }
    }
}

@cfg(not(feature = "arbitraryPrecision"))
implement Serialize for Number {
    func serialize<S: SerialSerializer>(&self, serializer: S) raises S.Error -> S.Ok {
        match self.n {
            N.PosInt(n) => serializer.serializeU64(n)?
            N.NegInt(n) => serializer.serializeI64(n)?
            N.Float(x) => serializer.serializeF64(x)?
        }
    }
}

@cfg(feature = "arbitraryPrecision")
implement Serialize for Number {
    func serialize<S: SerialSerializer>(&self, serializer: S) raises S.Error -> S.Ok {
        var state = serializer.serializeStruct(NUMBER_TOKEN, 1)?
        state.serializeField(NUMBER_TOKEN, self.n.asStr())?
        state.end()?
    }
}

struct NumberVisitor

implement<de> Visitor<de> for NumberVisitor {
    type Value = Number
    func expecting(&self, f: &mut fmt.Formatter) raises fmt.Error { f.writeStr("a JSON number")? }
    func visitI64<E: DeError>(self, v: int64) raises E -> Number { Number.from(v) }
    func visitU64<E: DeError>(self, v: uint64) raises E -> Number { Number.from(v) }
    func visitI128<E: DeError>(self, v: int128) raises E -> Number { Number.fromI128(v).okOrElse(func() { E.custom("JSON number out of range") })? }
    func visitU128<E: DeError>(self, v: uint128) raises E -> Number { Number.fromU128(v).okOrElse(func() { E.custom("JSON number out of range") })? }
    func visitF64<E: DeError>(self, v: float64) raises E -> Number { Number.fromF64(v).okOrElse(func() { E.custom("not a JSON number") })? }

    @cfg(feature = "arbitraryPrecision")
    func visitMap<A: MapAccess<de>>(self, var map: A) raises A.Error -> Number {
        let key: Option<String> = map.nextKey()?
        match key {
            Some(k) if k.asStr() == NUMBER_TOKEN => {
                let s: String = map.nextValue()?
                Number { n: s }
            }
            _ => raise DeError.custom("invalid number")
        }
    }
}

@cfg(not(feature = "arbitraryPrecision"))
implement<de> Deserialize<de> for Number {
    func deserialize<D: SerialDeserializer<de>>(deserializer: D) raises D.Error -> Number { deserializer.deserializeAny(NumberVisitor)? }
}

@cfg(feature = "arbitraryPrecision")
implement<de> Deserialize<de> for Number {
    func deserialize<D: SerialDeserializer<de>>(deserializer: D) raises D.Error -> Number {
        deserializer.deserializeStruct(NUMBER_TOKEN, &[NUMBER_TOKEN], NumberVisitor)?
    }
}

implement<de> SerialDeserializer<de> for Number {
    type Error = Error
    func deserializeAny<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.visit(visitor)? }
    func deserializeBool<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeI8<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeI8(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeI16<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeI16(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeI32<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeI32(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeI64<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeI64(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeU8<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeU8(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeU16<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeU16(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeU32<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeU32(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeU64<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeU64(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeF32<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeF32(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeF64<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeF64(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeI128<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeI128(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeU128<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeU128(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeChar<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeStr<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeString<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeBytes<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeByteBuf<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeOption<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeUnit<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeUnitStruct<V: Visitor<de>>(self, name: &static string, visitor: V) raises Error -> V.Value {
        let _ = name
        self.deserializeAny(visitor)?
    }
    func deserializeNewtypeStruct<V: Visitor<de>>(self, name: &static string, visitor: V) raises Error -> V.Value {
        let _ = name
        self.deserializeAny(visitor)?
    }
    func deserializeSeq<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeTuple<V: Visitor<de>>(self, len: uint, visitor: V) raises Error -> V.Value {
        let _ = len
        self.deserializeAny(visitor)?
    }
    func deserializeTupleStruct<V: Visitor<de>>(self, name: &static string, len: uint, visitor: V) raises Error -> V.Value {
        let _ = (name, len)
        self.deserializeAny(visitor)?
    }
    func deserializeMap<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeStruct<V: Visitor<de>>(self, name: &static string, fields: &static [&static string], visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        if name == NUMBER_TOKEN {
            return visitor.visitMap(RawMapAccess.owned(NUMBER_TOKEN, self.n))?
        }
        let _ = (name, fields)
        self.deserializeAny(visitor)?
    }
    func deserializeEnum<V: Visitor<de>>(self, name: &static string, variants: &static [&static string], visitor: V) raises Error -> V.Value {
        let _ = (name, variants)
        self.deserializeAny(visitor)?
    }
    func deserializeIdentifier<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeIgnoredAny<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
}

implement<a, de> SerialDeserializer<de> for &a Number {
    type Error = Error
    func deserializeAny<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.visit(visitor)? }
    func deserializeBool<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeI8<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeI8(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeI16<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeI16(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeI32<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeI32(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeI64<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeI64(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeU8<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeU8(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeU16<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeU16(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeU32<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeU32(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeU64<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeU64(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeF32<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeF32(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeF64<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeF64(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeI128<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeI128(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeU128<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        return Deserializer.fromStr(self.n.asStr()).deserializeU128(visitor)?
        @cfg(not(feature = "arbitraryPrecision"))
        self.deserializeAny(visitor)?
    }
    func deserializeChar<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeStr<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeString<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeBytes<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeByteBuf<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeOption<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeUnit<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeUnitStruct<V: Visitor<de>>(self, name: &static string, visitor: V) raises Error -> V.Value {
        let _ = name
        self.deserializeAny(visitor)?
    }
    func deserializeNewtypeStruct<V: Visitor<de>>(self, name: &static string, visitor: V) raises Error -> V.Value {
        let _ = name
        self.deserializeAny(visitor)?
    }
    func deserializeSeq<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeTuple<V: Visitor<de>>(self, len: uint, visitor: V) raises Error -> V.Value {
        let _ = len
        self.deserializeAny(visitor)?
    }
    func deserializeTupleStruct<V: Visitor<de>>(self, name: &static string, len: uint, visitor: V) raises Error -> V.Value {
        let _ = (name, len)
        self.deserializeAny(visitor)?
    }
    func deserializeMap<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeStruct<V: Visitor<de>>(self, name: &static string, fields: &static [&static string], visitor: V) raises Error -> V.Value {
        @cfg(feature = "arbitraryPrecision")
        if name == NUMBER_TOKEN {
            return visitor.visitMap(RawMapAccess.owned(NUMBER_TOKEN, self.n.clone()))?
        }
        let _ = (name, fields)
        self.deserializeAny(visitor)?
    }
    func deserializeEnum<V: Visitor<de>>(self, name: &static string, variants: &static [&static string], visitor: V) raises Error -> V.Value {
        let _ = (name, variants)
        self.deserializeAny(visitor)?
    }
    func deserializeIdentifier<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeIgnoredAny<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
}

@cfg(not(feature = "arbitraryPrecision"))
implement From<uint8> for Number { func from(n: uint8) -> Number { Number { n: N.PosInt(n as uint64) } } }
@cfg(not(feature = "arbitraryPrecision"))
implement From<uint16> for Number { func from(n: uint16) -> Number { Number { n: N.PosInt(n as uint64) } } }
@cfg(not(feature = "arbitraryPrecision"))
implement From<uint32> for Number { func from(n: uint32) -> Number { Number { n: N.PosInt(n as uint64) } } }
@cfg(not(feature = "arbitraryPrecision"))
implement From<uint64> for Number { func from(n: uint64) -> Number { Number { n: N.PosInt(n) } } }
@cfg(not(feature = "arbitraryPrecision"))
implement From<uint> for Number { func from(n: uint) -> Number { Number { n: N.PosInt(n as uint64) } } }
@cfg(not(feature = "arbitraryPrecision"))
implement From<int8> for Number { func from(n: int8) -> Number { Number { n: if n < 0 { N.NegInt(n as int64) } else { N.PosInt(n as uint64) } } } }
@cfg(not(feature = "arbitraryPrecision"))
implement From<int16> for Number { func from(n: int16) -> Number { Number { n: if n < 0 { N.NegInt(n as int64) } else { N.PosInt(n as uint64) } } } }
@cfg(not(feature = "arbitraryPrecision"))
implement From<int32> for Number { func from(n: int32) -> Number { Number { n: if n < 0 { N.NegInt(n as int64) } else { N.PosInt(n as uint64) } } } }
@cfg(not(feature = "arbitraryPrecision"))
implement From<int64> for Number { func from(n: int64) -> Number { Number { n: if n < 0 { N.NegInt(n) } else { N.PosInt(n as uint64) } } } }
@cfg(not(feature = "arbitraryPrecision"))
implement From<int> for Number { func from(n: int) -> Number { Number { n: if n < 0 { N.NegInt(n as int64) } else { N.PosInt(n as uint64) } } } }

@cfg(feature = "arbitraryPrecision")
implement From<uint8> for Number { func from(n: uint8) -> Number { Number { n: n.toString() } } }
@cfg(feature = "arbitraryPrecision")
implement From<uint16> for Number { func from(n: uint16) -> Number { Number { n: n.toString() } } }
@cfg(feature = "arbitraryPrecision")
implement From<uint32> for Number { func from(n: uint32) -> Number { Number { n: n.toString() } } }
@cfg(feature = "arbitraryPrecision")
implement From<uint64> for Number { func from(n: uint64) -> Number { Number { n: n.toString() } } }
@cfg(feature = "arbitraryPrecision")
implement From<uint> for Number { func from(n: uint) -> Number { Number { n: n.toString() } } }
@cfg(feature = "arbitraryPrecision")
implement From<int8> for Number { func from(n: int8) -> Number { Number { n: n.toString() } } }
@cfg(feature = "arbitraryPrecision")
implement From<int16> for Number { func from(n: int16) -> Number { Number { n: n.toString() } } }
@cfg(feature = "arbitraryPrecision")
implement From<int32> for Number { func from(n: int32) -> Number { Number { n: n.toString() } } }
@cfg(feature = "arbitraryPrecision")
implement From<int64> for Number { func from(n: int64) -> Number { Number { n: n.toString() } } }
@cfg(feature = "arbitraryPrecision")
implement From<int> for Number { func from(n: int) -> Number { Number { n: n.toString() } } }
