/// Reading JSON: the `Deserializer`, and the `StreamDeserializer` for many
/// values in a row.
package de

import { PhantomData } from "marker"
import "io"
import { Deserialize, Deserializer as SerialDeserializer } from "serial"
import { DeserializeSeed, EnumAccess, Error as DeError, Expected, MapAccess, SeqAccess, Unexpected, VariantAccess, Visitor } from "serial/de"
import { Error, ErrorCode, Result } from "json/error"

/// Reads values from JSON.
///
/// `json.fromStr` and its relatives cover most uses. Make one of these to
/// read several values in a row (`intoIter`), or one of a type that needs a
/// seed.
public struct Deserializer<R> {
    read: R
    /// Strings are built here when they have escapes, and long numbers.
    scratch: Vec<uint8>
    remainingDepth: uint8
    /// Whether the float being read is a `float32`.
    singlePrecision: bool
    @cfg(feature = "unboundedDepth")
    disableLimit: bool
}

implement<R: io.BlockingReader> Deserializer<IoRead<R>> {
    /// Reads JSON from a reader. It's read a byte at a time, so give it a
    /// `BufReader`.
    public func fromReader(reader: R) -> Deserializer<IoRead<R>> { Deserializer.make(IoRead.new(reader)) }
}

implement<a> Deserializer<SliceRead<a>> {
    /// Reads JSON from bytes.
    public func fromSlice(bytes: &a [uint8]) -> Deserializer<SliceRead<a>> { Deserializer.make(SliceRead.new(bytes)) }
}

implement<a> Deserializer<StrRead<a>> {
    /// Reads JSON from a string.
    public func fromStr(s: &a string) -> Deserializer<StrRead<a>> { Deserializer.make(StrRead.new(s)) }
}

implement<R> Deserializer<R> {
    @cfg(not(feature = "unboundedDepth"))
    func make(read: R) -> Deserializer<R> {
        Deserializer { read, scratch: Vec.new(), remainingDepth: 128, singlePrecision: false }
    }

    @cfg(feature = "unboundedDepth")
    func make(read: R) -> Deserializer<R> {
        Deserializer { read, scratch: Vec.new(), remainingDepth: 128, singlePrecision: false, disableLimit: false }
    }

    /// Disables the 128-level nesting recursion limit.
    @cfg(feature = "unboundedDepth")
    public func disableRecursionLimit(&mut self) {
        self.disableLimit = true
    }
}

/// Internal struct tokens used by `rawValue` and `arbitraryPrecision`.
public const RAW_VALUE_TOKEN: &static string = "$serde_json::private::RawValue"
public const NUMBER_TOKEN: &static string = "$serde_json::private::Number"

/// A number, as it was written.
internal enum ParserNumber {
    F64(float64)
    U64(uint64)
    I64(int64)
}

implement ParserNumber {
    func visit<de, V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self {
            ParserNumber.F64(x) => visitor.visitF64(x)
            ParserNumber.U64(x) => visitor.visitU64(x)
            ParserNumber.I64(x) => visitor.visitI64(x)
        }
    }

    func invalidType(self, exp: &dyn Expected) -> Error {
        DeError.invalidType(match self {
            ParserNumber.F64(x) => Unexpected.Float(x)
            ParserNumber.U64(x) => Unexpected.Unsigned(x)
            ParserNumber.I64(x) => Unexpected.Signed(x)
        }, exp)
    }
}

