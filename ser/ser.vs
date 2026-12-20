/// Writing JSON: the `Serializer`, and the `Formatter`s that lay it out.
package ser

import "fmt"
import "io"
import { Impossible, SerializeMap, SerializeSeq, SerializeStruct, SerializeStructVariant, SerializeTuple, SerializeTupleStruct, SerializeTupleVariant } from "serial/ser"
import { Serialize, Serializer as SerialSerializer } from "serial"
import { Error, ErrorCode } from "json/error"

/// Writes values as JSON to `writer`, laid out by `formatter`.
///
/// `json.toString` and its relatives cover most uses. Make one of these for
/// another layout:
///
/// ```vertex
/// var out: Vec<uint8> = Vec.new()
/// var serializer = Serializer.withFormatter(&mut out, PrettyFormatter.withIndent(b"    "))
/// value.serialize(&mut serializer)?
/// ```
public struct Serializer<W, F = CompactFormatter> {
    writer: W
    formatter: F
}

implement<W: io.BlockingWriter> Serializer<W, CompactFormatter> {
    /// Writes JSON with no spaces.
    public func new(writer: W) -> Serializer<W, CompactFormatter> { Serializer { writer, formatter: CompactFormatter } }
}

implement<W: io.BlockingWriter> Serializer<W, PrettyFormatter<static>> {
    /// Writes JSON for people to read, indented by two spaces.
    public func pretty(writer: W) -> Serializer<W, PrettyFormatter<static>> { Serializer { writer, formatter: PrettyFormatter.new() } }
}

implement<W: io.BlockingWriter, F: Formatter> Serializer<W, F> {
    /// Writes JSON laid out by `formatter`.
    public func withFormatter(writer: W, formatter: F) -> Serializer<W, F> { Serializer { writer, formatter } }

    /// Gives the writer back.
    public func intoInner(self) -> W { self.writer }

    /// Writes `{"Variant":`, how an enum's variant with data starts.
    func beginVariant(&mut self, variant: &string) raises Error {
        self.formatter.beginObject(&mut self.writer).mapErr(Error.io)?
        self.formatter.beginObjectKey(&mut self.writer, true).mapErr(Error.io)?
        writeEscapedStr(&mut self.writer, &mut self.formatter, variant).mapErr(Error.io)?
        self.formatter.endObjectKey(&mut self.writer).mapErr(Error.io)?
        self.formatter.beginObjectValue(&mut self.writer).mapErr(Error.io)?
    }

    /// Writes the `}` that `beginVariant` needs.
    func endVariant(&mut self) raises Error {
        self.formatter.endObjectValue(&mut self.writer).mapErr(Error.io)?
        self.formatter.endObject(&mut self.writer).mapErr(Error.io)?
    }
}

