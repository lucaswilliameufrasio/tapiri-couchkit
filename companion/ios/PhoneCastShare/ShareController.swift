import Security
import UIKit
import UniformTypeIdentifiers

private struct Destination: Decodable {
    let host: String
    let port: Int
    let token: String
    let kind: String
}

private func stored<T: Decodable>(_ key: String, as type: T.Type) -> T? {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrAccount as String: key,
        kSecAttrService as String: "flutter_secure_storage_service",
        kSecReturnData as String: true
    ]
    var value: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
          let data = value as? Data else { return nil }
    return try? JSONDecoder().decode(type, from: data)
}

final class ShareController: UITableViewController {
    private var destinations: [Destination] = []
    private var names: [String: String] = [:]
    private var sending = false
    private var upload: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        destinations = (stored("endpoints", as: [Destination].self) ?? []).filter { $0.kind == "phonecast" }
        names = stored("tv_names", as: [String: String].self) ?? [:]
        let cancel = UIButton(type: .system)
        cancel.setTitle("Cancelar", for: .normal)
        cancel.frame.size.height = 48
        cancel.addTarget(self, action: #selector(close), for: .touchUpInside)
        tableView.tableFooterView = cancel
        tableView.reloadData()
    }

    @objc private func close() {
        upload?.cancel()
        extensionContext?.completeRequest(returningItems: nil)
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if sending { return "Enviando ao PhoneCast…" }
        return destinations.isEmpty ? "Pareie o PhoneCast no Couchkit antes de compartilhar." : "Enviar para a TV"
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        destinations.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        let host = destinations[path.row].host
        cell.textLabel?.text = names[host] ?? host
        cell.detailTextLabel?.text = host
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        guard !sending, let input = extensionContext?.inputItems.first as? NSExtensionItem,
              let provider = input.attachments?.first else { return }
        let destination = destinations[path.row]
        sending = true
        tableView.reloadData()
        upload = Task {
            do {
                try await send(provider, to: destination)
                close()
            } catch {
                if Task.isCancelled { return }
                sending = false
                tableView.reloadData()
                let alert = UIAlertController(title: "Não foi possível enviar", message: "Confira a mídia, a rede local e o pareamento da TV.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            }
        }
    }

    private func send(_ provider: NSItemProvider, to tv: Destination) async throws {
        var target = URLComponents()
        target.scheme = "http"
        target.host = tv.host
        target.port = tv.port
        var query = [URLQueryItem(name: "k", value: tv.token)]
        var file: URL?
        defer { if let file = file { try? FileManager.default.removeItem(at: file) } }
        if let type = provider.registeredTypeIdentifiers.compactMap({ UTType($0) }).first(where: {
            $0.conforms(to: .image) || $0.conforms(to: .movie)
        }) {
            let copy: URL = try await withCheckedThrowingContinuation { continuation in
                provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                    do {
                        guard let source = url else { throw error ?? URLError(.cannotOpenFile) }
                        let copy = FileManager.default.temporaryDirectory
                            .appendingPathComponent(UUID().uuidString).appendingPathExtension(source.pathExtension)
                        try FileManager.default.copyItem(at: source, to: copy)
                        continuation.resume(returning: copy)
                    } catch { continuation.resume(throwing: error) }
                }
            }
            file = copy
            query.append(URLQueryItem(name: "name", value: provider.suggestedName ?? copy.lastPathComponent))
            query.append(URLQueryItem(name: "type", value: type.preferredMIMEType ?? UTType(filenameExtension: copy.pathExtension)?.preferredMIMEType))
            target.path = "/api/upload"
        } else {
            let isURL = provider.hasItemConformingToTypeIdentifier(UTType.url.identifier)
            let link: String = try await withCheckedThrowingContinuation { continuation in
                provider.loadItem(forTypeIdentifier: (isURL ? UTType.url : .plainText).identifier, options: nil) { item, error in
                    let text = (item as? URL)?.absoluteString ?? (item as? String)
                    if let text = text, let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
                       ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil {
                        continuation.resume(returning: url.absoluteString)
                    } else { continuation.resume(throwing: error ?? URLError(.badURL)) }
                }
            }
            query.append(URLQueryItem(name: "url", value: link))
            target.path = "/api/link"
        }
        target.queryItems = query
        guard let url = target.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        let response: URLResponse
        let data: Data
        if let file = file {
            request.httpMethod = "POST"
            (data, response) = try await URLSession.shared.upload(for: request, fromFile: file)
        } else {
            (data, response) = try await URLSession.shared.data(for: request)
        }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let result = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              result["ok"] as? Bool == true else {
            throw URLError(.badServerResponse)
        }
    }
}
