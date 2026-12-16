/// `Value`, which holds any JSON, for when there's no type for it.
package value

import "fmt"
import { Hash, Hasher } from "hash"
import { replace } from "mem"
import { fromUtf8Unchecked } from "str"
import { PrettyFormatter, Serializer as TextSerializer } from "json/ser"
import { Map } from "json/map"
import { Serialize } from "serial"
import "io"

/// Any JSON value.
///
/// ```vertex
/// let value: Value = fromStr("{\"name\": \"Ada\", \"tags\": [1, 2]}")?
/// value["name"]             // "Ada"
/// value["tags"][0].asI64()  // Some(1)
/// value["nothing"]["here"]  // null
/// ```
@derive(Clone, PartialEq, Eq, Hash)
public enum Value {
    Null
    Bool(bool)
    Number(Number)
    String(string)
    Array(Vec<Value>)
    Object(Map<string, Value>)
}

/// An array's index, as `pointer` writes it: no sign and no leading zeros.
func parseIndex(s: &string) -> Option<uint> {
    if s.startsWith("+") || (s.startsWith("0") && s.len() != 1) {
        return None
    }
    s.parse<uint>().ok()
}

implement Value {
    /// The value at an array's index or an object's key, if it's there.
    public func get<a, I: Index>(&a self, index: I) -> Option<&a Value> { index.indexInto(self) }

    /// The value at an array's index or an object's key, to change.
    public func getMut<a, I: Index>(&a mut self, index: I) -> Option<&a mut Value> { index.indexIntoMut(self) }

    public func isObject(&self) -> bool { self.asObject().isSome() }

    public func asObject<a>(&a self) -> Option<&a Map<string, Value>> {
        match self {
            Value.Object(map) => Some(map)
            _ => None
        }
    }

    public func asObjectMut<a>(&a mut self) -> Option<&a mut Map<string, Value>> {
        match self {
            Value.Object(map) => Some(map)
            _ => None
        }
    }

    public func isArray(&self) -> bool { self.asArray().isSome() }

    public func asArray<a>(&a self) -> Option<&a Vec<Value>> {
        match self {
            Value.Array(items) => Some(items)
            _ => None
        }
    }

    public func asArrayMut<a>(&a mut self) -> Option<&a mut Vec<Value>> {
        match self {
            Value.Array(items) => Some(items)
            _ => None
        }
    }

    public func isString(&self) -> bool { self.asStr().isSome() }

    public func asStr<a>(&a self) -> Option<&a string> {
        match self {
            Value.String(s) => Some(s.asStr())
            _ => None
        }
    }

    public func isNumber(&self) -> bool { self.asNumber().isSome() }

    public func asNumber<a>(&a self) -> Option<&a Number> {
        match self {
            Value.Number(n) => Some(n)
            _ => None
        }
    }

    /// Whether it's an integer that fits `int64`.
    public func isI64(&self) -> bool { self.asI64().isSome() }

    /// Whether it's an integer that fits `uint64`.
    public func isU64(&self) -> bool { self.asU64().isSome() }

    /// Whether it's a float: `1.0` is, `1` isn't.
    public func isF64(&self) -> bool { self.asNumber().mapOr(false, func(n) { n.isF64() }) }

    public func asI64(&self) -> Option<int64> { self.asNumber().andThen(func(n) { n.asI64() }) }
    public func asU64(&self) -> Option<uint64> { self.asNumber().andThen(func(n) { n.asU64() }) }

    /// The number as a float. Big integers are rounded.
    public func asF64(&self) -> Option<float64> { self.asNumber().andThen(func(n) { n.asF64() }) }

    func asF32(&self) -> Option<float32> { self.asNumber().andThen(func(n) { n.asF32() }) }

    public func isBoolean(&self) -> bool { self.asBool().isSome() }

    public func asBool(&self) -> Option<bool> {
        match self {
            Value.Bool(b) => Some(*b)
            _ => None
        }
    }

    public func isNull(&self) -> bool { self.asNull().isSome() }

    public func asNull(&self) -> Option<()> {
        match self {
            Value.Null => Some(())
            _ => None
        }
    }

    /// The value that a JSON Pointer (RFC 6901) names: `/a/0` is `["a"][0]`.
    /// `~1` stands for `/` in a key, and `~0` for `~`.
    public func pointer<a>(&a self, pointer: &string) -> Option<&a Value> {
        if pointer.isEmpty() {
            return Some(self)
        }
        if !pointer.startsWith("/") {
            return None
        }
        var target = self
        for part in pointer.split("/").skip(1) {
            let token = part.replace("~1", "/").replace("~0", "~")
            target = match target {
                Value.Object(map) => map.get(&token)?
                Value.Array(items) => items.get(parseIndex(&token)?)?
                _ => return None
            }
        }
        Some(target)
    }

    /// The value that a JSON Pointer names, to change.
    public func pointerMut<a>(&a mut self, pointer: &string) -> Option<&a mut Value> {
        if pointer.isEmpty() {
            return Some(self)
        }
        if !pointer.startsWith("/") {
            return None
        }
        var target = self
        for part in pointer.split("/").skip(1) {
            let token = part.replace("~1", "/").replace("~0", "~")
            target = match target {
                Value.Object(map) => map.getMut(&token)?
                Value.Array(items) => items.getMut(parseIndex(&token)?)?
                _ => return None
            }
        }
        Some(target)
    }

    /// Takes the value, and leaves `null`.
    public func take(&mut self) -> Value { replace(self, Value.Null) }

    /// Sorts the keys of every object in the value, as they are already.
    public func sortAllObjects(&mut self) {
        match self {
            Value.Object(map) => {
                map.sortKeys()
                for value in map.valuesMut() {
                    value.sortAllObjects()
                }
            }
            Value.Array(items) => {
                for value in items.iterMut() {
                    value.sortAllObjects()
                }
            }
            _ => {}
        }
    }
}