implement<a, W: io.BlockingWriter, F: Formatter> SerialSerializer for &a mut Serializer<W, F> {
    type Ok = ()
    type Error = Error
    type SerializeSeq = Compound<a, W, F>
    type SerializeTuple = Compound<a, W, F>
    type SerializeTupleStruct = Compound<a, W, F>
    type SerializeTupleVariant = Compound<a, W, F>
    type SerializeMap = Compound<a, W, F>
    type SerializeStruct = Compound<a, W, F>
    type SerializeStructVariant = Compound<a, W, F>

    @inline
    func serializeBool(self, v: bool) raises Error { self.formatter.writeBool(&mut self.writer, v).mapErr(Error.io)? }

    @inline
    func serializeI8(self, v: int8) raises Error { self.formatter.writeI8(&mut self.writer, v).mapErr(Error.io)? }

    @inline
    func serializeI16(self, v: int16) raises Error { self.formatter.writeI16(&mut self.writer, v).mapErr(Error.io)? }

    @inline
    func serializeI32(self, v: int32) raises Error { self.formatter.writeI32(&mut self.writer, v).mapErr(Error.io)? }

    @inline
    func serializeI64(self, v: int64) raises Error { self.formatter.writeI64(&mut self.writer, v).mapErr(Error.io)? }

    @inline
    func serializeU8(self, v: uint8) raises Error { self.formatter.writeU8(&mut self.writer, v).mapErr(Error.io)? }

    @inline
    func serializeU16(self, v: uint16) raises Error { self.formatter.writeU16(&mut self.writer, v).mapErr(Error.io)? }

    @inline
    func serializeU32(self, v: uint32) raises Error { self.formatter.writeU32(&mut self.writer, v).mapErr(Error.io)? }

    @inline
    func serializeU64(self, v: uint64) raises Error { self.formatter.writeU64(&mut self.writer, v).mapErr(Error.io)? }

    @inline
    func serializeI128(self, v: int128) raises Error { self.formatter.writeI128(&mut self.writer, v).mapErr(Error.io)? }

    @inline
    func serializeU128(self, v: uint128) raises Error { self.formatter.writeU128(&mut self.writer, v).mapErr(Error.io)? }

    /// JSON has no infinity or NaN, so they become `null`.
    func serializeF32(self, v: float32) raises Error {
        if v.isFinite() {
            self.formatter.writeF32(&mut self.writer, v).mapErr(Error.io)?
        } else {
            self.serializeUnit()?
        }
    }

    /// JSON has no infinity or NaN, so they become `null`.
    func serializeF64(self, v: float64) raises Error {
        if v.isFinite() {
            self.formatter.writeF64(&mut self.writer, v).mapErr(Error.io)?
        } else {
            self.serializeUnit()?
        }
    }

    func serializeChar(self, v: char) raises Error {
        var buf: [uint8; 4] = [0; 4]
        self.serializeStr(v.encodeUtf8(&mut buf))?
    }

    @inline
    func serializeStr(self, v: &string) raises Error {
        writeEscapedStr(&mut self.writer, &mut self.formatter, v).mapErr(Error.io)?
    }

    func serializeBytes(self, v: &[uint8]) raises Error {
        self.formatter.writeByteArray(&mut self.writer, v).mapErr(Error.io)?
    }

    func serializeNone(self) raises Error { self.serializeUnit()? }
    func serializeSome<T: ?Sized + Serialize>(self, value: &T) raises Error { value.serialize(self)? }
    func serializeUnit(self) raises Error { self.formatter.writeNull(&mut self.writer).mapErr(Error.io)? }
    func serializeUnitStruct(self, name: &static string) raises Error {
        let _ = name
        self.serializeUnit()?
    }
    func serializeUnitVariant(self, name: &static string, variantIndex: uint32, variant: &static string) raises Error {
        let _ = (name, variantIndex)
        self.serializeStr(variant)?
    }
    func serializeNewtypeStruct<T: ?Sized + Serialize>(self, name: &static string, value: &T) raises Error {
        let _ = name
        value.serialize(self)?
    }
    func serializeNewtypeVariant<T: ?Sized + Serialize>(self, name: &static string, variantIndex: uint32, variant: &static string, value: &T) raises Error {
        let _ = (name, variantIndex)
        self.beginVariant(variant)?
        value.serialize(&mut *self)?
        self.endVariant()?
    }

    func serializeSeq(self, len: Option<uint>) raises Error -> Compound<a, W, F> {
        self.formatter.beginArray(&mut self.writer).mapErr(Error.io)?
        if len == Some(0) {
            self.formatter.endArray(&mut self.writer).mapErr(Error.io)?
            return Compound { ser: self, state: State.Empty }
        }
        Compound { ser: self, state: State.First }
    }
    func serializeTuple(self, len: uint) raises Error -> Compound<a, W, F> { self.serializeSeq(Some(len))? }
    func serializeTupleStruct(self, name: &static string, len: uint) raises Error -> Compound<a, W, F> {
        let _ = name
        self.serializeSeq(Some(len))?
    }
    func serializeTupleVariant(self, name: &static string, variantIndex: uint32, variant: &static string, len: uint) raises Error -> Compound<a, W, F> {
        let _ = (name, variantIndex)
        self.beginVariant(variant)?
        self.serializeSeq(Some(len))?
    }
    func serializeMap(self, len: Option<uint>) raises Error -> Compound<a, W, F> {
        self.formatter.beginObject(&mut self.writer).mapErr(Error.io)?
        if len == Some(0) {
            self.formatter.endObject(&mut self.writer).mapErr(Error.io)?
            return Compound { ser: self, state: State.Empty }
        }
        Compound { ser: self, state: State.First }
    }
    func serializeStruct(self, name: &static string, len: uint) raises Error -> Compound<a, W, F> {
        @cfg(feature = "rawValue")
        if name == "$serde_json::private::RawValue" {
            return Compound { ser: self, state: State.Raw }
        }
        @cfg(feature = "arbitraryPrecision")
        if name == "$serde_json::private::Number" {
            return Compound { ser: self, state: State.Raw }
        }
        let _ = name
        self.serializeMap(Some(len))?
    }
    func serializeStructVariant(self, name: &static string, variantIndex: uint32, variant: &static string, len: uint) raises Error -> Compound<a, W, F> {
        let _ = (name, variantIndex)
        self.beginVariant(variant)?
        self.serializeMap(Some(len))?
    }

    /// Writes the text a piece at a time, so it's never all in memory.
    func collectStr<T: ?Sized + fmt.Display>(self, value: &T) raises Error {
        self.formatter.beginString(&mut self.writer).mapErr(Error.io)?
        var pieces = StringPieces { writer: &mut self.writer, formatter: &mut self.formatter, error: None }
        if write(&mut pieces, "{value}").isErr() {
            raise Error.io(pieces.error.expect("a Display implementation returned an error unexpectedly"))
        }
        self.formatter.endString(&mut self.writer).mapErr(Error.io)?
    }
}

