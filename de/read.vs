package de

import { Result as CoreResult } from "result"
import "io"
import { fromUtf8, fromUtf8Unchecked, Str } from "str"
import { Error, ErrorCode, Result } from "json/error"

/// Where JSON comes from: a string (`StrRead`), bytes (`SliceRead`) or a
/// reader (`IoRead`). Only this package can implement it.
public trait Read<de>: Sealed {
    /// Takes the next byte.
    func next(&mut self) -> Result<Option<uint8>>

    /// Looks at the next byte.
    func peek(&mut self) -> Result<Option<uint8>>

    /// Takes the byte that `peek` showed.
    func discard(&mut self)

    /// The place of the last byte taken. Finding it can be slow, so it's
    /// only for errors.
    func position(&self) -> Position

    /// The place of the byte that `peek` shows.
    func peekPosition(&self) -> Position

    /// How many bytes were taken.
    func byteOffset(&self) -> uint

    /// Reads the rest of a string whose opening quote was taken, undoing its
    /// escapes. It's borrowed from the input when there are none, and built
    /// in `scratch`, which must be empty, when there are.
    func parseStr<s>(&mut self, scratch: &s mut Vec<uint8>) -> Result<Reference<de, s, Str>>

    /// As `parseStr`, for bytes: they can be invalid UTF-8, and a lone
    /// surrogate escape is accepted.
    func parseStrRaw<s>(&mut self, scratch: &s mut Vec<uint8>) -> Result<Reference<de, s, [uint8]>>

    /// Skips the rest of a string.
    func ignoreStr(&mut self) -> Result<()>

    /// Reads the four digits of a `\u` escape.
    func decodeHexEscape(&mut self) -> Result<uint16>

    /// Called after an error, so that a stream stops there. Sets `failed`
    /// if this reader can't make sure of it alone.
    func setFailed(&mut self, failed: &mut bool)

    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    func beginRawBuffering(&mut self)

    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    func endRawBuffering(&mut self) -> Result<RawText<de>>
}

@cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
public enum RawText<de> {
    Borrowed(&de string)
    Owned(String)
}

internal trait Sealed {}

/// A place in the input.
public struct Position {
    /// Counts from 1.
    public line: uint
    /// Counts bytes from 1.
    public column: uint
}

/// Data from the input, or a copy with its escapes undone.
public enum Reference<b, c, T: ?Sized> {
    Borrowed(&b T)
    Copied(&c T)
}

/// Reads JSON from a string.
public struct StrRead<a> {
    delegate: SliceRead<a>
}

implement<a> StrRead<a> {
    public func new(s: &a string) -> StrRead<a> { StrRead { delegate: SliceRead.new(s.asBytes()) } }
}

/// Reads JSON from bytes, checking that its strings are UTF-8.
public struct SliceRead<a> {
    slice: &a [uint8]
    /// The index of the next byte.
    index: uint
    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    rawStart: uint
}

/// Reads JSON from a reader, a byte at a time: give it a `BufReader`.
public struct IoRead<R> {
    reader: R
    line: uint
    column: uint
    startOfLine: uint
    /// The byte `peek` showed, if it wasn't taken yet.
    peeked: Option<uint8>
    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    rawBuf: Option<Vec<uint8>>
}

implement<R: io.BlockingReader> IoRead<R> {
    @cfg(not(any(feature = "rawValue", feature = "arbitraryPrecision")))
    public func new(reader: R) -> IoRead<R> { IoRead { reader, line: 1, column: 0, startOfLine: 0, peeked: None } }

    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    public func new(reader: R) -> IoRead<R> { IoRead { reader, line: 1, column: 0, startOfLine: 0, peeked: None, rawBuf: None } }

    func pull(&mut self) -> Result<Option<uint8>> {
        var byte: [uint8; 1] = [0]
        loop {
            match self.reader.readBlocking(&mut byte) {
                Ok(0) => return Ok(None)
                Ok(_) => break
                Err(e) if e.kind() == io.ErrorKind.Interrupted => {}
                Err(e) => return Err(Error.io(e))
            }
        }
        if byte[0] == b'\n' {
            self.startOfLine += self.column + 1
            self.line += 1
            self.column = 0
        } else {
            self.column += 1
        }
        Ok(Some(byte[0]))
    }

    func parseInto(&mut self, scratch: &mut Vec<uint8>, validate: bool) -> Result<()> {
        loop {
            let ch = nextOrEof(self)?
            if !isEscape(ch, true) {
                scratch.push(ch)
                continue
            }
            match ch {
                b'"' => return Ok(())
                b'\\' => parseEscape(self, validate, scratch)?
                _ => {
                    if validate {
                        return Err(errorAt(self, ErrorCode.ControlCharacterWhileParsingString))
                    }
                    scratch.push(ch)
                }
            }
        }
    }
}

