package de

import "fmt"
import { fromUtf8Unchecked } from "str"
import { Visitor } from "serial/de"
import { ErrorCode, Error } from "json/error"

// Reading numbers. One with no fraction or exponent stays an integer if it
// fits `uint64` or `int64`. The rest become the nearest float, rounded
// correctly whatever their length.

/// Powers of ten that a `float64` holds exactly.
const exactPowers: &static [float64] = &[
    1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11,
    1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22
]

/// Whether `n * 10 + digit` is more than a `uint64` holds.
@inline
func overflows(n: uint64, digit: uint64) -> bool {
    n >= uint64.MAX / 10 && (n > uint64.MAX / 10 || digit > uint64.MAX % 10)
}

implement<de, R: Read<de>> Deserializer<R> {
    // The visitors here can be for any lifetime, since numbers borrow nothing.

    internal func deserializeNumber<any, V: Visitor<any>>(&mut self, visitor: V) raises Error -> V.Value {
        let value = match self.peekValue()? {
            b'-' | b'0'..=b'9' => self.parseAnyNumber()?.visit(visitor)
            _ => raise self.peekInvalidType(&visitor)
        }
        self.placed(value)?
    }

    internal func readF32<any, V: Visitor<any>>(&mut self, visitor: V) raises Error -> V.Value {
        self.singlePrecision = true
        let value = self.deserializeNumber(visitor)
        self.singlePrecision = false
        value?
    }

    internal func readI128<any, V: Visitor<any>>(&mut self, visitor: V) raises Error -> V.Value {
        let negative = self.peekValue()? == b'-'
        if negative {
            self.eatChar()
        }
        let digits = self.scanInteger128(negative)?
        let n = try { digits.parse<int128>()? } except { raise self.error(ErrorCode.NumberOutOfRange) }
        self.placed(visitor.visitI128(n))?
    }

    internal func readU128<any, V: Visitor<any>>(&mut self, visitor: V) raises Error -> V.Value {
        if self.peekValue()? == b'-' {
            raise self.peekError(ErrorCode.NumberOutOfRange)
        }
        let digits = self.scanInteger128(false)?
        let n = try { digits.parse<uint128>()? } except { raise self.error(ErrorCode.NumberOutOfRange) }
        self.placed(visitor.visitU128(n))?
    }

    /// Reads a number that's all of an object's key, with `read`.
    internal func wholeKey<T, F: for<a> FnOnce(&a mut Deserializer<R>) raises Error -> T>(&mut self, read: F) raises Error -> T {
        match self.peek()? {
            Some(b'0'..=b'9' | b'-') => {}
            _ => raise Error.syntax(ErrorCode.ExpectedNumericKey, 0, 0)
        }
        let value = read(self)?
        if self.peek()?.isSome() {
            raise Error.syntax(ErrorCode.ExpectedNumericKey, 0, 0)
        }
        value
    }

    /// Reads a number whose first character was seen.
    func parseAnyNumber(&mut self) raises Error -> ParserNumber {
        if self.peekOrNull()? == b'-' {
            self.eatChar()
            return self.parseInteger(false)?
        }
        self.parseInteger(true)?
    }

    /// Reads a number that's all of the input.
    internal func parseWholeNumber(&mut self) raises Error -> ParserNumber {
        let value = match self.peek()? {
            None => raise self.peekError(ErrorCode.EofWhileParsingValue)
            Some(b'-' | b'0'..=b'9') => self.parseAnyNumber()
            Some(_) => raise self.peekError(ErrorCode.InvalidNumber)
        }
        if self.peek()?.isSome() {
            raise self.peekError(ErrorCode.InvalidNumber)
        }
        value?
    }

    func parseInteger(&mut self, positive: bool) raises Error -> ParserNumber {
        match self.read.next()? {
            None => raise self.error(ErrorCode.EofWhileParsingValue)
            Some(b'0') => {
                // Nothing but a lone zero starts with one.
                if let b'0'..=b'9' = self.peekOrNull()? {
                    raise self.peekError(ErrorCode.InvalidNumber)
                }
                self.parseNumber(positive, 0)?
            }
            Some(b @ b'1'..=b'9') => {
                var significand = (b - b'0') as uint64
                loop {
                    let b = self.peekOrNull()?
                    if !b.isAsciiDigit() {
                        return self.parseNumber(positive, significand)?
                    }
                    let digit = (b - b'0') as uint64
                    if overflows(significand, digit) {
                        return ParserNumber.F64(self.parseLongInteger(positive, significand)?)
                    }
                    self.eatChar()
                    significand = significand * 10 + digit
                }
            }
            Some(_) => raise self.error(ErrorCode.InvalidNumber)
        }
    }

    /// Reads what's after the integer part.
    func parseNumber(&mut self, positive: bool, significand: uint64) raises Error -> ParserNumber {
        match self.peekOrNull()? {
            b'.' => ParserNumber.F64(self.parseDecimal(positive, significand)?)
            b'e' | b'E' => ParserNumber.F64(self.parseExponent(positive, significand, 0)?)
            _ => {
                if positive {
                    return ParserNumber.U64(significand)
                }
                let negated = (significand as int64).wrappingNeg()
                // Too low for an integer, or `-0`, which only a float has.
                if negated >= 0 {
                    return ParserNumber.F64(-(significand as float64))
                }
                ParserNumber.I64(negated)
            }
        }
    }

    func parseDecimal(&mut self, positive: bool, significand: uint64) raises Error -> float64 {
        self.eatChar()
        var significand = significand
        var exponent: int32 = 0
        loop {
            let b = self.peekOrNull()?
            if !b.isAsciiDigit() {
                break
            }
            let digit = (b - b'0') as uint64
            if overflows(significand, digit) {
                return self.parseLongFraction(positive, significand, (-exponent) as uint)?
            }
            self.eatChar()
            significand = significand * 10 + digit
            exponent -= 1
        }
        if exponent == 0 {
            raise self.missingDigit()?
        }
        match self.peekOrNull()? {
            b'e' | b'E' => self.parseExponent(positive, significand, exponent)?
            _ => self.floatFromParts(positive, significand, exponent)?
        }
    }

    /// The error for a point with no digits after it.
    func missingDigit(&mut self) raises Error -> Error {
        match self.peek()? {
            Some(_) => self.peekError(ErrorCode.InvalidNumber)
            None => self.peekError(ErrorCode.EofWhileParsingValue)
        }
    }

    func parseExponent(&mut self, positive: bool, significand: uint64, startingExponent: int32) raises Error -> float64 {
        match self.scanExponent()? {
            (e, false) => self.floatFromParts(positive, significand, startingExponent.saturatingAdd(e))?
            (e, true) => self.hugeExponent(positive, significand == 0, e > 0)?
        }
    }

    /// Reads an exponent. The second part is whether it's too big for the
    /// first, which is then only a sign.
    func scanExponent(&mut self) raises Error -> (int32, bool) {
        self.eatChar()
        var sign: int32 = 1
        match self.peekOrNull()? {
            b'+' => self.eatChar()
            b'-' => {
                self.eatChar()
                sign = -1
            }
            _ => {}
        }
        var exponent: int32 = match self.read.next()? {
            Some(b @ b'0'..=b'9') => (b - b'0') as int32
            Some(_) => raise self.error(ErrorCode.InvalidNumber)
            None => raise self.error(ErrorCode.EofWhileParsingValue)
        }
        loop {
            let b = self.peekOrNull()?
            if !b.isAsciiDigit() {
                return (sign * exponent, false)
            }
            self.eatChar()
            match exponent.checkedMul(10).andThen(func(e) { e.checkedAdd((b - b'0') as int32) }) {
                Some(e) => exponent = e
                None => return (sign, true)
            }
        }
    }

    /// Finishes a number whose exponent is past all reason.
    func hugeExponent(&mut self, positive: bool, isZero: bool, positiveExponent: bool) raises Error -> float64 {
        if !isZero && positiveExponent {
            raise self.error(ErrorCode.NumberOutOfRange)
        }
        while self.peekOrNull()?.isAsciiDigit() {
            self.eatChar()
        }
        if positive { 0.0 } else { -0.0 }
    }

    /// `significand * 10^exponent`, where the significand is exact.
    func floatFromParts(&mut self, positive: bool, significand: uint64, exponent: int32) raises Error -> float64 {
        // Both are exact as floats, so one operation rounds once.
        if !self.singlePrecision && significand <= 1 << 53 && exponent >= -22 && exponent <= 22 {
            let power = exactPowers[exponent.unsignedAbs() as uint]
            let x = if exponent < 0 { significand as float64 / power } else { significand as float64 * power }
            return if positive { x } else { -x }
        }
        self.scratch.clear()
        let _ = write(&mut Digits { out: &mut self.scratch }, "{significand}")
        self.floatFromScratch(positive, exponent)?
    }

    // A number with more digits than a `uint64` holds. They're collected in
    // `scratch`, without the point, which moves into the exponent.

    func parseLongInteger(&mut self, positive: bool, significand: uint64) raises Error -> float64 {
        self.scratch.clear()
        let _ = write(&mut Digits { out: &mut self.scratch }, "{significand}")
        self.scanDigits()?
        match self.peekOrNull()? {
            b'.' => {
                self.eatChar()
                let fraction = self.scanDigits()?
                if fraction == 0 {
                    raise self.missingDigit()?
                }
                self.finishLong(positive, fraction)?
            }
            _ => self.finishLong(positive, 0)?
        }
    }

    func parseLongFraction(&mut self, positive: bool, significand: uint64, fraction: uint) raises Error -> float64 {
        self.scratch.clear()
        let _ = write(&mut Digits { out: &mut self.scratch }, "{significand}")
        let more = self.scanDigits()?
        self.finishLong(positive, fraction + more)?
    }

    /// Collects digits, and counts them.
    func scanDigits(&mut self) raises Error -> uint {
        var count: uint = 0
        loop {
            let b = self.peekOrNull()?
            if !b.isAsciiDigit() {
                return count
            }
            self.eatChar()
            self.scratch.push(b)
            count += 1
        }
    }

    func finishLong(&mut self, positive: bool, fraction: uint) raises Error -> float64 {
        var exponent: int32 = 0
        if let b'e' | b'E' = self.peekOrNull()? {
            match self.scanExponent()? {
                (e, false) => exponent = e
                (e, true) => {
                    let isZero = self.scratch.iter().all(func(b) { *b == b'0' })
                    return self.hugeExponent(positive, isZero, e > 0)?
                }
            }
        }
        let fraction = fraction.min(int32.MAX as uint) as int32
        self.floatFromScratch(positive, exponent.saturatingSub(fraction))?
    }

    /// The float that the digits in `scratch` make with `exponent`.
    func floatFromScratch(&mut self, positive: bool, exponent: int32) raises Error -> float64 {
        let _ = write(&mut Digits { out: &mut self.scratch }, "e{exponent}")
        // Safety: only digits and an exponent were written to it.
        let text = unsafe { fromUtf8Unchecked(&self.scratch) }
        let x = if self.singlePrecision {
            text.parse<float32>().unwrapOr(float32.INFINITY) as float64
        } else {
            text.parse<float64>().unwrapOr(float64.INFINITY)
        }
        if x.isInfinite() {
            raise self.error(ErrorCode.NumberOutOfRange)
        }
        if positive { x } else { -x }
    }

    /// Reads the digits of a 128-bit integer. `parse` does the rest.
    func scanInteger128(&mut self, negative: bool) raises Error -> string {
        var digits = string.new()
        if negative {
            digits.push('-')
        }
        match self.nextCharOrNull()? {
            b'0' => {
                digits.push('0')
                if let b'0'..=b'9' = self.peekOrNull()? {
                    raise self.peekError(ErrorCode.InvalidNumber)
                }
            }
            b @ b'1'..=b'9' => {
                digits.push(b as char)
                loop {
                    let b = self.peekOrNull()?
                    if !b.isAsciiDigit() {
                        break
                    }
                    self.eatChar()
                    digits.push(b as char)
                }
            }
            _ => raise self.error(ErrorCode.InvalidNumber)
        }
        digits
    }

    /// Skips a number after its sign.
    func ignoreInteger(&mut self) raises Error {
        match self.read.next()? {
            Some(b'0') => if let b'0'..=b'9' = self.peekOrNull()? {
                raise self.peekError(ErrorCode.InvalidNumber)
            }
            Some(b'1'..=b'9') => self.skipDigits()?
            Some(_) => raise self.error(ErrorCode.InvalidNumber)
            None => raise self.error(ErrorCode.EofWhileParsingValue)
        }
        if self.peekOrNull()? == b'.' {
            self.eatChar()
            match self.peek()? {
                Some(b'0'..=b'9') => self.skipDigits()?
                Some(_) => raise self.peekError(ErrorCode.InvalidNumber)
                None => raise self.peekError(ErrorCode.EofWhileParsingValue)
            }
        }
        if let b'e' | b'E' = self.peekOrNull()? {
            self.eatChar()
            if let b'+' | b'-' = self.peekOrNull()? {
                self.eatChar()
            }
            match self.read.next()? {
                Some(b'0'..=b'9') => self.skipDigits()?
                Some(_) => raise self.error(ErrorCode.InvalidNumber)
                None => raise self.error(ErrorCode.EofWhileParsingValue)
            }
        }
    }

    func skipDigits(&mut self) raises Error {
        while self.peekOrNull()?.isAsciiDigit() {
            self.eatChar()
        }
    }
}

/// Formats into bytes.
struct Digits<a> {
    out: &a mut Vec<uint8>
}

implement<a> fmt.Write for Digits<a> {
    func writeStr(&mut self, s: &string) raises fmt.Error {
        self.out.extendFromSlice(s.asBytes())
    }
}
