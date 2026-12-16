package ser

import "io"

/// A character that JSON writes as an escape.
public enum CharEscape {
    /// `\"`
    Quote
    /// `\\`
    ReverseSolidus
    /// `\/`, which nothing here writes: JSON doesn't need it escaped.
    Solidus
    /// `\b`
    Backspace
    /// `\f`
    FormFeed
    /// `\n`
    LineFeed
    /// `\r`
    CarriageReturn
    /// `\t`
    Tab
    /// `\u00XX`, any other control character.
    AsciiControl(uint8)
}

/// Decides how JSON is laid out. Every method has a default that writes it
/// with no spaces, so a formatter implements only what it changes.
public trait Formatter {
    /// Writes `null`.
    func writeNull<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> {
        writer.writeAllBlocking(b"null")
    }

    /// Writes `true` or `false`.
    func writeBool<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: bool) -> io.Result<()> {
        writer.writeAllBlocking(if value { b"true" } else { b"false" })
    }

    /// Writes a number, such as `-12`.
    @inline
    func writeI8<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: int8) -> io.Result<()> {
        writer.writeAllBlocking(formatI64(value as int64).asBytes())
    }

    /// Writes a number, such as `-12`.
    @inline
    func writeI16<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: int16) -> io.Result<()> {
        writer.writeAllBlocking(formatI64(value as int64).asBytes())
    }

    /// Writes a number, such as `-12`.
    @inline
    func writeI32<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: int32) -> io.Result<()> {
        writer.writeAllBlocking(formatI64(value as int64).asBytes())
    }

    /// Writes a number, such as `-12`.
    @inline
    func writeI64<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: int64) -> io.Result<()> {
        writer.writeAllBlocking(formatI64(value).asBytes())
    }

    /// Writes a number, such as `12`.
    @inline
    func writeU8<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: uint8) -> io.Result<()> {
        writer.writeAllBlocking(formatU64(value as uint64).asBytes())
    }

    /// Writes a number, such as `12`.
    @inline
    func writeU16<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: uint16) -> io.Result<()> {
        writer.writeAllBlocking(formatU64(value as uint64).asBytes())
    }

    /// Writes a number, such as `12`.
    @inline
    func writeU32<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: uint32) -> io.Result<()> {
        writer.writeAllBlocking(formatU64(value as uint64).asBytes())
    }

    /// Writes a number, such as `12`.
    @inline
    func writeU64<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: uint64) -> io.Result<()> {
        writer.writeAllBlocking(formatU64(value).asBytes())
    }

    /// Writes a number, such as `-12`.
    @inline
    func writeI128<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: int128) -> io.Result<()> {
        writer.writeAllBlocking(format("{value}").asBytes())
    }

    /// Writes a number, such as `12`.
    @inline
    func writeU128<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: uint128) -> io.Result<()> {
        writer.writeAllBlocking(format("{value}").asBytes())
    }

    /// Writes a number, such as `-1.5`.
    @inline
    func writeF32<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: float32) -> io.Result<()> {
        writer.writeAllBlocking(formatF32(value).asBytes())
    }

    /// Writes a number, such as `-1.5`.
    @inline
    func writeF64<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: float64) -> io.Result<()> {
        writer.writeAllBlocking(formatF64(value).asBytes())
    }

    /// Writes a number that's already text.
    func writeNumberStr<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: &string) -> io.Result<()> {
        writer.writeAllBlocking(value.asBytes())
    }

    /// Writes a string's opening `"`.
    func beginString<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> {
        writer.writeAllBlocking(b"\"")
    }

    /// Writes a string's closing `"`.
    func endString<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> {
        writer.writeAllBlocking(b"\"")
    }

    /// Writes part of a string that needs no escapes.
    func writeStringFragment<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, fragment: &string) -> io.Result<()> {
        writer.writeAllBlocking(fragment.asBytes())
    }

    /// Writes an escaped character.
    func writeCharEscape<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, charEscape: CharEscape) -> io.Result<()> {
        let letter = match charEscape {
            CharEscape.Quote => b'"'
            CharEscape.ReverseSolidus => b'\\'
            CharEscape.Solidus => b'/'
            CharEscape.Backspace => b'b'
            CharEscape.FormFeed => b'f'
            CharEscape.LineFeed => b'n'
            CharEscape.CarriageReturn => b'r'
            CharEscape.Tab => b't'
            CharEscape.AsciiControl(byte) => {
                let hex = b"0123456789abcdef"
                return writer.writeAllBlocking(&[b'\\', b'u', b'0', b'0', hex[(byte >> 4) as uint], hex[(byte & 0xF) as uint]])
            }
        }
        writer.writeAllBlocking(&[b'\\', letter])
    }

    /// Writes bytes as an array of numbers.
    func writeByteArray<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, value: &[uint8]) -> io.Result<()> {
        self.beginArray(writer)?
        for (i, byte) in value.iter().enumerate() {
            self.beginArrayValue(writer, i == 0)?
            self.writeU8(writer, *byte)?
            self.endArrayValue(writer)?
        }
        self.endArray(writer)
    }

    /// Writes `[`.
    func beginArray<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> { writer.writeAllBlocking(b"[") }

    /// Writes `]`.
    func endArray<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> { writer.writeAllBlocking(b"]") }

    /// Comes before each element: writes the `,` after the one before it.
    func beginArrayValue<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, first: bool) -> io.Result<()> {
        if first { Ok(()) } else { writer.writeAllBlocking(b",") }
    }

    /// Comes after each element.
    func endArrayValue<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> {
        let _ = writer
        Ok(())
    }

    /// Writes `{`.
    func beginObject<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> { writer.writeAllBlocking(b"{") }

    /// Writes `}`.
    func endObject<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> { writer.writeAllBlocking(b"}") }

    /// Comes before each key: writes the `,` after the entry before it.
    func beginObjectKey<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, first: bool) -> io.Result<()> {
        if first { Ok(()) } else { writer.writeAllBlocking(b",") }
    }

    /// Comes after each key. The `:` is `beginObjectValue`'s.
    func endObjectKey<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> {
        let _ = writer
        Ok(())
    }

    /// Writes the `:` between a key and its value.
    func beginObjectValue<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> { writer.writeAllBlocking(b":") }

    /// Comes after each value.
    func endObjectValue<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> {
        let _ = writer
        Ok(())
    }

    /// Writes JSON that's already text.
    func writeRawFragment<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, fragment: &string) -> io.Result<()> {
        writer.writeAllBlocking(fragment.asBytes())
    }
}

