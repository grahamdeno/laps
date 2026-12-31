import Accelerate
import Foundation

// What happens to Jonas's own voice after the model has spoken (voice kit R6b, 2026-12-29): each pause is set to its length, then loudness and tone. A port of the kit's say.py,
// step for step, checked against its numbers in VoiceShapingTests. Works on plain samples, so it doesn't care which model they came from.

/// The one place for the voice: which model and mix, and every number the sound depends on (Resources/JonasVoice/voice.json). Another voice is another set of files, not other code.
struct VoiceRules: Codable, Equatable {
    var name: String
    var model: String
    /// 256 numbers: the mix at one fixed style row.
    var style: String
    var pitchSemitones: Double
    var highestPitch: Double
    var trebleDB: Double
    var longestHesitation: Double
    var atTheEnd: Double
    var levelLUFS: Double
    var highestPeakDB: Double
    var compressAboveDB: Double
    var compressRatio: Double
    var attackMS: Double
    var releaseMS: Double
    var peakRatio: Double
    /// How words are found, and its pauses and pace (0.69).
    var speech: VoiceSpeech
}

/// A stretch of speech ready for the model: its sounds as numbers, the room left after each, and how long each pause is to be.
struct VoicePiece: Codable, Equatable {
    struct Pause: Codable, Equatable { var at: Int; var seconds: Double }
    var ids: [Int64]
    var extra: [Float]
    var speed: Float
    var pauses: [Pause]
}

enum VoiceShaping {
    static let rate = 24_000.0
    /// 5 ms, the step everything quiet is measured in.
    private static let n = 120
    private static let quiet = 0.012

    // MARK: Pauses

    static func energy(_ a: ArraySlice<Double>) -> [Double] {
        let k = a.count / n
        guard k > 0 else { return [] }
        var e = [Double](repeating: 0, count: k)
        a.withUnsafeBufferPointer { p in for i in 0..<k { var m = 0.0; vDSP_measqvD(p.baseAddress! + i * n, 1, &m, vDSP_Length(n)); e[i] = m.squareRoot() } }
        var out = [Double](repeating: 0, count: k)
        for i in 0..<k {
            let before: Double = i > 0 ? e[i - 1] : 0, after: Double = i + 1 < k ? e[i + 1] : 0
            out[i] = (before + e[i] + after) / 3
        }
        return out
    }

    private static func fadeOut(_ x: inout [Double], _ f: Int) {
        guard f > 0 else { return }
        for j in 0..<f { x[x.count - f + j] *= f == 1 ? 1 : 1 - Double(j) / Double(f - 1) }
    }

    /// A hesitation inside a sentence, where nothing is written to pause for, is closed up.
    static func closeUp(_ whole: [Double], _ low: Double, _ longest: Double) -> [Double] {
        var x = whole
        let e = energy(x[...]), k = e.count, most = Int(longest * rate / Double(n)), keep = Int(0.05 * rate / Double(n))
        var out: [Double] = [], here = 0, i = 0
        while i < k {
            if e[i] >= low { i += 1; continue }
            var j = i
            while j < k, e[j] < low { j += 1 }
            if j - i > most, i > 0, j < k {
                let m = (i + keep / 2) * n, q = (j - keep / 2) * n
                if m - here >= n, q + n <= x.count {
                    var a = Array(x[here..<m])
                    fadeOut(&a, n)
                    for t in 0..<n { x[q + t] *= Double(t) / Double(n - 1) }
                    out += a
                    here = q
                }
            }
            i = j
        }
        return out + x[here...]
    }

