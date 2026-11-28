// swift-tools-version: 6.0
// Vendored Tree-sitter runtime and OpenSCAD grammar. See VENDORED.md.
import PackageDescription

let package = Package(
    name: "TreeSitter",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "TreeSitterOpenSCAD", targets: ["TreeSitter", "TreeSitterOpenSCAD"])
    ],
    targets: [
        .target(
            name: "TreeSitter",
            exclude: ["LICENSE"],
            // lib.c is an amalgamation that includes every other source file.
            sources: ["src/lib.c"],
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("src"),
                .define("_DEFAULT_SOURCE"),
                .define("_DARWIN_C_SOURCE"),
            ]
        ),
        .target(
            name: "TreeSitterOpenSCAD",
            exclude: ["LICENSE", "grammar.js", "src/grammar.json", "src/node-types.json"],
            sources: ["src/parser.c"],
            publicHeadersPath: "include",
            cSettings: [.headerSearchPath("src")]
        ),
    ],
    cLanguageStandard: .c11
)
