import Foundation

/// Cuts a long recording into stretches a model with a limited window can
/// take, each cut in the middle of the quietest moment near the limit, so it
/// falls between words. The stretches join up to the whole recording: nothing
/// is judged to be silence and dropped, because a quiet word dropped here is
/// lost for good.
nonisolated struct QuietPointSegmenter: Sendable {
    /// The longest stretch handed out.
    let maximumSampleCount: Int
    /// How far back from the limit a cut may move to find a quiet moment.
    let searchSampleCount: Int
    /// How long a quiet moment is.
    let pauseSampleCount: Int

    func segments(of samples: [Float]) -> [Range<Int>] {
        var segments: [Range<Int>] = []
        var start = 0
        while samples.count - start > maximumSampleCount {
            let limit = start + maximumSampleCount
            let cut = quietestMoment(in: samples, from: limit - searchSampleCount, to: limit)
            segments.append(start..<cut)
            start = cut
        }
        segments.append(start..<samples.count)
        return segments
    }

    /// The middle of the `pauseSampleCount` samples with the least energy.
    /// Slides one window along the span, so the cost is one pass.
    private func quietestMoment(in samples: [Float], from lower: Int, to upper: Int) -> Int {
        func energy(_ index: Int) -> Double { Double(samples[index]) * Double(samples[index]) }

        var windowEnergy = (lower..<lower + pauseSampleCount).reduce(0) { $0 + energy($1) }
        var quietest = (start: lower, energy: windowEnergy)
        for start in (lower + 1)..<(upper - pauseSampleCount + 1) {
            windowEnergy += energy(start + pauseSampleCount - 1) - energy(start - 1)
            if windowEnergy < quietest.energy { quietest = (start, windowEnergy) }
        }
        return quietest.start + pauseSampleCount / 2
    }
}
