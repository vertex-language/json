# json

JSON for Vertex, after Rust's [serde_json](https://github.com/serde-rs/json),
on [serial](https://github.com/vertex-language/serial)'s traits.

```vertex
import { SortedMap } from "collections"
import { Result, Value, fromStr, toString } from "json"

func run() -> Result<()> {
    let ages: SortedMap<string, uint8> = fromStr("{\"Ada\": 36, \"Alan\": 41}")?
    println("{}", ages["Ada"])

    // With no type for it, anything is a `Value`.
    var v: Value = fromStr("{\"tags\": [\"a\", \"b\"]}")?
    v["count"] = 2.into()
    println("{}", v["tags"][0])
    println("{}", toString(&v)?)
    println("{v:#}")
    Ok(())
}
```

- `fromStr`, `fromSlice` and `fromReader` read; `toString`, `toVec` and
  `toWriter` write, each with a `Pretty` form. `fromValue` and `toValue` go
  between a `Value` and other types.
- `json.value({…})` is serde_json's `json!`: JSON written in the code, where
  any variable or expression can stand for a value or key.

  ```vertex
  let request = json.value({
      "model": model,
      "messages": [{ "role": "user", "content": prompt }],
      "stream": false,
  })
  ```
- `Deserializer.fromStr(text).intoIter<T>()` reads many values in a row.
- Floats are read exactly, and written with the fewest digits that read back
  the same.
- Arrays and objects can be 127 deep, so that hostile input can't overflow the
  stack.

Not here yet: serde_json's options (`preserve_order`, `raw_value`,
`arbitrary_precision`, `unbounded_depth`). They wait for features in Vertex.

## Compared with serde_json

Values, text, errors and their positions are the same. Only the types' names
in errors differ: `expected uint8`, not `expected u8`.

## License

[MIT](LICENSE). It's ported from serde_json, by Erick Tryzelaar, David Tolnay and its
contributors, which is offered under MIT or Apache 2.0 and used here under MIT.
