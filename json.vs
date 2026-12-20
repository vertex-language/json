/// JSON, read and written through `serial`'s traits.
///
/// ```vertex
/// import { fromStr, toString, Value } from "json"
///
/// let numbers: Vec<int32> = fromStr("[1, 2, 3]")?
/// let text = toString(&numbers)?
/// let anything: Value = fromStr("{\"a\": [true, null]}")?
/// ```
package json

import "io"
@cfg(feature = "rawValue")
import { Box } from "boxed"
import { Deserialize, DeserializeOwned, Serialize } from "serial"
import "json/de"
import "json/error"
import "json/map"
import "json/ser"
import "json/value"

/// Any error from reading or writing JSON.
public type Error = error.Error
/// A result whose error is a JSON `Error`.
public type Result<T> = error.Result<T>
/// Any JSON value.
public type Value = value.Value
/// A JSON number.
public type Number = value.Number
/// A JSON object.
public type Map<K, V> = map.Map<K, V>
/// Reads values from JSON.
public type Deserializer<R> = de.Deserializer<R>
/// Reads many values in a row, from `Deserializer.intoIter`.
public type StreamDeserializer<a, R, T> = de.StreamDeserializer<a, R, T>
/// Writes values as JSON.
public type Serializer<W, F> = ser.Serializer<W, F>
/// A slice of unparsed JSON text (`features rawValue`).
@cfg(feature = "rawValue")
public type RawValue = value.RawValue

/// Serializes `value` directly into a `Box<RawValue>` (`features rawValue`).
@cfg(feature = "rawValue")
public func toRawValue<T: ?Sized + Serialize>(v: &T) raises Error -> Box<RawValue> { value.toRawValue(v)? }

/// Reads one `T` and checks that nothing follows it.
func fromRead<a, R: de.Read<a>, T: Deserialize<a>>(read: R) raises Error -> T {
    var deserializer = de.Deserializer.new(read)
    let value = T.deserialize(&mut deserializer)?
    deserializer.end()?
    value
}

/// Reads a `T` from JSON in a string.
public func fromStr<a, T: Deserialize<a>>(s: &a string) raises Error -> T { fromRead(de.StrRead.new(s))? }

/// Reads a `T` from JSON in bytes.
public func fromSlice<a, T: Deserialize<a>>(bytes: &a [uint8]) raises Error -> T { fromRead(de.SliceRead.new(bytes))? }

/// Reads a `T` from a reader, which must end after it. For a connection
/// that stays open, use a `Deserializer`.
///
/// It reads a byte at a time, so give it a `BufReader`. For a file, reading
/// all of it and using `fromSlice` is usually faster.
public func fromReader<R: io.BlockingReader, T: DeserializeOwned>(reader: R) raises Error -> T { fromRead(de.IoRead.new(reader))? }

/// Turns a `Value` into a `T`.
public func fromValue<T: DeserializeOwned>(value: Value) raises Error -> T { T.deserialize(value)? }

/// Turns anything into a `Value`.
public func toValue<T: Serialize>(from: T) raises Error -> Value { from.serialize(value.Serializer)? }

/// Writes `value` to `writer` as JSON with no spaces.
public func toWriter<W: io.BlockingWriter, T: ?Sized + Serialize>(writer: W, value: &T) raises Error {
    var serializer = ser.Serializer.new(writer)
    value.serialize(&mut serializer)?
}

/// Writes `value` to `writer` as indented JSON.
public func toWriterPretty<W: io.BlockingWriter, T: ?Sized + Serialize>(writer: W, value: &T) raises Error {
    var serializer = ser.Serializer.pretty(writer)
    value.serialize(&mut serializer)?
}

/// `value` as JSON bytes with no spaces.
public func toVec<T: ?Sized + Serialize>(value: &T) raises Error -> Vec<uint8> {
    var out: Vec<uint8> = Vec.withCapacity(128)
    toWriter(&mut out, value)?
    out
}

/// `value` as indented JSON bytes.
public func toVecPretty<T: ?Sized + Serialize>(value: &T) raises Error -> Vec<uint8> {
    var out: Vec<uint8> = Vec.withCapacity(128)
    toWriterPretty(&mut out, value)?
    out
}

/// `value` as JSON with no spaces.
public func toString<T: ?Sized + Serialize>(value: &T) raises Error -> string {
    // Safety: the serializer only writes UTF-8.
    unsafe { string.fromUtf8Unchecked(toVec(value)?) }
}

/// `value` as indented JSON.
public func toStringPretty<T: ?Sized + Serialize>(value: &T) raises Error -> string {
    // Safety: the serializer only writes UTF-8.
    unsafe { string.fromUtf8Unchecked(toVecPretty(value)?) }
}
