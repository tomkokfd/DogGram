import Foundation
import Postbox
import SwiftSignalKit
import Security

private let cloudGramServer = "http://31.76.29.190:8790"
private let cloudGramServerKey = "cg-7Qp2mXv9Lr4sTn8wKd3bHf6yJc1aZe5u"
private let maxPublishedGifts = 100

func cloudGramRequest(method: String, path: String, body: Data?, completion: @escaping ([String: Any]?) -> Void) {
    guard let url = URL(string: cloudGramServer + path) else {
        completion(nil)
        return
    }
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20.0)
    request.setValue(cloudGramServerKey, forHTTPHeaderField: "X-CloudGram-Key")
    if let body {
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    URLSession.shared.dataTask(with: request, completionHandler: { data, response, _ in
        guard let data, let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            completion(nil)
            return
        }
        completion((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])
    }).resume()
}

/// A random secret kept in the Keychain (UserDefaults if the Keychain refuses).
func cloudGramSecret(service: String, account: String) -> String {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account
    ]
    var readQuery = query
    readQuery[kSecReturnData as String] = true
    readQuery[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    if SecItemCopyMatching(readQuery as CFDictionary, &item) == errSecSuccess, let data = item as? Data, let value = String(data: data, encoding: .utf8) {
        return value
    }

    let fallbackKey = "\(service).Fallback.\(account)"
    let value = UserDefaults.standard.string(forKey: fallbackKey) ?? (UUID().uuidString + UUID().uuidString)
    var addQuery = query
    addQuery[kSecValueData as String] = Data(value.utf8)
    addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    if SecItemAdd(addQuery as CFDictionary, nil) != errSecSuccess {
        UserDefaults.standard.set(value, forKey: fallbackKey)
    }
    return value
}

/// Publishes this account's CloudGram profile and receives the profiles of other CloudGram users.
/// Only visual profile values are sent; the panel's Stars balance stays on the device.
public final class CloudGramSync {
    private let account: Account
    private let queue = Queue(name: "CloudGramSync")
    private var timer: SwiftSignalKit.Timer?
    private var blockTimer: SwiftSignalKit.Timer?
    private var observer: NSObjectProtocol?
    private var isPulling = false
    private var isPushing = false
    private var pushScheduled = false
    private let licenseDisposable = MetaDisposable()
    private let refreshDisposable = DisposableSet()

    public init(account: Account) {
        self.account = account

        let observer = NotificationCenter.default.addObserver(forName: cloudGramProfilesDidChangeNotification, object: nil, queue: nil) { [weak self] notification in
            guard let self, let ids = notification.userInfo?["peerIds"] as? [Int64], ids.contains(self.account.peerId.toInt64()) else {
                return
            }
            self.queue.async {
                self.schedulePush()
            }
        }
        self.observer = observer

        self.queue.async { [self] in
            let timer = SwiftSignalKit.Timer(timeout: 60.0, repeat: true, completion: { [weak self] in
                guard let self else {
                    return
                }
                self.refreshLicense()
                self.push()
                self.pull()
            }, queue: self.queue)
            self.timer = timer
            timer.start()
            let blockTimer = SwiftSignalKit.Timer(timeout: 4.0, repeat: true, completion: { [weak self] in
                guard let self else {
                    return
                }
                CloudGramLicense.refreshBlocked(peerId: self.account.peerId)
            }, queue: self.queue)
            self.blockTimer = blockTimer
            blockTimer.start()
            CloudGramLicense.refreshBlocked(peerId: self.account.peerId)
            self.refreshLicense()
            self.push()
            self.pull()
        }
    }

    deinit {
        if let observer = self.observer {
            NotificationCenter.default.removeObserver(observer)
        }
        self.timer?.invalidate()
        self.blockTimer?.invalidate()
        self.refreshDisposable.dispose()
        self.licenseDisposable.dispose()
    }

    private func refreshLicense() {
        self.licenseDisposable.set(CloudGramLicense.refresh(peerId: self.account.peerId).startStrict())
    }

    private var accountId: Int64 {
        return self.account.peerId.toInt64()
    }

    private func schedulePush() {
        if self.pushScheduled {
            return
        }
        self.pushScheduled = true
        self.queue.after(2.0, { [weak self] in
            guard let self else {
                return
            }
            self.pushScheduled = false
            self.push()
        })
    }

    // MARK: - Publishing

