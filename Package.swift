// swift-tools-version:5.9
// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE
import PackageDescription

let package = Package(
    name: "Paranza",
    platforms: [.macOS("14.4")],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.2")],
    targets: [
        .executableTarget(
            name: "Paranza",
            dependencies: ["Sparkle"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]) // where make_app.sh puts Sparkle
    ]
)
