// swift-tools-version: 5.9
import PackageDescription

// sherpa-onnx's own package does not resolve: it pins onnxruntime-libs 1.28.2,
// whose macOS archive holds broken symlinks that SwiftPM refuses to extract
// (https://github.com/csukuangfj/onnxruntime-libs/issues/78). It also fetches
// the iOS and visionOS builds. This one pins the two macOS archives VCDR links,
// with onnxruntime at 1.28.1: the same runtime API, and a valid archive.
let package = Package(
    name: "SherpaOnnx",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SherpaOnnx", targets: ["SherpaOnnx"])
    ],
    targets: [
        .binaryTarget(
            name: "SherpaOnnxC",
            url: "https://github.com/k2-fsa/sherpa-onnx/releases/download/xcframework/sherpa-onnx-v2.0.4-macos-static.xcframework.zip",
            checksum: "6bf091daa974d63f63230b5f444d6439108d068e27d0f394e7465ab349e194b6"
        ),
        .binaryTarget(
            name: "onnxruntime",
            url: "https://github.com/csukuangfj/onnxruntime-libs/releases/download/v1.28.1/onnxruntime-macos-static-xcframework-1.28.1.xcframework.zip",
            checksum: "38c9a1e8bcf2497ff5eb721195743e4b4367ade3cd1eb9869c0cfd1bd367c36b"
        ),
        .target(
            name: "SherpaOnnx",
            dependencies: ["SherpaOnnxC", "onnxruntime"],
            linkerSettings: [
                .linkedLibrary("c++"),
                .linkedFramework("CoreML"),
                .linkedFramework("Foundation")
            ]
        )
    ]
)
