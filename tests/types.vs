// Types written as the derive will write them: one of each shape.
package json_tests

import "fmt"
import { Deserialize, Deserializer, Serialize, Serializer } from "serial"
import { EnumAccess, Error, IgnoredAny, MapAccess, SeqAccess, Unexpected, VariantAccess, Visitor } from "serial/de"
import { SerializeStruct, SerializeStructVariant, SerializeTupleVariant } from "serial/ser"

@derive(Clone, PartialEq, Debug)
struct Sibling {
    rfilename: string
    size: Option<uint64>
}

implement Serialize for Sibling {
    func serialize<S: Serializer>(&self, serializer: S) raises S.Error -> S.Ok {
        var state = serializer.serializeStruct("Sibling", 2)?
        state.serializeField("rfilename", &self.rfilename)?
        state.serializeField("size", &self.size)?
        state.end()?
    }
}

enum SiblingField { Rfilename; Size; Ignore }

struct SiblingFieldVisitor

implement<de> Visitor<de> for SiblingFieldVisitor {
    type Value = SiblingField
    func expecting(&self, f: &mut fmt.Formatter) raises fmt.Error { f.writeStr("field identifier")? }
    func visitStr<E: Error>(self, v: &string) raises E -> SiblingField {
        match v {
            "rfilename" => SiblingField.Rfilename
            "size" => SiblingField.Size
            _ => SiblingField.Ignore
        }
    }
}

implement<de> Deserialize<de> for SiblingField {
    func deserialize<D: Deserializer<de>>(deserializer: D) raises D.Error -> SiblingField {
        deserializer.deserializeIdentifier(SiblingFieldVisitor)?
    }
}

struct SiblingVisitor

implement<de> Visitor<de> for SiblingVisitor {
    type Value = Sibling
    func expecting(&self, f: &mut fmt.Formatter) raises fmt.Error { f.writeStr("struct Sibling")? }
    func visitSeq<A: SeqAccess<de>>(self, seq: A) raises A.Error -> Sibling {
        var seq = seq
        let rfilename: string = match seq.nextElement()? {
            Some(v) => v
            None => raise Error.invalidLength(0, &"struct Sibling with 2 elements")
        }
        let size: Option<uint64> = match seq.nextElement()? {
            Some(v) => v
            None => raise Error.invalidLength(1, &"struct Sibling with 2 elements")
        }
        Sibling { rfilename: rfilename, size: size }
    }
    func visitMap<A: MapAccess<de>>(self, map: A) raises A.Error -> Sibling {
        var map = map
        var rfilename: Option<string> = None
        var size: Option<Option<uint64>> = None
        while let Some(key) = map.nextKey<SiblingField>()? {
            match key {
                SiblingField.Rfilename => {
                    if rfilename.isSome() {
                        raise Error.duplicateField("rfilename")
                    }
                    rfilename = Some(map.nextValue()?)
                }
                SiblingField.Size => {
                    if size.isSome() {
                        raise Error.duplicateField("size")
                    }
                    size = Some(map.nextValue()?)
                }
                SiblingField.Ignore => {
                    let _: IgnoredAny = map.nextValue()?
                }
            }
        }
        let rfilename = match rfilename {
            Some(v) => v
            None => raise Error.missingField("rfilename")
        }
        Sibling { rfilename: rfilename, size: size.flatten() }
    }
}

implement<de> Deserialize<de> for Sibling {
    func deserialize<D: Deserializer<de>>(deserializer: D) raises D.Error -> Sibling {
        deserializer.deserializeStruct("Sibling", &["rfilename", "size"], SiblingVisitor)?
    }
}

/// One variant of each shape.
@derive(Clone, PartialEq, Debug)
enum Shape {
    Unit
    Newtype(int32)
    Tuple(int32, string)
    Struct { a: int32 }
}

implement Serialize for Shape {
    func serialize<S: Serializer>(&self, serializer: S) raises S.Error -> S.Ok {
        match self {
            Shape.Unit => serializer.serializeUnitVariant("Shape", 0, "Unit")?
            Shape.Newtype(n) => serializer.serializeNewtypeVariant("Shape", 1, "Newtype", n)?
            Shape.Tuple(a, b) => {
                var state = serializer.serializeTupleVariant("Shape", 2, "Tuple", 2)?
                state.serializeField(a)?
                state.serializeField(b)?
                state.end()?
            }
            Shape.Struct { a } => {
                var state = serializer.serializeStructVariant("Shape", 3, "Struct", 1)?
                state.serializeField("a", a)?
                state.end()?
            }
        }
    }
}

