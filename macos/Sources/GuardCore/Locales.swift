import Foundation

public enum Locales {
    public static func parse(_ xml: String) -> [String: String] {
        guard let expression = try? NSRegularExpression(pattern: "<s key=\"([^\"]+)\">([\\s\\S]*?)</s>", options: []) else { return [:] }
        let range = NSRange(xml.startIndex..<xml.endIndex, in: xml)
        var result: [String: String] = [:]
        expression.enumerateMatches(in: xml, options: [], range: range) { match, _, _ in
            guard let match, match.numberOfRanges == 3,
                  let keyRange = Range(match.range(at: 1), in: xml),
                  let valueRange = Range(match.range(at: 2), in: xml) else { return }
            result[String(xml[keyRange])] = decodeEntities(String(xml[valueRange])).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }

    public static func resolve(preference: String, preferredLanguages: [String], supported: [String]) -> String {
        let known = Set(supported)
        if preference != "auto" { return known.contains(preference) ? preference : "en" }
        for tag in preferredLanguages {
            let normalized = tag.replacingOccurrences(of: "_", with: "-")
            if known.contains(normalized) { return normalized }
            let primary = normalized.split(separator: "-").first.map(String.init) ?? normalized
            if primary == "zh" && known.contains("zh") { return "zh" }
            if known.contains(primary) { return primary }
        }
        return "en"
    }

    public static func format(_ template: String, _ args: [String]) -> String {
        var result = template
        for (index, arg) in args.enumerated() {
            result = result.replacingOccurrences(of: "{\(index)}", with: arg)
        }
        return result
    }

    private static func decodeEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
