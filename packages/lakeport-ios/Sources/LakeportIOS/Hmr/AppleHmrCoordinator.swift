import Foundation

/// Coordinates authenticated Mach-O `.dylib` and `.lpcss` hot reloads on iOS & macOS.
///
/// Guarantees:
/// - Verifies P-256 ECDSA, optional HMAC-SHA256, anti-replay nonce/sequence, SHA-256,
///   and Mach-O headers via `AppleHmrVerifier` before touching the live session.
/// - Defers disruptive swaps while an IME text composition is active (`hasActiveTextComposition`)
///   and automatically flushes the latest deferred candidate when composition commits/ends.
/// - Reconciles in-flight effects cleanly (`reconcileEffects: true`) so superseded timers,
///   network requests, and WebSockets are cancelled at cutover and candidate init effects rebind.
/// - Reclaims superseded staged `.dylib` files immediately after `dlclose` (`oldClient.close()`)
///   so 100+ reload dev sessions stay flat in RSS, Mach-O image count, and disk usage.
@MainActor
public final class AppleHmrCoordinator {
    public enum AdmissionOutcome: Equatable, Sendable {
        case admittedModule(reload: UInt32, sequence: UInt64)
        case admittedStyles(sequence: UInt64)
        case deferredForComposition(sequence: UInt64)
        case rejected(String)
    }

    public private(set) var admittedModuleCount: Int = 0
    public private(set) var admittedStyleCount: Int = 0
    public private(set) var deferredCount: Int = 0
    public private(set) var rejectedCount: Int = 0
    public private(set) var reclaimedDylibCount: Int = 0
    public private(set) var activeModuleSha256: String

    private unowned let session: NativeRuntimeSession
    private let verifier: AppleHmrVerifier
    private var activeStagedModuleURL: URL?
    private var deferredArtifact: VerifiedAppleHmrArtifact?
    private var pollTask: Task<Void, Never>?
    private var onAdmission: (@MainActor @Sendable (AdmissionOutcome) -> Void)?

    public init(session: NativeRuntimeSession,
                verifier: AppleHmrVerifier,
                initialModuleSha256: String = "",
                onAdmission: (@MainActor @Sendable (AdmissionOutcome) -> Void)? = nil) {
        self.session = session
        self.verifier = verifier
        self.activeModuleSha256 = initialModuleSha256.lowercased()
        self.onAdmission = onAdmission
        session.onCompositionEnd = { [weak self] in
            self?.flushDeferredIfReady()
        }
    }

    deinit {
        pollTask?.cancel()
    }

    /// Admit a signed manifest + artifact bytes (from HTTP dev server, file watcher, or test harness).
    @discardableResult
    public func admit(
        manifestBytes: Data,
        nowEpochSeconds: Int64 = Int64(Date().timeIntervalSince1970),
        fetchStylesheet: (String) throws -> Data,
        fetchModule: ((String) throws -> Data)? = nil
    ) -> AdmissionOutcome {
        let verified: VerifiedAppleHmrArtifact
        do {
            verified = try verifier.verifyAndStage(
                manifestBytes: manifestBytes,
                nowEpochSeconds: nowEpochSeconds,
                fetchStylesheet: fetchStylesheet,
                fetchModule: fetchModule
            )
        } catch {
            rejectedCount += 1
            let outcome = AdmissionOutcome.rejected(String(describing: error))
            onAdmission?(outcome)
            return outcome
        }

        if verified.manifest.kind == .module && session.hasActiveTextComposition {
            // Supersede any older deferred staged dylib cleanly on disk.
            if let oldDeferred = deferredArtifact?.stagedModuleURL {
                Self.removeStagedFile(oldDeferred)
            }
            deferredArtifact = verified
            deferredCount += 1
            let outcome = AdmissionOutcome.deferredForComposition(sequence: verified.manifest.sequence)
            onAdmission?(outcome)
            return outcome
        }

        return applyVerified(verified)
    }

    /// Automatically called via `session.onCompositionEnd` (or manually by platform IME delegates).
    @discardableResult
    public func flushDeferredIfReady() -> AdmissionOutcome? {
        guard let pending = deferredArtifact, !session.hasActiveTextComposition else { return nil }
        deferredArtifact = nil
        return applyVerified(pending)
    }

