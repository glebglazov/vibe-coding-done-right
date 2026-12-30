import Foundation

/// TinyASR's published files, as both apps install them: the recognizer for
/// English, Russian and Ukrainian, the voice detector, and the detector that
/// tells the language when nobody chose one (`docs/adr/0033`).
///
/// They stay packed on disk, as published, so their hashes stay true and an
/// install is never half unpacked. Each load unpacks them into memory.
nonisolated struct TinyASRFiles: Sendable {
    static let recognizer = PublishedModelFile(
        name: "en-ru-uk.tzf.gz", byteCount: 33_400_935,
        sha256: "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53"
    )
    static let voiceDetector = PublishedModelFile(
        name: "silero_vad.onnx.gz", byteCount: 1_936_861,
        sha256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13"
    )
    static let languageDetector = PublishedModelFile(
        name: "tinylid.bin.gz", byteCount: 3_877_996,
        sha256: "40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876"
    )
    /// Pinned to one revision, so the hashes stay true.
    private static let source = URL(string: """
        https://huggingface.co/TelegramMessenger/TinyASR\
        /resolve/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models
        """)!

    let directory: URL

    var download: ModelFileDownload {
        ModelFileDownload(
            files: [Self.recognizer, Self.voiceDetector, Self.languageDetector],
            source: Self.source,
            directory: directory
        )
    }

    func unpacked(_ file: PublishedModelFile) throws -> Data {
        try GzipData.unpacked(Data(contentsOf: directory.appending(path: file.name), options: .mappedIfSafe))
    }
}