implement<de, R: Read<de>> Deserializer<R> {
    /// Reads JSON from any of this package's sources.
    public func new(read: R) -> Deserializer<R> { Deserializer.make(read) }

    /// Checks that only whitespace is left. Call it after the last value.
    public func end(&mut self) -> Result<()> {
        match self.parseWhitespace()? {
            Some(_) => Err(self.peekError(ErrorCode.TrailingCharacters))
            None => Ok(())
        }
    }

    /// Reads values of type `T` until the input ends.
    public func intoIter<T: Deserialize<de>>(self) -> StreamDeserializer<de, R, T> {
        let offset = self.read.byteOffset()
        StreamDeserializer { de: self, offset, failed: false, output: PhantomData, lifetime: PhantomData }
    }

    @inline
    func peek(&mut self) -> Result<Option<uint8>> { self.read.peek() }

    /// A zero byte stands for the end, where it makes no difference.
    @inline
    func peekOrNull(&mut self) -> Result<uint8> { Ok(self.read.peek()?.unwrapOr(0)) }

    @inline
    func eatChar(&mut self) { self.read.discard() }

    func nextCharOrNull(&mut self) -> Result<uint8> { Ok(self.read.next()?.unwrapOr(0)) }

    func error(&self, reason: ErrorCode) -> Error {
        let position = self.read.position()
        Error.syntax(reason, position.line, position.column)
    }

    func peekError(&self, reason: ErrorCode) -> Error {
        let position = self.read.peekPosition()
        Error.syntax(reason, position.line, position.column)
    }

    /// Fills in the position of an error from a visitor, which can't know
    /// it. It can be off by one: there's no telling whether the problem is
    /// the last byte taken or the next.
    func placed<T>(&self, result: Result<T>) -> Result<T> {
        match result {
            Ok(v) => Ok(v)
            Err(e) => Err(self.fixPosition(e))
        }
    }

    func fixPosition(&self, e: Error) -> Error {
        if !e.needsPosition() {
            return e
        }
        let position = self.read.position()
        e.fixPosition(position.line, position.column)
    }

    /// Skips whitespace and looks at what's after it.
    func parseWhitespace(&mut self) -> Result<Option<uint8>> {
        loop {
            match self.peek()? {
                Some(b' ' | b'\n' | b'\t' | b'\r') => self.eatChar()
                other => return Ok(other)
            }
        }
    }

    /// Skips whitespace and looks at the value after it.
    func peekValue(&mut self) -> Result<uint8> {
        match self.parseWhitespace()? {
            Some(b) => Ok(b)
            None => Err(self.peekError(ErrorCode.EofWhileParsingValue))
        }
    }

    /// The error for a value of the wrong type. The value is read, to say
    /// what it was.
    func peekInvalidType(&mut self, exp: &dyn Expected) -> Error {
        let e = match self.peekOrNull().unwrapOr(0) {
            b'n' => {
                if let Err(e) = self.parseIdent(b"null") {
                    return e
                }
                DeError.invalidType(Unexpected.Unit, exp)
            }
            b't' => {
                if let Err(e) = self.parseIdent(b"true") {
                    return e
                }
                DeError.invalidType(Unexpected.Bool(true), exp)
            }
            b'f' => {
                if let Err(e) = self.parseIdent(b"false") {
                    return e
                }
                DeError.invalidType(Unexpected.Bool(false), exp)
            }
            b'-' | b'0'..=b'9' => match self.parseAnyNumber() {
                Ok(n) => n.invalidType(exp)
                Err(e) => return e
            }
            b'"' => {
                self.eatChar()
                self.scratch.clear()
                match self.read.parseStr(&mut self.scratch) {
                    Ok(Reference.Borrowed(s)) => DeError.invalidType(Unexpected.Str(s), exp)
                    Ok(Reference.Copied(s)) => DeError.invalidType(Unexpected.Str(s), exp)
                    Err(e) => return e
                }
            }
            b'[' => DeError.invalidType(Unexpected.Seq, exp)
            b'{' => DeError.invalidType(Unexpected.Map, exp)
            _ => self.peekError(ErrorCode.ExpectedSomeValue)
        }
        self.fixPosition(e)
    }

    /// Reads one of the three words, whose first letter was seen.
    func parseIdent(&mut self, ident: &[uint8]) -> Result<()> {
        self.eatChar()
        self.parseRest(&ident[1..])
    }

    func parseRest(&mut self, rest: &[uint8]) -> Result<()> {
        for expected in rest {
            match self.read.next()? {
                None => return Err(self.error(ErrorCode.EofWhileParsingValue))
                Some(b) => if b != *expected {
                    return Err(self.error(ErrorCode.ExpectedSomeIdent))
                }
            }
        }
        Ok(())
    }

    /// Reads a string whose opening quote was seen.
    func visitString<V: Visitor<de>>(&mut self, visitor: V) -> Result<V.Value> {
        self.eatChar()
        self.scratch.clear()
        match self.read.parseStr(&mut self.scratch)? {
            Reference.Borrowed(s) => visitor.visitBorrowedStr(s)
            Reference.Copied(s) => visitor.visitStr(s)
        }
    }

    /// Goes one level into an array or object, unless it's too deep: the
    /// limit keeps hostile input from overflowing the stack.
    func enter(&mut self) -> Result<()> {
        @cfg(feature = "unboundedDepth")
        if self.disableLimit {
            self.eatChar()
            return Ok(())
        }
        self.remainingDepth -= 1
        if self.remainingDepth == 0 {
            return Err(self.peekError(ErrorCode.RecursionLimitExceeded))
        }
        self.eatChar()
        Ok(())
    }

    func leave(&mut self) {
        @cfg(feature = "unboundedDepth")
        if self.disableLimit {
            return
        }
        self.remainingDepth += 1
    }

    /// Reads an array whose `[` was seen.
    func visitArray<V: Visitor<de>>(&mut self, visitor: V) -> Result<V.Value> {
        self.enter()?
        let value = visitor.visitSeq(Elements { de: &mut *self, first: true })
        self.leave()
        let end = self.endSeq()
        let value = value?
        end?
        Ok(value)
    }

    /// Reads an object whose `{` was seen.
    func visitObject<V: Visitor<de>>(&mut self, visitor: V) -> Result<V.Value> {
        self.enter()?
        let value = visitor.visitMap(Entries { de: &mut *self, first: true })
        self.leave()
        let end = self.endMap()
        let value = value?
        end?
        Ok(value)
    }

    func parseObjectColon(&mut self) -> Result<()> {
        match self.parseWhitespace()? {
            Some(b':') => {
                self.eatChar()
                Ok(())
            }
            Some(_) => Err(self.peekError(ErrorCode.ExpectedColon))
            None => Err(self.peekError(ErrorCode.EofWhileParsingObject))
        }
    }

    func endSeq(&mut self) -> Result<()> {
        match self.parseWhitespace()? {
            Some(b']') => {
                self.eatChar()
                Ok(())
            }
            Some(b',') => {
                self.eatChar()
                match self.parseWhitespace() {
                    Ok(Some(b']')) => Err(self.peekError(ErrorCode.TrailingComma))
                    _ => Err(self.peekError(ErrorCode.TrailingCharacters))
                }
            }
            Some(_) => Err(self.peekError(ErrorCode.TrailingCharacters))
            None => Err(self.peekError(ErrorCode.EofWhileParsingList))
        }
    }

    func endMap(&mut self) -> Result<()> {
        match self.parseWhitespace()? {
            Some(b'}') => {
                self.eatChar()
                Ok(())
            }
            Some(b',') => Err(self.peekError(ErrorCode.TrailingComma))
            Some(_) => Err(self.peekError(ErrorCode.TrailingCharacters))
            None => Err(self.peekError(ErrorCode.EofWhileParsingObject))
        }
    }

    /// Skips a value without recursion, so its depth doesn't matter. The
    /// brackets still open are kept in `scratch`, the innermost apart.
    func ignoreValue(&mut self) -> Result<()> {
        self.scratch.clear()
        var enclosing: Option<uint8> = None
        loop {
            let opened = match self.peekValue()? {
                b'n' => {
                    self.parseIdent(b"null")?
                    false
                }
                b't' => {
                    self.parseIdent(b"true")?
                    false
                }
                b'f' => {
                    self.parseIdent(b"false")?
                    false
                }
                b'-' => {
                    self.eatChar()
                    self.ignoreInteger()?
                    false
                }
                b'0'..=b'9' => {
                    self.ignoreInteger()?
                    false
                }
                b'"' => {
                    self.eatChar()
                    self.read.ignoreStr()?
                    false
                }
                bracket @ (b'[' | b'{') => {
                    if let Some(outer) = enclosing.take() {
                        self.scratch.push(outer)
                    }
                    self.eatChar()
                    enclosing = Some(bracket)
                    true
                }
                _ => return Err(self.peekError(ErrorCode.ExpectedSomeValue))
            }
            var frame = match enclosing {
                Some(b) => b
                None => return Ok(())
            }
            var acceptComma = !opened

            // Closes as many levels as end here.
            loop {
                match self.parseWhitespace()? {
                    Some(b',') if acceptComma => {
                        self.eatChar()
                        break
                    }
                    Some(b']') if frame == b'[' => {}
                    Some(b'}') if frame == b'{' => {}
                    Some(_) => {
                        if !acceptComma {
                            break
                        }
                        return Err(self.peekError(if frame == b'[' { ErrorCode.ExpectedListCommaOrEnd } else { ErrorCode.ExpectedObjectCommaOrEnd }))
                    }
                    None => return Err(self.peekError(if frame == b'[' { ErrorCode.EofWhileParsingList } else { ErrorCode.EofWhileParsingObject }))
                }
                self.eatChar()
                frame = match self.scratch.pop() {
                    Some(b) => b
                    None => return Ok(())
                }
                acceptComma = true
            }

            if frame == b'{' {
                match self.parseWhitespace()? {
                    Some(b'"') => self.eatChar()
                    Some(_) => return Err(self.peekError(ErrorCode.KeyMustBeAString))
                    None => return Err(self.peekError(ErrorCode.EofWhileParsingObject))
                }
                self.read.ignoreStr()?
                self.parseObjectColon()?
            }
            enclosing = Some(frame)
        }
    }
}

