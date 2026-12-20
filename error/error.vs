/// What goes wrong reading or writing JSON, and where.
package error

import { Box } from "boxed"
import { Error as StdError } from "error"
import "fmt"
import "io"
import { Result as CoreResult } from "result"
import { Error as DeError, Expected, Unexpected } from "serial/de"
import { Error as SerError } from "serial/ser"
import { formatF64 } from "json/ser"

/// Any error from reading or writing JSON.
///
/// It's one pointer wide, so a `Result` of a small value stays small.
public struct Error {
    inner: Box<ErrorImpl>
}

/// A result whose error is a JSON `Error`.
public type Result<T> = CoreResult<T, Error>

struct ErrorImpl {
    code: ErrorCode
    line: uint
    column: uint
}

/// What kind of thing went wrong.
@derive(Clone, Copy, PartialEq, Eq, Debug)
public enum Category {
    /// Reading or writing bytes failed.
    Io
    /// The input isn't JSON.
    Syntax
    /// The input is JSON, but not of the type that was asked for: a string
    /// where a number was wanted, or a missing field.
    Data
    /// The input ended too early. A stream may have the rest later.
    Eof
}

internal enum ErrorCode {
    /// Anything a type's `Serialize` or `Deserialize` says.
    Message(string)
    Io(io.Error)
    EofWhileParsingList
    EofWhileParsingObject
    EofWhileParsingString
    EofWhileParsingValue
    ExpectedColon
    ExpectedListCommaOrEnd
    ExpectedObjectCommaOrEnd
    ExpectedSomeIdent
    ExpectedSomeValue
    ExpectedDoubleQuote
    InvalidEscape
    InvalidNumber
    NumberOutOfRange
    InvalidUnicodeCodePoint
    ControlCharacterWhileParsingString
    KeyMustBeAString
    ExpectedNumericKey
    FloatKeyMustBeFinite
    LoneLeadingSurrogateInHexEscape
    TrailingComma
    TrailingCharacters
    UnexpectedEndOfHexEscape
    RecursionLimitExceeded
}

implement Error {
    /// The line the error was found on, counting from 1, or 0 when it isn't
    /// about a place in the input.
    public func line(&self) -> uint { self.inner.line }

    /// The column the error was found at, counting bytes from 1. Column 0 is
    /// possible, when the problem is the line break before the line.
    public func column(&self) -> uint { self.inner.column }

    /// What kind of error this is.
    public func classify(&self) -> Category {
        match &self.inner.code {
            ErrorCode.Message(_) => Category.Data
            ErrorCode.Io(_) => Category.Io
            ErrorCode.EofWhileParsingList
            | ErrorCode.EofWhileParsingObject
            | ErrorCode.EofWhileParsingString
            | ErrorCode.EofWhileParsingValue => Category.Eof
            _ => Category.Syntax
        }
    }

    /// Whether reading or writing bytes failed.
    public func isIo(&self) -> bool { self.classify() == Category.Io }

    /// Whether the input isn't JSON.
    public func isSyntax(&self) -> bool { self.classify() == Category.Syntax }

    /// Whether the input is JSON of the wrong type.
    public func isData(&self) -> bool { self.classify() == Category.Data }

    /// Whether the input ended too early.
    public func isEof(&self) -> bool { self.classify() == Category.Eof }

    /// The kind of the I/O error behind this one, if there is one.
    public func ioErrorKind(&self) -> Option<io.ErrorKind> {
        match &self.inner.code {
            ErrorCode.Io(e) => Some(e.kind())
            _ => None
        }
    }

    internal func syntax(code: ErrorCode, line: uint, column: uint) -> Error {
        Error { inner: Box.new(ErrorImpl { code, line, column }) }
    }

    /// `?` can't do this by itself: a `From` besides `Error`'s own would leave
    /// the error of a visitor's generic methods unknown.
    internal func io(e: io.Error) -> Error { Error.syntax(ErrorCode.Io(e), 0, 0) }

    /// Says where an error from a type's `Deserialize` happened: the type
    /// can't know, so the parser fills it in.
    internal func fixPosition(self, line: uint, column: uint) -> Error {
        if self.inner.line != 0 {
            return self
        }
        var inner = self.inner
        inner.line = line
        inner.column = column
        Error { inner }
    }

    internal func needsPosition(&self) -> bool { self.inner.line == 0 }
}

implement From<Error> for io.Error {
    func from(e: Error) -> io.Error {
        let kind = match e.classify() {
            Category.Io => {
                let inner = Box.intoInner(e.inner)
                return match inner.code {
                    ErrorCode.Io(source) => source
                    _ => unreachable()
                }
            }
            Category.Eof => io.ErrorKind.UnexpectedEof
            Category.Syntax | Category.Data => io.ErrorKind.InvalidData
        }
        io.Error.wrap(kind, e)
    }
}