implement<R> Sealed for IoRead<R> {}

implement<de, R: io.BlockingReader> Read<de> for IoRead<R> {
    @inline
    func next(&mut self) -> Result<Option<uint8>> {
        let got = match self.peeked.take() {
            Some(ch) => Some(ch)
            None => self.pull()?
        }
        @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
        if let (Some(ch), Some(buf)) = (got, &mut self.rawBuf) {
            buf.push(ch)
        }
        Ok(got)
    }

    @inline
    func peek(&mut self) -> Result<Option<uint8>> {
        if self.peeked.isNone() {
            self.peeked = self.pull()?
        }
        Ok(self.peeked)
    }

    @inline
    func discard(&mut self) {
        let taken = self.peeked.take()
        @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
        if let (Some(ch), Some(buf)) = (taken, &mut self.rawBuf) {
            buf.push(ch)
        }
    }

    func position(&self) -> Position { Position { line: self.line, column: self.column } }

    // `peek` moves the position, so it's right already.
    func peekPosition(&self) -> Position { Position { line: self.line, column: self.column } }

    func byteOffset(&self) -> uint {
        let pulled = self.startOfLine + self.column
        if self.peeked.isSome() { pulled - 1 } else { pulled }
    }

    func parseStr<s>(&mut self, scratch: &s mut Vec<uint8>) -> Result<Reference<de, s, Str>> {
        self.parseInto(scratch, true)?
        let bytes: &s [uint8] = scratch
        Ok(Reference.Copied(asStr(&self.position(), bytes)?))
    }

    func parseStrRaw<s>(&mut self, scratch: &s mut Vec<uint8>) -> Result<Reference<de, s, [uint8]>> {
        self.parseInto(scratch, false)?
        let bytes: &s [uint8] = scratch
        Ok(Reference.Copied(bytes))
    }

    func ignoreStr(&mut self) -> Result<()> {
        loop {
            let ch = nextOrEof(self)?
            if !isEscape(ch, true) {
                continue
            }
            match ch {
                b'"' => return Ok(())
                b'\\' => ignoreEscape(self)?
                _ => return Err(errorAt(self, ErrorCode.ControlCharacterWhileParsingString))
            }
        }
    }

    func decodeHexEscape(&mut self) -> Result<uint16> {
        let digits = [nextOrEof(self)?, nextOrEof(self)?, nextOrEof(self)?, nextOrEof(self)?]
        match decodeFourHexDigits(&digits) {
            Some(n) => Ok(n)
            None => Err(errorAt(self, ErrorCode.InvalidEscape))
        }
    }

    func setFailed(&mut self, failed: &mut bool) { *failed = true }

    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    func beginRawBuffering(&mut self) { self.rawBuf = Some(Vec.new()) }

    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    func endRawBuffering(&mut self) -> Result<RawText<de>> {
        let buf = self.rawBuf.take().unwrapOr(Vec.new())
        match String.fromUtf8(buf) {
            Ok(s) => Ok(RawText.Owned(s))
            Err(_) => Err(Error.syntax(ErrorCode.InvalidUnicodeCodePoint, self.line, self.column))
        }
    }
}