implement<a, de, R: Read<de>> SerialDeserializer<de> for &a mut Deserializer<R> {
    type Error = Error

    func deserializeAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        let value = match self.peekValue()? {
            b'n' => {
                self.parseIdent(b"null")?
                visitor.visitUnit()
            }
            b't' => {
                self.parseIdent(b"true")?
                visitor.visitBool(true)
            }
            b'f' => {
                self.parseIdent(b"false")?
                visitor.visitBool(false)
            }
            b'-' | b'0'..=b'9' => {
                @cfg(feature = "arbitraryPrecision")
                {
                    let v = self.visitRawNumber(visitor)
                    return self.placed(v)
                }
                @cfg(not(feature = "arbitraryPrecision"))
                self.parseAnyNumber()?.visit(visitor)
            }
            b'"' => self.visitString(visitor)
            b'[' => self.visitArray(visitor)
            b'{' => self.visitObject(visitor)
            _ => Err(self.peekError(ErrorCode.ExpectedSomeValue))
        }
        self.placed(value)
    }

    func deserializeBool<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        let value = match self.peekValue()? {
            b't' => {
                self.parseIdent(b"true")?
                visitor.visitBool(true)
            }
            b'f' => {
                self.parseIdent(b"false")?
                visitor.visitBool(false)
            }
            _ => Err(self.peekInvalidType(&visitor))
        }
        self.placed(value)
    }

    func deserializeI8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeNumber(visitor) }

    func deserializeI16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeNumber(visitor) }

    func deserializeI32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeNumber(visitor) }

    func deserializeI64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeNumber(visitor) }

    func deserializeU8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeNumber(visitor) }

    func deserializeU16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeNumber(visitor) }

    func deserializeU32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeNumber(visitor) }

    func deserializeU64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeNumber(visitor) }

    func deserializeF32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.readF32(visitor) }

    func deserializeF64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeNumber(visitor) }

    func deserializeI128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.readI128(visitor) }

    func deserializeU128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.readU128(visitor) }

    func deserializeChar<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeStr(visitor) }

    func deserializeStr<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        let value = match self.peekValue()? {
            b'"' => self.visitString(visitor)
            _ => Err(self.peekInvalidType(&visitor))
        }
        self.placed(value)
    }

    func deserializeString<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeStr(visitor) }

    /// Bytes are a string's, or an array's of numbers. A string can hold
    /// what `string` can't: invalid UTF-8, and lone surrogates.
    func deserializeBytes<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        let value = match self.peekValue()? {
            b'"' => {
                self.eatChar()
                self.scratch.clear()
                match self.read.parseStrRaw(&mut self.scratch)? {
                    Reference.Borrowed(b) => visitor.visitBorrowedBytes(b)
                    Reference.Copied(b) => visitor.visitBytes(b)
                }
            }
            b'[' => self.deserializeSeq(visitor)
            _ => Err(self.peekInvalidType(&visitor))
        }
        self.placed(value)
    }

    func deserializeByteBuf<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeBytes(visitor) }

    func deserializeOption<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        match self.parseWhitespace()? {
            Some(b'n') => {
                self.parseIdent(b"null")?
                visitor.visitNone()
            }
            _ => visitor.visitSome(self)
        }
    }

    func deserializeUnit<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        let value = match self.peekValue()? {
            b'n' => {
                self.parseIdent(b"null")?
                visitor.visitUnit()
            }
            _ => Err(self.peekInvalidType(&visitor))
        }
        self.placed(value)
    }

    func deserializeUnitStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        self.deserializeUnit(visitor)
    }

    func deserializeNewtypeStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        visitor.visitNewtypeStruct(self)
    }

    func deserializeSeq<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        let value = match self.peekValue()? {
            b'[' => self.visitArray(visitor)
            _ => Err(self.peekInvalidType(&visitor))
        }
        self.placed(value)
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
        let value = match self.peekValue()? {
            b'{' => self.visitObject(visitor)
            _ => Err(self.peekInvalidType(&visitor))
        }
        self.placed(value)
    }

    /// A struct is an object, or an array of its fields in order.
    func deserializeStruct<V: Visitor<de>>(self, name: &static string, fields: &static [&static string], visitor: V) -> Result<V.Value> {
        @cfg(feature = "rawValue")
        if name == RAW_VALUE_TOKEN {
            let v = self.visitRawValue(visitor)
            return self.placed(v)
        }
        @cfg(feature = "arbitraryPrecision")
        if name == NUMBER_TOKEN {
            let v = self.visitRawNumber(visitor)
            return self.placed(v)
        }
        let _ = (name, fields)
        let value = match self.peekValue()? {
            b'[' => self.visitArray(visitor)
            b'{' => self.visitObject(visitor)
            _ => Err(self.peekInvalidType(&visitor))
        }
        self.placed(value)
    }

    /// A variant is its name in quotes, or an object with the name as its
    /// only key and the data as the value.
    func deserializeEnum<V: Visitor<de>>(self, name: &static string, variants: &static [&static string], visitor: V) -> Result<V.Value> {
        let _ = (name, variants)
        match self.parseWhitespace()? {
            Some(b'{') => {
                self.enter()?
                let value = visitor.visitEnum(Variant { de: &mut *self })
                self.leave()
                let value = value?
                match self.parseWhitespace()? {
                    Some(b'}') => {
                        self.eatChar()
                        Ok(value)
                    }
                    Some(_) => Err(self.error(ErrorCode.ExpectedSomeValue))
                    None => Err(self.error(ErrorCode.EofWhileParsingObject))
                }
            }
            Some(b'"') => visitor.visitEnum(UnitVariant { de: self })
            Some(_) => Err(self.peekError(ErrorCode.ExpectedSomeValue))
            None => Err(self.peekError(ErrorCode.EofWhileParsingValue))
        }
    }

    func deserializeIdentifier<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeStr(visitor) }

    func deserializeIgnoredAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        self.ignoreValue()?
        visitor.visitUnit()
    }
}

