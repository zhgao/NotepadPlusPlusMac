// swift-tools-version: 5.9
import PackageDescription

let package = Package(name: "Notepad++Mac", platforms: [.macOS(.v13)], products: [.executable(name: "Notepad++Mac", targets: ["NoteMac"])], targets: [.executableTarget(name: "NoteMac", path: "Editor")])
