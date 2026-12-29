import Testing
@testable import vcdr_mac

@Suite("Cutting a long recording at quiet points")
struct QuietPointSegmenterTests {

    private let segmenter = QuietPointSegmenter(maximumSampleCount: 100, searchSampleCount: 50, pauseSampleCount: 10)

    @Test("A recording within the limit stays whole", arguments: [0, 1, 100])
    func shortRecordingStaysWhole(sampleCount: Int) {
        let samples = [Float](repeating: 0.5, count: sampleCount)

        #expect(segmenter.segments(of: samples) == [0..<sampleCount])
    }

    @Test("The cut falls in the middle of the pause nearest the limit's search span")
    func cutFallsInThePause() {
        var samples = [Float](repeating: 0.5, count: 150)
        samples.replaceSubrange(70..<80, with: repeatElement(0, count: 10))

        #expect(segmenter.segments(of: samples) == [0..<75, 75..<150])
    }

    @Test("Speech with no pause is still cut within the limit, and every sample is kept")
    func nothingIsDropped() {
        let samples = (0..<1037).map { Float($0 % 7) - 3 }

        let segments = segmenter.segments(of: samples)

        #expect(segments.allSatisfy { !$0.isEmpty && $0.count <= 100 })
        #expect(segments.flatMap { samples[$0] } == samples)
    }
}
