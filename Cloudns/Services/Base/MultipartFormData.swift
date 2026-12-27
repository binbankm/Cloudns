import Foundation

// MARK: - MultipartPart

/// A single part of a `multipart/form-data` payload.
struct MultipartPart: Sendable {
    let name: String
    let filename: String?
    let contentType: String?
    let data: Data
}

// MARK: - MultipartFormData

/// Minimal `multipart/form-data` encoder / decoder used for Cloudflare Worker & Snippet uploads.
enum MultipartFormData {
    /// Extracts the `boundary` parameter from a `Content-Type` header value.
    static func boundary(fromContentType contentType: String) -> String? {
        for rawParam in contentType.split(separator: ";") {
            let param = rawParam.trimmingCharacters(in: .whitespaces)
            guard param.lowercased().hasPrefix("boundary=") else { continue }
            var value = String(param.dropFirst("boundary=".count))
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            return value.isEmpty ? nil : value
        }
        return nil
    }

    /// Parses a `multipart/form-data` body into its parts.
    static func parse(data: Data, boundary: String) -> [MultipartPart] {
        let delimiter = Data("--\(boundary)".utf8)
        let headerSeparator = Data("\r\n\r\n".utf8)
        let crlf = Data("\r\n".utf8)

        var parts: [MultipartPart] = []
        guard var cursor = data.range(of: delimiter)?.upperBound else { return parts }

        while cursor < data.endIndex {
            // Closing delimiter "--boundary--"
            if data[cursor...].starts(with: Data("--".utf8)) { break }
            // Skip the CRLF that follows the delimiter line
            if data[cursor...].starts(with: crlf) { cursor = data.index(cursor, offsetBy: crlf.count) }

            guard let nextDelimiter = data.range(of: delimiter, in: cursor ..< data.endIndex) else { break }
            var partEnd = nextDelimiter.lowerBound
            // Body is terminated by CRLF right before the next delimiter
            if partEnd - cursor >= crlf.count,
               data[data.index(partEnd, offsetBy: -crlf.count) ..< partEnd] == crlf {
                partEnd = data.index(partEnd, offsetBy: -crlf.count)
            }

            let partData = data[cursor ..< partEnd]
            if let headerEnd = partData.range(of: headerSeparator) {
                let headerText = String(data: partData[partData.startIndex ..< headerEnd.lowerBound], encoding: .utf8) ?? ""
                let body = Data(partData[headerEnd.upperBound ..< partData.endIndex])
                let headers = parseHeaders(headerText)
                let disposition = headers["content-disposition"] ?? ""
                let name = dispositionParameter("name", in: disposition) ?? ""
                let filename = dispositionParameter("filename", in: disposition)
                parts.append(MultipartPart(
                    name: name.isEmpty ? (filename ?? "") : name,
                    filename: filename,
                    contentType: headers["content-type"],
                    data: body
                ))
            }
            cursor = nextDelimiter.upperBound
        }
        return parts
    }

    /// Encodes the given parts into a `multipart/form-data` body.
    static func encode(parts: [MultipartPart], boundary: String) -> Data {
        var body = Data()
        for part in parts {
            body.append(Data("--\(boundary)\r\n".utf8))
            var disposition = "Content-Disposition: form-data; name=\"\(escape(part.name))\""
            if let filename = part.filename {
                disposition += "; filename=\"\(escape(filename))\""
            }
            body.append(Data("\(disposition)\r\n".utf8))
            if let contentType = part.contentType, !contentType.isEmpty {
                // Content types round-trip from server responses; never let one
                // inject extra multipart headers.
                let safeContentType = contentType
                    .replacingOccurrences(of: "\r", with: "")
                    .replacingOccurrences(of: "\n", with: "")
                body.append(Data("Content-Type: \(safeContentType)\r\n".utf8))
            }
            body.append(Data("\r\n".utf8))
            body.append(part.data)
            body.append(Data("\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        return body
    }

    // MARK: - Private Helpers

    private static func parseHeaders(_ text: String) -> [String: String] {
        var headers: [String: String] = [:]
        for line in text.components(separatedBy: "\r\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[line.startIndex ..< colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }
        return headers
    }

    private static func dispositionParameter(_ key: String, in disposition: String) -> String? {
        for rawParam in disposition.split(separator: ";") {
            let param = rawParam.trimmingCharacters(in: .whitespaces)
            let prefix = "\(key)="
            guard param.lowercased().hasPrefix(prefix) else { continue }
            var value = String(param.dropFirst(prefix.count))
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            return value
        }
        return nil
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "\"", with: "%22")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
    }
}
