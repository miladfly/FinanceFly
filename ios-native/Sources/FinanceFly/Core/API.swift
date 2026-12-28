import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct APIError: LocalizedError {
    let status: Int
    let message: String
    var errorDescription: String? { message }
}

/// Talks to the FinanceFly server with the session token (Authorization: Bearer).
/// No cookies are used, so the server's cross-site checks never apply to the app.
final class APIClient {
    /// e.g. "https://finance.example.com" (no trailing slash)
    let server: String
    var token: String?
    private let session: URLSession

    init(server: String, token: String? = nil) {
        self.server = server
        self.token = token
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    func data(_ method: String, _ path: String, body: Data? = nil) async throws -> Data {
        guard let url = URL(string: server + "/api" + path) else { throw APIError(status: 0, message: "آدرس سرور معتبر نیست.") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 25
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw APIError(status: 0, message: "ارتباط با سرور برقرار نشد. اینترنت و روشن بودن سرور را بررسی کنید.")
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            throw APIError(status: code, message: object?["error"] as? String ?? "خطای سرور (\(code))")
        }
        return data
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do {
            return try APIClient.decoder.decode(T.self, from: data)
        } catch {
            throw APIError(status: 0, message: "پاسخ سرور خوانده نشد. سرور را به آخرین نسخه به‌روز کنید.")
        }
    }

    func get<T: Decodable>(_ path: String) async throws -> T {
        try decode(try await data("GET", path))
    }

    /// POST / PUT / PATCH / DELETE with a JSON object. Values that are nil are sent as null.
    @discardableResult
    func send(_ method: String, _ path: String, _ json: [String: Any?]? = nil) async throws -> Ok {
        var body: Data?
        if let json {
            body = try JSONSerialization.data(withJSONObject: json.mapValues { $0 ?? NSNull() })
        }
        return try decode(try await data(method, path, body: body))
    }
}
