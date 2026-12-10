import Foundation
import ObjectiveC.runtime
import UIKit
import AuthenticationServices

private func findActiveKeyWindow() -> UIWindow? {
    let windowScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    if let activeScene = windowScenes.first(where: { $0.activationState == .foregroundActive }) {
        if #available(iOS 15.0, *), let keyWindow = activeScene.keyWindow {
            return keyWindow
        }
        if let keyWindow = activeScene.windows.first(where: { $0.isKeyWindow }) {
            return keyWindow
        }
        if let firstWindow = activeScene.windows.first {
            return firstWindow
        }
    }
    for scene in windowScenes {
        if #available(iOS 15.0, *), let keyWindow = scene.keyWindow {
            return keyWindow
        }
        if let keyWindow = scene.windows.first(where: { $0.isKeyWindow }) {
            return keyWindow
        }
    }
    return windowScenes.first?.windows.first
}

@available(iOS 13.0, *)
@objc public class AppleAuthBridge: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    @objc public static let shared = AppleAuthBridge()
    private var activeController: ASAuthorizationController?
    private var isSigningIn: Bool = false

    @objc public func startSignIn() {
        DispatchQueue.main.async {
            guard !self.isSigningIn else { return }
            self.isSigningIn = true

            let appleIDProvider = ASAuthorizationAppleIDProvider()
            let request = appleIDProvider.createRequest()
            request.requestedScopes = [.fullName, .email]

            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            self.activeController = controller
            controller.performRequests()
        }
    }

    public func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        if let window = findActiveKeyWindow() {
            return window
        }
        return UIWindow()
    }

    public func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        let dict: [String: Any]
        if let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential {
            let userId = appleIDCredential.user
            let idTokenData = appleIDCredential.identityToken
            let idTokenString = idTokenData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let email = appleIDCredential.email ?? ""
            let givenName = appleIDCredential.fullName?.givenName ?? ""
            let familyName = appleIDCredential.fullName?.familyName ?? ""
            let displayName = [givenName, familyName].filter { !$0.isEmpty }.joined(separator: " ")

            dict = [
                "status": "success",
                "user_id": userId,
                "id_token": idTokenString,
                "identity_token": idTokenString,
                "email": email,
                "display_name": displayName
            ]
        } else {
            dict = [
                "status": "error",
                "error": "Unsupported credential type"
            ]
        }
        DispatchQueue.main.async {
            self.isSigningIn = false
            self.activeController = nil
            AppURLInterceptor.saveAuthResult(dict, filename: "auth_apple_result.json")
        }
    }

    public func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        let nsErr = error as NSError
        let isCancelled = (error as? ASAuthorizationError)?.code == .canceled
            || (nsErr.domain == ASAuthorizationError.errorDomain && nsErr.code == ASAuthorizationError.canceled.rawValue)
        let dict: [String: Any]
        if isCancelled {
            dict = [
                "status": "cancelled",
                "code": ASAuthorizationError.canceled.rawValue
            ]
        } else {
            dict = [
                "status": "error",
                "error": error.localizedDescription,
                "code": nsErr.code
            ]
        }
        DispatchQueue.main.async {
            self.isSigningIn = false
            self.activeController = nil
            AppURLInterceptor.saveAuthResult(dict, filename: "auth_apple_result.json")
        }
    }
}

@objc public class AppURLInterceptor: NSObject {
    private typealias OpenURLIMP = @convention(c) (AnyObject, Selector, UIApplication, URL, [UIApplication.OpenURLOptionsKey: Any]) -> Bool
    private typealias SceneOpenURLIMP = @convention(c) (AnyObject, Selector, UIScene, Set<UIOpenURLContext>) -> Void
    private typealias SceneWillConnectIMP = @convention(c) (AnyObject, Selector, UIScene, UISceneSession, UIScene.ConnectionOptions) -> Void

    private static var swizzledOpenURLClasses: Set<ObjectIdentifier> = []
    private static var originalOpenURLIMPs: [ObjectIdentifier: IMP] = [:]
    private static var installedOpenURLIMPs: Set<IMP> = []

    private static var swizzledSceneOpenURLClasses: Set<ObjectIdentifier> = []
    private static var originalSceneOpenURLIMPs: [ObjectIdentifier: IMP] = [:]
    private static var installedSceneOpenURLIMPs: Set<IMP> = []

    private static var swizzledSceneWillConnectClasses: Set<ObjectIdentifier> = []
    private static var originalSceneWillConnectIMPs: [ObjectIdentifier: IMP] = [:]
    private static var installedSceneWillConnectIMPs: Set<IMP> = []

