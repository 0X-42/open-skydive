import Foundation

/// What the user reads when something fails. The brain sends a fixed code
/// (`openskydive/server/failures.py`); the words are written here, so they
/// can name the cause and the next step and later follow the system language.
public struct ErrorCopy: Equatable, Sendable {
    public static let titleLimit = 40
    static let detailLimit = 300
    /// No limit the brain can report is this large; a bigger number is not one.
    static let largestCount = 1e9

    /// Short, for the pill next to the pointer.
    public var title: String
    /// What happened and what to do next, for the menu-bar panel.
    public var detail: String

    /// `message` is the brain's own English line, used only for a code this
    /// app does not know yet, and then only as a quotation: the title is
    /// always ours. `model` is the provider's name as Settings shows it.
    public init(code: String, message: String = "", limit: Double? = nil, model: String? = nil) {
        let m = model.map { ScreenText.clean($0, limit: Self.titleLimit) }.flatMap { $0.isEmpty ? nil : $0 } ?? "The model"
        let line = ScreenText.clean(message, limit: Self.detailLimit)
        let unknown = (
            "Something went wrong",
            line.isEmpty ? "The brain reported a problem without details (code \(ScreenText.clean(code, limit: Self.titleLimit)))."
                : "The brain reported: “\(line)”"
        )
        (title, detail) = Self.known(code, model: m, limit: limit.flatMap(Self.whole)) ?? unknown
    }

    /// A count for a sentence, or nil for a number no limit could be.
    static func whole(_ value: Double) -> String? {
        value.isFinite && value >= 0 && value < largestCount ? String(Int(value.rounded())) : nil
    }

    /// A step the safety rules refused outright (`computer.safety.finished`, outcome block).
    public init(blocked reasonCode: String?) {
        let rule = ("Blocked by a safety rule", "A safety rule refused this step, so it was not run and the task stopped.")
        (title, detail) = (reasonCode == "shell" ? Self.ending("blocked", nil) : nil) ?? rule
    }

    /// Why Live went off, or nil when it is on or the user turned it off.
    /// An older brain sends a sentence and no code; that sentence is shown.
    public init?(live state: LiveState) {
        guard !state.on, state.code != nil || state.error != nil else { return nil }
        self.init(code: state.code ?? "", message: state.error ?? "")
    }

    static func known(_ code: String, model m: String, limit n: String?) -> (String, String)? {
        model(code, m) ?? ending(code, n) ?? refused(code) ?? voice(code)
    }

    static func model(_ code: String, _ m: String) -> (String, String)? {
        switch code {
        case "model_key":
            return ("The model needs an API key", "\(m) has no API key yet. Add one in Settings > Models, or pick another model.")
        case "model_auth":
            return ("The API key was rejected",
                    "\(m) did not accept the API key. It may be mistyped, expired or revoked. Replace it in Settings > Models.")
        case "model_credit":
            return ("The model account is out of credit",
                    "\(m) says the account has no credit left. Add credit with the provider, or pick another model in Settings > Models.")
        case "model_not_found":
            return ("The model name wasn't found", "\(m) has no model with that name. Check the spelling in Settings > Models.")
        case "model_rate_limit":
            return ("The model is busy, try again soon",
                    "\(m) is limiting requests right now. Wait a minute and ask again, or pick another model in Settings > Models.")
        case "model_unreachable":
            return ("Can't reach the model",
                    "\(m) did not answer. Check the internet connection and ask again. A model on this Mac has to be running first.")
        default: return nil
        }
    }

    static func ending(_ code: String, _ n: String?) -> (String, String)? {
        let again = "Ask again to carry on from where the screen is now."
        switch code {
        case "max_turns":
            return ("Stopped at the planning limit",
                    "Not finished \(n.map { "after \($0) planning rounds" } ?? "within the planning limit"), so OpenSkydive stopped. \(again)")
        case "timeout":
            return ("Stopped at the time limit", "Not finished \(n.map { "after \($0) seconds" } ?? "within the time limit"), so OpenSkydive stopped. \(again)")
        case "unverified":
            return ("Couldn't confirm it worked",
                    "The model said it was done, but a check of the screen could not confirm it. Look at the result before you rely on it.")
        case "stopped": return ("Stopped", "The task was stopped before it finished.")
        case "blocked":
            return ("Blocked a dangerous command",
                    "OpenSkydive does not type commands it recognises as able to erase the disk or take over the Mac, such as sudo or rm -rf. The task was stopped.")
        case "declined":
            return ("Stopped: a step wasn't allowed", "A step needed your OK and did not get it, so the task stopped. To go on, ask again and choose Allow.")
        case "step_failed":
            return ("A step didn't go through", "The app did not accept one of the steps, so the task stopped. Check that its window is visible, then ask again.")
        case "no_frame":
            return ("Can't see the screen", "No picture of the screen arrived. Check Screen Recording for OpenSkydive in System Settings > Privacy & Security.")
        case "task":
            return ("The task failed", "Something went wrong while running the task. Ask again. If it keeps failing, see ~/Library/Logs/OpenSkydive/brain.log.")
        default: return nil
        }
    }

    static func refused(_ code: String) -> (String, String)? {
        switch code {
        case "busy":
            return ("Still working on the last task", "The previous task is still running. Wait for it to finish or press Stop, then ask again.")
        case "bad_event":
            return ("Something went wrong", "OpenSkydive and its brain disagreed about a message. Ask again. If it keeps happening, quit and reopen OpenSkydive.")
        case "dry_run_only":
            return ("The Demo model only rehearses",
                    "The Demo model replays a fixed script, so it only runs as a dry run. Pick a real model in Settings > Models to act on apps.")
        default: return nil
        }
    }

    static func voice(_ code: String) -> (String, String)? {
        switch code {
        case "stt_key":
            return ("Voice has no working API key",
                    "Speech-to-text has no working API key (it uses OpenAI unless you changed it). Add the key in Settings > Models, or type your request.")
        case "audio":
            return ("Couldn't turn speech into text", "The speech-to-text service did not return any text. Try again, or type your request.")
        case "no_speech":
            return ("Didn't hear anything", "No words were picked up. Hold Control + Space, or the mic button, while you speak.")
        case "live_key":
            return ("Live needs an API key",
                    "Live uses a realtime model from Gemini or OpenAI, and its key is missing or was rejected. Add it in Settings > Models.")
        case "live_failed":
            return ("Live couldn't start",
                    "The realtime model did not start. Check the internet connection and the key in Settings > Models, then turn Live on again.")
        case "live_closed":
            return ("Live ended", "The realtime model closed the session, so Live is off. Turn Live on again to carry on.")
        case "mic":
            return ("Can't use the microphone",
                    "Allow OpenSkydive in System Settings > Privacy & Security > Microphone, or type your request.")
        default: return nil
        }
    }
}
