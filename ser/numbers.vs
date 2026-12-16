// Numbers as JSON text, written into a small buffer on the stack.
package ser

import "fmt"
import { fromUtf8Unchecked } from "str"

/// A number's digits.
internal struct NumberText {
    buf: [uint8; 40]
    start: uint
    end: uint
}

implement NumberText {
    internal func asBytes(&self) -> &[uint8] { &self.buf[self.start..self.end] }

    internal func asStr(&self) -> &string {
        // Safety: only ASCII is written to the buffer.
        unsafe { fromUtf8Unchecked(self.asBytes()) }
    }

    func push(&mut self, b: uint8) {
        self.buf[self.end] = b
        self.end += 1
    }
}

const digitPairs: &static [uint8; 200] = b"0001020304050607080910111213141516171819\
2021222324252627282930313233343536373839\
4041424344454647484950515253545556575859\
6061626364656667686970717273747576777879\
8081828384858687888990919293949596979899"

/// `n`, with a minus sign if `negative`.
@inline
internal func formatInteger(negative: bool, n: uint64) -> NumberText {
    var text = NumberText { buf: [0; 40], start: 40, end: 40 }
    var n = n
    while n >= 100 {
        let pair = (n % 100) as uint * 2
        n /= 100
        text.start -= 2
        text.buf[text.start] = digitPairs[pair]
        text.buf[text.start + 1] = digitPairs[pair + 1]
    }
    if n >= 10 {
        let pair = n as uint * 2
        text.start -= 2
        text.buf[text.start] = digitPairs[pair]
        text.buf[text.start + 1] = digitPairs[pair + 1]
    } else {
        text.start -= 1
        text.buf[text.start] = b'0' + n as uint8
    }
    if negative {
        text.start -= 1
        text.buf[text.start] = b'-'
    }
    text
}

@inline
internal func formatI64(n: int64) -> NumberText { formatInteger(n < 0, n.unsignedAbs()) }

internal func formatU64(n: uint64) -> NumberText { formatInteger(false, n) }

/// Where `{:e}` writes to.
struct Scratch {
    buf: [uint8; 40]
    len: uint
}

implement fmt.Write for Scratch {
    func writeStr(&mut self, s: &string) -> fmt.Result {
        let bytes = s.asBytes()
        self.buf[self.len..self.len + bytes.len()].copyFromSlice(bytes)
        self.len += bytes.len()
        Ok(())
    }
}

/// The shortest digits that read back as `x`, which must be finite.
///
/// It always shows as a float: `1.0`, not `1`. Exponents are for what would
/// otherwise need a lot of zeros: `1e+16` and up, and `1e-6` and down.
internal func formatF64(x: float64) -> NumberText {
    if !x.isFinite() {
        return notFinite(x.isNan(), x < 0.0)
    }
    var scratch = Scratch { buf: [0; 40], len: 0 }
    let _ = write(&mut scratch, "{x:e}")
    layOut(&scratch.buf[..scratch.len], -5, 15)
}

/// As `formatF64`, with `float32`'s digits: fewer are needed to tell its
/// values apart.
internal func formatF32(x: float32) -> NumberText {
    if !x.isFinite() {
        return notFinite(x.isNan(), x < 0.0)
    }
    var scratch = Scratch { buf: [0; 40], len: 0 }
    let _ = write(&mut scratch, "{x:e}")
    layOut(&scratch.buf[..scratch.len], -6, 12)
}

/// JSON has no such numbers; these are for error messages.
func notFinite(nan: bool, negative: bool) -> NumberText {
    var text = NumberText { buf: [0; 40], start: 0, end: 0 }
    let name: &[uint8] = if nan { b"NaN" } else if negative { b"-inf" } else { b"inf" }
    for b in name {
        text.push(*b)
    }
    text
}

/// Turns `-1.234e5` into `-123400.0`, leaving it in exponent form when the
/// exponent isn't in `low..=high`.
func layOut(sci: &[uint8], low: int32, high: int32) -> NumberText {
    var out = NumberText { buf: [0; 40], start: 0, end: 0 }
    var digits: [uint8; 20] = [0; 20]
    var count: uint = 0
    var i: uint = 0
    if sci[0] == b'-' {
        out.push(b'-')
        i = 1
    }
    while sci[i] != b'e' {
        if sci[i] != b'.' {
            digits[count] = sci[i]
            count += 1
        }
        i += 1
    }
    i += 1
    let negative = sci[i] == b'-'
    if negative {
        i += 1
    }
    var exponent: int32 = 0
    while i < sci.len() {
        exponent = exponent * 10 + (sci[i] - b'0') as int32
        i += 1
    }
    if negative {
        exponent = -exponent
    }

    if exponent < low || exponent > high {
        // 1.234e33
        out.push(digits[0])
        if count > 1 {
            out.push(b'.')
            for d in &digits[1..count] {
                out.push(*d)
            }
        }
        out.push(b'e')
        out.push(if exponent < 0 { b'-' } else { b'+' })
        for b in formatU64(exponent.unsignedAbs() as uint64).asBytes() {
            out.push(*b)
        }
    } else if exponent < 0 {
        // 0.001234
        out.push(b'0')
        out.push(b'.')
        for _ in 1..-exponent {
            out.push(b'0')
        }
        for d in &digits[..count] {
            out.push(*d)
        }
    } else {
        // 12.34 and 1234000.0
        let whole = exponent as uint + 1
        for k in 0..whole {
            out.push(if k < count { digits[k] } else { b'0' })
        }
        out.push(b'.')
        if count > whole {
            for d in &digits[whole..count] {
                out.push(*d)
            }
        } else {
            out.push(b'0')
        }
    }
    out
}