/// Escapes what's formatted into it. `fmt.Error` carries nothing, so the
/// real error is kept here.
struct StringPieces<a, W, F> {
    writer: &a mut W
    formatter: &a mut F
    error: Option<io.Error>
}

implement<a, W: io.BlockingWriter, F: Formatter> fmt.Write for StringPieces<a, W, F> {
    func writeStr(&mut self, s: &string) raises fmt.Error {
        try { writeEscapedContents(self.writer, self.formatter, s)? } except e {
            self.error = Some(e)
            raise fmt.Error
        }
    }
}

@derive(Clone, Copy, PartialEq)
enum State {
    /// Known to be empty from the start, and already closed.
    Empty
    /// Nothing written yet.
    First
    Rest
    /// Writing raw JSON text directly (`rawValue` or `arbitraryPrecision`).
    Raw
}

/// An array or object being written.
public struct Compound<a, W, F> {
    ser: &a mut Serializer<W, F>
    state: State
}

implement<a, W: io.BlockingWriter, F: Formatter> Compound<a, W, F> {
    /// Whether the next part is the first one.
    func isFirst(&mut self) -> bool {
        let first = self.state == State.First
        self.state = State.Rest
        first
    }

    func element<T: ?Sized + Serialize>(&mut self, value: &T) raises Error {
        let first = self.isFirst()
        self.ser.formatter.beginArrayValue(&mut self.ser.writer, first).mapErr(Error.io)?
        value.serialize(&mut *self.ser)?
        self.ser.formatter.endArrayValue(&mut self.ser.writer).mapErr(Error.io)?
    }

    func key<T: ?Sized + Serialize>(&mut self, key: &T) raises Error {
        let first = self.isFirst()
        self.ser.formatter.beginObjectKey(&mut self.ser.writer, first).mapErr(Error.io)?
        key.serialize(MapKeySerializer { ser: &mut *self.ser })?
        self.ser.formatter.endObjectKey(&mut self.ser.writer).mapErr(Error.io)?
    }

    func value<T: ?Sized + Serialize>(&mut self, value: &T) raises Error {
        self.ser.formatter.beginObjectValue(&mut self.ser.writer).mapErr(Error.io)?
        value.serialize(&mut *self.ser)?
        self.ser.formatter.endObjectValue(&mut self.ser.writer).mapErr(Error.io)?
    }

    func field<T: ?Sized + Serialize>(&mut self, key: &static string, value: &T) raises Error {
        self.key(key)?
        self.value(value)?
    }

    func endArray(&mut self) raises Error {
        if self.state == State.Empty {
            return
        }
        self.ser.formatter.endArray(&mut self.ser.writer).mapErr(Error.io)?
    }

    func endObject(&mut self) raises Error {
        if self.state == State.Empty || self.state == State.Raw {
            return
        }
        self.ser.formatter.endObject(&mut self.ser.writer).mapErr(Error.io)?
    }
}