    private static var hasRegisteredSceneObserver: Bool = false

    private static let authResultFilenames = ["auth_apple_result.json", "oauth_callback_result.json"]
    static let authMarkerFilename = "auth_user_dir_marker.json"
    static let authCleanupFilename = "auth_cleanup_trigger.json"
    private static let dirLock = NSLock()
    private static var activeUserDir: URL?

    public static func getSearchDirectories() -> [URL] {
        var dirs: [URL] = []
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            dirs.append(docs)
        }
        if let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            dirs.append(appSupport)
            dirs.append(appSupport.appendingPathComponent("Godot/app_userdata/Spiritbound"))
            dirs.append(appSupport.appendingPathComponent("Spiritbound"))
        }
        return dirs
    }

    public static func recordUserDirectory(_ dir: URL) {
        dirLock.lock()
        activeUserDir = dir
        dirLock.unlock()
    }

    public static func resolveUserDirectory() -> URL? {
        dirLock.lock()
        let cached = activeUserDir
        dirLock.unlock()
        if let cached = cached {
            return cached
        }
        let fm = FileManager.default
        for dir in getSearchDirectories() {
            if fm.fileExists(atPath: dir.appendingPathComponent(authMarkerFilename).path)
                || fm.fileExists(atPath: dir.appendingPathComponent("auth_apple_trigger.json").path) {
                recordUserDirectory(dir)
                return dir
            }
        }
        return fm.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    private static func excludeFromBackup(_ url: URL) {
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }

    public static func removeStaleAuthFiles(excluding keepURL: URL? = nil, filenames: [String]? = nil) {
        let fm = FileManager.default
        let targets = filenames ?? authResultFilenames
        let keepPath = keepURL?.standardizedFileURL.path
        for dir in getSearchDirectories() {
            for name in targets {
                let candidate = dir.appendingPathComponent(name).standardizedFileURL
                if let keepPath = keepPath, candidate.path == keepPath {
                    continue
                }
                if fm.fileExists(atPath: candidate.path) {
                    try? fm.removeItem(at: candidate)
                }
            }
        }
    }

    public static func saveAuthResult(_ dict: [String: Any], filename: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted]) else { return }
        guard let targetDir = resolveUserDirectory() else { return }
        try? FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        let targetURL = targetDir.appendingPathComponent(filename)
        removeStaleAuthFiles(excluding: targetURL, filenames: [filename])
        try? data.write(to: targetURL, options: [.atomic, .completeFileProtection])
        excludeFromBackup(targetURL)
    }

    @objc public static func setup(launchOptions: [AnyHashable: Any]? = nil) {
        removeStaleAuthFiles()
        if let gdtDelegate = NSClassFromString("GDTApplicationDelegate") {
            swizzleOpenURL(on: gdtDelegate)
            swizzleSceneOpenURL(on: gdtDelegate)
            swizzleSceneWillConnect(on: gdtDelegate)
        }
        if let appDelegate = UIApplication.shared.delegate {
            let delegateClass: AnyClass = type(of: appDelegate)
            swizzleOpenURL(on: delegateClass)
            swizzleSceneOpenURL(on: delegateClass)
            swizzleSceneWillConnect(on: delegateClass)
        }
        for scene in UIApplication.shared.connectedScenes {
            if let delegate = scene.delegate {
                let sceneDelegateClass: AnyClass = type(of: delegate)
                swizzleSceneOpenURL(on: sceneDelegateClass)
                swizzleSceneWillConnect(on: sceneDelegateClass)
            }
        }
        if !hasRegisteredSceneObserver {
            hasRegisteredSceneObserver = true
            NotificationCenter.default.addObserver(
                forName: UIScene.willConnectNotification,
                object: nil,
                queue: .main
            ) { notif in
                guard let scene = notif.object as? UIScene, let delegate = scene.delegate else { return }
                let sceneDelegateClass: AnyClass = type(of: delegate)
                swizzleSceneOpenURL(on: sceneDelegateClass)
                swizzleSceneWillConnect(on: sceneDelegateClass)
            }
        }
        if let launchURL = launchOptions?[UIApplication.LaunchOptionsKey.url] as? URL {
            _ = handleIncomingURL(launchURL)
        }
    }

    private static func swizzleOpenURL(on cls: AnyClass) {
        let classID = ObjectIdentifier(cls)
        guard !swizzledOpenURLClasses.contains(classID) else { return }
        swizzledOpenURLClasses.insert(classID)

        let sel = #selector(UIApplicationDelegate.application(_:open:options:))
        let existingMethod = class_getInstanceMethod(cls, sel)
        if let method = existingMethod {
            let origIMP = method_getImplementation(method)
            if installedOpenURLIMPs.contains(origIMP) {
                return
            }
            originalOpenURLIMPs[classID] = origIMP
        }

        let typeEncoding: UnsafePointer<CChar>?
        if let method = existingMethod {
            typeEncoding = method_getTypeEncoding(method)
        } else if let stub = class_getInstanceMethod(AppURLInterceptor.self, #selector(_openURLTypeEncodingStub(_:open:options:))) {
            typeEncoding = method_getTypeEncoding(stub)
        } else {
            typeEncoding = nil
        }

        let block: @convention(block) (AnyObject, UIApplication, URL, [UIApplication.OpenURLOptionsKey: Any]) -> Bool = { target, app, url, options in
            if AppURLInterceptor.handleIncomingURL(url) {
                return true
            }
            var cursor: AnyClass? = type(of: target)
            while let current = cursor {
                if let origIMP = AppURLInterceptor.originalOpenURLIMPs[ObjectIdentifier(current)] {
                    let fn = unsafeBitCast(origIMP, to: OpenURLIMP.self)
                    return fn(target, sel, app, url, options)
                }
                cursor = class_getSuperclass(current)
            }
            return false
        }
        let newIMP = imp_implementationWithBlock(block)
        installedOpenURLIMPs.insert(newIMP)
        class_replaceMethod(cls, sel, newIMP, typeEncoding)
    }

    private static func swizzleSceneOpenURL(on cls: AnyClass) {
        let classID = ObjectIdentifier(cls)
        guard !swizzledSceneOpenURLClasses.contains(classID) else { return }
        swizzledSceneOpenURLClasses.insert(classID)

        let sel = #selector(UIWindowSceneDelegate.scene(_:openURLContexts:))
        let existingMethod = class_getInstanceMethod(cls, sel)
        if let method = existingMethod {
            let origIMP = method_getImplementation(method)
            if installedSceneOpenURLIMPs.contains(origIMP) {
                return
            }
            originalSceneOpenURLIMPs[classID] = origIMP
        }

        let typeEncoding: UnsafePointer<CChar>?
        if let method = existingMethod {
            typeEncoding = method_getTypeEncoding(method)
        } else if let stub = class_getInstanceMethod(AppURLInterceptor.self, #selector(_sceneOpenURLTypeEncodingStub(_:openURLContexts:))) {
            typeEncoding = method_getTypeEncoding(stub)
        } else {
            typeEncoding = nil
        }

        let block: @convention(block) (AnyObject, UIScene, Set<UIOpenURLContext>) -> Void = { target, scene, urlContexts in
            var unmatched = Set<UIOpenURLContext>()
            for ctx in urlContexts {
                if !AppURLInterceptor.handleIncomingURL(ctx.url) {
                    unmatched.insert(ctx)
                }
            }
            guard !unmatched.isEmpty else { return }
            var cursor: AnyClass? = type(of: target)
            while let current = cursor {
                if let origIMP = AppURLInterceptor.originalSceneOpenURLIMPs[ObjectIdentifier(current)] {
                    let fn = unsafeBitCast(origIMP, to: SceneOpenURLIMP.self)
                    fn(target, sel, scene, unmatched)
                    return
                }
                cursor = class_getSuperclass(current)
            }
        }
        let newIMP = imp_implementationWithBlock(block)
        installedSceneOpenURLIMPs.insert(newIMP)
        class_replaceMethod(cls, sel, newIMP, typeEncoding)
    }

    private static func swizzleSceneWillConnect(on cls: AnyClass) {
        let classID = ObjectIdentifier(cls)
        guard !swizzledSceneWillConnectClasses.contains(classID) else { return }
        swizzledSceneWillConnectClasses.insert(classID)

        let sel = #selector(UIWindowSceneDelegate.scene(_:willConnectTo:options:))
        let existingMethod = class_getInstanceMethod(cls, sel)
        if let method = existingMethod {
            let origIMP = method_getImplementation(method)
            if installedSceneWillConnectIMPs.contains(origIMP) {
                return
            }
            originalSceneWillConnectIMPs[classID] = origIMP
        }

        let typeEncoding: UnsafePointer<CChar>?
        if let method = existingMethod {
            typeEncoding = method_getTypeEncoding(method)
        } else if let stub = class_getInstanceMethod(AppURLInterceptor.self, #selector(_sceneWillConnectTypeEncodingStub(_:willConnectTo:options:))) {
            typeEncoding = method_getTypeEncoding(stub)
        } else {
            typeEncoding = nil
        }

        let block: @convention(block) (AnyObject, UIScene, UISceneSession, UIScene.ConnectionOptions) -> Void = { target, scene, session, connectionOptions in
            for ctx in connectionOptions.urlContexts {
                AppURLInterceptor.handleIncomingURL(ctx.url)
            }
            var cursor: AnyClass? = type(of: target)
            while let current = cursor {
                if let origIMP = AppURLInterceptor.originalSceneWillConnectIMPs[ObjectIdentifier(current)] {
                    let fn = unsafeBitCast(origIMP, to: SceneWillConnectIMP.self)
                    fn(target, sel, scene, session, connectionOptions)
                    return
                }
                cursor = class_getSuperclass(current)
            }
        }
        let newIMP = imp_implementationWithBlock(block)
        installedSceneWillConnectIMPs.insert(newIMP)
        class_replaceMethod(cls, sel, newIMP, typeEncoding)
    }

    @objc private func _openURLTypeEncodingStub(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) -> Bool {
        return false
    }

    @objc private func _sceneOpenURLTypeEncodingStub(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    }

    @objc private func _sceneWillConnectTypeEncodingStub(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
    }

    @discardableResult
    static func handleIncomingURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "spiritbound" else {
            return false
        }
        let dict: [String: Any] = ["url": url.absoluteString]
        saveAuthResult(dict, filename: "oauth_callback_result.json")
        return true
    }
}

