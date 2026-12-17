// Generates the launch video's soundtrack from scratch (no samples, no third-party audio), so it is free to use.
// A calm ambient pad, a soft plucked arpeggio and a light pulse. Run:
//   swift music/make-music.swift public/audio/music.wav && ffmpeg -y -i public/audio/music.wav -b:a 192k public/audio/music.mp3
import Foundation

let sampleRate = 44_100.0
let bpm = 84.0
let beat = 60.0 / bpm
let bars = 32                       // 32 bars of 4/4 at 84 BPM is about 91 seconds
let total = Double(bars) * 4 * beat + 4
let n = Int(total * sampleRate)
var left = [Float](repeating: 0, count: n)
var right = [Float](repeating: 0, count: n)

func freq(_ midi: Double) -> Double { 440 * pow(2, (midi - 69) / 12) }

// Chord progression, two bars each: Fmaj9, Am7, Dm9, Bbmaj7(#11) then a lift to C6/9.
let chords: [[Double]] = [
    [53, 60, 64, 67, 69], [57, 60, 64, 67, 72], [50, 57, 60, 65, 69], [46, 57, 62, 65, 69],
    [53, 60, 64, 67, 69], [57, 60, 64, 67, 72], [50, 57, 60, 65, 69], [48, 55, 62, 64, 69],
]

var rngState: UInt64 = 7
func noise() -> Double {
    rngState = rngState &* 6_364_136_223_846_793_005 &+ 1
    return Double(Int64(bitPattern: rngState >> 1) % 2_000_000) / 1_000_000 - 1
}

func add(_ i: Int, _ l: Double, _ r: Double) {
    guard i >= 0, i < n else { return }
    left[i] += Float(l)
    right[i] += Float(r)
}

// 1. Pad: detuned sines with slow swells, chord changes every 2 bars.
let barLen = 4 * beat
for bar in stride(from: 0, to: bars, by: 2) {
    let chord = chords[(bar / 2) % chords.count]
    let start = Double(bar) * barLen
    let length = 2 * barLen + 1.5
    let s0 = Int(start * sampleRate)
    let len = Int(length * sampleRate)
    for (vi, note) in chord.enumerated() {
        let f = freq(note)
        let pan = 0.5 + 0.35 * sin(Double(vi) * 1.7)
        for k in 0..<len {
            let t = Double(k) / sampleRate
            let env = min(1, t / 1.6) * min(1, (length - t) / 1.8)
            let wob = 1 + 0.0025 * sin(2 * .pi * 0.15 * t + Double(vi))
            var v = sin(2 * .pi * f * t * wob) + 0.5 * sin(2 * .pi * f * 1.003 * t) + 0.2 * sin(2 * .pi * f * 2 * t)
            v *= 0.022 * env
            add(s0 + k, v * (1 - pan) * 2, v * pan * 2)
        }
    }
}

// 2. Plucked arpeggio from bar 4: eighth notes walking up the chord, an octave up.
for bar in 4..<(bars - 2) {
    let chord = chords[(bar / 2) % chords.count]
    for step in 0..<8 {
        let note = chord[[1, 2, 3, 4, 3, 2, 4, 3][step]] + 12
        let start = (Double(bar) * barLen + Double(step) * beat / 2)
        let s0 = Int(start * sampleRate)
        let f = freq(note)
        let len = Int(1.4 * sampleRate)
        let vel = step % 2 == 0 ? 1.0 : 0.7
        let pan = step % 2 == 0 ? 0.35 : 0.65
        for k in 0..<len {
            let t = Double(k) / sampleRate
            let env = exp(-t * 4.2) * min(1, t * 400)
            let v = (sin(2 * .pi * f * t) + 0.25 * sin(2 * .pi * f * 2 * t) * exp(-t * 9)) * 0.05 * env * vel
            add(s0 + k, v * (1 - pan) * 2, v * pan * 2)
        }
    }
}

// 3. Soft pulse (a felt kick and a brushed hat) from bar 8, easing out for the end card.
for bar in 8..<(bars - 3) {
    for b in 0..<4 {
        let start = Double(bar) * barLen + Double(b) * beat
        let s0 = Int(start * sampleRate)
        if b == 0 || b == 2 {
            for k in 0..<Int(0.35 * sampleRate) {
                let t = Double(k) / sampleRate
                let f = 50 + 70 * exp(-t * 30)
                let v = sin(2 * .pi * f * t) * exp(-t * 9) * 0.16
                add(s0 + k, v, v)
            }
        }
        let hs = s0 + Int(beat / 2 * sampleRate)
        for k in 0..<Int(0.08 * sampleRate) {
            let t = Double(k) / sampleRate
            let v = noise() * exp(-t * 60) * 0.018
            add(hs + k, v * 0.8, v * 1.2)
        }
    }
}

// 4. Simple stereo reverb: a few feedback delays.
func reverb(_ x: inout [Float], delays: [Double], feedback: Float, mix: Float) {
    var out = x
    for d in delays {
        let dn = Int(d * sampleRate)
        var buf = x
        for i in dn..<n { buf[i] += buf[i - dn] * feedback }
        for i in 0..<n { out[i] += buf[i] * mix / Float(delays.count) }
    }
    x = out
}
reverb(&left, delays: [0.031, 0.047, 0.073, 0.113], feedback: 0.62, mix: 0.5)
reverb(&right, delays: [0.037, 0.053, 0.079, 0.107], feedback: 0.62, mix: 0.5)

// 5. Master fade and normalize.
var peak: Float = 0
for i in 0..<n {
    let t = Double(i) / sampleRate
    let fade = Float(min(1, t / 2) * min(1, (total - t) / 5))
    left[i] *= fade
    right[i] *= fade
    peak = max(peak, abs(left[i]), abs(right[i]))
}
let gain = peak > 0 ? 0.89 / peak : 1

// Write 16-bit stereo WAV.
var data = Data()
func u32(_ v: UInt32) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 4)) }
func u16(_ v: UInt16) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 2)) }
data.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + n * 4)); data.append("WAVE".data(using: .ascii)!)
data.append("fmt ".data(using: .ascii)!); u32(16); u16(1); u16(2); u32(UInt32(sampleRate)); u32(UInt32(sampleRate) * 4); u16(4); u16(16)
data.append("data".data(using: .ascii)!); u32(UInt32(n * 4))
var pcm = [Int16](repeating: 0, count: n * 2)
for i in 0..<n {
    pcm[2 * i] = Int16(max(-1, min(1, left[i] * gain)) * 32_767)
    pcm[2 * i + 1] = Int16(max(-1, min(1, right[i] * gain)) * 32_767)
}
pcm.withUnsafeBytes { data.append(contentsOf: $0) }
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "music.wav"
try data.write(to: URL(fileURLWithPath: out))
print("Wrote \(out), \(String(format: "%.1f", total)) s")