implement Default for Value {
    func default() -> Value { Value.Null }
}

implement fmt.Debug for Value {
    func fmt(&self, f: &mut fmt.Formatter) -> fmt.Result {
        match self {
            Value.Null => f.writeStr("Null")
            Value.Bool(b) => write(f, "Bool({b})")
            Value.Number(n) => fmt.Debug.fmt(n, f)
            Value.String(s) => write(f, "String({s:?})")
            Value.Array(items) => {
                f.writeStr("Array ")?
                fmt.Debug.fmt(items, f)
            }
            Value.Object(map) => {
                f.writeStr("Object ")?
                fmt.Debug.fmt(map, f)
            }
        }
    }
}

/// The JSON text: on one line for `{}`, indented for `{:#}`.
implement fmt.Display for Value {
    func fmt(&self, f: &mut fmt.Formatter) -> fmt.Result {
        let pretty = f.alternate()
        var out = TextWriter { f: f }
        let result = if pretty {
            var serializer = TextSerializer.withFormatter(&mut out, PrettyFormatter.new())
            self.serialize(&mut serializer)
        } else {
            var serializer = TextSerializer.new(&mut out)
            self.serialize(&mut serializer)
        }
        result.mapErr(func(_) { fmt.Error })
    }
}

/// Writes bytes, which are all parts of strings, to a formatter.
struct TextWriter<a, b> {
    f: &a mut fmt.Formatter<b>
}

implement<a, b> io.BlockingWriter for TextWriter<a, b> {
    func writeBlocking(&mut self, buf: &[uint8]) -> io.Result<uint> {
        // Safety: the serializer only ever writes whole strings.
        let s = unsafe { fromUtf8Unchecked(buf) }
        match self.f.writeStr(s) {
            Ok(_) => Ok(buf.len())
            Err(_) => Err(io.Error.from(io.ErrorKind.Other))
        }
    }
    func flushBlocking(&mut self) -> io.Result<()> { Ok(()) }
}
