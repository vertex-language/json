package value

@cfg(feature = "rawValue")
import { Box } from "boxed"
@cfg(feature = "rawValue")
import "fmt"
@cfg(feature = "rawValue")
import { transmute } from "mem"
@cfg(feature = "rawValue")
@cfg(feature = "rawValue")
import { Str } from "str"
@cfg(feature = "rawValue")
import { Deserialize, Deserializer as SerialDeserializer, Serialize, Serializer as SerialSerializer } from "serial"
@cfg(feature = "rawValue")
import { Error as DeError, MapAccess, Visitor } from "serial/de"
@cfg(feature = "rawValue")
import { SerializeStruct } from "serial/ser"
@cfg(feature = "rawValue")
import { Deserializer, RAW_VALUE_TOKEN } from "json/de"
@cfg(feature = "rawValue")
import { Error } from "json/error"
@cfg(feature = "rawValue")
import { Serializer as JsonSerializer } from "json/ser"

/// A reference to a slice of valid JSON text, kept unparsed (`serde_json::value::RawValue`).
@cfg(feature = "rawValue")
public struct RawValue {
    json: Str
}

@cfg(feature = "rawValue")
implement RawValue {
    /// Parses and validates `json` as a single JSON value, returning a boxed `RawValue`.
    public func fromString(json: String) raises Error -> Box<RawValue> {
        var de = Deserializer.fromStr(json.asStr())
        de.validateSingleValue()?
        RawValue.fromBoxedStrUnchecked(json.intoBoxedStr())
    }

    /// Returns the raw JSON text.
    public func get(&self) -> &string { &self.json }

    /// Copies this `RawValue` into a `Box<RawValue>`.
    public func toOwned(&self) -> Box<RawValue> {
        RawValue.fromBoxedStrUnchecked(self.json.toString().intoBoxedStr())
    }

    func fromBorrowedStrUnchecked<a>(s: &a string) -> &a RawValue {
        unsafe { transmute<&a string, &a RawValue>(s) }
    }

    func fromBoxedStrUnchecked(b: Box<Str>) -> Box<RawValue> {
        unsafe { transmute<Box<Str>, Box<RawValue>>(b) }
    }
}

@cfg(feature = "rawValue")
implement Clone for Box<RawValue> {
    func clone(&self) -> Box<RawValue> { (**self).toOwned() }
}

@cfg(feature = "rawValue")
implement PartialEq for RawValue {
    func eq(&self, other: &RawValue) -> bool { self.get() == other.get() }
}

@cfg(feature = "rawValue")
implement Eq for RawValue {}

@cfg(feature = "rawValue")
implement fmt.Display for RawValue {
    func fmt(&self, f: &mut fmt.Formatter) raises fmt.Error { f.writeStr(self.get())? }
}

@cfg(feature = "rawValue")
implement fmt.Debug for RawValue {
    func fmt(&self, f: &mut fmt.Formatter) raises fmt.Error { write(f, "RawValue({})", self.get())? }
}

@cfg(feature = "rawValue")
implement Serialize for RawValue {
    func serialize<S: SerialSerializer>(&self, serializer: S) raises S.Error -> S.Ok {
        var state = serializer.serializeStruct(RAW_VALUE_TOKEN, 1)?
        state.serializeField(RAW_VALUE_TOKEN, self.get())?
        state.end()?
    }
}

@cfg(feature = "rawValue")
struct BorrowedRawVisitor

@cfg(feature = "rawValue")
implement<de> Visitor<de> for BorrowedRawVisitor {
    type Value = &de RawValue

    func expecting(&self, f: &mut fmt.Formatter) raises fmt.Error {
        f.writeStr("any valid JSON value")?
    }

    func visitMap<A: MapAccess<de>>(self, var map: A) raises A.Error -> &de RawValue {
        let key: Option<String> = map.nextKey()?
        match key {
            Some(k) if k.asStr() == RAW_VALUE_TOKEN => {
                let s: &de string = map.nextValue()?
                RawValue.fromBorrowedStrUnchecked(s)
            }
            _ => raise DeError.custom("invalid raw value")
        }
    }
}

@cfg(feature = "rawValue")
implement<de> Deserialize<de> for &de RawValue {
    func deserialize<D: SerialDeserializer<de>>(deserializer: D) raises D.Error -> &de RawValue {
        deserializer.deserializeStruct(RAW_VALUE_TOKEN, &[RAW_VALUE_TOKEN], BorrowedRawVisitor)?
    }
}

@cfg(feature = "rawValue")
struct BoxedRawVisitor

@cfg(feature = "rawValue")
implement<de> Visitor<de> for BoxedRawVisitor {
    type Value = Box<RawValue>

    func expecting(&self, f: &mut fmt.Formatter) raises fmt.Error {
        f.writeStr("any valid JSON value")?
    }

    func visitMap<A: MapAccess<de>>(self, var map: A) raises A.Error -> Box<RawValue> {
        let key: Option<String> = map.nextKey()?
        match key {
            Some(k) if k.asStr() == RAW_VALUE_TOKEN => {
                let s: String = map.nextValue()?
                RawValue.fromBoxedStrUnchecked(s.intoBoxedStr())
            }
            _ => raise DeError.custom("invalid raw value")
        }
    }
}

@cfg(feature = "rawValue")
implement<de> Deserialize<de> for Box<RawValue> {
    func deserialize<D: SerialDeserializer<de>>(deserializer: D) raises D.Error -> Box<RawValue> {
        deserializer.deserializeStruct(RAW_VALUE_TOKEN, &[RAW_VALUE_TOKEN], BoxedRawVisitor)?
    }
}

/// Serializes `value` directly into a `Box<RawValue>`.
@cfg(feature = "rawValue")
public func toRawValue<T: ?Sized + Serialize>(value: &T) raises Error -> Box<RawValue> {
    var out: Vec<uint8> = Vec.withCapacity(128)
    var ser = JsonSerializer.new(&mut out)
    value.serialize(&mut ser)?
    let text = unsafe { String.fromUtf8Unchecked(out) }
    RawValue.fromBoxedStrUnchecked(text.intoBoxedStr())
}
