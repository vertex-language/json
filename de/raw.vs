package de

import { DeserializeSeed, Error as DeError, MapAccess, Visitor } from "serial/de"
import { Deserializer as SerialDeserializer } from "serial"
import { Error, ErrorCode } from "json/error"

@cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
struct RawTextDeserializer<de> {
    raw: RawText<de>
}

@cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
implement<de> SerialDeserializer<de> for RawTextDeserializer<de> {
    type Error = Error

    func deserializeAny<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value {
        match self.raw {
            RawText.Borrowed(s) => visitor.visitBorrowedStr(s)?
            RawText.Owned(s) => visitor.visitString(s)?
        }
    }

    func deserializeStr<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeString<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeBool<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeI8<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeI16<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeI32<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeI64<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeU8<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeU16<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeU32<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeU64<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeF32<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeF64<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeChar<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeBytes<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeByteBuf<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeOption<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeUnit<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeUnitStruct<V: Visitor<de>>(self, _: &static string, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeNewtypeStruct<V: Visitor<de>>(self, _: &static string, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeSeq<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeTuple<V: Visitor<de>>(self, _: uint, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeTupleStruct<V: Visitor<de>>(self, _: &static string, _: uint, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeMap<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeStruct<V: Visitor<de>>(self, _: &static string, _: &static [&static string], visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeEnum<V: Visitor<de>>(self, _: &static string, _: &static [&static string], visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeIdentifier<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { self.deserializeAny(visitor)? }
    func deserializeIgnoredAny<V: Visitor<de>>(self, visitor: V) raises Error -> V.Value { visitor.visitUnit()? }
}

/// A 1-entry map carrying `(token, rawText)` for `RawValue` and `arbitraryPrecision` `Number`.
@cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
public struct RawMapAccess<de> {
    key: Option<&static string>
    value: Option<RawText<de>>
}

@cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
implement<de> RawMapAccess<de> {
    public func borrowed(key: &static string, text: &de string) -> RawMapAccess<de> {
        RawMapAccess { key: Some(key), value: Some(RawText.Borrowed(text)) }
    }

    public func owned(key: &static string, text: String) -> RawMapAccess<de> {
        RawMapAccess { key: Some(key), value: Some(RawText.Owned(text)) }
    }
}

@cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
implement<de> MapAccess<de> for RawMapAccess<de> {
    type Error = Error

    func nextKeySeed<K: DeserializeSeed<de>>(&mut self, seed: K) raises Error -> Option<K.Value> {
        match self.key.take() {
            Some(k) => Some(seed.deserialize(RawTextDeserializer { raw: RawText.Owned(k.toString()) })?)
            None => None
        }
    }

    func nextValueSeed<V: DeserializeSeed<de>>(&mut self, seed: V) raises Error -> V.Value {
        match self.value.take() {
            Some(v) => seed.deserialize(RawTextDeserializer { raw: v })?
            None => raise DeError.custom("missing raw value")
        }
    }
}

@cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
implement<de, R: Read<de>> Deserializer<R> {
    /// Captures one complete raw JSON value without parsing it into a tree.
    @cfg(feature = "rawValue")
    internal func visitRawValue<V: Visitor<de>>(&mut self, visitor: V) raises Error -> V.Value {
        let _ = self.peekValue()?
        self.read.beginRawBuffering()
        let ignored = self.ignoreValue()
        let raw = self.read.endRawBuffering()
        ignored?
        let raw = raw?
        visitor.visitMap(RawMapAccess { key: Some(RAW_VALUE_TOKEN), value: Some(raw) })?
    }

    /// Captures one complete JSON number's exact text.
    @cfg(feature = "arbitraryPrecision")
    internal func visitRawNumber<V: Visitor<de>>(&mut self, visitor: V) raises Error -> V.Value {
        match self.peekValue()? {
            b'-' | b'0'..=b'9' => {}
            _ => raise self.peekInvalidType(&visitor)
        }
        self.read.beginRawBuffering()
        let ok = if self.peekOrNull()? == b'-' {
            self.eatChar()
            self.ignoreInteger()
        } else {
            self.ignoreInteger()
        }
        let raw = self.read.endRawBuffering()
        ok?
        let raw = raw?
        visitor.visitMap(RawMapAccess { key: Some(NUMBER_TOKEN), value: Some(raw) })?
    }

    /// Reads one complete JSON number that is all of the input, returning its exact text.
    @cfg(feature = "arbitraryPrecision")
    public func parseRawWholeNumber(&mut self) raises Error -> String {
        match self.peek()? {
            None => raise self.peekError(ErrorCode.EofWhileParsingValue)
            Some(b'-' | b'0'..=b'9') => {}
            Some(_) => raise self.peekError(ErrorCode.InvalidNumber)
        }
        self.read.beginRawBuffering()
        let ok = if self.peekOrNull()? == b'-' {
            self.eatChar()
            self.ignoreInteger()
        } else {
            self.ignoreInteger()
        }
        let raw = self.read.endRawBuffering()
        ok?
        if self.peek()?.isSome() {
            raise self.peekError(ErrorCode.InvalidNumber)
        }
        match raw? {
            RawText.Borrowed(s) => s.toString()
            RawText.Owned(s) => s
        }
    }

    /// Validates that `s` is one valid JSON value with no trailing tokens.
    @cfg(feature = "rawValue")
    public func validateSingleValue(&mut self) raises Error {
        self.ignoreValue()?
        self.end()?
    }
}
