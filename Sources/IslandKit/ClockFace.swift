import Foundation

/// The arithmetic of the Now Playing times, kept apart from Core Animation so it can be tested.
/// A time reads m:ss, or mm:ss from ten minutes up, the way the iOS scrubber shows it. Each digit
/// is one glyph of a strip, and while the item plays each digit loops through its glyphs over
/// its place value (a second, ten seconds, a minute, ten minutes), so the render server keeps a
/// running clock without this process waking up.
struct ClockFace: Equatable {
    static let blank = 10

    /// Minute digits: 1 below ten minutes, 2 up to 99:59.
    var slots: Int
    var countsDown: Bool

    /// Nil when the item is too long to show this way, so the times are left out.
    init?(duration: Double, countsDown: Bool) {
        guard duration.isFinite, duration >= 0, duration < 6000 else { return nil }
        slots = duration < 600 ? 1 : 2
        self.countsDown = countsDown
    }

    /// Place value and base of each digit, most significant first.
    var places: [(place: Double, base: Int)] {
        let minutes: [(Double, Int)] = slots == 2 ? [(600, 10), (60, 10)] : [(60, 10)]
        return minutes + [(10, 6), (1, 10)]
    }

    /// The glyph the digit at `index` shows when the clock reads `value` seconds.
    func glyph(_ index: Int, value: Double) -> Int {
        let (place, base) = places[index]
        return label(index, Int(floor(max(value, 0) / place)) % base)
    }

    /// One loop of the digit at `index`: the glyphs it walks through, each held for its place
    /// value, and the time offset that lines the loop up with a clock reading `value` now.
    func cycle(_ index: Int, value: Double) -> (glyphs: [Int], period: Double, offset: Double) {
        let (place, base) = places[index]
        let period = place * Double(base)
        let phase = max(value, 0).truncatingRemainder(dividingBy: period)
        let digits = countsDown ? Array((0..<base).reversed()) : Array(0..<base)
        let offset = countsDown ? (period - phase).truncatingRemainder(dividingBy: period) : phase
        return (digits.map { label(index, $0) }, period, offset)
    }

    /// Leading minute digits left blank when the clock reads `value`.
    func blanks(value: Double) -> Int {
        slots == 2 && value < 600 ? 1 : 0
    }

    /// Seconds from now until the number of blank digits changes, if the clock gets there
    /// before reading `end` (counting up) or zero (counting down).
    func blanksChange(value: Double, end: Double) -> Double? {
        guard slots == 2 else { return nil }
        if countsDown {
            return value >= 600 ? value - 600 + 0.001 : nil
        }
        return value < 600 && end >= 600 ? 600 - value : nil
    }

    /// The text the glyphs spell, for tests and accessibility.
    func text(value: Double) -> String {
        let digits = places.indices.map { glyph($0, value: value) }
        let minutes = digits.dropLast(2).filter { $0 != Self.blank }.map(String.init).joined()
        let seconds = digits.suffix(2).map(String.init).joined()
        return (countsDown ? "−" : "") + minutes + ":" + seconds
    }

    private func label(_ index: Int, _ digit: Int) -> Int {
        slots == 2 && index == 0 && digit == 0 ? Self.blank : digit
    }
}