    /// The model's own sound with each written pause set to length. `lasts`: how long the model held each sound, in its frames.
    static func paused(_ raw: [Double], lasts: [Double], _ piece: VoicePiece, longest: Double) -> [Double] {
        var at = [0.0]
        for d in lasts { at.append(at[at.count - 1] + d) }
        at = at.map { $0 * 600 }
        let e = energy(raw[...]), k = e.count
        let low = quiet * (raw.map(abs).max() ?? 0)
        guard k > 40, low > 0 else { return raw }
        func most(_ a: Int, _ b: Int) -> Double { let lo = max(0, a), hi = min(k, b); return lo < hi ? e[lo..<hi].max() ?? 0 : 0 }
        func mean(_ a: Int, _ b: Int) -> Double { let hi = min(k, b); return a < hi ? e[a..<hi].reduce(0, +) / Double(hi - a) : 0 }
        var out: [Double] = [], here = 0
        for w in piece.pauses {
            guard w.at + 1 < at.count else { continue }
            // From where the last word has died away to where the next one begins; a breath in between goes too.
            var l = max(here / n, Int(at[w.at + 1]) / n - 8)
            let stop = min(k - 1, Int(at[min(w.at + 3, at.count - 1)]) / n)
            while l < stop - 4, most(l, l + 3) >= low { l += 1 }
            while l > here / n + 1, e[l - 1] < low { l -= 1 }
            var r = max(l + 1, stop - 24)
            while r < min(k - 12, stop + 90), mean(r, r + 12) < 5 * low { r += 1 }
            while r < k - 1, e[r] < 2 * low { r += 1 }
            while r > l + 2, e[r - 1] >= low { r -= 1 }
            if r > stop, most(stop, r) >= low { r = max(l + 2, stop - 2) }
            let end = r - 1, room = max(0, end - l)
            let part = Int(w.seconds * rate / Double(n) * 0.4)
            let tail = min(14, part, room / 2), lead = min(4, tail)
            let from = (l + tail) * n, to = (end + 1 - lead) * n
            guard from > here, from <= raw.count, to <= raw.count, to >= from else { continue }
            var x = closeUp(Array(raw[here..<from]), low, longest)
            fadeOut(&x, min(x.count, tail * n))
            // A fading word is still partly heard, so it counts for less.
            let heard: Double = Double(tail) * 0.4 + Double(lead) * 0.5
            let still: Double = max(0, w.seconds - heard * Double(n) / rate)
            out += x
            out += [Double](repeating: 0, count: Int(still * rate))
            here = to
        }
        return out + closeUp(Array(raw[here...]), low, longest)
    }

    /// Without the empty start and end, letting the last word die away completely. `died`: how many seconds that took.
    static func ends(_ a: [Double]) -> (sound: [Double], died: Double) {
        let e = energy(a[...]), m = a.map(abs).max() ?? 0
        guard let first = e.firstIndex(where: { $0 > quiet * m }), let loud = e.lastIndex(where: { $0 > quiet * m }), let last = e.lastIndex(where: { $0 > 0.001 * m }) else { return (a, 0) }
        var x = Array(a[(max(0, first - 3) * n)..<min(a.count, (last + 2) * n)])
        fadeOut(&x, min(x.count, 4 * n))
        return (x, Double((last + 2 - loud) * n) / rate)
    }

    /// Every piece the model said, one after another with the pause between them, and the quiet at the end.
    static func joined(_ said: [(raw: [Float], lasts: [Float], piece: VoicePiece)], between: Double, _ v: VoiceRules) -> [Double] {
        var out: [Double] = [], died = 0.0
        for (i, s) in said.enumerated() {
            if i > 0 { out += [Double](repeating: 0, count: Int(max(0, between - died) * rate)) }
            let x = ends(paused(s.raw.map { Double($0) }, lasts: s.lasts.map { Double($0) }, s.piece, longest: v.longestHesitation))
            out += x.sound
            died = x.died
        }
        return out + [Double](repeating: 0, count: Int(v.atTheEnd * rate))
    }

    /// Seconds of speech, leaving out every gap of 0.1 s or more below -40 dB.
    static func talking(_ a: [Double]) -> Double {
        let k = a.count / n, low = 0.01 * (a.map(abs).max() ?? 0)
        var still = 0, run = 0
        a.withUnsafeBufferPointer { p in
            for i in 0..<k {
                var m = 0.0
                vDSP_measqvD(p.baseAddress! + i * n, 1, &m, vDSP_Length(n))
                if m.squareRoot() < low { run += 1 } else { if Double(run * n) / rate >= 0.1 { still += run }; run = 0 }
            }
        }
        if Double(run * n) / rate >= 0.1 { still += run }
        return Double((k - still) * n) / rate
    }

