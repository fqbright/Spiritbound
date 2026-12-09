import Foundation
import ObjectiveC.runtime
import UIKit
import AuthenticationServices
import GameKit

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

@objc public class TapticBridge: NSObject {
    public static let shared = TapticBridge()
    private let lightGen = UIImpactFeedbackGenerator(style: .light)
    private let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private let heavyGen = UIImpactFeedbackGenerator(style: .heavy)
    private let softGen = UIImpactFeedbackGenerator(style: .soft)
    private let rigidGen = UIImpactFeedbackGenerator(style: .rigid)
    private let notifGen = UINotificationFeedbackGenerator()

    public func trigger(_ kind: String) {
        DispatchQueue.main.async {
            switch kind {
            case "tap":
                self.lightGen.prepare()
                self.lightGen.impactOccurred()
            case "card_drag":
                self.softGen.prepare()
                self.softGen.impactOccurred()
            case "shield", "hit":
                self.mediumGen.prepare()
                self.mediumGen.impactOccurred()
            case "heavy":
                self.heavyGen.prepare()
                self.heavyGen.impactOccurred()
            case "lethal":
                self.rigidGen.prepare()
                self.rigidGen.impactOccurred()
                self.notifGen.notificationOccurred(.warning)
            case "success", "victory":
                self.notifGen.notificationOccurred(.success)
            case "defeat":
                self.notifGen.notificationOccurred(.error)
            default:
                self.lightGen.impactOccurred()
            }
        }
    }
}

@objc public class GameCenterBridge: NSObject {
    public static let shared = GameCenterBridge()
    public var isAuthenticated: Bool = false

    public func authenticateLocalPlayer() {
        GKLocalPlayer.local.authenticateHandler = { vc, _ in
            if let vc = vc {
                DispatchQueue.main.async {
                    if let rootVC = findActiveKeyWindow()?.rootViewController {
                        rootVC.present(vc, animated: true)
                    }
                }
            } else if GKLocalPlayer.local.isAuthenticated {
                self.isAuthenticated = true
                let dict: [String: Any] = [
                    "status": "authenticated",
                    "player_id": GKLocalPlayer.local.gamePlayerID,
                    "alias": GKLocalPlayer.local.alias
                ]
                AppURLInterceptor.saveResultToAll(dict, filename: "gamecenter_status.json")
            }
        }
    }

    public func submitScore(leaderboardId: String, score: Int) {
        if #available(iOS 14.0, *) {
            GKLeaderboard.submitScore(score, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [leaderboardId]) { _ in }
        }
    }

    public func reportAchievement(achievementId: String, percentComplete: Double) {
        let ach = GKAchievement(identifier: achievementId)
        ach.percentComplete = percentComplete
        ach.showsCompletionBanner = true
        GKAchievement.report([ach]) { _ in }
    }
}

@objc public class ICloudSyncBridge: NSObject {
    public static let shared = ICloudSyncBridge()

    public func saveProfileSnapshot(_ jsonStr: String) {
        NSUbiquitousKeyValueStore.default.set(jsonStr, forKey: "spiritbound_cloud_save")
        NSUbiquitousKeyValueStore.default.synchronize()
    }

    public func fetchProfileSnapshot() -> String? {
        return NSUbiquitousKeyValueStore.default.string(forKey: "spiritbound_cloud_save")
    }
}

@objc public class LiveActivityBridge: NSObject {
    public static let shared = LiveActivityBridge()
    public func updateActivity(stamina: Int, maxStamina: Int, realm: Int, pagodaFloor: Int) {
        let payload: [String: Any] = [
            "stamina": stamina,
            "max_stamina": maxStamina,
            "realm": realm,
            "pagoda": pagodaFloor,
            "timestamp": Date().timeIntervalSince1970
        ]
        AppURLInterceptor.saveResultToAll(payload, filename: "live_activity_status.json")
    }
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
            AppURLInterceptor.saveResultToAll(dict, filename: "auth_apple_result.json")
        }
    }

    public func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        let dict: [String: Any] = [
            "status": "error",
            "error": error.localizedDescription
        ]
        DispatchQueue.main.async {
            self.isSigningIn = false
            self.activeController = nil
            AppURLInterceptor.saveResultToAll(dict, filename: "auth_apple_result.json")
        }
    }
}

@objc public class AppURLInterceptor: NSObject {
    private typealias OpenURLIMP = @convention(c) (AnyObject, Selector, UIApplication, URL, [UIApplication.OpenURLOptionsKey: Any]) -> Bool
    private typealias SceneOpenURLIMP = @convention(c) (AnyObject, Selector, UIScene, Set<UIOpenURLContext>) -> Void

    private static var swizzledOpenURLClasses: Set<ObjectIdentifier> = []
    private static var originalOpenURLIMPs: [ObjectIdentifier: IMP] = [:]
    private static var installedOpenURLIMPs: Set<IMP> = []

