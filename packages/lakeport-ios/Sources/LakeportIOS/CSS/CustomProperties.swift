import Foundation

/// Computed custom properties (`--*`) of one element as an immutable persistent chain over its parent's.
public final class CustomProperties: Sendable {
    enum Entry: Equatable, Sendable {
        case valid(String)
        case invalid // guaranteed-invalid (e.g. `initial` on unregistered or cycle member); hides inherited values
    }

    public static let EMPTY = CustomProperties(parent: nil, own: [:], registrations: [:])

    let parent: CustomProperties?
    let own: [String: Entry]
    let registrations: [String: LpCssStylesheet.PropertyRegistration]

    init(
        parent: CustomProperties?,
        own: [String: Entry],
        registrations: [String: LpCssStylesheet.PropertyRegistration] = [:]
    ) {
        self.parent = parent
        self.own = own
        self.registrations = registrations
    }

    /// Computed value (whitespace-trimmed token string), or `nil` when absent or guaranteed-invalid.
    public func get(_ name: String) -> String? {
        if let entry = own[name] {
            switch entry {
            case .valid(let v): return v
            case .invalid: return nil
            }
        }
        if let reg = registrations[name], !reg.inherits {
            return reg.initialValue
        }
        var cur: CustomProperties? = parent
        while let c = cur {
            if let entry = c.own[name] {
                switch entry {
                case .valid(let v): return v
                case .invalid: return nil
                }
            }
            cur = c.parent
        }
        return registrations[name]?.initialValue
    }

    var declaresOwn: Bool {
        !own.isEmpty
    }

    /// Flattened view of active valid custom properties.
    public func flatten() -> [String: String] {
        var merged: [String: Entry] = [:]
        for (name, reg) in registrations {
            if let iv = reg.initialValue {
                merged[name] = .valid(iv)
            }
        }
        var ancestors: [CustomProperties] = []
        var cur: CustomProperties? = parent
        while let c = cur {
            ancestors.append(c)
            cur = c.parent
        }
        for c in ancestors.reversed() {
            for (k, v) in c.own {
                if let reg = registrations[k], !reg.inherits {
                    continue
                }
                merged[k] = v
            }
        }
        for (k, v) in own {
            merged[k] = v
        }
        var out: [String: String] = [:]
        for (k, v) in merged {
            if case .valid(let str) = v {
                out[k] = str
            }
        }
        return out
    }
}
