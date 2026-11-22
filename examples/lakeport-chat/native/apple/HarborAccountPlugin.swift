import Foundation
import Security
import StoreKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
#if canImport(LakeportIOS)
import LakeportIOS
#endif

/// App-owned trusted platform glue. No product IDs or entitlement business rules invented here.
public final class HarborAccountPlugin: LakeportNativePlugin {
    public let pluginId = "dev.lakeport.harbor.account"
    private let store = HarborSecureStore()
    private let gate = NSLock()
    private var prompting = false
    public static func register() { LakeportPluginRegistry.shared.register(plugin: HarborAccountPlugin()) }
    private var products: [String] {
        (Bundle.main.object(forInfoDictionaryKey: "LakeportIAPProductIDs") as? [String] ?? []).filter { !$0.isEmpty }
    }
    private func account(_ value: String) throws -> String {
        // Credential namespace is the configured endpoint origin, never a filesystem path.
        guard let url = URL(string: value), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/", value.utf8.count <= 512 else {
            throw LakeportPluginError(code: .invalidArgs, message: "Credential requires an HTTPS endpoint origin")
        }
        return "\(url.scheme!)://\(url.host!.lowercased())\(url.port.map { ":\($0)" } ?? "")"
    }
    public func invoke(method: String, payload: String, completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        do {
            switch method {
            case "capabilities.v1": completion(.success(products.isEmpty ? "secure.v1" : "secure.v1|storekit.v1"))
            case "credential.status.v1": completion(.success(try store.read(account: account(payload)) == nil ? "absent" : "stored"))
            case "credential.delete.v1": try store.remove(account: account(payload)); completion(.success("absent"))
            case "credential.edit.v1":
                let key = try account(payload)
                DispatchQueue.main.async { self.prompt(account: key, completion: completion) }
            case "iap.reconcile.v1", "iap.restore.v1", "iap.purchase.v1":
                guard #available(iOS 15.0, macOS 12.0, *), !products.isEmpty else {
                    throw LakeportPluginError(code: .unavailable, message: "No sandbox store products configured for this app")
                }
                let allowed = products
                Task {
                    do {
                        if method == "iap.restore.v1" { try await AppStore.sync() }
                        if method == "iap.purchase.v1" {
                            #if !targetEnvironment(simulator)
                            guard Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" else {
                                throw LakeportPluginError(code: .unavailable, message: "Purchases are restricted to the sandbox environment")
                            }
                            #endif
                            guard allowed.contains(payload) else { throw LakeportPluginError(code: .invalidArgs, message: "Product is not configured for this app") }
                            guard let product = try await Product.products(for: [payload]).first else {
                                throw LakeportPluginError(code: .unavailable, message: "Configured product is unavailable from this storefront")
                            }
                            guard product.type != .consumable else {
                                throw LakeportPluginError(code: .unavailable, message: "Consumable fulfillment is not configured")
                            }
                            switch try await product.purchase() {
                            case .userCancelled: throw LakeportPluginError(code: .cancelled, message: "Purchase cancelled")
                            case .pending: completion(.success("pending")); return
                            case .success(let verification):
                                guard case .verified(let transaction) = verification else {
                                    throw LakeportPluginError(code: .permissionDenied, message: "Store transaction verification failed")
                                }
                                // Non-consumable/subscription only. Consumables require a durable fulfillment ledger.
                                guard transaction.productType != .consumable else {
                                    throw LakeportPluginError(code: .unavailable, message: "Consumable fulfillment is not configured")
                                }
                                await transaction.finish()
                            @unknown default: throw LakeportPluginError(code: .unavailable, message: "Unknown store outcome; reconcile before retrying")
                            }
                        }
                        var owned: [String] = []
                        for await result in Transaction.currentEntitlements {
                            guard case .verified(let tx) = result else {
                                throw LakeportPluginError(code: .permissionDenied, message: "Entitlement verification failed")
                            }
                            if allowed.contains(tx.productID), tx.revocationDate == nil,
                               tx.expirationDate == nil || tx.expirationDate! > Date() { owned.append(tx.productID) }
                        }
                        completion(.success(owned.isEmpty ? "none" : "owned:" + owned.sorted().joined(separator: ",")))
                    } catch let error as LakeportPluginError { completion(.failure(error)) }
                    catch { completion(.failure(.init(code: .unavailable, message: "Store request failed; reconcile before retrying"))) }
                }
            default: throw LakeportPluginError(code: .notImplemented, message: "Unknown account method version")
            }
        } catch let error as LakeportPluginError { completion(.failure(error)) }
        catch { completion(.failure(.init(code: .unavailable, message: "Platform credential store is locked or unavailable"))) }
    }
    private func prompt(account: String, completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        gate.lock(); let busy = prompting; if !busy { prompting = true }; gate.unlock()
        guard !busy else { completion(.failure(.init(code: .unavailable, message: "Credential prompt already open"))); return }
        let done: (Result<String, LakeportPluginError>) -> Void = { result in
            self.gate.lock(); self.prompting = false; self.gate.unlock(); completion(result)
        }
        let save: (String) -> Void = { text in
            do { try self.store.put(account: account, secret: Data(text.utf8)); done(.success("stored")) }
            catch { done(.failure(.init(code: .unavailable, message: "Credential could not be saved"))) }
        }
        #if canImport(UIKit)
        let presentationCheck = LakeportOwnerScope()
        guard var presenter = LakeportApplicationContext.shared.foregroundPresenter(for: presentationCheck) else {
            done(.failure(.init(code: .unavailable, message: "No foreground credential presentation context"))); return
        }
        while let child = presenter.presentedViewController { presenter = child }
        let alert = UIAlertController(title: "Store endpoint credential", message: account + "\nStored on this device. Never displayed in chat logs.", preferredStyle: .alert)
        alert.addTextField { field in field.isSecureTextEntry = true; field.placeholder = "Access token"; field.textContentType = .password }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done(.failure(.init(code: .cancelled, message: "Credential entry cancelled"))) })
        alert.addAction(UIAlertAction(title: "Save", style: .default) { _ in save(alert.textFields?.first?.text ?? "") })
        presenter.present(alert, animated: true)
        #elseif canImport(AppKit)
        guard NSApp.isActive else { done(.failure(.init(code: .unavailable, message: "App is not active"))); return }
        let alert = NSAlert(); alert.messageText = "Store endpoint credential"; alert.informativeText = account
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24)); alert.accessoryView = field
        alert.addButton(withTitle: "Save"); alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { save(field.stringValue) }
        else { done(.failure(.init(code: .cancelled, message: "Credential entry cancelled"))) }
        #endif
    }
}