    private static var swizzledSceneOpenURLClasses: Set<ObjectIdentifier> = []
    private static var originalSceneOpenURLIMPs: [ObjectIdentifier: IMP] = [:]
    private static var installedSceneOpenURLIMPs: Set<IMP> = []

    private static var hasRegisteredSceneObserver: Bool = false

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

    public static func saveResultToAll(_ dict: [String: Any], filename: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted]) else { return }
        for dir in getSearchDirectories() {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let fileURL = dir.appendingPathComponent(filename)
            try? data.write(to: fileURL)
        }
    }

    @objc public static func setup(launchOptions: [AnyHashable: Any]? = nil) {
        if let gdtDelegate = NSClassFromString("GDTApplicationDelegate") {
            swizzleOpenURL(on: gdtDelegate)
            swizzleSceneOpenURL(on: gdtDelegate)
        }
        if let appDelegate = UIApplication.shared.delegate {
            let delegateClass: AnyClass = type(of: appDelegate)
            swizzleOpenURL(on: delegateClass)
            swizzleSceneOpenURL(on: delegateClass)
        }
        for scene in UIApplication.shared.connectedScenes {
            if let delegate = scene.delegate {
                swizzleSceneOpenURL(on: type(of: delegate))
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
                swizzleSceneOpenURL(on: type(of: delegate))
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

    @objc private func _openURLTypeEncodingStub(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) -> Bool {
        return false
    }

    @objc private func _sceneOpenURLTypeEncodingStub(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    }

    @discardableResult
    static func handleIncomingURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "spiritbound" else {
            return false
        }
        let dict: [String: Any] = ["url": url.absoluteString]
        saveResultToAll(dict, filename: "oauth_callback_result.json")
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
            let trigger = dir.appendingPathComponent("auth_apple_trigger.json")
            if fm.fileExists(atPath: trigger.path) {
                try? fm.removeItem(at: trigger)
                DispatchQueue.main.async {
                    if #available(iOS 13.0, *) {
                        AppleAuthBridge.shared.startSignIn()
                    }
                }
            }

            let hapticTrigger = dir.appendingPathComponent("haptic_trigger.json")
            if fm.fileExists(atPath: hapticTrigger.path) {
                if let data = try? Data(contentsOf: hapticTrigger),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let kind = json["kind"] as? String {
                    TapticBridge.shared.trigger(kind)
                }
                try? fm.removeItem(at: hapticTrigger)
            }

            let gcTrigger = dir.appendingPathComponent("gamecenter_trigger.json")
            if fm.fileExists(atPath: gcTrigger.path) {
                if let data = try? Data(contentsOf: gcTrigger),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let action = json["action"] as? String {
                    DispatchQueue.main.async {
                        if action == "auth" {
                            GameCenterBridge.shared.authenticateLocalPlayer()
                        } else if action == "score", let lb = json["leaderboard_id"] as? String, let score = json["score"] as? Int {
                            GameCenterBridge.shared.submitScore(leaderboardId: lb, score: score)
                        } else if action == "achievement", let ach = json["achievement_id"] as? String {
                            let pct = json["percent"] as? Double ?? 100.0
                            GameCenterBridge.shared.reportAchievement(achievementId: ach, percentComplete: pct)
                        }
                    }
                }
                try? fm.removeItem(at: gcTrigger)
            }

            let icloudTrigger = dir.appendingPathComponent("icloud_trigger.json")
            if fm.fileExists(atPath: icloudTrigger.path) {
                if let data = try? Data(contentsOf: icloudTrigger),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let action = json["action"] as? String {
                    if action == "save", let payload = json["payload"] as? String {
                        ICloudSyncBridge.shared.saveProfileSnapshot(payload)
                    } else if action == "load" {
                        if let cloudStr = ICloudSyncBridge.shared.fetchProfileSnapshot() {
                            let res: [String: Any] = ["status": "success", "data": cloudStr]
                            AppURLInterceptor.saveResultToAll(res, filename: "icloud_result.json")
                        }
                    }
                }
                try? fm.removeItem(at: icloudTrigger)
            }

            let actTrigger = dir.appendingPathComponent("live_activity_trigger.json")
            if fm.fileExists(atPath: actTrigger.path) {
                if let data = try? Data(contentsOf: actTrigger),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let st = json["stamina"] as? Int ?? 100
                    let maxSt = json["max_stamina"] as? Int ?? 100
                    let r = json["realm"] as? Int ?? 0
                    let pag = json["highest_pagoda"] as? Int ?? 1
                    LiveActivityBridge.shared.updateActivity(stamina: st, maxStamina: maxSt, realm: r, pagodaFloor: pag)
                }
                try? fm.removeItem(at: actTrigger)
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
