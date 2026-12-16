import Foundation
import OpenSkydiveCore

/// Settings > General, Models and Privacy, and Allow Drive mode: how the app
/// keeps them between launches and what each one changes. The rules of
/// Settings > Safety are `TrustSettings`; API keys are `KeyVault`. Here, and
/// not in the app target (which has no tests), so the keys, the fallbacks and
/// the wiring are all tested.
public struct AppSettings: Equatable {
    // The names earlier versions wrote. Renaming one puts everyone's choice back to the default.
    enum Key {
        static let mode = "mode", driveConsent = "driveConsent", showBuddy = "showBuddy", followCursor = "followCursor"
        static let seeOpenSkydive = "seeOpenSkydive", brainURL = "brainURL", provider = "provider", model = "model"
        static let autoStartBrain = "autoStartBrain"
    }

    static let defaultProvider = "OpenAI"

    /// Drive, which moves the real pointer, is only ever the mode with consent.
    public var mode: InputMode {
        didSet { if mode == .drive && !driveConsent { mode = .background } }
    }
    /// Allow Drive mode. Taking it back ends Drive at once.
    public var driveConsent: Bool {
        didSet { if !driveConsent && mode == .drive { mode = .background } }
    }
    /// Show the on-screen pointer.
    public var showBuddy: Bool
    /// Follow my cursor when idle.
    public var followCursor: Bool
    /// Let the model see OpenSkydive's own pointer, labels and panels.
    public var letModelSeeOpenSkydive: Bool
    public var brainURL: String
    /// Set with `choose(provider:)`, so that the model goes with it.
    public private(set) var provider: String
    public var model: String
    /// Start a brain on this Mac when nothing answers at a local address.
    public var autoStartBrain: Bool

    /// What is stored. A value that is missing or that nobody could have chosen
    /// falls back to the default; Drive without consent never loads as Drive.
    public init(defaults d: SettingsStore) {
        let consent = d.object(forKey: Key.driveConsent) as? Bool ?? false
        let picked = (d.object(forKey: Key.mode) as? String).flatMap(InputMode.init(rawValue:)) ?? .background
        let stored = d.object(forKey: Key.provider) as? String
        let known = Self.known(stored)
        let named = known ?? BrainLaunch.provider(named: Self.defaultProvider)
        // A model goes with the provider it was chosen with, so it is dropped when that
        // provider is gone. With no provider stored at all, it is the default one's.
        let gone = stored != nil && known == nil
        let model = gone ? "" : (d.object(forKey: Key.model) as? String ?? "")
        let address = d.object(forKey: Key.brainURL) as? String ?? ""
        driveConsent = consent
        mode = picked == .drive && !consent ? .background : picked
        showBuddy = d.object(forKey: Key.showBuddy) as? Bool ?? true
        followCursor = d.object(forKey: Key.followCursor) as? Bool ?? true
        letModelSeeOpenSkydive = d.object(forKey: Key.seeOpenSkydive) as? Bool ?? false
        brainURL = Self.blank(address) ? OpenSkydive.defaultBrainURL : address
        provider = named.name
        self.model = Self.blank(model) ? named.defaultModel : model
        autoStartBrain = d.object(forKey: Key.autoStartBrain) as? Bool ?? true
    }

    public func save(to d: SettingsStore) {
        d.set(mode.rawValue, forKey: Key.mode)
        d.set(driveConsent, forKey: Key.driveConsent)
        d.set(showBuddy, forKey: Key.showBuddy)
        d.set(followCursor, forKey: Key.followCursor)
        d.set(letModelSeeOpenSkydive, forKey: Key.seeOpenSkydive)
        d.set(brainURL, forKey: Key.brainURL)
        d.set(provider, forKey: Key.provider)
        d.set(model, forKey: Key.model)
        d.set(autoStartBrain, forKey: Key.autoStartBrain)
    }

    // MARK: Models

    /// A provider the app offers. Any other name is not taken.
    public mutating func choose(provider name: String) {
        guard let p = Self.known(name) else { return }
        provider = p.name
        model = p.defaultModel
    }

    public var providerSpec: String { BrainLaunch.spec(provider: provider, model: model) }

    static func known(_ name: String?) -> BrainLaunch.Provider? {
        name.flatMap { n in BrainLaunch.providers.first { $0.name.caseInsensitiveCompare(n) == .orderedSame } }
    }

    static func blank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // MARK: Brain

    /// What a session connects to: the address as typed, or the default when it is blank.
    public var brainAddress: String {
        Self.blank(brainURL) ? OpenSkydive.defaultBrainURL : brainURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Why the address cannot be used, in plain words; nil when it can.
    public var brainAddressProblem: String? {
        URL(string: brainAddress).map(BrainConnection.canConnect(to:)) == true ? nil : BrainConnection.badAddress
    }

    /// True when the app may start a brain itself and the address points at this Mac.
    public var startsOwnBrain: Bool { autoStartBrain && BrainLaunch.localEndpoint(brainAddress) != nil }

    // MARK: What a change does

    /// The mode a session really gets. `forced` is the first-run dry run.
    public func effectiveMode(forced: InputMode? = nil) -> InputMode {
        BrainLaunch.effectiveMode(requested: forced ?? mode, provider: provider, driveConsent: driveConsent)
    }

    /// For a session about to open. `address` is the one that was checked when the
    /// connection began: the field can change while a brain starts. An address that
    /// cannot be used leaves the config as it was.
    public func configure(_ config: inout SessionConfig, forced: InputMode? = nil, address: String? = nil) {
        if let url = URL(string: address ?? brainAddress), BrainConnection.canConnect(to: url) { config.brainURL = url }
        config.mode = effectiveMode(forced: forced)
        config.driveConsent = driveConsent
        config.capture.includeOwnWindows = letModelSeeOpenSkydive
    }

    /// For what is already running: the pointer and what the model may see of it.
    public func apply(to overlay: OverlayController) {
        overlay.model.visible = showBuddy
        overlay.model.followPointer = followCursor
        overlay.setVisibleToCapture(letModelSeeOpenSkydive)
    }

    /// True when the open session was made with something that has changed since:
    /// the mode it really runs in (the scripted model makes it a dry run), the Drive
    /// consent the brain was told of (only taking it back matters), or whether it
    /// captures OpenSkydive's own windows. All of these are fixed when a session
    /// starts. The address and the model are applied when they are submitted.
    public func needsNewSession(since old: AppSettings) -> Bool {
        effectiveMode() != old.effectiveMode() || (old.driveConsent && !driveConsent)
            || letModelSeeOpenSkydive != old.letModelSeeOpenSkydive
    }

    /// Everything a change does, in one place: it is kept, the pointer and what the
    /// model sees follow it, and the answer is whether the open session has to go.
    @discardableResult
    public func changed(from old: AppSettings, store: SettingsStore, overlay: OverlayController) -> Bool {
        save(to: store)
        apply(to: overlay)
        return needsNewSession(since: old)
    }
}