    private func applyVerified(_ artifact: VerifiedAppleHmrArtifact) -> AdmissionOutcome {
        switch artifact.manifest.kind {
        case .styles:
            guard let base = artifact.manifest.baseModuleSha256?.lowercased(),
                  activeModuleSha256.isEmpty || base == activeModuleSha256 else {
                rejectedCount += 1
                let outcome = AdmissionOutcome.rejected("stylesheet belongs to an unadmitted Mach-O generation")
                onAdmission?(outcome)
                return outcome
            }
            do {
                try session.replaceStylesheet(artifact.stylesheet)
                admittedStyleCount += 1
                let outcome = AdmissionOutcome.admittedStyles(sequence: artifact.manifest.sequence)
                onAdmission?(outcome)
                return outcome
            } catch {
                rejectedCount += 1
                let outcome = AdmissionOutcome.rejected(String(describing: error))
                onAdmission?(outcome)
                return outcome
            }

        case .module:
            guard let stagedURL = artifact.stagedModuleURL else {
                rejectedCount += 1
                let outcome = AdmissionOutcome.rejected("missing staged Mach-O URL")
                onAdmission?(outcome)
                return outcome
            }
            do {
                try session.replace(moduleURL: stagedURL, stylesheet: artifact.stylesheet, reconcileEffects: true)
                let previousURL = activeStagedModuleURL
                activeStagedModuleURL = stagedURL
                if let sha = artifact.moduleSha256 { activeModuleSha256 = sha }
                admittedModuleCount += 1
                if let previousURL {
                    // Old client has already been dlclose'd inside session.commit(_:); unlink staged file now.
                    Self.removeStagedFile(previousURL)
                    reclaimedDylibCount += 1
                }
                let outcome = AdmissionOutcome.admittedModule(reload: session.epoch.reload, sequence: artifact.manifest.sequence)
                onAdmission?(outcome)
                return outcome
            } catch {
                Self.removeStagedFile(stagedURL)
                rejectedCount += 1
                let outcome = AdmissionOutcome.rejected(String(describing: error))
                onAdmission?(outcome)
                return outcome
            }
        }
    }

    /// Start background HTTP polling against a Lakeport native dev server (`manifest.json` + relative assets).
    public func startPolling(baseURL: URL, intervalNanoseconds: UInt64 = 350_000_000, urlSession: URLSession = .shared) {
        stopPolling()
        pollTask = Task { @MainActor [weak self] in
            var lastETag: String?
            while !Task.isCancelled {
                guard let self, !self.session.isClosed else { break }
                let manifestURL = baseURL.appendingPathComponent("manifest.json")
                var request = URLRequest(url: manifestURL)
                request.cachePolicy = .reloadIgnoringLocalCacheData
                if let etag = lastETag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
                do {
                    let (data, response) = try await urlSession.data(for: request)
                    if let http = response as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty {
                        lastETag = http.value(forHTTPHeaderField: "ETag")
                        let manifest = try AppleHmrManifest.decode(data)
                        let styleData = try await Self.fetchAsset(baseURL: baseURL, relativePath: manifest.stylePath, session: urlSession)
                        let moduleData: Data?
                        if manifest.kind == .module, let modPath = manifest.modulePath {
                            moduleData = try await Self.fetchAsset(baseURL: baseURL, relativePath: modPath, session: urlSession)
                        } else {
                            moduleData = nil
                        }
                        _ = self.admit(
                            manifestBytes: data,
                            fetchStylesheet: { _ in styleData },
                            fetchModule: { _ in
                                guard let moduleData else { throw AppleHmrManifest.Failure("missing fetched module bytes") }
                                return moduleData
                            }
                        )
                    }
                } catch {
                    // Transient dev-server poll failures leave the active app untouched.
                }
                try? await Task.sleep(nanoseconds: intervalNanoseconds)
            }
        }
    }

    public func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    public func cleanup() {
        stopPolling()
        if let pending = deferredArtifact?.stagedModuleURL {
            Self.removeStagedFile(pending)
            deferredArtifact = nil
        }
        if let active = activeStagedModuleURL {
            Self.removeStagedFile(active)
            activeStagedModuleURL = nil
        }
    }

    private static func fetchAsset(baseURL: URL, relativePath: String, session: URLSession) async throws -> Data {
        guard NativeAppConfiguration.validRelativeAsset(relativePath) else {
            throw AppleHmrManifest.Failure("invalid relative asset path \(relativePath)")
        }
        var request = URLRequest(url: baseURL.appendingPathComponent(relativePath))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw AppleHmrManifest.Failure("failed to fetch \(relativePath)")
        }
        return data
    }

    private static func removeStagedFile(_ url: URL) {
        _ = chmod(url.path, 0o600)
        try? FileManager.default.removeItem(at: url)
    }
}