/// The elements of an array.
struct Elements<a, R> {
    de: &a mut Deserializer<R>
    first: bool
}

implement<a, de, R: Read<de>> SeqAccess<de> for Elements<a, R> {
    type Error = Error

    func nextElementSeed<T: DeserializeSeed<de>>(&mut self, seed: T) -> Result<Option<T.Value>> {
        match self.de.parseWhitespace()? {
            None => return Err(self.de.peekError(ErrorCode.EofWhileParsingList))
            Some(b']') => return Ok(None)
            Some(_) if self.first => self.first = false
            Some(b',') => {
                self.de.eatChar()
                match self.de.parseWhitespace()? {
                    Some(b']') => return Err(self.de.peekError(ErrorCode.TrailingComma))
                    Some(_) => {}
                    None => return Err(self.de.peekError(ErrorCode.EofWhileParsingValue))
                }
            }
            Some(_) => return Err(self.de.peekError(ErrorCode.ExpectedListCommaOrEnd))
        }
        Ok(Some(seed.deserialize(&mut *self.de)?))
    }
}

/// The entries of an object.
struct Entries<a, R> {
    de: &a mut Deserializer<R>
    first: bool
}

implement<a, de, R: Read<de>> MapAccess<de> for Entries<a, R> {
    type Error = Error

    func nextKeySeed<K: DeserializeSeed<de>>(&mut self, seed: K) -> Result<Option<K.Value>> {
        match self.de.parseWhitespace()? {
            None => return Err(self.de.peekError(ErrorCode.EofWhileParsingObject))
            Some(b'}') => return Ok(None)
            Some(b) if self.first => {
                self.first = false
                if b != b'"' {
                    return Err(self.de.peekError(ErrorCode.KeyMustBeAString))
                }
            }
            Some(b',') => {
                self.de.eatChar()
                match self.de.parseWhitespace()? {
                    Some(b'"') => {}
                    Some(b'}') => return Err(self.de.peekError(ErrorCode.TrailingComma))
                    Some(_) => return Err(self.de.peekError(ErrorCode.KeyMustBeAString))
                    None => return Err(self.de.peekError(ErrorCode.EofWhileParsingValue))
                }
            }
            Some(_) => return Err(self.de.peekError(ErrorCode.ExpectedObjectCommaOrEnd))
        }
        Ok(Some(seed.deserialize(MapKey { de: &mut *self.de })?))
    }

    func nextValueSeed<V: DeserializeSeed<de>>(&mut self, seed: V) -> Result<V.Value> {
        self.de.parseObjectColon()?
        seed.deserialize(&mut *self.de)
    }
}

