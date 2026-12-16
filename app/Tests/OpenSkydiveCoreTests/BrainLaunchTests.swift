import Testing
@testable import OpenSkydiveCore

@Suite struct BrainLaunchTests {
    @Test func providerSpecUsesModelOrDefault() {
        #expect(BrainLaunch.spec(provider: "OpenRouter", model: "google/gemini-3.1-flash-lite") == "openrouter:google/gemini-3.1-flash-lite")
        #expect(BrainLaunch.spec(provider: "Anthropic", model: "  ") == "anthropic:claude-haiku-5-5")
        #expect(BrainLaunch.spec(provider: "Local", model: "llava") == "ollama:llava")
        #expect(BrainLaunch.spec(provider: "Demo", model: "") == "fake:demo")
        #expect(BrainLaunch.spec(provider: "openai", model: "gpt-6-luna") == "openai:gpt-6-luna")
        #expect(BrainLaunch.keyAccounts == ["OPENROUTER_API_KEY", "OPENAI_API_KEY", "ANTHROPIC_API_KEY", "GEMINI_API_KEY"])
        #expect(BrainLaunch.provider(named: "Demo").keyAccount == nil)
    }

    @Test func demoModelAlwaysGetsADryRun() {
        // Demo picked with Drive allowed: the scripted click and typing must stay a dry run.
        for requested in InputMode.allCases {
            for consent in [false, true] {
                #expect(BrainLaunch.effectiveMode(requested: requested, provider: "Demo", driveConsent: consent) == .dryRun)
            }
        }
        #expect(BrainLaunch.provider(named: "Demo").scripted)
        #expect(BrainLaunch.providers.filter(\.scripted).map(\.name) == ["Demo"])
        // Real models keep the requested mode; Drive still needs consent.
        #expect(BrainLaunch.effectiveMode(requested: .drive, provider: "OpenAI", driveConsent: true) == .drive)
        #expect(BrainLaunch.effectiveMode(requested: .drive, provider: "OpenAI", driveConsent: false) == .background)
        #expect(BrainLaunch.effectiveMode(requested: .background, provider: "Local", driveConsent: false) == .background)
        #expect(BrainLaunch.effectiveMode(requested: .dryRun, provider: "Gemini", driveConsent: true) == .dryRun)
    }

    @Test func onlyLocalURLsAreStarted() {
        let a = BrainLaunch.localEndpoint("ws://127.0.0.1:8765/v1/session")
        #expect(a?.host == "127.0.0.1" && a?.port == 8765)
        let b = BrainLaunch.localEndpoint("ws://localhost:9000/v1/session")
        #expect(b?.host == "127.0.0.1" && b?.port == 9000)
        #expect(BrainLaunch.localEndpoint("ws://localhost/v1/session")!.port == 8765)
        #expect(BrainLaunch.localEndpoint("wss://brain.example.com/v1/session") == nil)
        #expect(BrainLaunch.localEndpoint("not a url") == nil)
        // A port that cannot exist is no place to start a brain (it would trap converting to UInt16).
        #expect(BrainLaunch.localEndpoint("ws://127.0.0.1:99999/v1/session") == nil)
        #expect(BrainLaunch.localEndpoint("ws://127.0.0.1:0/v1/session") == nil)
        #expect(BrainLaunch.localEndpoint("ws://127.0.0.1:65535/v1/session")?.port == 65535)
    }

    let app = "/src/openskydive/app/build/OpenSkydive.app"

    func command(_ install: BrainLaunch.Install?, files: Set<String>) throws -> BrainLaunch.Command {
        try BrainLaunch.command(install: install, bundlePath: app, uvCandidates: ["/u/.local/bin/uv", "/opt/homebrew/bin/uv"],
                                host: "127.0.0.1", port: 8765, providerSpec: "fake:demo", exists: { files.contains($0) })
    }

