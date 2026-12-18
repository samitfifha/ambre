import Foundation

/// Coût d'une réponse de Claude, en équivalent API.
public struct CostEntry: Codable, Equatable, Sendable {
    public var t: Double
    public var r: String
    public var project: String
    public var usd: Double

    public init(t: Double, r: String, project: String, usd: Double) {
        self.t = t; self.r = r; self.project = project; self.usd = usd
    }
}

public enum Pricing {
    public static let updated = "2026-11-03"

    /// in, out, écriture cache 5 min, écriture cache 1 h, lecture cache ; en $ par million de tokens.
    private typealias Rates = (inp: Double, out: Double, w5m: Double, w1h: Double, read: Double)

    private static let opus55: Rates = (4, 20, 5, 8, 0.20)
    private static let opus: Rates = (5, 25, 6.25, 10, 0.50)
    private static let table: [String: Rates] = [
        "claude-opus-5-5": opus55,
        "claude-opus-5": opus, "claude-opus-4-8": opus, "claude-opus-4-7": opus, "claude-opus-4-6": opus,
        "claude-sonnet-5-5": (2, 10, 2.5, 4, 0.10),
        "claude-sonnet-5": (2, 10, 2.5, 4, 0.20),
        "claude-haiku-5-5": (0.10, 0.50, 0.125, 0.20, 0.01),
        "claude-fable-5-2": (8, 40, 10, 16, 0.20),
    ]
    private static let families = [
        "opus": "claude-opus-5-5", "sonnet": "claude-sonnet-5-5",
        "haiku": "claude-haiku-5-5", "fable": "claude-fable-5-2",
    ]

    // Un seul formateur pour des millions de lignes ; il ne change jamais après création.
    nonisolated(unsafe) private static let dateFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static func rates(for model: String) -> Rates {
        if let exact = table[model] { return exact }
        for (family, key) in families where model.contains(family) { return table[key]! }
        return opus55
    }

    private static func tokens(_ value: JSONValue?) -> Double? {
        if case .number(let n)? = value { return n }
        return nil
    }

    // shortcut: palier Haiku au-delà de 100K tokens ignoré, à prendre en compte si Haiku devient fréquent.
    static func usd(model: String, usage: JSONValue) -> Double? {
        if model == "<synthetic>" { return nil }
        let r = rates(for: model)
        let t5 = tokens(usage["cache_creation"]?["ephemeral_5m_input_tokens"])
        let t1 = tokens(usage["cache_creation"]?["ephemeral_1h_input_tokens"])
        let w5: Double, w1: Double
        if t5 != nil || t1 != nil {
            (w5, w1) = (t5 ?? 0, t1 ?? 0)
        } else {
            (w5, w1) = (tokens(usage["cache_creation_input_tokens"]) ?? 0, 0)
        }
        let total = (tokens(usage["input_tokens"]) ?? 0) * r.inp
            + (tokens(usage["output_tokens"]) ?? 0) * r.out
            + (tokens(usage["cache_read_input_tokens"]) ?? 0) * r.read
            + w5 * r.w5m + w1 * r.w1h
        return total / 1_000_000
    }

    static func entry(line: Data, projectOf: (String) -> String) -> CostEntry? {
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: line),
              let usage = json["message"]?["usage"],
              let model = json["message"]?["model"]?.string,
              let requestId = json["requestId"]?.string,
              let cwd = json["cwd"]?.string,
              let stamp = json["timestamp"]?.string,
              let date = dateFormatter.date(from: stamp),
              let usd = usd(model: model, usage: usage)
        else { return nil }
        return CostEntry(t: date.timeIntervalSince1970, r: requestId, project: projectOf(cwd), usd: usd)
    }
}