    // MARK: Loudness and tone

    static func filter(_ x: [Double], _ b: [Double], _ a: [Double]) -> [Double] {
        let b0 = b[0] / a[0], b1 = b[1] / a[0], b2 = (b.count > 2 ? b[2] : 0) / a[0], a1 = a[1] / a[0], a2 = (a.count > 2 ? a[2] : 0) / a[0]
        var y = [Double](repeating: 0, count: x.count), s1 = 0.0, s2 = 0.0
        x.withUnsafeBufferPointer { x in
            y.withUnsafeMutableBufferPointer { y in
                for i in 0..<x.count {
                    let v = x[i], o = b0 * v + s1
                    s1 = b1 * v - a1 * o + s2
                    s2 = b2 * v - a2 * o
                    y[i] = o
                }
            }
        }
        return y
    }

    /// Everything above a point up or down: `g` how much, `c` and `r` from the point and its slope.
    private static func highShelf(_ x: [Double], _ g: Double, _ c: Double, _ r: Double) -> [Double] {
        let up: Double = g + 1, dn: Double = g - 1
        let b0: Double = g * (up + dn * c + r), b1: Double = -2 * g * (dn + up * c), b2: Double = g * (up + dn * c - r)
        let a0: Double = up - dn * c + r, a1: Double = 2 * (dn - up * c), a2: Double = up - dn * c - r
        return filter(x, [b0, b1, b2], [a0, a1, a2])
    }

    /// Integrated loudness, as broadcasters measure it (ITU-R BS.1770).
    static func loudness(_ x: [Double]) -> Double {
        var y = x
        do {
            let g: Double = pow(10, 4.0 / 40), w: Double = 2 * Double.pi * 1500 / rate
            let al: Double = sin(w) / 2 * 2.0.squareRoot()
            y = highShelf(y, g, cos(w), 2 * g.squareRoot() * al)
        }
        do {
            let w: Double = 2 * Double.pi * 38 / rate, al: Double = sin(w), c: Double = cos(w)
            let b: [Double] = [(1 + c) / 2, -(1 + c), (1 + c) / 2], a: [Double] = [1 + al, -2 * c, 1 - al]
            y = filter(y, b, a)
        }
        let seconds = Double(x.count) / rate
        guard seconds > 0.4 else { return -70 }
        let blocks = Int(((seconds - 0.4) / 0.1).rounded(.toNearestOrEven)) + 1
        var power: [Double] = []
        y.withUnsafeBufferPointer { p in
            for j in 0..<blocks {
                let step: Double = Double(j) * 0.25
                let l = Int(0.4 * step * rate), u = min(y.count, Int(0.4 * (step + 1) * rate))
                var s = 0.0
                if u > l { vDSP_svesqD(p.baseAddress! + l, 1, &s, vDSP_Length(u - l)) }
                power.append(s / (0.4 * rate))
            }
        }
        func lufs(_ z: Double) -> Double { -0.691 + 10 * log10(max(z, 1e-12)) }
        func average(_ z: [Double]) -> Double { z.isEmpty ? 0 : z.reduce(0, +) / Double(z.count) }
        let floor = lufs(average(power.filter { lufs($0) >= -70 })) - 10
        return lufs(average(power.filter { lufs($0) > floor && lufs($0) > -70 }))
    }

