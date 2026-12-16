package json

import "json/map"
import "json/value"

/// A `Value`, written as JSON. A variable or expression can stand for any
/// value or key, and must implement `Serialize` (a key, `Into<string>`).
///
/// ```vertex
/// let request = json.value({
///     "model": model,
///     "messages": [{ "role": "user", "content": prompt }],
///     "stream": false,
/// })
/// ```
///
/// It panics if a value's `serialize` fails, or if it holds a map whose
/// keys aren't strings.
public macro value {
    ($($json:tt)+) => { valueInternal($($json)+) }
}

// serde_json's `json_internal!`, arm for arm.
macro valueInternal {
    // Arrays: the elements so far in brackets, then what's left.

    // Done, with a trailing comma.
    (@array [$($elems:expr,)*]) => { vec[$($elems,)*] }

    // Done, without one.
    (@array [$($elems:expr),*]) => { vec[$($elems),*] }

    (@array [$($elems:expr,)*] null $($rest:tt)*) => {
        valueInternal(@array [$($elems,)* valueInternal(null)] $($rest)*)
    }
    (@array [$($elems:expr,)*] true $($rest:tt)*) => {
        valueInternal(@array [$($elems,)* valueInternal(true)] $($rest)*)
    }
    (@array [$($elems:expr,)*] false $($rest:tt)*) => {
        valueInternal(@array [$($elems,)* valueInternal(false)] $($rest)*)
    }
    (@array [$($elems:expr,)*] [$($array:tt)*] $($rest:tt)*) => {
        valueInternal(@array [$($elems,)* valueInternal([$($array)*])] $($rest)*)
    }
    (@array [$($elems:expr,)*] {$($map:tt)*} $($rest:tt)*) => {
        valueInternal(@array [$($elems,)* valueInternal({$($map)*})] $($rest)*)
    }

    // An expression, with a comma after it.
    (@array [$($elems:expr,)*] $next:expr, $($rest:tt)*) => {
        valueInternal(@array [$($elems,)* valueInternal($next),] $($rest)*)
    }

    // The last element, with none.
    (@array [$($elems:expr,)*] $last:expr) => {
        valueInternal(@array [$($elems,)* valueInternal($last)])
    }

    // The comma after an element.
    (@array [$($elems:expr),*] , $($rest:tt)*) => {
        valueInternal(@array [$($elems,)*] $($rest)*)
    }

    // Anything else there.
    (@array [$($elems:expr),*] $unexpected:tt $($rest:tt)*) => { valueUnexpected($unexpected) }

    // Objects: the map, the key so far, what's left, and a copy of what's
    // left to point at when it's wrong.

    (@object $object:ident () () ()) => {}

    // Insert an entry, with a comma after it.
    (@object $object:ident [$($key:tt)+] ($value:expr) , $($rest:tt)*) => {
        let _ = $object.insert(($($key)+).into(), $value)
        valueInternal(@object $object () ($($rest)*) ($($rest)*))
    }

    // Something else after it.
    (@object $object:ident [$($key:tt)+] ($value:expr) $unexpected:tt $($rest:tt)*) => {
        valueUnexpected($unexpected)
    }

    // Insert the last entry.
    (@object $object:ident [$($key:tt)+] ($value:expr)) => {
        let _ = $object.insert(($($key)+).into(), $value)
    }

    (@object $object:ident ($($key:tt)+) (: null $($rest:tt)*) $copy:tt) => {
        valueInternal(@object $object [$($key)+] (valueInternal(null)) $($rest)*)
    }
    (@object $object:ident ($($key:tt)+) (: true $($rest:tt)*) $copy:tt) => {
        valueInternal(@object $object [$($key)+] (valueInternal(true)) $($rest)*)
    }
    (@object $object:ident ($($key:tt)+) (: false $($rest:tt)*) $copy:tt) => {
        valueInternal(@object $object [$($key)+] (valueInternal(false)) $($rest)*)
    }
    (@object $object:ident ($($key:tt)+) (: [$($array:tt)*] $($rest:tt)*) $copy:tt) => {
        valueInternal(@object $object [$($key)+] (valueInternal([$($array)*])) $($rest)*)
    }
    (@object $object:ident ($($key:tt)+) (: {$($map:tt)*} $($rest:tt)*) $copy:tt) => {
        valueInternal(@object $object [$($key)+] (valueInternal({$($map)*})) $($rest)*)
    }

    // An expression, with a comma after it.
    (@object $object:ident ($($key:tt)+) (: $value:expr , $($rest:tt)*) $copy:tt) => {
        valueInternal(@object $object [$($key)+] (valueInternal($value)) , $($rest)*)
    }

    // The last one, with none.
    (@object $object:ident ($($key:tt)+) (: $value:expr) $copy:tt) => {
        valueInternal(@object $object [$($key)+] (valueInternal($value)))
    }

    // The last entry has no value: an error about the end of the arguments.
    (@object $object:ident ($($key:tt)+) (:) $copy:tt) => { valueInternal() }

    // It has no colon either.
    (@object $object:ident ($($key:tt)+) () $copy:tt) => { valueInternal() }

    // A colon where a key goes.
    (@object $object:ident () (: $($rest:tt)*) ($colon:tt $($copy:tt)*)) => { valueUnexpected($colon) }

    // A comma inside a key.
    (@object $object:ident ($($key:tt)*) (, $($rest:tt)*) ($comma:tt $($copy:tt)*)) => { valueUnexpected($comma) }

    // A key in parentheses, so nothing in it ends it.
    (@object $object:ident () (($key:expr) : $($rest:tt)*) $copy:tt) => {
        valueInternal(@object $object ($key) (: $($rest)*) (: $($rest)*))
    }

    // Don't take the colon as part of the key.
    (@object $object:ident ($($key:tt)*) (: $($unexpected:tt)+) $copy:tt) => {
        valueExpectExprComma($($unexpected)+)
    }

    // Take a token as part of the key.
    (@object $object:ident ($($key:tt)*) ($tt:tt $($rest:tt)*) $copy:tt) => {
        valueInternal(@object $object ($($key)* $tt) ($($rest)*) ($($rest)*))
    }

    // Values.

    (null) => { value.Value.Null }
    (true) => { value.Value.Bool(true) }
    (false) => { value.Value.Bool(false) }
    ([]) => { value.Value.Array(vec[]) }
    ([ $($tt:tt)+ ]) => { value.Value.Array(valueInternal(@array [] $($tt)+)) }
    ({}) => { value.Value.Object(map.Map.new()) }
    ({ $($tt:tt)+ }) => {
        value.Value.Object({
            var object = map.Map.new()
            valueInternal(@object object () ($($tt)+) ($($tt)+))
            object
        })
    }

    // A variable, a literal or any other expression. Taking a reference to
    // it means it's still there afterward.
    ($other:expr) => { toValue(&$other).unwrap() }
}

// Never called with what it accepts: the error points at the token.
macro valueUnexpected { () => {} }

macro valueExpectExprComma { ($e:expr , $($tt:tt)*) => {} }