/// Writes JSON with no spaces: `{"a":[1,2]}`.
@derive(Clone, Debug, Default)
public struct CompactFormatter

implement Formatter for CompactFormatter {}

/// Writes JSON for people to read, with each element and entry on its own
/// line.
@derive(Clone, Debug)
public struct PrettyFormatter<a> {
    currentIndent: uint
    hasValue: bool
    indent: &a [uint8]
}

implement PrettyFormatter<static> {
    /// Indents by two spaces.
    public func new() -> PrettyFormatter<static> { PrettyFormatter.withIndent(b"  ") }
}

implement<a> PrettyFormatter<a> {
    /// Indents by `indent`, which should be spaces or tabs.
    public func withIndent(indent: &a [uint8]) -> PrettyFormatter<a> {
        PrettyFormatter { currentIndent: 0, hasValue: false, indent }
    }

    /// Starts a line.
    func newLine<W: ?Sized + io.BlockingWriter>(&self, writer: &mut W, first: bool) -> io.Result<()> {
        writer.writeAllBlocking(if first { b"\n" } else { b",\n" })?
        for _ in 0..self.currentIndent {
            writer.writeAllBlocking(self.indent)?
        }
        Ok(())
    }

    func open<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, bracket: &[uint8]) -> io.Result<()> {
        self.currentIndent += 1
        self.hasValue = false
        writer.writeAllBlocking(bracket)
    }

    /// An empty array or object closes on the line it opened.
    func close<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, bracket: &[uint8]) -> io.Result<()> {
        self.currentIndent -= 1
        if self.hasValue {
            self.newLine(writer, true)?
        }
        writer.writeAllBlocking(bracket)
    }
}

implement Default for PrettyFormatter<static> {
    func default() -> PrettyFormatter<static> { PrettyFormatter.new() }
}

implement<a> Formatter for PrettyFormatter<a> {
    func beginArray<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> { self.open(writer, b"[") }
    func endArray<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> { self.close(writer, b"]") }
    func beginArrayValue<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, first: bool) -> io.Result<()> { self.newLine(writer, first) }
    func endArrayValue<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> {
        let _ = writer
        self.hasValue = true
        Ok(())
    }
    func beginObject<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> { self.open(writer, b"{") }
    func endObject<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> { self.close(writer, b"}") }
    func beginObjectKey<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W, first: bool) -> io.Result<()> { self.newLine(writer, first) }
    func beginObjectValue<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> { writer.writeAllBlocking(b": ") }
    func endObjectValue<W: ?Sized + io.BlockingWriter>(&mut self, writer: &mut W) -> io.Result<()> {
        let _ = writer
        self.hasValue = true
        Ok(())
    }
}

/// Writes `value` in quotes, with what JSON needs escaped.
func writeEscapedStr<W: ?Sized + io.BlockingWriter, F: ?Sized + Formatter>(writer: &mut W, formatter: &mut F, value: &string) -> io.Result<()> {
    formatter.beginString(writer)?
    writeEscapedContents(writer, formatter, value)?
    formatter.endString(writer)
}

func writeEscapedContents<W: ?Sized + io.BlockingWriter, F: ?Sized + Formatter>(writer: &mut W, formatter: &mut F, value: &string) -> io.Result<()> {
    let bytes = value.asBytes()
    var start: uint = 0
    for (i, byte) in bytes.iter().enumerate() {
        // Everything else, non-ASCII text included, goes out as it is.
        if *byte >= 0x20 && *byte != b'"' && *byte != b'\\' {
            continue
        }
        if start < i {
            formatter.writeStringFragment(writer, &value[start..i])?
        }
        start = i + 1
        formatter.writeCharEscape(writer, match *byte {
            b'"' => CharEscape.Quote
            b'\\' => CharEscape.ReverseSolidus
            0x08 => CharEscape.Backspace
            b'\t' => CharEscape.Tab
            b'\n' => CharEscape.LineFeed
            0x0C => CharEscape.FormFeed
            b'\r' => CharEscape.CarriageReturn
            other => CharEscape.AsciiControl(other)
        })?
    }
    if start < bytes.len() {
        formatter.writeStringFragment(writer, &value[start..])?
    }
    Ok(())
}
