import Foundation

public struct LimitWindow: Codable, Equatable, Sendable {
    public var usedPercentage: Double
    public var resetsAt: Double

    public init(usedPercentage: Double, resetsAt: Double) {
        self.usedPercentage = usedPercentage; self.resetsAt = resetsAt
    }

    enum CodingKeys: String, CodingKey {
        case usedPercentage = "used_percentage"
        case resetsAt = "resets_at"
    }
}

/// Clés `five_hour` et `seven_day`.
public typealias Limits = [String: LimitWindow]

public enum LimitRules {
    static let windows = ["five_hour", "seven_day"]
    static let sameWindowTolerance = 60.0  // secondes

    /// Garde la mesure la plus récente de chaque fenêtre : dans une même fenêtre,
    /// l'usage ne fait qu'augmenter, donc la plus grande valeur est la plus récente.
    public static func merge(old: Limits, new: JSONValue?, now: Double) -> Limits {
        var merged: Limits = [:]
        for name in windows {
            let candidates = [old[name], window(new?[name])].compactMap { $0 }.filter { $0.resetsAt > now }
            guard let latest = candidates.map(\.resetsAt).max() else { continue }
            let current = candidates.filter { latest - $0.resetsAt <= sameWindowTolerance }
            merged[name] = LimitWindow(usedPercentage: current.map(\.usedPercentage).max()!, resetsAt: latest)
        }
        return merged
    }

    /// Vrai si le pourcentage entier, l'ensemble des fenêtres ou une fenêtre (resets_at) a changé.
    static func worthRecording(old: Limits, new: Limits) -> Bool {
        guard Set(old.keys) == Set(new.keys) else { return true }
        return new.contains { name, window in
            let before = old[name]!
            return Int(before.usedPercentage.rounded()) != Int(window.usedPercentage.rounded())
                || abs(before.resetsAt - window.resetsAt) > sameWindowTolerance
        }
    }

    static func window(_ value: JSONValue?) -> LimitWindow? {
        guard case .number(let used)? = value?["used_percentage"],
              case .number(let reset)? = value?["resets_at"] else { return nil }
        return LimitWindow(usedPercentage: used, resetsAt: reset)
    }
}