/// A variant with data: `{"Name": data}`, with the `{` taken.
struct Variant<a, R> {
    de: &a mut Deserializer<R>
}

implement<a, de, R: Read<de>> EnumAccess<de> for Variant<a, R> {
    type Error = Error
    type Variant = Variant<a, R>

    func variantSeed<V: DeserializeSeed<de>>(self, seed: V) -> Result<(V.Value, Variant<a, R>)> {
        match self.de.parseWhitespace()? {
            Some(b'"') => {}
            Some(b'}') => return Err(self.de.peekError(ErrorCode.ExpectedSomeValue))
            Some(_) => return Err(self.de.peekError(ErrorCode.KeyMustBeAString))
            None => return Err(self.de.peekError(ErrorCode.EofWhileParsingObject))
        }
        let name = seed.deserialize(MapKey { de: &mut *self.de })
        let name = self.de.placed(name)?
        self.de.parseObjectColon()?
        Ok((name, self))
    }
}

implement<a, de, R: Read<de>> VariantAccess<de> for Variant<a, R> {
    type Error = Error

    func unitVariant(self) -> Result<()> { Deserialize.deserialize(self.de) }
    func newtypeVariantSeed<T: DeserializeSeed<de>>(self, seed: T) -> Result<T.Value> { seed.deserialize(self.de) }
    func tupleVariant<V: Visitor<de>>(self, len: uint, visitor: V) -> Result<V.Value> {
        let _ = len
        self.de.deserializeSeq(visitor)
    }
    func structVariant<V: Visitor<de>>(self, fields: &static [&static string], visitor: V) -> Result<V.Value> {
        self.de.deserializeStruct("", fields, visitor)
    }
}