public final class TriggerWatcher {
    public static let shared = TriggerWatcher()

    private let queue = DispatchQueue(label: "com.jiacong.spiritbound.triggerwatcher", qos: .utility)
    private let searchDirectories: [URL]
    private var timer: DispatchSourceTimer?
    private var isRunning: Bool = false
    private var hasStarted: Bool = false

    private init() {
        self.searchDirectories = AppURLInterceptor.getSearchDirectories()
    }

    public func start() {
        guard !hasStarted else { return }
        hasStarted = true

        NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.pause()
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.pause()
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.resume()
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.resume()
        }
        resume()
    }

    public func resume() {
        queue.async { [weak self] in
            guard let self = self, !self.isRunning else { return }
            let t = DispatchSource.makeTimerSource(queue: self.queue)
            t.schedule(deadline: .now(), repeating: .milliseconds(150), leeway: .milliseconds(50))
            t.setEventHandler { [weak self] in
                self?.pollOnce()
            }
            self.isRunning = true
            self.timer = t
            t.resume()
        }
    }

    public func pause() {
        queue.async { [weak self] in
            guard let self = self, self.isRunning else { return }
            self.timer?.cancel()
            self.timer = nil
            self.isRunning = false
        }
    }

    private func pollOnce() {
        let fm = FileManager.default
        for dir in searchDirectories {
            let marker = dir.appendingPathComponent(AppURLInterceptor.authMarkerFilename)
            if fm.fileExists(atPath: marker.path) {
                AppURLInterceptor.recordUserDirectory(dir)
                try? fm.removeItem(at: marker)
            }
            let cleanup = dir.appendingPathComponent(AppURLInterceptor.authCleanupFilename)
            if fm.fileExists(atPath: cleanup.path) {
                try? fm.removeItem(at: cleanup)
                AppURLInterceptor.removeStaleAuthFiles()
            }
            let trigger = dir.appendingPathComponent("auth_apple_trigger.json")
            if fm.fileExists(atPath: trigger.path) {
                AppURLInterceptor.recordUserDirectory(dir)
                try? fm.removeItem(at: trigger)
                DispatchQueue.main.async {
                    if #available(iOS 13.0, *) {
                        AppleAuthBridge.shared.startSignIn()
                    }
                }
            }
        }
    }
}

private enum LaunchBootstrap {
    static var hasRegisteredLaunchObserver: Bool = false
    static var launchObserverToken: NSObjectProtocol?
}

@_cdecl("StartAppleSignInWatcher")
public func StartAppleSignInWatcher() {
    guard !LaunchBootstrap.hasRegisteredLaunchObserver else { return }
    LaunchBootstrap.hasRegisteredLaunchObserver = true
    LaunchBootstrap.launchObserverToken = NotificationCenter.default.addObserver(
        forName: UIApplication.didFinishLaunchingNotification,
        object: nil,
        queue: .main
    ) { notif in
        if let token = LaunchBootstrap.launchObserverToken {
            NotificationCenter.default.removeObserver(token)
            LaunchBootstrap.launchObserverToken = nil
        }
        AppURLInterceptor.setup(launchOptions: notif.userInfo)
        TriggerWatcher.shared.start()
    }
}
