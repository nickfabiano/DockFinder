import Foundation

/// Turns dock data into sentences that sound natural when spoken.
enum SpokenText {
    /// "W 21 St & 6 Ave" -> "West 21 Street and 6 Avenue", so the voice doesn't say "W twenty-one saint".
    static func stationName(_ raw: String) -> String {
        var words = raw
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "/", with: " and ")
            .split(separator: " ")
            .map(String.init)

        let replacements: [String: String] = [
            "W": "West", "E": "East", "N": "North", "S": "South",
            "Ave": "Avenue", "Av": "Avenue", "Blvd": "Boulevard", "Pl": "Place",
            "Dr": "Drive", "Pkwy": "Parkway", "Sq": "Square", "Rd": "Road",
            "Ln": "Lane", "Ter": "Terrace", "Hwy": "Highway", "Ct": "Court",
            "Expwy": "Expressway", "Bklyn": "Brooklyn",
        ]

        for i in words.indices {
            let word = words[i]
            let bare = word.trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
            let startsSegment = i == 0 || words[i - 1] == "and"
            let nextIsWord = i + 1 < words.count && words[i + 1] != "and"
            if bare == "St" {
                // "St Marks Pl" is Saint; "W 21 St" and "Bleecker St" are Street.
                words[i] = startsSegment && nextIsWord ? "Saint" : "Street"
            } else if let full = replacements[bare] {
                // Single letters ("W", "E") only expand when they lead a street name, not in "Ave E".
                if bare.count == 1 && !(startsSegment && nextIsWord) { continue }
                words[i] = full
            }
        }
        return words.joined(separator: " ")
    }

    static func distance(_ meters: Double, locale: Locale = .current) -> String {
        if usesImperial(locale) {
            let feet = meters * 3.28084
            if feet < 1_000 {
                let rounded = max(50, Int((feet / 50).rounded()) * 50)
                return "\(rounded) feet"
            }
            let tenths = (meters / 1_609.344 * 10).rounded() / 10
            if tenths == 1 { return "1 mile" }
            return tenths == tenths.rounded() ? "\(Int(tenths)) miles" : String(format: "%.1f miles", tenths)
        }
        if meters < 1_000 {
            let rounded = max(50, Int((meters / 50).rounded()) * 50)
            return "\(rounded) meters"
        }
        return String(format: "%.1f kilometers", meters / 1_000)
    }

    /// Walking time at an easy 1.3 m/s.
    static func walkTime(_ meters: Double) -> String {
        let minutes = max(1, Int((meters / 1.3 / 60).rounded()))
        return minutes == 1 ? "1 minute walk" : "\(minutes) minute walk"
    }

    static func openDocks(_ count: Int) -> String {
        count == 1 ? "1 open spot" : "\(count) open spots"
    }

    static func spotsLeft(_ count: Int) -> String {
        count == 1 ? "1 spot left" : "\(count) spots left"
    }

    static func usesImperial(_ locale: Locale) -> Bool {
        locale.measurementSystem == .us
    }
}

/// Spoken answers to a reroute question.
enum VoiceAnswer: Equatable {
    case yes
    case no
    case noResponse
    /// No chance to answer by voice: voice is off, the mic or speech recognition couldn't be used,
    /// or the question was dropped.
    case unavailable
}

enum VoiceAnswerParser {
    static let yesWords: Set<String> = ["yes", "yeah", "yep", "yup", "sure", "ok", "okay", "switch", "reroute", "go", "affirmative", "correct"]
    static let noWords: Set<String> = ["no", "nope", "nah", "keep", "stay", "cancel", "don't", "dont", "negative"]
    /// A yes word right after one of these means no: "don't switch", "do not reroute".
    static let negations: Set<String> = ["don't", "dont", "not"]
    /// Anything longer isn't a reply to the question. It's more likely music, a podcast or someone nearby.
    static let maxReplyWords = 3

    /// A short, clear answer: "yes", "no thanks", "don't switch". Nil for anything longer than
    /// `maxReplyWords`, with no yes or no in it, or mixing the two ("no wait yes").
    static func parse(_ transcript: String) -> VoiceAnswer? {
        let words = transcript
            .lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'") // dictation can use a curly apostrophe
            .components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted)
            .filter { !$0.isEmpty }
        guard !words.isEmpty, words.count <= maxReplyWords else { return nil }
        var saidYes = false
        var saidNo = false
        for (index, word) in words.enumerated() {
            let negated = index > 0 && negations.contains(words[index - 1])
            if yesWords.contains(word) {
                if negated { saidNo = true } else { saidYes = true }
            } else if noWords.contains(word) {
                saidNo = true
            }
        }
        guard saidYes != saidNo else { return nil }
        return saidYes ? .yes : .no
    }
}

/// Decides when what the mic heard counts as an answer. Only a short reply that has stopped changing
/// counts: a rider's "yes" stands on its own, while a song or podcast playing nearby keeps adding words.
struct ReplyDetector {
    /// How long the words must stay the same before they count.
    static let settleSeconds: TimeInterval = 0.8

    /// Everything heard so far; the recognizer sends the whole transcript each time.
    private(set) var transcript = ""
    private var changedAt = Date.distantPast

    mutating func heard(_ text: String, at time: Date) {
        guard text != transcript else { return }
        transcript = text
        changedAt = time
    }

    /// The answer, once the words have held still for `settleSeconds` and make a short, clear yes or no.
    func answer(at time: Date) -> VoiceAnswer? {
        guard !transcript.isEmpty, time.timeIntervalSince(changedAt) >= Self.settleSeconds else { return nil }
        return VoiceAnswerParser.parse(transcript)
    }

    /// Words arrived within the last `settleSeconds`, so an answer may be about to settle.
    func isSettling(at time: Date) -> Bool {
        !transcript.isEmpty && time.timeIntervalSince(changedAt) < Self.settleSeconds
    }
}
