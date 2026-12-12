import Foundation
import UIKit

struct AgentHealth: Decodable {
    let ok: Bool
    let hostname: String?
    let user: String?
    let desktop: String?
    let version: String?
}

struct AgentResult: Decodable {
    let ok: Bool
    let message: String?
    let path: String?
    let output: String?
}

struct RemoteApp: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let icon: String?
    let comment: String?
    let terminal: Bool?
}

enum AgentError: LocalizedError {
    case invalidURL
    case unauthorized
    case http(Int, String?)
    case transport(String)
    case decoding

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Endereço do agente inválido."
        case .unauthorized:
            return "Token do agente recusado. Confira o token no PC."
        case .http(let code, let message):
            if let message, !message.isEmpty { return "Agente respondeu \(code): \(message)" }
            return "Agente respondeu HTTP \(code)."
        case .transport(let message):
            return "Não consegui falar com o agente: \(message)"
        case .decoding:
            return "Resposta inesperada do agente."
        }
    }
}

final class AgentClient {
    let baseURL: URL
    let token: String
    private let session: URLSession

    init?(host: Host, token: String) {
        guard !token.isEmpty, let baseURL = host.agentBaseURL else { return nil }
        self.baseURL = baseURL
        self.token = token

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 20
        configuration.waitsForConnectivity = false
        configuration.allowsCellularAccess = true
        configuration.allowsExpensiveNetworkAccess = true
        configuration.httpMaximumConnectionsPerHost = 4
        self.session = URLSession(configuration: configuration)
    }

    func health() async throws -> AgentHealth {
        let data = try await get(path: "health")
        return try decode(AgentHealth.self, from: data)
    }

    func apps() async throws -> [RemoteApp] {
        let data = try await get(path: "apps")
        struct Payload: Decodable { let apps: [RemoteApp] }
        return try decode(Payload.self, from: data).apps
    }

    func icon(id: String) async -> UIImage? {
        guard var components = URLComponents(url: baseURL.appendingPathComponent("icon"),
                                             resolvingAgainstBaseURL: false) else { return nil }
        components.queryItems = [URLQueryItem(name: "id", value: id)]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 8
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            return UIImage(data: data)
        } catch {
            return nil
        }
    }

    func run(action: String, arg: String? = nil) async throws -> AgentResult {
        var body: [String: Any] = ["action": action]
        if let arg { body["arg"] = arg }
        let data = try JSONSerialization.data(withJSONObject: body)

        var request = URLRequest(url: baseURL.appendingPathComponent("action"))
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("CachyRemote/1.0", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20

        let (responseData, response): (Data, URLResponse)
        do {
            (responseData, response) = try await session.data(for: request)
        } catch {
            throw AgentError.transport(error.localizedDescription)
        }
        try validate(response: response, data: responseData)
        return try decode(AgentResult.self, from: responseData)
    }

    func fetchFile(path: String) async throws -> Data {
        guard var components = URLComponents(url: baseURL.appendingPathComponent("file"),
                                             resolvingAgainstBaseURL: false) else {
            throw AgentError.invalidURL
        }
        components.queryItems = [URLQueryItem(name: "path", value: path)]
        guard let url = components.url else { throw AgentError.invalidURL }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw AgentError.transport(error.localizedDescription)
        }
        try validate(response: response, data: data)
        return data
    }

    // MARK: - Helpers

    private func get(path: String) async throws -> Data {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("CachyRemote/1.0", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 8

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw AgentError.transport(error.localizedDescription)
        }
        try validate(response: response, data: data)
        return data
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw AgentError.decoding }
        if http.statusCode == 401 { throw AgentError.unauthorized }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8)
            throw AgentError.http(http.statusCode, message)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw AgentError.decoding
        }
    }
}

final class IconCache {
    static let shared = IconCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(for key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func store(_ image: UIImage, for key: String) {
        cache.setObject(image, forKey: key as NSString)
    }
}
