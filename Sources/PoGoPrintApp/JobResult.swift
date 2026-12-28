import Foundation

/// What happened to a job or a check, understood from the messages of `pogo`.
enum JobResult: Equatable {
    case sent, savedTest, answered, added, found
    case notFound(String), noAnswer(String), refused(String), tooManySheets(String), other(String)

    init(message: String) {
        if message.hasPrefix("Sent to") {
            self = .sent
        } else if message.hasPrefix("Test mode, saved") {
            self = .savedTest
        } else if message.hasPrefix("No known Polaroid printer") || message.hasPrefix("No Polaroid printer found") {
            self = .notFound(message)
        } else if message.hasPrefix("The printer did not answer") || message.hasPrefix("The printer cannot be reached") {
            self = .noAnswer(message)
        } else if message.contains("the printer refused") {
            self = .refused(message)
        } else if message.hasPrefix("The job needs") {
            self = .tooManySheets(message)
        } else {
            self = .other(message)
        }
    }

    var isProblem: Bool { details != nil }

    /// The original message of a problem.
    var details: String? {
        switch self {
        case .sent, .savedTest, .answered, .added, .found: return nil
        case .notFound(let text), .noAnswer(let text), .refused(let text), .tooManySheets(let text), .other(let text): return text
        }
    }

    var title: String {
        switch self {
        case .sent: return NSLocalizedString("Sent to the PoGo", comment: "")
        case .savedTest: return NSLocalizedString("Test mode: photo saved", comment: "")
        case .answered: return NSLocalizedString("The PoGo is on and answers", comment: "")
        case .added: return NSLocalizedString("Added to this Mac's printers", comment: "")
        case .found: return NSLocalizedString("The PoGo was found", comment: "")
        case .notFound: return NSLocalizedString("No PoGo found", comment: "")
        case .noAnswer: return NSLocalizedString("The PoGo did not answer", comment: "")
        case .refused: return NSLocalizedString("The PoGo refused the photo", comment: "")
        case .tooManySheets: return NSLocalizedString("Rejected: more than one sheet", comment: "")
        case .other(let text): return NSLocalizedString(text, comment: "")
        }
    }
}

struct Entry: Identifiable {
    let id = UUID()
    let date = Date()
    /// Job number, or what else was done.
    let job: String
    let result: JobResult

    var time: String { date.formatted(date: .omitted, time: .shortened) }
}