implement<a> SliceRead<a> {
    @cfg(not(any(feature = "rawValue", feature = "arbitraryPrecision")))
    public func new(slice: &a [uint8]) -> SliceRead<a> { SliceRead { slice, index: 0 } }

    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    public func new(slice: &a [uint8]) -> SliceRead<a> { SliceRead { slice, index: 0, rawStart: 0 } }

    func positionOf(&self, i: uint) -> Position {
        var line: uint = 1
        var startOfLine: uint = 0
        for (k, b) in self.slice[..i].iter().enumerate() {
            if *b == b'\n' {
                line += 1
                startOfLine = k + 1
            }
        }
        Position { line, column: i - startOfLine }
    }

    /// Moves to the next quote, backslash or control character, or the end.
    func skipToEscape(&mut self, forbidControl: bool) {
        let slice = self.slice
        var i = self.index
        // Eight bytes at a time: a borrow out of a byte marks one that was
        // below what's subtracted (Mycroft's trick).
        if forbidControl {
            let ones: uint64 = 0x0101010101010101
            while i + 8 <= slice.len() {
                let word = uint64.fromLeBytes([
                    slice[i], slice[i + 1], slice[i + 2], slice[i + 3],
                    slice[i + 4], slice[i + 5], slice[i + 6], slice[i + 7]
                ])
                let control = word.wrappingSub(ones * 0x20) & !word
                let quote = word ^ (ones * 0x22)
                let backslash = word ^ (ones * 0x5C)
                let found = (control | (quote.wrappingSub(ones) & !quote) | (backslash.wrappingSub(ones) & !backslash)) & (ones << 7)
                if found != 0 {
                    self.index = i + (found.trailingZeros() / 8) as uint
                    return
                }
                i += 8
            }
        }
        while i < slice.len() && !isEscape(slice[i], forbidControl) {
            i += 1
        }
        self.index = i
    }

    func parseStrBytes<s>(&mut self, scratch: &s mut Vec<uint8>, validate: bool) -> Result<Reference<a, s, [uint8]>> {
        let slice = self.slice
        // The first byte not in `scratch` yet.
        var start = self.index
        loop {
            self.skipToEscape(validate)
            if self.index == slice.len() {
                return Err(errorAt(self, ErrorCode.EofWhileParsingString))
            }
            let run = &slice[start..self.index]
            let ch = slice[self.index]
            self.index += 1
            match ch {
                b'"' => {
                    if scratch.isEmpty() {
                        return Ok(Reference.Borrowed(run))
                    }
                    scratch.extendFromSlice(run)
                    let bytes: &s [uint8] = scratch
                    return Ok(Reference.Copied(bytes))
                }
                b'\\' => {
                    scratch.extendFromSlice(run)
                    parseEscape(self, validate, scratch)?
                    start = self.index
                }
                _ => return Err(errorAt(self, ErrorCode.ControlCharacterWhileParsingString))
            }
        }
    }
}

implement<a> Sealed for SliceRead<a> {}

implement<a> Read<a> for SliceRead<a> {
    @inline
    func next(&mut self) -> Result<Option<uint8>> {
        if self.index < self.slice.len() {
            let ch = self.slice[self.index]
            self.index += 1
            Ok(Some(ch))
        } else {
            Ok(None)
        }
    }

    @inline
    func peek(&mut self) -> Result<Option<uint8>> {
        if self.index < self.slice.len() { Ok(Some(self.slice[self.index])) } else { Ok(None) }
    }

    @inline
    func discard(&mut self) { self.index += 1 }

    func position(&self) -> Position { self.positionOf(self.index) }

    // At the end, the last call may have been `next`, which took the last
    // byte.
    func peekPosition(&self) -> Position { self.positionOf((self.index + 1).min(self.slice.len())) }

    func byteOffset(&self) -> uint { self.index }

    func parseStr<s>(&mut self, scratch: &s mut Vec<uint8>) -> Result<Reference<a, s, Str>> {
        match self.parseStrBytes(scratch, true)? {
            Reference.Borrowed(b) => Ok(Reference.Borrowed(asStr(&self.position(), b)?))
            Reference.Copied(b) => Ok(Reference.Copied(asStr(&self.position(), b)?))
        }
    }

    func parseStrRaw<s>(&mut self, scratch: &s mut Vec<uint8>) -> Result<Reference<a, s, [uint8]>> {
        self.parseStrBytes(scratch, false)
    }

    func ignoreStr(&mut self) -> Result<()> {
        loop {
            self.skipToEscape(true)
            if self.index == self.slice.len() {
                return Err(errorAt(self, ErrorCode.EofWhileParsingString))
            }
            match self.slice[self.index] {
                b'"' => {
                    self.index += 1
                    return Ok(())
                }
                b'\\' => {
                    self.index += 1
                    ignoreEscape(self)?
                }
                _ => return Err(errorAt(self, ErrorCode.ControlCharacterWhileParsingString))
            }
        }
    }

    func decodeHexEscape(&mut self) -> Result<uint16> {
        if self.index + 4 > self.slice.len() {
            self.index = self.slice.len()
            return Err(errorAt(self, ErrorCode.EofWhileParsingString))
        }
        let digits = &self.slice[self.index..self.index + 4]
        self.index += 4
        match decodeFourHexDigits(digits) {
            Some(n) => Ok(n)
            None => Err(errorAt(self, ErrorCode.InvalidEscape))
        }
    }

    // Cutting the input short makes everything after this the end.
    func setFailed(&mut self, failed: &mut bool) {
        let _ = failed
        self.slice = &self.slice[..self.index]
    }

    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    func beginRawBuffering(&mut self) { self.rawStart = self.index }

    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    func endRawBuffering(&mut self) -> Result<RawText<a>> {
        let raw = &self.slice[self.rawStart..self.index]
        Ok(RawText.Borrowed(asStr(&self.position(), raw)?))
    }
}