/// A variant that's only a name.
struct UnitVariant<a, R> {
    de: &a mut Deserializer<R>
}

implement<a, de, R: Read<de>> EnumAccess<de> for UnitVariant<a, R> {
    type Error = Error
    type Variant = UnitVariant<a, R>

    func variantSeed<V: DeserializeSeed<de>>(self, seed: V) -> Result<(V.Value, UnitVariant<a, R>)> {
        let name = seed.deserialize(&mut *self.de)?
        Ok((name, self))
    }
}

implement<a, de, R: Read<de>> VariantAccess<de> for UnitVariant<a, R> {
    type Error = Error

    func unitVariant(self) -> Result<()> { Ok(()) }
    func newtypeVariantSeed<T: DeserializeSeed<de>>(self, seed: T) -> Result<T.Value> {
        let _ = seed
        Err(DeError.invalidType(Unexpected.UnitVariant, &"newtype variant"))
    }
    func tupleVariant<V: Visitor<de>>(self, len: uint, visitor: V) -> Result<V.Value> {
        let _ = (len, visitor)
        Err(DeError.invalidType(Unexpected.UnitVariant, &"tuple variant"))
    }
    func structVariant<V: Visitor<de>>(self, fields: &static [&static string], visitor: V) -> Result<V.Value> {
        let _ = (fields, visitor)
        Err(DeError.invalidType(Unexpected.UnitVariant, &"struct variant"))
    }
}