    /// The highest point between samples too, in dB.
    static func peak(_ x: [Double]) -> Double {
        var h = (0...80).map { i -> Double in
            let m = Double(i - 40), q: Double = Double.pi * m / 4, t: Double = m / 40
            let s: Double = i == 40 ? 1 : sin(q) / q
            return s * bessel(5 * max(0, 1 - t * t).squareRoot())
        }
        let sum = h.reduce(0, +)
        h = h.map { $0 / sum * 4 }
        let none = [Double](repeating: 0, count: 10)
        var padded = none
        padded += x
        padded += none
        var top = 0.0
        for r in 0..<4 {
            // Each phase between two samples: sum of x[k] h[4(m - k) + r + 40].
            let f = (-10...10).map { j -> Double in let i = 4 * j + r + 40; return i >= 0 && i <= 80 ? h[i] : 0 }
            var y = [Double](repeating: 0, count: x.count)
            padded.withUnsafeBufferPointer { p in f.withUnsafeBufferPointer { f in vDSP_convD(p.baseAddress!, 1, f.baseAddress! + 20, -1, &y, 1, vDSP_Length(x.count), 21) } }
            var m = 0.0
            vDSP_maxmgvD(y, 1, &m, vDSP_Length(y.count))
            top = max(top, m)
        }
        return 20 * log10(max(top, 1e-9))
    }
    private static func bessel(_ x: Double) -> Double {
        var sum = 1.0, term = 1.0, k = 1.0
        while term > 1e-14 * sum { term *= (x / (2 * k)) * (x / (2 * k)); sum += term; k += 1 }
        return sum
    }

    private static func scaled(_ x: [Double], _ by: Double) -> [Double] { vDSP.multiply(by, x) }
    private static func to(_ lufs: Double, _ x: [Double]) -> [Double] { scaled(x, pow(10, (lufs - loudness(x)) / 20)) }

    /// Evens out the peaks by shifting phase only: nothing is cut, and it can't be heard.
    static func spread(_ x: [Double]) -> [Double] {
        var best = x, least = vDSP.maximumMagnitude(x)
        for fs in [[150.0], [150, 300], [120, 250, 500], [200, 400, 800], [100, 200, 400, 800]] {
            var y = x
            for f in fs {
                let t = tan(.pi * f / rate), c = (t - 1) / (t + 1)
                for _ in 0..<2 { y = filter(y, [c, 1], [1, c]) }
            }
            let m = vDSP.maximumMagnitude(y)
            if m < least { best = y; least = m }
        }
        return best
    }

    /// Two gentle steps: a slow one evens out loud and quiet words, a soft one eases sharp pulses down in proportion.
    static func levelled(_ whole: [Double], _ v: VoiceRules) -> [Double] {
        let ms = Int(rate) / 1000
        var x = to(v.levelLUFS, spread(whole))
        let k = x.count / ms
        guard k > 1 else { return x }
        var g = [Double](repeating: 0, count: k), now = 0.0
        let up = exp(-1 / v.attackMS), down = exp(-1 / v.releaseMS)
        for i in 0..<k {
            var m = 0.0
            for j in (i * ms)..<((i + 1) * ms) { m += x[j] * x[j] }
            let loud: Double = 10 * log10(m / Double(ms) + 1e-9)
            let t: Double = -max(0, loud - v.compressAboveDB) * (1 - 1 / v.compressRatio), c: Double = t < now ? up : down
            now = c * now + (1 - c) * t
            g[i] = now
        }
        for i in x.indices {
            let p: Double = (Double(i) - Double(ms) / 2) / Double(ms), a: Double = min(max(p, 0), Double(k - 1))
            let lo = Int(a), hi = min(lo + 1, k - 1)
            let db: Double = g[lo] + (g[hi] - g[lo]) * (a - Double(lo))
            x[i] *= pow(10, db / 20)
        }
        x = to(v.levelLUFS, x)
        var start = -1.0, y = x
        while start > -14.1 {
            y = to(v.levelLUFS, x)
            for _ in 0..<2 {
                let high = highest(y, 8 * ms)
                let by: Double = 1 - 1 / v.peakRatio, from = start
                let cut = high.map { (p: Double) -> Double in -max(0, 20 * log10(p + 1e-6) - from) * by }
                let soft = smooth(cut, 1.6 * Double(ms))
                for i in y.indices where soft[i] != 0 { y[i] *= pow(10, soft[i] / 20) }
                y = to(v.levelLUFS, y)
            }
            if peak(y) <= v.highestPeakDB - 0.6 { break }
            start -= 0.5
        }
        return y
    }

