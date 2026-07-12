import Foundation

struct CaptionsResult: Decodable {
    let success: Bool
    let captions: [String]?
    let type: String?
    let detectedType: String?
    let costUSD: Double?
    let durationMs: Int?
    let model: String?
    let error: String?
    let message: String?

    enum CodingKeys: String, CodingKey {
        case success
        case captions
        case type
        case detectedType = "detected_type"
        case costUSD = "cost_usd"
        case durationMs = "duration_ms"
        case model
        case error
        case message
    }
}

struct ThreadCaptionsResult: Decodable {
    let success: Bool
    let threads: [[String]]?
    let type: String?
    let detectedType: String?
    let costUSD: Double?
    let durationMs: Int?
    let model: String?
    let error: String?
    let message: String?

    enum CodingKeys: String, CodingKey {
        case success
        case threads
        case type
        case detectedType = "detected_type"
        case costUSD = "cost_usd"
        case durationMs = "duration_ms"
        case model
        case error
        case message
    }
}

struct PostResult: Decodable {
    let success: Bool
    let statusURL: String?
    let handle: String?
    let caption: String?
    let dryRun: Bool?
    let readyToPost: Bool?
    let error: String?
    let message: String?

    enum CodingKeys: String, CodingKey {
        case success
        case statusURL = "status_url"
        case handle
        case caption
        case dryRun = "dry_run"
        case readyToPost = "ready_to_post"
        case error
        case message
    }
}

struct PythonRunnerError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