/// An object's key. It's always a string in JSON, so numbers and booleans
/// are read from inside the quotes. The opening quote was seen.
struct MapKey<a, R> {
    de: &a mut Deserializer<R>
}

implement<a, de, R: Read<de>> MapKey<a, R> {
    /// Checks that a number follows the quote.
    func beginNumber(&mut self) -> Result<()> {
        self.de.eatChar()
        match self.de.peek()? {
            Some(b'0'..=b'9' | b'-') => Ok(())
            _ => Err(self.de.error(ErrorCode.ExpectedNumericKey))
        }
    }

    /// Takes the quote after a number.
    func endNumber(&mut self) -> Result<()> {
        match self.de.peek()? {
            Some(b'"') => {
                self.de.eatChar()
                Ok(())
            }
            _ => Err(self.de.peekError(ErrorCode.ExpectedDoubleQuote))
        }
    }
}

implement<a, de, R: Read<de>> SerialDeserializer<de> for MapKey<a, R> {
    type Error = Error

    func deserializeAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.de.visitString(visitor) }

    func deserializeBool<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        self.de.eatChar()
        let value = match self.de.peek()? {
            None => return Err(self.de.peekError(ErrorCode.EofWhileParsingValue))
            Some(b't') => {
                self.de.parseIdent(b"true\"")?
                visitor.visitBool(true)
            }
            Some(b'f') => {
                self.de.parseIdent(b"false\"")?
                visitor.visitBool(false)
            }
            Some(_) => {
                self.de.scratch.clear()
                match self.de.read.parseStr(&mut self.de.scratch)? {
                    Reference.Borrowed(s) => Err(DeError.invalidType(Unexpected.Str(s), &visitor))
                    Reference.Copied(s) => Err(DeError.invalidType(Unexpected.Str(s), &visitor))
                }
            }
        }
        self.de.placed(value)
    }

    func deserializeI8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        var this = self
        this.beginNumber()?
        let value = (&mut *this.de).deserializeI8(visitor)?
        this.endNumber()?
        Ok(value)
    }

    func deserializeI16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        var this = self
        this.beginNumber()?
        let value = (&mut *this.de).deserializeI16(visitor)?
        this.endNumber()?
        Ok(value)
    }

    func deserializeI32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        var this = self
        this.beginNumber()?
        let value = (&mut *this.de).deserializeI32(visitor)?
        this.endNumber()?
        Ok(value)
    }

    func deserializeI64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        var this = self
        this.beginNumber()?
        let value = (&mut *this.de).deserializeI64(visitor)?
        this.endNumber()?
        Ok(value)
    }

    func deserializeU8<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        var this = self
        this.beginNumber()?
        let value = (&mut *this.de).deserializeU8(visitor)?
        this.endNumber()?
        Ok(value)
    }

    func deserializeU16<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        var this = self
        this.beginNumber()?
        let value = (&mut *this.de).deserializeU16(visitor)?
        this.endNumber()?
        Ok(value)
    }

    func deserializeU32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        var this = self
        this.beginNumber()?
        let value = (&mut *this.de).deserializeU32(visitor)?
        this.endNumber()?
        Ok(value)
    }

    func deserializeU64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        var this = self
        this.beginNumber()?
        let value = (&mut *this.de).deserializeU64(visitor)?
        this.endNumber()?
        Ok(value)
    }

    func deserializeF32<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        var this = self
        this.beginNumber()?
        let value = (&mut *this.de).deserializeF32(visitor)?
        this.endNumber()?
        Ok(value)
    }

    func deserializeF64<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        var this = self
        this.beginNumber()?
        let value = (&mut *this.de).deserializeF64(visitor)?
        this.endNumber()?
        Ok(value)
    }

    func deserializeI128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        var this = self
        this.beginNumber()?
        let value = (&mut *this.de).deserializeI128(visitor)?
        this.endNumber()?
        Ok(value)
    }

    func deserializeU128<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> {
        var this = self
        this.beginNumber()?
        let value = (&mut *this.de).deserializeU128(visitor)?
        this.endNumber()?
        Ok(value)
    }

    func deserializeChar<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }

    func deserializeStr<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }

    func deserializeString<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }

    func deserializeUnit<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }

    func deserializeSeq<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }

    func deserializeMap<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }

    func deserializeIdentifier<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }

    func deserializeIgnoredAny<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.deserializeAny(visitor) }

    func deserializeBytes<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.de.deserializeBytes(visitor) }

    func deserializeByteBuf<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { self.de.deserializeBytes(visitor) }

    /// A key is never null.
    func deserializeOption<V: Visitor<de>>(self, visitor: V) -> Result<V.Value> { visitor.visitSome(self) }

    func deserializeUnitStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        self.deserializeAny(visitor)
    }

    func deserializeNewtypeStruct<V: Visitor<de>>(self, name: &static string, visitor: V) -> Result<V.Value> {
        let _ = name
        visitor.visitNewtypeStruct(self)
    }

    func deserializeTuple<V: Visitor<de>>(self, len: uint, visitor: V) -> Result<V.Value> {
        let _ = len
        self.deserializeAny(visitor)
    }

    func deserializeTupleStruct<V: Visitor<de>>(self, name: &static string, len: uint, visitor: V) -> Result<V.Value> {
        let _ = (name, len)
        self.deserializeAny(visitor)
    }

    func deserializeStruct<V: Visitor<de>>(self, name: &static string, fields: &static [&static string], visitor: V) -> Result<V.Value> {
        let _ = (name, fields)
        self.deserializeAny(visitor)
    }

    func deserializeEnum<V: Visitor<de>>(self, name: &static string, variants: &static [&static string], visitor: V) -> Result<V.Value> { self.de.deserializeEnum(name, variants, visitor) }
}

