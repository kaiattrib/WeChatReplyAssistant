// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WeChatReplyAssistant",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "WeChatReplyAssistant", targets: ["WeChatReplyAssistant"])],
    targets: [.executableTarget(name: "WeChatReplyAssistant")]
)