    private func push() {
        if self.isPushing {
            return
        }
        let accountId = self.accountId
        var profile = CloudGramStore.shared.profile(peerId: accountId)
        if let gifts = profile?.gifts {
            profile?.gifts = Array(gifts.filter { $0.savedToProfile }.sorted(by: { $0.date > $1.date }).prefix(maxPublishedGifts))
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let encoded = profile.flatMap { try? encoder.encode($0) }

        let publishedKey = "CloudGram.Published.v1.\(accountId)"
        let published = UserDefaults.standard.data(forKey: publishedKey)
        if encoded == published {
            return
        }

        let object: Any = encoded.flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? NSNull()
        guard let body = try? JSONSerialization.data(withJSONObject: ["id": accountId, "token": cloudGramSecret(service: "CloudGram.Sync", account: "\(accountId)"), "profile": object] as [String: Any]) else {
            return
        }
        self.isPushing = true
        cloudGramRequest(method: "PUT", path: "/v1/profile", body: body, completion: { [weak self] result in
            guard let self else {
                return
            }
            self.queue.async {
                self.isPushing = false
                if result != nil {
                    if let encoded {
                        UserDefaults.standard.set(encoded, forKey: publishedKey)
                    } else {
                        UserDefaults.standard.removeObject(forKey: publishedKey)
                    }
                }
            }
        })
    }

    // MARK: - Receiving

    private func pull() {
        if self.isPulling {
            return
        }
        self.isPulling = true
        let revisionKey = "CloudGram.Revision.v1.\(self.accountId)"
        let since = UserDefaults.standard.integer(forKey: revisionKey)
        cloudGramRequest(method: "GET", path: "/v1/profiles?since=\(since)", body: nil, completion: { [weak self] result in
            guard let self else {
                return
            }
            self.queue.async {
                self.isPulling = false
                guard let result, let revision = (result["rev"] as? NSNumber)?.intValue, let items = result["items"] as? [[String: Any]] else {
                    return
                }
                var updates: [Int64: CloudGramProfile?] = [:]
                for item in items {
                    guard let id = (item["id"] as? NSNumber)?.int64Value, id != self.accountId else {
                        continue
                    }
                    var profile: CloudGramProfile?
                    if let object = item["profile"] as? [String: Any], let data = try? JSONSerialization.data(withJSONObject: object) {
                        profile = try? JSONDecoder().decode(CloudGramProfile.self, from: data)
                    }
                    updates.updateValue(profile, forKey: id)
                }
                CloudGramStore.shared.updateRemoteProfiles(updates)
                for (id, profile) in updates {
                    if let profile, !profile.gifts.isEmpty {
                        self.refreshGifts(peerId: id, profile: profile)
                    }
                }
                UserDefaults.standard.set(revision, forKey: revisionKey)
                if result["more"] as? Bool == true {
                    self.pull()
                }
            }
        })
    }

    /// Another account's file references don't work here, so the gifts are read again from Telegram.
    private func refreshGifts(peerId: Int64, profile: CloudGramProfile) {
        let account = self.account
        let signals: [Signal<CloudGramGift, NoError>] = profile.gifts.map { item in
            return cloudGramRefreshedGift(account: account, peerId: EnginePeer.Id(peerId), item: item)
        }
        self.refreshDisposable.add((combineLatest(signals)
        |> take(1)
        |> deliverOn(self.queue)).startStrict(next: { gifts in
            var updated = profile
            updated.gifts = gifts
            CloudGramStore.shared.updateRemoteProfiles([peerId: updated])
        }))
    }
}

private func cloudGramRefreshedGift(account: Account, peerId: EnginePeer.Id, item: CloudGramGift) -> Signal<CloudGramGift, NoError> {
    func replaced(_ gift: StarGift) -> CloudGramGift {
        var result = item
        result.gift = cloudGramOwned(gift, by: peerId)
        return result
    }
    switch item.gift {
    case let .generic(generic):
        return _internal_cachedStarGifts(postbox: account.postbox)
        |> take(1)
        |> map { list -> CloudGramGift in
            if let gift = list?.items.first(where: { gift in
                if case let .generic(value) = gift {
                    return value.id == generic.id
                }
                return false
            }) {
                return replaced(gift)
            }
            return item
        }
    case let .unique(uniqueGift):
        if uniqueGift.slug.hasPrefix("CloudGram") {
            // Made inside CloudGram: take the same attributes from the collection's real ones.
            return _internal_getStarGiftUpgradeAttributes(account: account, giftId: uniqueGift.giftId)
            |> take(1)
            |> map { all -> CloudGramGift in
                guard let all else {
                    return item
                }
                let attributes = uniqueGift.attributes.map { attribute -> StarGift.UniqueGift.Attribute in
                    switch attribute {
                    case let .model(name, _, _, _):
                        return all.first(where: { if case let .model(value, _, _, _) = $0 { return value == name } else { return false } }) ?? attribute
                    case let .pattern(name, _, _):
                        return all.first(where: { if case let .pattern(value, _, _) = $0 { return value == name } else { return false } }) ?? attribute
                    default:
                        return attribute
                    }
                }
                return replaced(.unique(uniqueGift.withAttributes(attributes)))
            }
        }
        return _internal_getUniqueStarGift(account: account, slug: uniqueGift.slug)
        |> map { gift -> CloudGramGift in
            return replaced(.unique(gift))
        }
        |> `catch` { _ -> Signal<CloudGramGift, NoError> in
            return .single(item)
        }
    }
}