    /// The highest point within half of `size` on each side.
    private static func highest(_ x: [Double], _ size: Int) -> [Double] {
        let half = size / 2, a = vDSP.absolute(x)
        var out = [Double](repeating: 0, count: a.count), line = [Int](repeating: 0, count: a.count), head = 0, tail = 0, next = 0
        for i in a.indices {
            while next < a.count, next <= i + half - 1 {
                while tail > head, a[line[tail - 1]] <= a[next] { tail -= 1 }
                line[tail] = next; tail += 1; next += 1
            }
            while line[head] < i - half { head += 1 }
            out[i] = a[line[head]]
        }
        return out
    }

    private static func smooth(_ x: [Double], _ sigma: Double) -> [Double] {
        let r = Int(4 * sigma + 0.5)
        guard x.count > r else { return x }
        var w = (-r...r).map { (i: Int) -> Double in exp(-0.5 * Double(i * i) / (sigma * sigma)) }
        let s = w.reduce(0, +)
        w = w.map { $0 / s }
        var padded: [Double] = x[..<r].reversed()
        padded += x
        padded += x[(x.count - r)...].reversed()
        // The basic call: Apple's shorter one gives back one sample too few. The weights are the same both ways round.
        var out = [Double](repeating: 0, count: x.count)
        vDSP_convD(padded, 1, w, 1, &out, 1, vDSP_Length(x.count), vDSP_Length(w.count))
        return out
    }

    static func treble(_ x: [Double], _ f: Double, _ db: Double) -> [Double] {
        guard db != 0 else { return x }
        let a: Double = pow(10, db / 40), w: Double = 2 * Double.pi * f / rate
        let al: Double = sin(w) / 2 * 2.0.squareRoot()
        return highShelf(x, a, cos(w), 2 * a.squareRoot() * al)
    }

    /// How much of the sound is above 5,000 Hz, in dB.
    static func brightness(_ x: [Double]) -> Double {
        var log2n = 1
        while 1 << log2n < x.count { log2n += 1 }
        let size = 1 << log2n
        guard let setup = vDSP_create_fftsetupD(vDSP_Length(log2n), FFTRadix(kFFTRadix2)) else { return 0 }
        defer { vDSP_destroy_fftsetupD(setup) }
        var re = [Double](repeating: 0, count: size / 2), im = re, above = 0.0, below = 0.0
        for i in 0..<x.count { if i % 2 == 0 { re[i / 2] = x[i] } else { im[i / 2] = x[i] } }
        re.withUnsafeMutableBufferPointer { r in
            im.withUnsafeMutableBufferPointer { i in
                var z = DSPDoubleSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                vDSP_fft_zripD(setup, &z, 1, vDSP_Length(log2n), FFTDirection(FFT_FORWARD))
                for q in 1..<(size / 2) {
                    let f = Double(q) * rate / Double(size)
                    if f > 5000 { above += r[q] * r[q] + i[q] * i[q] } else if f > 100, f < 5000 { below += r[q] * r[q] + i[q] * i[q] }
                }
            }
        }
        return 10 * log10(max(above, 1e-30) / max(below, 1e-30))
    }

    /// Everything after the model, in the kit's order.
    static func finished(_ raw: [Float], lasts: [Float], _ piece: VoicePiece, _ v: VoiceRules) -> [Double] { polished(joined([(raw, lasts, piece)], between: 0, v), v) }

    /// Loudness, then tone.
    static func polished(_ said: [Double], _ v: VoiceRules) -> [Double] {
        let was = brightness(said)
        var y = levelled(said, v)
        // Tone comes after loudness, which brightens the sound a little.
        for _ in 0..<3 { y = treble(y, 5000, was + v.trebleDB - brightness(y)) }
        y = to(v.levelLUFS, y)
        let room: Double = v.highestPeakDB - 0.3 - peak(y)
        return scaled(y, min(1, pow(10, room / 20)))
    }

    /// A sound file any player takes: 16 bit, one channel.
    static func wav(_ x: [Double]) -> Data {
        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = UInt32(x.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); put(36 + bytes); d.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate) * 2); put(UInt16(2)); put(UInt16(16))
        d.append(contentsOf: Array("data".utf8)); put(bytes)
        var s = x.map { Int16((min(1, max(-1, $0)) * 32_767).rounded()).littleEndian }
        s.withUnsafeMutableBytes { d.append(contentsOf: $0) }
        return d
    }
}