    @Test func prefersRecordedVenvThenVenvNextToTheApp() throws {
        #expect(BrainLaunch.rootNextTo(bundlePath: app) == "/src/openskydive")
        let recorded = try command(.init(python: "/x/.venv/bin/python", root: "/x"), files: ["/x/.venv/bin/python", "/x/pyproject.toml"])
        #expect(recorded.executable == "/x/.venv/bin/python")
        #expect(recorded.arguments == ["-m", "openskydive.cli", "serve", "--host", "127.0.0.1", "--port", "8765", "--provider", "fake:demo"])
        let near = try command(nil, files: ["/src/openskydive/pyproject.toml", "/src/openskydive/.venv/bin/python"])
        #expect(near.executable == "/src/openskydive/.venv/bin/python")
    }

    @Test func fallsBackToUvThenExplains() throws {
        let uv = try command(nil, files: ["/src/openskydive/pyproject.toml", "/opt/homebrew/bin/uv"])
        #expect(uv.executable == "/opt/homebrew/bin/uv")
        #expect(Array(uv.arguments.prefix(5)) == ["run", "--quiet", "--project", "/src/openskydive", "python"])
        #expect(throws: BrainLaunch.LaunchError.notInstalled) { try command(nil, files: ["/opt/homebrew/bin/uv"]) }
        #expect(throws: BrainLaunch.LaunchError.notInstalled) { try command(.init(python: "/gone/python"), files: []) }
    }

    @Test func keywordOnlyRiskCheckIsPassedToTheBrain() throws {
        let python = "/x/.venv/bin/python", uv = "/opt/homebrew/bin/uv"
        func arguments(_ check: RiskCheck, files: Set<String>) throws -> [String] {
            try BrainLaunch.command(install: .init(root: "/x"), bundlePath: app, uvCandidates: [uv], host: "127.0.0.1", port: 8765,
                                    providerSpec: "anthropic:m", decider: check.deciderArgument, exists: { files.contains($0) }).arguments
        }
        #expect(Array(try arguments(.keywordsOnly, files: ["/x/pyproject.toml", python]).suffix(2)) == ["--decider", "local"])
        #expect(Array(try arguments(.keywordsOnly, files: ["/x/pyproject.toml", uv]).suffix(2)) == ["--decider", "local"])
        // Following the model is the brain's own default, so nothing is passed.
        #expect(!(try arguments(.followModel, files: ["/x/pyproject.toml", python])).contains("--decider"))
    }

    func explain(_ log: String, port: Int = 8765) -> String { BrainLaunch.explain(logTail: log, port: port) }

    @Test func explainsCommonFailuresInPlainWords() {
        #expect(explain("ModuleNotFoundError: No module named 'websockets'").contains("make app"))
        #expect(explain("error: port 8765 is already in use.").hasPrefix("Port 8765 is taken"))
        #expect(explain("PermissionError: ~/.openskydive must be private (0700)").contains("chmod 700"))
        #expect(explain("boom\nValueError: bad provider\n\n")
            == "The brain stopped: ValueError: bad provider. The full log is at ~/Library/Logs/OpenSkydive/brain.log")
        #expect(explain("").contains("brain.log"))
    }

    /// Every start failure names a next step: a command to run, a place in Settings, or the log to read.
    @Test func everyStartFailureSaysWhatToDoNext() {
        let messages = [
            BrainLaunch.notInstalledMessage, BrainLaunch.couldNotRun("/x/python", why: "Permission denied"),
            explain("No module named 'openskydive'"), explain("Address already in use"), explain("must be private"),
            explain("requires a different Python"), explain("Traceback\nKeyError: 'x'"), explain(""),
        ]
        for m in messages {
            #expect(m.contains("run: ") || m.contains("Settings > ") || m.contains("brain.log"), "\(m)")
            #expect(!m.contains("\n"))
        }
        #expect(BrainLaunch.couldNotRun("/x/python", why: "Permission denied").contains("/x/python"))
    }

    @Test func aLogLineCannotBreakTheMessage() {
        let line = explain("ok\n\u{202E}evil \"quoted\" " + String(repeating: "x", count: 400))
        #expect(!line.unicodeScalars.contains("\u{202E}"))
        #expect(line.count < 260)
    }
}
