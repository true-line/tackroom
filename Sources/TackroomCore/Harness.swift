/// A coding harness and the folders, relative to the home directory, that hold its state.
public struct Harness: Sendable {
    public let id: String
    public let name: String
    public let folders: [String]
    /// State that moving `folders` does not cover.
    public let note: String?

    public init(id: String, name: String, folders: [String], note: String? = nil) {
        self.id = id
        self.name = name
        self.folders = folders
        self.note = note
    }

    /// App group ID without the Team ID prefix.
    public var groupSuffix: String { "ai.true-line.tackroom.\(id)" }

    public static func find(_ id: String) -> Harness? {
        all.first { $0.id == id.lowercased() }
    }

    public static let all: [Harness] = [
        Harness(id: "amp", name: "Amp", folders: [".amp", ".local/share/amp", ".config/amp"]),
        Harness(id: "antigravity", name: "Antigravity", folders: [".antigravity", ".antigravity-ide"],
                note: "It may also use ~/.gemini, which belongs to the gemini entry."),
        Harness(id: "claude", name: "Claude Code", folders: [".claude"],
                note: "~/.claude.json and Keychain items stay where they are."),
        Harness(id: "cline", name: "Cline", folders: [".cline"]),
        Harness(id: "codex", name: "Codex", folders: [".codex"]),
        Harness(id: "commandcode", name: "Command Code", folders: [".commandcode"]),
        Harness(id: "copilot", name: "GitHub Copilot", folders: [".copilot"]),
        Harness(id: "devin", name: "Devin", folders: [
            ".local/share/devin", ".config/devin", ".devin", ".devin-next", ".devin-shared",
        ]),
        Harness(id: "factory", name: "Factory", folders: [".factory"]),
        Harness(id: "gemini", name: "Gemini", folders: [".gemini"],
                note: "Antigravity may also use this folder and would need its own grant."),
        Harness(id: "grok", name: "Grok Build", folders: [".grok"]),
        Harness(id: "grokbot", name: "Grok Bot", folders: [".grokbot"]),
        Harness(id: "hermes", name: "Hermes Agent", folders: [".hermes"]),
        Harness(id: "kilo", name: "Kilo", folders: [".kilo", ".local/share/kilo", ".config/kilo"]),
        Harness(id: "kimi", name: "Kimi", folders: [".kimi-code", ".kimi-work", ".kimi-webbridge"]),
        Harness(id: "kiro", name: "Kiro", folders: [".kiro", ".kiro-shared"],
                note: "Sign-in tokens may live in ~/.aws/sso/cache or Application Support instead."),
        Harness(id: "magnitude", name: "Magnitude", folders: [".magnitude"]),
        Harness(id: "minimax", name: "MiniMax Code", folders: [".minimax"]),
        Harness(id: "muse", name: "Muse", folders: [".local/share/muse", ".config/muse"]),
        Harness(id: "omnigent", name: "Omnigent", folders: [".omnigent"]),
        Harness(id: "opencode", name: "OpenCode", folders: [".opencode", ".local/share/opencode", ".config/opencode"]),
        Harness(id: "qwen", name: "Qwen", folders: [".qwen"]),
        Harness(id: "t3code", name: "T3 Code", folders: [".t3"]),
        Harness(id: "trae", name: "Trae", folders: [".trae"]),
        Harness(id: "unstoppable", name: "Unstoppable Code", folders: [".unstoppable-code"]),
        Harness(id: "vibe", name: "Vibe", folders: [".vibe"]),
        Harness(id: "warp", name: "Warp", folders: [".warp"]),
        Harness(id: "zcode", name: "ZCode", folders: [".zcode"]),
    ]
}
