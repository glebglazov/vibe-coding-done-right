// swift-tools-version: 5.9
import PackageDescription

// TinyASR publishes Rust source and no Apple binary. scripts/build-tinyasr
// builds this archive from one pinned commit, so a build of VCDR needs no Rust.
let package = Package(
    name: "TinyASR",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "TinyASR", targets: ["TinyASR"])
    ],
    targets: [
        .binaryTarget(
            name: "CTinyASR",
            url: "https://github.com/glebglazov/vibe-coding-done-right/releases/download/tinyasr-c2e03f2/TinyASR.xcframework.zip",
            checksum: "06a0068d0071510cb0305e7db4120647b7c6038f37f9c42acfea079ab10ebaeb"
        ),
        .target(name: "TinyASR", dependencies: ["CTinyASR"])
    ]
)
