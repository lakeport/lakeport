#if canImport(UIKit)
import Foundation
import UIKit
#if canImport(LakeportIOS)
import LakeportIOS
#endif

@MainActor
private final class ConformanceBadgeView: UIView {
    static var creationCount: Int = 0

    let instanceNumber: Int
    private var updateCount: Int = 0
    let label = UILabel()

    override init(frame: CGRect) {
        Self.creationCount += 1
        self.instanceNumber = Self.creationCount
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.02, green: 0.59, blue: 0.41, alpha: 1.0)
        layer.cornerRadius = 6
        clipsToBounds = true

        label.textColor = .white
        label.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .bold)
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        label.isAccessibilityElement = false
        addSubview(label)

        isAccessibilityElement = true
        accessibilityIdentifier = "conformance-native-badge"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 6, dy: 2)
    }

    func apply(attributes: [String: String]) {
        updateCount += 1
        let status = attributes["status"] ?? "missing"
        let ready = attributes["ready"] ?? "missing"
        let text = "NV#\(instanceNumber) upd=\(updateCount) ready=\(ready) \(status)"
        label.text = text
        accessibilityLabel = text
    }
}

@_cdecl("lakeport_autolink_register_plugins")
public func lakeport_autolink_register_plugins() {
    precondition(Thread.isMainThread, "lakeport_autolink_register_plugins must be invoked on the main thread")
    MainActor.assumeIsolated {
        _ = NativeAppleViewRegistry.registerAppShellConfigurator(id: "lakeport.conformance.badge") { registry in
            registry.register(
                viewType: "lakeport.conformance.badge",
                factory: { _, _, attributes in
                    let v = ConformanceBadgeView(frame: .zero)
                    v.apply(attributes: attributes)
                    return v
                },
                updater: { view, attributes in
                    if let badge = view as? ConformanceBadgeView {
                        badge.apply(attributes: attributes)
                    }
                }
            )
        }
    }
}
#endif
