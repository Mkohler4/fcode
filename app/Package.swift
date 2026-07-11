// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "FcodeApp",
  platforms: [
    .macOS(.v26)
  ],
  products: [
    .executable(
      name: "FcodeApp",
      targets: ["FcodeApp"]
    )
  ],
  dependencies: [
    // Proper syntax highlighting (highlight.js under the hood) instead of a
    // hand-rolled regex pass, which mis-colored things like `//` inside URLs.
    .package(url: "https://github.com/raspu/Highlightr.git", from: "2.1.0")
  ],
  targets: [
    .executableTarget(
      name: "FcodeApp",
      dependencies: [
        .product(name: "Highlightr", package: "Highlightr")
      ]
    ),
    .testTarget(
      name: "FcodeAppTests",
      dependencies: ["FcodeApp"]
    )
  ],
  // Match gunk: stay in the Swift 5 language mode so the macOS 26 platform
  // bump doesn't pull in Swift 6 strict concurrency. fcode reuses gunk's
  // design + LLM code verbatim, which assumes this mode.
  swiftLanguageModes: [.v5]
)