implement<a> Sealed for StrRead<a> {}

implement<a> Read<a> for StrRead<a> {
    @inline
    func next(&mut self) -> Result<Option<uint8>> { self.delegate.next() }
    @inline
    func peek(&mut self) -> Result<Option<uint8>> { self.delegate.peek() }
    @inline
    func discard(&mut self) { self.delegate.discard() }
    func position(&self) -> Position { self.delegate.position() }
    func peekPosition(&self) -> Position { self.delegate.peekPosition() }
    func byteOffset(&self) -> uint { self.delegate.byteOffset() }

    func parseStr<s>(&mut self, scratch: &s mut Vec<uint8>) -> Result<Reference<a, s, Str>> {
        // Safety: the input is a string, cut only at ASCII characters, and
        // the escapes were checked while they were undone.
        match self.delegate.parseStrBytes(scratch, true)? {
            Reference.Borrowed(b) => Ok(Reference.Borrowed(unsafe { fromUtf8Unchecked(b) }))
            Reference.Copied(b) => Ok(Reference.Copied(unsafe { fromUtf8Unchecked(b) }))
        }
    }

    func parseStrRaw<s>(&mut self, scratch: &s mut Vec<uint8>) -> Result<Reference<a, s, [uint8]>> {
        self.delegate.parseStrRaw(scratch)
    }

    func ignoreStr(&mut self) -> Result<()> { self.delegate.ignoreStr() }
    func decodeHexEscape(&mut self) -> Result<uint16> { self.delegate.decodeHexEscape() }
    func setFailed(&mut self, failed: &mut bool) { self.delegate.setFailed(failed) }

    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    func beginRawBuffering(&mut self) { self.delegate.beginRawBuffering() }

    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    func endRawBuffering(&mut self) -> Result<RawText<a>> {
        let raw = &self.delegate.slice[self.delegate.rawStart..self.delegate.index]
        Ok(RawText.Borrowed(unsafe { fromUtf8Unchecked(raw) }))
    }
}

implement<a, R: Sealed> Sealed for &a mut R {}

implement<a, de, R: Read<de>> Read<de> for &a mut R {
    func next(&mut self) -> Result<Option<uint8>> { (**self).next() }
    func peek(&mut self) -> Result<Option<uint8>> { (**self).peek() }
    func discard(&mut self) { (**self).discard() }
    func position(&self) -> Position { (**self).position() }
    func peekPosition(&self) -> Position { (**self).peekPosition() }
    func byteOffset(&self) -> uint { (**self).byteOffset() }
    func parseStr<s>(&mut self, scratch: &s mut Vec<uint8>) -> Result<Reference<de, s, Str>> { (**self).parseStr(scratch) }
    func parseStrRaw<s>(&mut self, scratch: &s mut Vec<uint8>) -> Result<Reference<de, s, [uint8]>> { (**self).parseStrRaw(scratch) }
    func ignoreStr(&mut self) -> Result<()> { (**self).ignoreStr() }
    func decodeHexEscape(&mut self) -> Result<uint16> { (**self).decodeHexEscape() }
    func setFailed(&mut self, failed: &mut bool) { (**self).setFailed(failed) }

    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    func beginRawBuffering(&mut self) { (**self).beginRawBuffering() }

    @cfg(any(feature = "rawValue", feature = "arbitraryPrecision"))
    func endRawBuffering(&mut self) -> Result<RawText<de>> { (**self).endRawBuffering() }
}

/// Whether `ch` ends a run of plain characters in a string.
@inline
func isEscape(ch: uint8, controlToo: bool) -> bool { ch == b'"' || ch == b'\\' || (controlToo && ch < 0x20) }

func errorAt<de, R: Read<de>>(read: &R, code: ErrorCode) -> Error {
    let position = read.position()
    Error.syntax(code, position.line, position.column)
}

func nextOrEof<de, R: Read<de>>(read: &mut R) -> Result<uint8> {
    match read.next()? {
        Some(b) => Ok(b)
        None => Err(errorAt(read, ErrorCode.EofWhileParsingString))
    }
}

func peekOrEof<de, R: Read<de>>(read: &mut R) -> Result<uint8> {
    match read.peek()? {
        Some(b) => Ok(b)
        None => Err(errorAt(read, ErrorCode.EofWhileParsingString))
    }
}

/// Checks that a string just read, whose closing quote is at `position`, is
/// UTF-8. The error points at the first bad byte, or near it when the string
/// had escapes.
func asStr<s>(position: &Position, bytes: &s [uint8]) -> Result<&s string> {
    match fromUtf8(bytes) {
        Ok(s) => Ok(s)
        Err(e) => {
            let column = position.column.saturatingSub(bytes.len() - e.validUpTo())
            Err(Error.syntax(ErrorCode.InvalidUnicodeCodePoint, position.line, column))
        }
    }
}

