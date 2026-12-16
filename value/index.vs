package value

import "fmt"
import { Index as IndexOp, IndexMut } from "ops"
import { Str } from "str"
import { Map } from "json/map"

/// What a `Value` can be indexed with: a `uint` for arrays, a string for
/// objects. Only this package can implement it.
public trait Index: Sealed {
    func indexInto<a>(&self, value: &a Value) -> Option<&a Value>
    func indexIntoMut<a>(&self, value: &a mut Value) -> Option<&a mut Value>
    func indexOrInsert<a>(&self, value: &a mut Value) -> &a mut Value
}

internal trait Sealed {}

implement Sealed for uint {}
implement Sealed for Str {}
implement Sealed for string {}
implement<a, T: ?Sized + Sealed> Sealed for &a T {}

implement Index for uint {
    func indexInto<a>(&self, value: &a Value) -> Option<&a Value> {
        match value {
            Value.Array(items) => items.get(*self)
            _ => None
        }
    }
    func indexIntoMut<a>(&self, value: &a mut Value) -> Option<&a mut Value> {
        match value {
            Value.Array(items) => items.getMut(*self)
            _ => None
        }
    }
    func indexOrInsert<a>(&self, value: &a mut Value) -> &a mut Value {
        match value {
            Value.Array(items) => {
                let len = items.len()
                if *self >= len {
                    panic("cannot access index {} of JSON array of length {len}", *self)
                }
                &mut items[*self]
            }
            other => panic("cannot access index {} of JSON {}", *self, typeName(other))
        }
    }
}

implement Index for Str {
    func indexInto<a>(&self, value: &a Value) -> Option<&a Value> {
        match value {
            Value.Object(map) => map.get(self)
            _ => None
        }
    }
    func indexIntoMut<a>(&self, value: &a mut Value) -> Option<&a mut Value> {
        match value {
            Value.Object(map) => map.getMut(self)
            _ => None
        }
    }
    func indexOrInsert<a>(&self, value: &a mut Value) -> &a mut Value {
        if value.isNull() {
            *value = Value.Object(Map.new())
        }
        match value {
            Value.Object(map) => map.entry(self).orInsert(Value.Null)
            other => panic("cannot access key {:?} in JSON {}", self, typeName(other))
        }
    }
}

implement Index for string {
    func indexInto<a>(&self, value: &a Value) -> Option<&a Value> { self.asStr().indexInto(value) }
    func indexIntoMut<a>(&self, value: &a mut Value) -> Option<&a mut Value> { self.asStr().indexIntoMut(value) }
    func indexOrInsert<a>(&self, value: &a mut Value) -> &a mut Value { self.asStr().indexOrInsert(value) }
}

implement<b, T: ?Sized + Index> Index for &b T {
    func indexInto<a>(&self, value: &a Value) -> Option<&a Value> { (**self).indexInto(value) }
    func indexIntoMut<a>(&self, value: &a mut Value) -> Option<&a mut Value> { (**self).indexIntoMut(value) }
    func indexOrInsert<a>(&self, value: &a mut Value) -> &a mut Value { (**self).indexOrInsert(value) }
}

func typeName(value: &Value) -> &static string {
    match value {
        Value.Null => "null"
        Value.Bool(_) => "boolean"
        Value.Number(_) => "number"
        Value.String(_) => "string"
        Value.Array(_) => "array"
        Value.Object(_) => "object"
    }
}

static null: Value = Value.Null

/// `value[index]` is `null` when there's nothing there. `get` tells the two
/// apart.
implement<I: Index> IndexOp<I> for Value {
    type Output = Value
    func index(&self, index: I) -> &Value { index.indexInto(self).unwrapOr(&null) }
}

/// Setting a key that's not there adds it, and turns `null` into an object.
/// Panics if the value is of another type, or for an index past the end of
/// an array.
implement<I: Index> IndexMut<I> for Value {
    func indexMut(&mut self, index: I) -> &mut Value { index.indexOrInsert(self) }
}
