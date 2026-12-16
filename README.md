# json

JSON serialization, deserialization, and dynamic `Value` manipulation for Vertex, built on [`serial`](https://github.com/vertex-language/serial).

## Installation

Add `json` to your `vs.mod`:

```text
require json git https://github.com/vertex-language/json
```

Or with the CLI:

```bash
vertex add json --git https://github.com/vertex-language/json
```

### Features

- `std` *(default)* — reader/writer integration (`fromReader`, `toWriter`, `toWriterPretty`) and `io.Error` conversion.
- `preserveOrder` — stores object keys in an `IndexMap` so key insertion order is preserved instead of sorting keys alphabetically.
- `rawValue` — adds `RawValue` and `toRawValue` for zero-copy borrowing or deferred parsing of raw JSON slices.
- `arbitraryPrecision` — preserves arbitrary-precision numbers verbatim as strings inside `Number`.
- `unboundedDepth` — removes the default 128-level recursion limit when parsing deeply nested JSON.
- `floatRoundtrip` — uses exact round-trip decimal-to-float parsing.

## Examples

### Typed Serialization and Deserialization

Serialize and deserialize any type implementing `serial.Serialize` / `serial.Deserialize` (including `@derive(Serialize, Deserialize)`):

```vertex
import { Serialize, Deserialize } from "serial"
import { fromStr, toString, toStringPretty } from "json"

@derive(Serialize, Deserialize, Debug)
struct User {
    id: uint64
    name: string
    roles: Vec<string>
}

func main() -> json.Result<()> {
    let raw = "{\"id\": 7, \"name\": \"Ada\", \"roles\": [\"admin\", \"dev\"]}"
    let user: User = fromStr(raw)?
    println("compact: {}", toString(&user)?)
    println("pretty:\n{}", toStringPretty(&user)?)
    Ok(())
}
```

### Dynamic `Value` and the `json.value(...)` Macro

Build or inspect untyped JSON documents directly with `json.Value` and the `json.value` macro:

```vertex
import "json"
import { fromStr, toString, Value } from "json"

func main() -> json.Result<()> {
    let model = "vertex-1"
    let payload = json.value({
        "model": model,
        "messages": [
            { "role": "user", "content": "Hello!" }
        ],
        "temperature": 0.5,
        "stream": false,
    })

    let encoded = toString(&payload)?
    let parsed: Value = fromStr(encoded.asStr())?
    println("model = {}", parsed["model"].asStr().unwrapOr(""))
    Ok(())
}
```

### Raw JSON Slices (`feature rawValue`)

Keep part of a JSON payload unparsed or embed pre-serialized JSON without re-parsing:

```vertex
import { fromStr, toString, RawValue } from "json"
import { Box } from "boxed"

func main() -> json.Result<()> {
    let raw: Box<RawValue> = fromStr("{\"a\": 1, \"b\": [2, 3]}")?
    println("verbatim: {}", raw.get())
    println("re-emitted: {}", toString(&raw)?)
    Ok(())
}
```

## License

MIT — see [LICENSE](LICENSE).
