import Foundation

extension Array where Element == Float {
    static func sine(_ frequency: Double, seconds: Double, rate: Double) -> [Float] {
        (0..<Int(seconds * rate)).map {
            Float(0.5 * sin(2 * .pi * frequency * Double($0) / rate))
        }
    }

    /// The middle of the signal, away from the fade at each end.
    private var steady: ArraySlice<Float> {
        self[(count / 4)..<(count * 3 / 4)]
    }

    var peak: Float {
        steady.map(abs).max() ?? 0
    }

    /// Frequency estimated from the number of upward zero crossings.
    func frequency(rate: Double) -> Double {
        let middle = steady
        let crossings = zip(middle, middle.dropFirst()).count { $0 < 0 && $1 >= 0 }
        return Double(crossings) * rate / Double(middle.count)
    }
}
