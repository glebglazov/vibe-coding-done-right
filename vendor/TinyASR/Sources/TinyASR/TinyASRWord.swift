import Foundation

/// One word and when it was said, in seconds from the start of the audio.
struct TinyASRWord: Decodable, Equatable {
    var text: String
    var start: Double
    var end: Double
    /// Written straight after the word before it, with no space.
    var join: Bool?

    func shifted(by seconds: Double) -> TinyASRWord {
        TinyASRWord(text: text, start: start + seconds, end: end + seconds, join: join)
    }
}

extension [TinyASRWord] {
    var text: String {
        reduce(into: "") { text, word in
            if !text.isEmpty, word.join != true { text += " " }
            text += word.text
        }
    }

    /// The words in a JSON array that TinyASR returned.
    init(json: UnsafePointer<CChar>) throws {
        self = try JSONDecoder().decode([TinyASRWord].self, from: Data(String(cString: json).utf8))
    }
}
