import Foundation
import Postbox
import SwiftSignalKit

public enum CloudGramActivationResult: Equatable {
    case success(until: Int32)
    case invalidCode
    case usedOnAnotherDevice
    case trialAlreadyUsed
    case expired
    case blocked
    case network
}

/// Posted when the CloudGram server blocks or unblocks an account of this device.
public let cloudGramBlockedDidChangeNotification = Notification.Name("CloudGramBlockedDidChange")

/// The CloudGram subscription of this device. Codes are issued by the CloudGram bot and bound to the
/// first device that activates them.
public enum CloudGramLicense {
    private static let adminUserId: Int64 = 5533679637
    private static let untilKey = "CloudGram.License.Until.v1"
    private static let botKey = "CloudGram.License.Bot.v1"

    private static func blockedKey(_ userId: Int64) -> String {
        return "CloudGram.Blocked.v1.\(userId)"
    }

    /// Blocked in CloudGram by its administrator; the Telegram account itself is not affected.
    public static func isBlocked(peerId: EnginePeer.Id) -> Bool {
        return UserDefaults.standard.bool(forKey: blockedKey(peerId.id._internalGetInt64Value()))
    }

    static func isActive(accountId: Int64) -> Bool {
        if UserDefaults.standard.bool(forKey: blockedKey(PeerId(accountId).id._internalGetInt64Value())) {
            return false
        }
        if PeerId(accountId).id._internalGetInt64Value() == adminUserId {
            return true
        }
        return Int64(UserDefaults.standard.integer(forKey: untilKey)) > Int64(Date().timeIntervalSince1970)
    }

    public static func isActive(peerId: EnginePeer.Id) -> Bool {
        return isActive(accountId: peerId.toInt64())
    }

    public static func isAdmin(peerId: EnginePeer.Id) -> Bool {
        return peerId.id._internalGetInt64Value() == adminUserId
    }

    /// Nil when this device has never had a subscription.
    public static var expiresAt: Int32? {
        let value = UserDefaults.standard.integer(forKey: untilKey)
        return value > 0 ? Int32(clamping: value) : nil
    }

    public static var botUsername: String? {
        return UserDefaults.standard.string(forKey: botKey)
    }

    private static func store(_ result: [String: Any], peerId: EnginePeer.Id) {
        if let blocked = result["blocked"] as? Bool, blocked != isBlocked(peerId: peerId) {
            UserDefaults.standard.set(blocked, forKey: blockedKey(peerId.id._internalGetInt64Value()))
            // The server dropped the profile: publish it anew once the block is lifted.
            UserDefaults.standard.removeObject(forKey: "CloudGram.Published.v1.\(peerId.toInt64())")
            NotificationCenter.default.post(name: cloudGramSettingsDidChangeNotification, object: nil)
            NotificationCenter.default.post(name: cloudGramBlockedDidChangeNotification, object: nil)
        }
        if let bot = result["bot"] as? String, !bot.isEmpty {
            UserDefaults.standard.set(bot, forKey: botKey)
        }
        if let until = (result["until"] as? NSNumber)?.intValue {
            let previous = UserDefaults.standard.integer(forKey: untilKey)
            if previous != until {
                UserDefaults.standard.set(until, forKey: untilKey)
                NotificationCenter.default.post(name: cloudGramSettingsDidChangeNotification, object: nil)
            }
        }
    }

    private static func request(path: String, peerId: EnginePeer.Id, code: String?) -> Signal<[String: Any]?, NoError> {
        var object: [String: Any] = [
            "device": cloudGramSecret(service: "CloudGram.Device", account: "device"),
            "user": peerId.id._internalGetInt64Value()
        ]
        if let code {
            object["code"] = code
        }
        let body = try? JSONSerialization.data(withJSONObject: object)
        return Signal { subscriber in
            if let body {
                cloudGramRequest(method: "POST", path: path, body: body, completion: { result in
                    subscriber.putNext(result)
                    subscriber.putCompletion()
                })
            } else {
                subscriber.putNext(nil)
                subscriber.putCompletion()
            }
            return EmptyDisposable
        }
    }

    public static func activate(code: String, peerId: EnginePeer.Id) -> Signal<CloudGramActivationResult, NoError> {
        return request(path: "/v1/activate", peerId: peerId, code: code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
        |> map { result -> CloudGramActivationResult in
            guard let result else {
                return .network
            }
            if result["ok"] as? Bool == true, let until = (result["until"] as? NSNumber)?.intValue {
                store(result, peerId: peerId)
                return .success(until: Int32(clamping: until))
            }
            switch result["error"] as? String {
            case "blocked":
                store(result, peerId: peerId)
                return .blocked
            case "used":
                return .usedOnAnotherDevice
            case "trial":
                return .trialAlreadyUsed
            case "expired":
                return .expired
            default:
                return .invalidCode
            }
        }
    }

    /// A light request, repeated every few seconds, so that a block applies while the app is open.
    public static func refreshBlocked(peerId: EnginePeer.Id) {
        cloudGramRequest(method: "GET", path: "/v1/status?user=\(peerId.id._internalGetInt64Value())", body: nil, completion: { result in
            guard let result, let blocked = result["blocked"] as? Bool, blocked != isBlocked(peerId: peerId) else {
                return
            }
            store(["blocked": blocked], peerId: peerId)
            // Brings back the subscription's end once the block is lifted.
            let _ = refresh(peerId: peerId).startStandalone()
        })
    }

    /// Picks up renewals and revocations, and the bot's username.
    public static func refresh(peerId: EnginePeer.Id) -> Signal<Never, NoError> {
        return request(path: "/v1/license", peerId: peerId, code: nil)
        |> mapToSignal { result -> Signal<Never, NoError> in
            if let result, result["ok"] as? Bool == true {
                store(result, peerId: peerId)
            }
            return .complete()
        }
    }
}
