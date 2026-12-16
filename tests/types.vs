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
    func serialize<S: Serializer>(&self, serializer: S) -> Result<S.Ok, S.Error> {
        var state = serializer.serializeStruct("Sibling", 2)?
        state.serializeField("rfilename", &self.rfilename)?
        state.serializeField("size", &self.size)?
        state.end()
    }
}

enum SiblingField { Rfilename; Size; Ignore }

struct SiblingFieldVisitor

implement<de> Visitor<de> for SiblingFieldVisitor {
    type Value = SiblingField
    func expecting(&self, f: &mut fmt.Formatter) -> fmt.Result { f.writeStr("field identifier") }
    func visitStr<E: Error>(self, v: &string) -> Result<SiblingField, E> {
        match v {
            "rfilename" => Ok(SiblingField.Rfilename)
            "size" => Ok(SiblingField.Size)
            _ => Ok(SiblingField.Ignore)
        }
    }
}

implement<de> Deserialize<de> for SiblingField {
    func deserialize<D: Deserializer<de>>(deserializer: D) -> Result<SiblingField, D.Error> {
        deserializer.deserializeIdentifier(SiblingFieldVisitor)
    }
}

struct SiblingVisitor

implement<de> Visitor<de> for SiblingVisitor {
    type Value = Sibling
    func expecting(&self, f: &mut fmt.Formatter) -> fmt.Result { f.writeStr("struct Sibling") }
    func visitSeq<A: SeqAccess<de>>(self, seq: A) -> Result<Sibling, A.Error> {
        var seq = seq
        let rfilename: string = match seq.nextElement()? {
            Some(v) => v
            None => return Err(Error.invalidLength(0, &"struct Sibling with 2 elements"))
        }
        let size: Option<uint64> = match seq.nextElement()? {
            Some(v) => v
            None => return Err(Error.invalidLength(1, &"struct Sibling with 2 elements"))
        }
        Ok(Sibling { rfilename: rfilename, size: size })
    }
    func visitMap<A: MapAccess<de>>(self, map: A) -> Result<Sibling, A.Error> {
        var map = map
        var rfilename: Option<string> = None
        var size: Option<Option<uint64>> = None
        while let Some(key) = map.nextKey<SiblingField>()? {
            match key {
                SiblingField.Rfilename => {
                    if rfilename.isSome() {
                        return Err(Error.duplicateField("rfilename"))
                    }
                    rfilename = Some(map.nextValue()?)
                }
                SiblingField.Size => {
                    if size.isSome() {
                        return Err(Error.duplicateField("size"))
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
            None => return Err(Error.missingField("rfilename"))
        }
        Ok(Sibling { rfilename: rfilename, size: size.flatten() })
    }
}

implement<de> Deserialize<de> for Sibling {
    func deserialize<D: Deserializer<de>>(deserializer: D) -> Result<Sibling, D.Error> {
        deserializer.deserializeStruct("Sibling", &["rfilename", "size"], SiblingVisitor)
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
    func serialize<S: Serializer>(&self, serializer: S) -> Result<S.Ok, S.Error> {
        match self {
            Shape.Unit => serializer.serializeUnitVariant("Shape", 0, "Unit")
            Shape.Newtype(n) => serializer.serializeNewtypeVariant("Shape", 1, "Newtype", n)
            Shape.Tuple(a, b) => {
                var state = serializer.serializeTupleVariant("Shape", 2, "Tuple", 2)?
                state.serializeField(a)?
                state.serializeField(b)?
                state.end()
            }
            Shape.Struct { a } => {
                var state = serializer.serializeStructVariant("Shape", 3, "Struct", 1)?
                state.serializeField("a", a)?
                state.end()
            }
        }
    }
}

const shapeVariants: &static [&static string] = &["Unit", "Newtype", "Tuple", "Struct"]

struct ShapeTag(uint)

struct ShapeTagVisitor

implement<de> Visitor<de> for ShapeTagVisitor {
    type Value = ShapeTag
    func expecting(&self, f: &mut fmt.Formatter) -> fmt.Result { f.writeStr("variant identifier") }
    func visitU64<E: Error>(self, v: uint64) -> Result<ShapeTag, E> {
        if v < 4 {
            Ok(ShapeTag(v as uint))
        } else {
            Err(E.invalidValue(Unexpected.Unsigned(v), &"variant index 0 <= i < 4"))
        }
    }
    func visitStr<E: Error>(self, v: &string) -> Result<ShapeTag, E> {
        match shapeVariants.iter().position(func(n) { *n == v }) {
            Some(i) => Ok(ShapeTag(i))
            None => Err(E.unknownVariant(v, shapeVariants))
        }
    }
}

implement<de> Deserialize<de> for ShapeTag {
    func deserialize<D: Deserializer<de>>(deserializer: D) -> Result<ShapeTag, D.Error> {
        deserializer.deserializeIdentifier(ShapeTagVisitor)
    }
}

struct PairVisitor

implement<de> Visitor<de> for PairVisitor {
    type Value = Shape
    func expecting(&self, f: &mut fmt.Formatter) -> fmt.Result { f.writeStr("tuple variant Shape.Tuple") }
    func visitSeq<A: SeqAccess<de>>(self, seq: A) -> Result<Shape, A.Error> {
        var seq = seq
        let a: int32 = match seq.nextElement()? {
            Some(v) => v
            None => return Err(Error.invalidLength(0, &"tuple variant Shape.Tuple with 2 elements"))
        }
        let b: string = match seq.nextElement()? {
            Some(v) => v
            None => return Err(Error.invalidLength(1, &"tuple variant Shape.Tuple with 2 elements"))
        }
        Ok(Shape.Tuple(a, b))
    }
}

struct StructVisitor

implement<de> Visitor<de> for StructVisitor {
    type Value = Shape
    func expecting(&self, f: &mut fmt.Formatter) -> fmt.Result { f.writeStr("struct variant Shape.Struct") }
    func visitSeq<A: SeqAccess<de>>(self, seq: A) -> Result<Shape, A.Error> {
        var seq = seq
        match seq.nextElement()? {
            Some(a) => Ok(Shape.Struct { a: a })
            None => Err(Error.invalidLength(0, &"struct variant Shape.Struct with 1 element"))
        }
    }
    func visitMap<A: MapAccess<de>>(self, map: A) -> Result<Shape, A.Error> {
        var map = map
        var a: Option<int32> = None
        while let Some(key) = map.nextKey<string>()? {
            if key == "a" {
                a = Some(map.nextValue()?)
            } else {
                return Err(Error.unknownField(&key, &["a"]))
            }
        }
        match a {
            Some(a) => Ok(Shape.Struct { a: a })
            None => Err(Error.missingField("a"))
        }
    }
}

struct ShapeVisitor

implement<de> Visitor<de> for ShapeVisitor {
    type Value = Shape
    func expecting(&self, f: &mut fmt.Formatter) -> fmt.Result { f.writeStr("enum Shape") }
    func visitEnum<A: EnumAccess<de>>(self, data: A) -> Result<Shape, A.Error> {
        let (tag, variant) = data.variant<ShapeTag>()?
        match tag.0 {
            0 => {
                variant.unitVariant()?
                Ok(Shape.Unit)
            }
            1 => Ok(Shape.Newtype(variant.newtypeVariant()?))
            2 => variant.tupleVariant(2, PairVisitor)
            _ => variant.structVariant(&["a"], StructVisitor)
        }
    }
}

implement<de> Deserialize<de> for Shape {
    func deserialize<D: Deserializer<de>>(deserializer: D) -> Result<Shape, D.Error> {
        deserializer.deserializeEnum("Shape", shapeVariants, ShapeVisitor)
    }
}