const shapeVariants: &static [&static string] = &["Unit", "Newtype", "Tuple", "Struct"]

struct ShapeTag(uint)

struct ShapeTagVisitor

implement<de> Visitor<de> for ShapeTagVisitor {
    type Value = ShapeTag
    func expecting(&self, f: &mut fmt.Formatter) raises fmt.Error { f.writeStr("variant identifier")? }
    func visitU64<E: Error>(self, v: uint64) raises E -> ShapeTag {
        if v < 4 {
            ShapeTag(v as uint)
        } else {
            raise E.invalidValue(Unexpected.Unsigned(v), &"variant index 0 <= i < 4")
        }
    }
    func visitStr<E: Error>(self, v: &string) raises E -> ShapeTag {
        match shapeVariants.iter().position(func(n) { *n == v }) {
            Some(i) => ShapeTag(i)
            None => raise E.unknownVariant(v, shapeVariants)
        }
    }
}

implement<de> Deserialize<de> for ShapeTag {
    func deserialize<D: Deserializer<de>>(deserializer: D) raises D.Error -> ShapeTag {
        deserializer.deserializeIdentifier(ShapeTagVisitor)?
    }
}

struct PairVisitor

implement<de> Visitor<de> for PairVisitor {
    type Value = Shape
    func expecting(&self, f: &mut fmt.Formatter) raises fmt.Error { f.writeStr("tuple variant Shape.Tuple")? }
    func visitSeq<A: SeqAccess<de>>(self, seq: A) raises A.Error -> Shape {
        var seq = seq
        let a: int32 = match seq.nextElement()? {
            Some(v) => v
            None => raise Error.invalidLength(0, &"tuple variant Shape.Tuple with 2 elements")
        }
        let b: string = match seq.nextElement()? {
            Some(v) => v
            None => raise Error.invalidLength(1, &"tuple variant Shape.Tuple with 2 elements")
        }
        Shape.Tuple(a, b)
    }
}

struct StructVisitor

implement<de> Visitor<de> for StructVisitor {
    type Value = Shape
    func expecting(&self, f: &mut fmt.Formatter) raises fmt.Error { f.writeStr("struct variant Shape.Struct")? }
    func visitSeq<A: SeqAccess<de>>(self, seq: A) raises A.Error -> Shape {
        var seq = seq
        match seq.nextElement()? {
            Some(a) => Shape.Struct { a: a }
            None => raise Error.invalidLength(0, &"struct variant Shape.Struct with 1 element")
        }
    }
    func visitMap<A: MapAccess<de>>(self, map: A) raises A.Error -> Shape {
        var map = map
        var a: Option<int32> = None
        while let Some(key) = map.nextKey<string>()? {
            if key == "a" {
                a = Some(map.nextValue()?)
            } else {
                raise Error.unknownField(&key, &["a"])
            }
        }
        match a {
            Some(a) => Shape.Struct { a: a }
            None => raise Error.missingField("a")
        }
    }
}

struct ShapeVisitor

implement<de> Visitor<de> for ShapeVisitor {
    type Value = Shape
    func expecting(&self, f: &mut fmt.Formatter) raises fmt.Error { f.writeStr("enum Shape")? }
    func visitEnum<A: EnumAccess<de>>(self, data: A) raises A.Error -> Shape {
        let (tag, variant) = data.variant<ShapeTag>()?
        match tag.0 {
            0 => {
                variant.unitVariant()?
                Shape.Unit
            }
            1 => Shape.Newtype(variant.newtypeVariant()?)
            2 => variant.tupleVariant(2, PairVisitor)?
            _ => variant.structVariant(&["a"], StructVisitor)?
        }
    }
}

implement<de> Deserialize<de> for Shape {
    func deserialize<D: Deserializer<de>>(deserializer: D) raises D.Error -> Shape {
        deserializer.deserializeEnum("Shape", shapeVariants, ShapeVisitor)?
    }
}