/// Undoes an escape whose backslash was taken.
func parseEscape<de, R: Read<de>>(read: &mut R, validate: bool, scratch: &mut Vec<uint8>) -> Result<()> {
    match nextOrEof(read)? {
        b'"' => scratch.push(b'"')
        b'\\' => scratch.push(b'\\')
        b'/' => scratch.push(b'/')
        b'b' => scratch.push(0x08)
        b'f' => scratch.push(0x0C)
        b'n' => scratch.push(b'\n')
        b'r' => scratch.push(b'\r')
        b't' => scratch.push(b'\t')
        b'u' => return parseUnicodeEscape(read, validate, scratch)
        _ => return Err(errorAt(read, ErrorCode.InvalidEscape))
    }
    Ok(())
}

/// Undoes a `\u` escape.
///
/// Characters past U+FFFF are two escapes, a surrogate pair. A string needs
/// both halves; `validate` is false for bytes, which take either alone.
func parseUnicodeEscape<de, R: Read<de>>(read: &mut R, validate: bool, scratch: &mut Vec<uint8>) -> Result<()> {
    var high = read.decodeHexEscape()?
    if validate && high >= 0xDC00 && high <= 0xDFFF {
        return Err(errorAt(read, ErrorCode.LoneLeadingSurrogateInHexEscape))
    }
    loop {
        if high < 0xD800 || high > 0xDBFF {
            pushCodePoint(high as uint32, scratch)
            return Ok(())
        }
        if peekOrEof(read)? != b'\\' {
            if validate {
                read.discard()
                return Err(errorAt(read, ErrorCode.UnexpectedEndOfHexEscape))
            }
            pushCodePoint(high as uint32, scratch)
            return Ok(())
        }
        read.discard()
        if peekOrEof(read)? != b'u' {
            if validate {
                read.discard()
                return Err(errorAt(read, ErrorCode.UnexpectedEndOfHexEscape))
            }
            pushCodePoint(high as uint32, scratch)
            // The backslash just taken starts another escape. It isn't `\u`,
            // so this goes one level deep at most.
            return parseEscape(read, validate, scratch)
        }
        read.discard()
        let low = read.decodeHexEscape()?
        if low >= 0xDC00 && low <= 0xDFFF {
            let n = (((high - 0xD800) as uint32) << 10 | (low - 0xDC00) as uint32) + 0x10000
            pushCodePoint(n, scratch)
            return Ok(())
        }
        if validate {
            return Err(errorAt(read, ErrorCode.LoneLeadingSurrogateInHexEscape))
        }
        pushCodePoint(high as uint32, scratch)
        // `low` may start a pair of its own.
        high = low
    }
}

/// Encodes a code point as UTF-8, surrogates too.
func pushCodePoint(n: uint32, scratch: &mut Vec<uint8>) {
    if n < 0x80 {
        scratch.push(n as uint8)
        return
    }
    if n < 0x800 {
        scratch.push((n >> 6) as uint8 | 0xC0)
    } else {
        if n < 0x10000 {
            scratch.push((n >> 12) as uint8 | 0xE0)
        } else {
            scratch.push((n >> 18) as uint8 | 0xF0)
            scratch.push((n >> 12 & 0x3F) as uint8 | 0x80)
        }
        scratch.push((n >> 6 & 0x3F) as uint8 | 0x80)
    }
    scratch.push((n & 0x3F) as uint8 | 0x80)
}

/// Skips an escape whose backslash was taken. Whether its surrogates pair up
/// isn't checked: that depends on whether it's text or bytes, and nobody
/// will know.
func ignoreEscape<de, R: Read<de>>(read: &mut R) -> Result<()> {
    match nextOrEof(read)? {
        b'"' | b'\\' | b'/' | b'b' | b'f' | b'n' | b'r' | b't' => Ok(())
        b'u' => {
            read.decodeHexEscape()?
            Ok(())
        }
        _ => Err(errorAt(read, ErrorCode.InvalidEscape))
    }
}

func decodeFourHexDigits(digits: &[uint8]) -> Option<uint16> {
    var n: uint16 = 0
    for d in digits {
        let value = match *d {
            b'0'..=b'9' => *d - b'0'
            b'a'..=b'f' => *d - b'a' + 10
            b'A'..=b'F' => *d - b'A' + 10
            _ => return None
        }
        n = n << 4 | value as uint16
    }
    Some(n)
}
