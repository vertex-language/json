package json_tests

import { BTreeMap } from "collections"
import "json"
import { toString, Value } from "json"

func valueText(v: &Value) -> string { toString(v).unwrap() }

@test
func valueScalars() {
    assertEq(json.value(null), Value.Null)
    assertEq(json.value(true), Value.Bool(true))
    assertEq(json.value(false), Value.Bool(false))
    assertEq(valueText(&json.value(1)), "1")
    assertEq(valueText(&json.value(-1)), "-1")
    assertEq(valueText(&json.value(1.5)), "1.5")
    assertEq(valueText(&json.value("a\"b")), "\"a\\\"b\"")
    assertEq(valueText(&json.value([])), "[]")
    assertEq(valueText(&json.value({})), "{}")
}

@test
func nested() {
    let model = "vertex-1"
    let prompt = "Hi".toString()
    let request = json.value({
        "model": model,
        "messages": [{ "role": "user", "content": prompt }],
        "temperature": 0.5 + 0.25,
        "stream": false,
        "stop": null,
        "n": -1,
        "empty": [[], {}, [null]],
    })
    let want = if cfg(feature = "preserveOrder") {
        "{\"model\":\"vertex-1\",\"messages\":[{\"role\":\"user\",\"content\":\"Hi\"}],\"temperature\":0.75,\"stream\":false,\"stop\":null,\"n\":-1,\"empty\":[[],{},[null]]}"
    } else {
        "{\"empty\":[[],{},[null]],\"messages\":[{\"content\":\"Hi\",\"role\":\"user\"}],\"model\":\"vertex-1\",\"n\":-1,\"stop\":null,\"stream\":false,\"temperature\":0.75}"
    }
    assertEq(valueText(&request), want)
    // It only borrowed it.
    assertEq(prompt, "Hi")
}

@test
func arrays() {
    let n = 2
    assertEq(valueText(&json.value([1, n, n + 1, [4, 5], { "six": 6 }, "seven", true, false, null])), "[1,2,3,[4,5],{\"six\":6},\"seven\",true,false,null]")
    assertEq(valueText(&json.value([1, 2,])), "[1,2]")
    assertEq(valueText(&json.value([
        max(1, 2),
        if n == 2 { "two" } else { "other" },
        vec[1, 2],
    ])), "[2,\"two\",[1,2]]")
}

func max(a: int32, b: int32) -> int32 { if a > b { a } else { b } }

@test
func keys() {
    let key = "k"
    let name = "name".toString()
    let v = json.value({
        key: 1,
        name.clone() + "2": 2,
        (if name.isEmpty() { "empty" } else { "full" }): 3,
        "a": 4
    })
    let want = if cfg(feature = "preserveOrder") {
        "{\"k\":1,\"name2\":2,\"full\":3,\"a\":4}"
    } else {
        "{\"a\":4,\"full\":3,\"k\":1,\"name2\":2}"
    }
    assertEq(valueText(&v), want)
}

@test
func serializable() {
    var ports = BTreeMap.new()
    ports.insert("http", 80)
    let some: Option<int32> = Some(5)
    let none: Option<int32> = None
    let want = if cfg(feature = "preserveOrder") {
        "{\"ports\":{\"http\":80},\"some\":5,\"none\":null,\"pair\":[1,\"x\"]}"
    } else {
        "{\"none\":null,\"pair\":[1,\"x\"],\"ports\":{\"http\":80},\"some\":5}"
    }
    assertEq(valueText(&json.value({ "ports": ports, "some": some, "none": none, "pair": (1, "x") })), want)
    let object = json.value({ "object": 1 })
    assertEq(valueText(&json.value([object, object])), "[{\"object\":1},{\"object\":1}]")
}

// As in Rust, about as big as it gets by default.
@test
func large() {
    let v = json.value({
        "a0": 0, "a1": 1, "a2": 2, "a3": 3, "a4": 4, "a5": 5, "a6": 6, "a7": 7, "a8": 8, "a9": 9,
        "b0": [0], "b1": [1], "b2": [2], "b3": [3], "b4": [4], "b5": [5], "b6": [6], "b7": [7], "b8": [8], "b9": [9],
        "c0": {}, "c1": {}, "c2": {}, "c3": {}, "c4": {}, "c5": {}, "c6": {}, "c7": {}, "c8": {}, "c9": {},
    })
    assertEq(v.asObject().unwrap().len(), 30)
}