implement<a, W: io.BlockingWriter, F: Formatter> SerializeSeq for Compound<a, W, F> {
    type Ok = ()
    type Error = Error
    func serializeElement<T: ?Sized + Serialize>(&mut self, value: &T) raises Error { self.element(value)? }
    func end(self) raises Error {
        var this = self
        this.endArray()?
    }
}

implement<a, W: io.BlockingWriter, F: Formatter> SerializeTuple for Compound<a, W, F> {
    type Ok = ()
    type Error = Error
    func serializeElement<T: ?Sized + Serialize>(&mut self, value: &T) raises Error { self.element(value)? }
    func end(self) raises Error {
        var this = self
        this.endArray()?
    }
}

implement<a, W: io.BlockingWriter, F: Formatter> SerializeTupleStruct for Compound<a, W, F> {
    type Ok = ()
    type Error = Error
    func serializeField<T: ?Sized + Serialize>(&mut self, value: &T) raises Error { self.element(value)? }
    func end(self) raises Error {
        var this = self
        this.endArray()?
    }
}

implement<a, W: io.BlockingWriter, F: Formatter> SerializeTupleVariant for Compound<a, W, F> {
    type Ok = ()
    type Error = Error
    func serializeField<T: ?Sized + Serialize>(&mut self, value: &T) raises Error { self.element(value)? }
    func end(self) raises Error {
        var this = self
        this.endArray()?
        this.ser.endVariant()?
    }
}

implement<a, W: io.BlockingWriter, F: Formatter> SerializeMap for Compound<a, W, F> {
    type Ok = ()
    type Error = Error
    func serializeKey<T: ?Sized + Serialize>(&mut self, key: &T) raises Error { self.key(key)? }
    func serializeValue<T: ?Sized + Serialize>(&mut self, value: &T) raises Error { self.value(value)? }
    func end(self) raises Error {
        var this = self
        this.endObject()?
    }
}

implement<a, W: io.BlockingWriter, F: Formatter> SerializeStruct for Compound<a, W, F> {
    type Ok = ()
    type Error = Error
    func serializeField<T: ?Sized + Serialize>(&mut self, key: &static string, value: &T) raises Error {
        if self.state == State.Raw {
            let _ = key
            return value.serialize(RawJsonSerializer { writer: &mut self.ser.writer })?
        }
        self.field(key, value)?
    }
    func end(self) raises Error {
        var this = self
        this.endObject()?
    }
}

/// Writes a string directly into the JSON output without quoting or escaping,
/// for `RawValue` and `arbitraryPrecision` numbers.
struct RawJsonSerializer<a, W> {
    writer: &a mut W
}