/// Reads values of type `T` one after another, from `Deserializer.intoIter`.
///
/// The values can be anything JSON has, separated by whitespace or nothing:
/// `1 2 {"a":3}[4]`. Numbers and the three words need something after them
/// to show where they end. It stops after an error in the JSON itself.
public struct StreamDeserializer<de, R, T> {
    de: Deserializer<R>
    offset: uint
    failed: bool
    output: PhantomData<T>
    lifetime: PhantomData<&de ()>
}

implement<de, R: Read<de>, T: Deserialize<de>> StreamDeserializer<de, R, T> {
    /// Reads values from any of this package's sources.
    public func new(read: R) -> StreamDeserializer<de, R, T> { Deserializer.new(read).intoIter() }

    /// How many bytes of the input the values so far took. After an
    /// end-of-input error, this is where the unfinished value starts, so
    /// that it can be tried again with more.
    public func byteOffset(&self) -> uint { self.offset }

    func checkEndOfValue(&mut self) -> Result<()> {
        match self.de.peek()? {
            None | Some(b' ' | b'\n' | b'\t' | b'\r' | b'"' | b'[' | b']' | b'{' | b'}' | b',' | b':') => Ok(())
            Some(_) => Err(self.de.peekError(ErrorCode.TrailingCharacters))
        }
    }
}

implement<de, R: Read<de>, T: Deserialize<de>> Iterator for StreamDeserializer<de, R, T> {
    type Item = Result<T>

    func next(&mut self) -> Option<Result<T>> {
        if self.failed {
            return None
        }
        let first = match self.de.parseWhitespace() {
            Ok(Some(b)) => b
            Ok(None) => {
                self.offset = self.de.read.byteOffset()
                return None
            }
            Err(e) => {
                self.de.read.setFailed(&mut self.failed)
                return Some(Err(e))
            }
        }
        self.offset = self.de.read.byteOffset()
        match T.deserialize(&mut self.de) {
            Ok(value) => {
                self.offset = self.de.read.byteOffset()
                // These three show where they end.
                if first == b'[' || first == b'"' || first == b'{' {
                    return Some(Ok(value))
                }
                Some(self.checkEndOfValue().map(func(_) { value }))
            }
            Err(e) => {
                self.de.read.setFailed(&mut self.failed)
                Some(Err(e))
            }
        }
    }
}