implement fmt.Display for ErrorCode {
    func fmt(&self, f: &mut fmt.Formatter) raises fmt.Error {
        f.writeStr(match self {
            ErrorCode.Message(msg) => msg.asStr()
            ErrorCode.Io(e) => return fmt.Display.fmt(e, f)?
            ErrorCode.EofWhileParsingList => "EOF while parsing a list"
            ErrorCode.EofWhileParsingObject => "EOF while parsing an object"
            ErrorCode.EofWhileParsingString => "EOF while parsing a string"
            ErrorCode.EofWhileParsingValue => "EOF while parsing a value"
            ErrorCode.ExpectedColon => "expected `:`"
            ErrorCode.ExpectedListCommaOrEnd => "expected `,` or `]`"
            ErrorCode.ExpectedObjectCommaOrEnd => "expected `,` or `}`"
            ErrorCode.ExpectedSomeIdent => "expected ident"
            ErrorCode.ExpectedSomeValue => "expected value"
            ErrorCode.ExpectedDoubleQuote => "expected `\"`"
            ErrorCode.InvalidEscape => "invalid escape"
            ErrorCode.InvalidNumber => "invalid number"
            ErrorCode.NumberOutOfRange => "number out of range"
            ErrorCode.InvalidUnicodeCodePoint => "invalid unicode code point"
            ErrorCode.ControlCharacterWhileParsingString => "control character (\\u0000-\\u001F) found while parsing a string"
            ErrorCode.KeyMustBeAString => "key must be a string"
            ErrorCode.ExpectedNumericKey => "invalid value: expected key to be a number in quotes"
            ErrorCode.FloatKeyMustBeFinite => "float key must be finite (got NaN or +/-inf)"
            ErrorCode.LoneLeadingSurrogateInHexEscape => "lone leading surrogate in hex escape"
            ErrorCode.TrailingComma => "trailing comma"
            ErrorCode.TrailingCharacters => "trailing characters"
            ErrorCode.UnexpectedEndOfHexEscape => "unexpected end of hex escape"
            ErrorCode.RecursionLimitExceeded => "recursion limit exceeded"
        })?
    }
}

implement fmt.Display for Error {
    func fmt(&self, f: &mut fmt.Formatter) raises fmt.Error {
        if self.inner.line == 0 {
            fmt.Display.fmt(&self.inner.code, f)?
        } else {
            write(f, "{} at line {} column {}", self.inner.code, self.inner.line, self.inner.column)?
        }
    }
}

// `unwrap` shows this one, so it's kept short.
implement fmt.Debug for Error {
    func fmt(&self, f: &mut fmt.Formatter) raises fmt.Error {
        let text = format("{}", self.inner.code)
        write(f, "Error({text:?}, line: {}, column: {})", self.inner.line, self.inner.column)?
    }
}

implement StdError for Error {
    func source(&self) -> Option<&dyn StdError> {
        match &self.inner.code {
            ErrorCode.Io(e) => e.source()
            _ => None
        }
    }
}

implement DeError for Error {
    func custom<T: fmt.Display>(msg: T) -> Error { makeError(format("{msg}")) }

    func invalidType(unexp: Unexpected, exp: &dyn Expected) -> Error {
        makeError(format("invalid type: {}, expected {exp}", JsonUnexpected(unexp)))
    }

    func invalidValue(unexp: Unexpected, exp: &dyn Expected) -> Error {
        makeError(format("invalid value: {}, expected {exp}", JsonUnexpected(unexp)))
    }
}

implement SerError for Error {
    func custom<T: fmt.Display>(msg: T) -> Error { makeError(format("{msg}")) }
}

/// `Unexpected` in JSON's words: `null` rather than "unit value".
struct JsonUnexpected<a>(Unexpected<a>)

implement<a> fmt.Display for JsonUnexpected<a> {
    func fmt(&self, f: &mut fmt.Formatter) raises fmt.Error {
        match self.0 {
            Unexpected.Unit => f.writeStr("null")?
            Unexpected.Float(x) => write(f, "floating point `{}`", formatF64(x).asStr())?
            other => fmt.Display.fmt(&other, f)?
        }
    }
}

/// Makes a message into an error. A message that already ends in a place,
/// because it was a JSON error turned into text on the way, keeps it.
func makeError(msg: string) -> Error {
    match lineAndColumn(&msg) {
        Some((end, line, column)) => {
            var msg = msg
            msg.truncate(end)
            Error.syntax(ErrorCode.Message(msg), line, column)
        }
        None => Error.syntax(ErrorCode.Message(msg), 0, 0)
    }
}

/// Splits "… at line L column C" into where the suffix starts, L and C.
func lineAndColumn(msg: &string) -> Option<(uint, uint, uint)> {
    let start = msg.rfind(" at line ")?
    let (line, column) = msg[start + " at line ".len()..].splitOnce(" column ")?
    if !isDigits(line) || !isDigits(column) {
        return None
    }
    Some((start, line.parse().ok()?, column.parse().ok()?))
}

func isDigits(s: &string) -> bool { !s.isEmpty() && s.bytes().all(func(b) { b.isAsciiDigit() }) }