implement<a, W: io.BlockingWriter> SerialSerializer for RawJsonSerializer<a, W> {
    type Ok = ()
    type Error = Error
    type SerializeSeq = Impossible<(), Error>
    type SerializeTuple = Impossible<(), Error>
    type SerializeTupleStruct = Impossible<(), Error>
    type SerializeTupleVariant = Impossible<(), Error>
    type SerializeMap = Impossible<(), Error>
    type SerializeStruct = Impossible<(), Error>
    type SerializeStructVariant = Impossible<(), Error>

    func serializeStr(self, v: &string) raises Error {
        self.writer.writeAllBlocking(v.asBytes()).mapErr(Error.io)?
    }

    func serializeBool(self, _: bool) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeI8(self, _: int8) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeI16(self, _: int16) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeI32(self, _: int32) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeI64(self, _: int64) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeU8(self, _: uint8) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeU16(self, _: uint16) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeU32(self, _: uint32) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeU64(self, _: uint64) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeF32(self, _: float32) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeF64(self, _: float64) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeChar(self, _: char) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeBytes(self, _: &[uint8]) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeNone(self) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeSome<T: ?Sized + Serialize>(self, _: &T) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeUnit(self) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeUnitStruct(self, _: &static string) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeUnitVariant(self, _: &static string, _: uint32, _: &static string) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeNewtypeStruct<T: ?Sized + Serialize>(self, _: &static string, _: &T) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeNewtypeVariant<T: ?Sized + Serialize>(self, _: &static string, _: uint32, _: &static string, _: &T) raises Error { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeSeq(self, _: Option<uint>) raises Error -> Impossible<(), Error> { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeTuple(self, _: uint) raises Error -> Impossible<(), Error> { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeTupleStruct(self, _: &static string, _: uint) raises Error -> Impossible<(), Error> { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeTupleVariant(self, _: &static string, _: uint32, _: &static string, _: uint) raises Error -> Impossible<(), Error> { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeMap(self, _: Option<uint>) raises Error -> Impossible<(), Error> { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeStruct(self, _: &static string, _: uint) raises Error -> Impossible<(), Error> { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
    func serializeStructVariant(self, _: &static string, _: uint32, _: &static string, _: uint) raises Error -> Impossible<(), Error> { raise Error.syntax(ErrorCode.ExpectedSomeValue, 0, 0) }
}

implement<a, W: io.BlockingWriter, F: Formatter> SerializeStructVariant for Compound<a, W, F> {
    type Ok = ()
    type Error = Error
    func serializeField<T: ?Sized + Serialize>(&mut self, key: &static string, value: &T) raises Error { self.field(key, value)? }
    func end(self) raises Error {
        var this = self
        this.endObject()?
        this.ser.endVariant()?
    }
}

internal func keyMustBeAString() -> Error { Error.syntax(ErrorCode.KeyMustBeAString, 0, 0) }
internal func floatKeyMustBeFinite() -> Error { Error.syntax(ErrorCode.FloatKeyMustBeFinite, 0, 0) }

/// Writes the keys of an object, which must be strings. Numbers and booleans
/// are put in quotes; anything else fails.
struct MapKeySerializer<a, W, F> {
    ser: &a mut Serializer<W, F>
}

implement<a, W: io.BlockingWriter, F: Formatter> SerialSerializer for MapKeySerializer<a, W, F> {
    type Ok = ()
    type Error = Error
    type SerializeSeq = Impossible<(), Error>
    type SerializeTuple = Impossible<(), Error>
    type SerializeTupleStruct = Impossible<(), Error>
    type SerializeTupleVariant = Impossible<(), Error>
    type SerializeMap = Impossible<(), Error>
    type SerializeStruct = Impossible<(), Error>
    type SerializeStructVariant = Impossible<(), Error>

    func serializeBool(self, v: bool) raises Error {
        self.ser.formatter.beginString(&mut self.ser.writer).mapErr(Error.io)?
        self.ser.formatter.writeBool(&mut self.ser.writer, v).mapErr(Error.io)?
        self.ser.formatter.endString(&mut self.ser.writer).mapErr(Error.io)?
    }
    func serializeI8(self, v: int8) raises Error {
        self.ser.formatter.beginString(&mut self.ser.writer).mapErr(Error.io)?
        self.ser.formatter.writeI8(&mut self.ser.writer, v).mapErr(Error.io)?
        self.ser.formatter.endString(&mut self.ser.writer).mapErr(Error.io)?
    }
    func serializeI16(self, v: int16) raises Error {
        self.ser.formatter.beginString(&mut self.ser.writer).mapErr(Error.io)?
        self.ser.formatter.writeI16(&mut self.ser.writer, v).mapErr(Error.io)?
        self.ser.formatter.endString(&mut self.ser.writer).mapErr(Error.io)?
    }
    func serializeI32(self, v: int32) raises Error {
        self.ser.formatter.beginString(&mut self.ser.writer).mapErr(Error.io)?
        self.ser.formatter.writeI32(&mut self.ser.writer, v).mapErr(Error.io)?
        self.ser.formatter.endString(&mut self.ser.writer).mapErr(Error.io)?
    }
    func serializeI64(self, v: int64) raises Error {
        self.ser.formatter.beginString(&mut self.ser.writer).mapErr(Error.io)?
        self.ser.formatter.writeI64(&mut self.ser.writer, v).mapErr(Error.io)?
        self.ser.formatter.endString(&mut self.ser.writer).mapErr(Error.io)?
    }
    func serializeU8(self, v: uint8) raises Error {
        self.ser.formatter.beginString(&mut self.ser.writer).mapErr(Error.io)?
        self.ser.formatter.writeU8(&mut self.ser.writer, v).mapErr(Error.io)?
        self.ser.formatter.endString(&mut self.ser.writer).mapErr(Error.io)?
    }
    func serializeU16(self, v: uint16) raises Error {
        self.ser.formatter.beginString(&mut self.ser.writer).mapErr(Error.io)?
        self.ser.formatter.writeU16(&mut self.ser.writer, v).mapErr(Error.io)?
        self.ser.formatter.endString(&mut self.ser.writer).mapErr(Error.io)?
    }
    func serializeU32(self, v: uint32) raises Error {
        self.ser.formatter.beginString(&mut self.ser.writer).mapErr(Error.io)?
        self.ser.formatter.writeU32(&mut self.ser.writer, v).mapErr(Error.io)?
        self.ser.formatter.endString(&mut self.ser.writer).mapErr(Error.io)?
    }
    func serializeU64(self, v: uint64) raises Error {
        self.ser.formatter.beginString(&mut self.ser.writer).mapErr(Error.io)?
        self.ser.formatter.writeU64(&mut self.ser.writer, v).mapErr(Error.io)?
        self.ser.formatter.endString(&mut self.ser.writer).mapErr(Error.io)?
    }
    func serializeI128(self, v: int128) raises Error {
        self.ser.formatter.beginString(&mut self.ser.writer).mapErr(Error.io)?
        self.ser.formatter.writeI128(&mut self.ser.writer, v).mapErr(Error.io)?
        self.ser.formatter.endString(&mut self.ser.writer).mapErr(Error.io)?
    }
    func serializeU128(self, v: uint128) raises Error {
        self.ser.formatter.beginString(&mut self.ser.writer).mapErr(Error.io)?
        self.ser.formatter.writeU128(&mut self.ser.writer, v).mapErr(Error.io)?
        self.ser.formatter.endString(&mut self.ser.writer).mapErr(Error.io)?
    }
    func serializeF32(self, v: float32) raises Error {
        if !v.isFinite() {
            raise floatKeyMustBeFinite()
        }
        self.ser.formatter.beginString(&mut self.ser.writer).mapErr(Error.io)?
        self.ser.formatter.writeF32(&mut self.ser.writer, v).mapErr(Error.io)?
        self.ser.formatter.endString(&mut self.ser.writer).mapErr(Error.io)?
    }
    func serializeF64(self, v: float64) raises Error {
        if !v.isFinite() {
            raise floatKeyMustBeFinite()
        }
        self.ser.formatter.beginString(&mut self.ser.writer).mapErr(Error.io)?
        self.ser.formatter.writeF64(&mut self.ser.writer, v).mapErr(Error.io)?
        self.ser.formatter.endString(&mut self.ser.writer).mapErr(Error.io)?
    }
    func serializeChar(self, v: char) raises Error { self.ser.serializeChar(v)? }
    func serializeStr(self, v: &string) raises Error { self.ser.serializeStr(v)? }
    func serializeUnitVariant(self, name: &static string, variantIndex: uint32, variant: &static string) raises Error {
        let _ = (name, variantIndex)
        self.ser.serializeStr(variant)?
    }
    func serializeNewtypeStruct<T: ?Sized + Serialize>(self, name: &static string, value: &T) raises Error {
        let _ = name
        value.serialize(self)?
    }
    func collectStr<T: ?Sized + fmt.Display>(self, value: &T) raises Error { self.ser.collectStr(value)? }
    func serializeBytes(self, v: &[uint8]) raises Error {
        let _ = v
        raise keyMustBeAString()
    }
    func serializeNone(self) raises Error { raise keyMustBeAString() }
    func serializeSome<T: ?Sized + Serialize>(self, value: &T) raises Error { value.serialize(self)? }
    func serializeUnit(self) raises Error { raise keyMustBeAString() }
    func serializeUnitStruct(self, name: &static string) raises Error {
        let _ = name
        raise keyMustBeAString()
    }
    func serializeNewtypeVariant<T: ?Sized + Serialize>(self, name: &static string, variantIndex: uint32, variant: &static string, value: &T) raises Error {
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
