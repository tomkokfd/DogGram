import Foundation
import Postbox
import SwiftSignalKit

/// The panel's values for one account, as the panel stores them in UserDefaults.
struct CloudGramPanelSettings {
    let object: [String: Any]

    static func key(accountId: Int64) -> String {
        return "DogGram.VisualSettings.v1.\(accountId)"
    }

    static func load(accountId: Int64) -> CloudGramPanelSettings? {
        guard let data = UserDefaults.standard.data(forKey: key(accountId: accountId)),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        return CloudGramPanelSettings(object: object)
    }

    private func string(_ key: String, unset: [String] = []) -> String? {
        guard let value = (self.object[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty, !unset.contains(value) else {
            return nil
        }
        return value
    }

    /// "33408112" and "381.82" were placeholder defaults of older builds; they are not a user's choice.
    var starsBalance: Int64? {
        guard let value = self.string("stars", unset: ["33408112"]), let parsed = Int64(value.replacingOccurrences(of: " ", with: "")), parsed >= 0 else {
            return nil
        }
        return parsed
    }

    var gramNano: Int64? {
        guard let value = self.string("gram", unset: ["381.82"]) else {
            return nil
        }
        let normalized = value.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")
        guard let total = Double(normalized), total >= 0.0, total < 9.0e9 else {
            return nil
        }
        return Int64((total * 1.0e9).rounded())
    }

    func apply(to profile: inout CloudGramProfile) {
        profile.phonePrice = self.string("numberPrice")
        profile.premium = self.object["premiumDemo"] as? Bool == true
        profile.check = self.object["checkDemo"] as? Bool == true
        profile.badgeFromStatus = self.object["badgeFromStatus"] as? Bool == true
        if let verification = self.string("verification"), verification == "Major" || verification == "Hold" {
            profile.verification = verification
        }

        var usernames: [CloudGramUsername] = []
        if let raw = self.object["usernames"] as? [[String: Any]] {
            for entry in raw {
                guard let name = entry["name"] as? String else {
                    continue
                }
                let trimmed = name.trimmingCharacters(in: CharacterSet(charactersIn: " @\t\n"))
                if trimmed.isEmpty || usernames.contains(where: { $0.name.lowercased() == trimmed.lowercased() }) {
                    continue
                }
                let date = (entry["date"] as? NSNumber)?.int32Value ?? 1_700_000_000
                usernames.append(CloudGramUsername(name: trimmed, price: entry["price"] as? String ?? "", currency: entry["currency"] as? String ?? "TON", date: date))
            }
        }
        profile.usernames = usernames

        if let number = self.string("displayNumber", unset: ["+888"]) {
            let digits = number.filter { $0.isNumber }
            if !digits.isEmpty {
                profile.phone = digits
            }
        }

        profile.address = self.string("address", unset: ["Не задан"])

        if let level = self.string("level"), let parsed = Int32(level), parsed > 0 {
            profile.ratingLevel = parsed
        }

        if let hours = self.string("workingHours", unset: ["Не заданы"]) {
            func minuteOfDay(_ value: Substring) -> Int? {
                let pieces = value.trimmingCharacters(in: .whitespaces).split(separator: ":")
                guard let hour = Int(pieces.first ?? ""), hour >= 0, hour <= 24 else {
                    return nil
                }
                var result = hour * 60
                if pieces.count > 1, let minute = Int(pieces[1]), minute >= 0, minute < 60 {
                    result += minute
                }
                return result
            }
            let parts = hours.split(whereSeparator: { $0 == "-" || $0 == "–" || $0 == "—" })
            if parts.count == 2, let start = minuteOfDay(parts[0]), let end = minuteOfDay(parts[1]), end > start {
                profile.workStartMinute = start
                profile.workEndMinute = end
            }
        }

        profile.gramNano = self.gramNano
    }
}

public let cloudGramSettingsDidChangeNotification = Notification.Name("CloudGramSettingsDidChange")
/// Posted after the effective profiles changed; `userInfo["peerIds"]` is a `[Int64]`.
public let cloudGramProfilesDidChangeNotification = Notification.Name("CloudGramProfilesDidChange")

/// The single source of CloudGram values. Own profiles come from the panel, other users' from the server.
public final class CloudGramStore: @unchecked Sendable {
    public static let shared = CloudGramStore()

    private let lock = NSRecursiveLock()
    private var accountIds = Set<Int64>()
    private var ownProfiles: [Int64: CloudGramProfile] = [:]
    private var localStates: [Int64: CloudGramLocalState] = [:]
    private var remoteProfiles: [Int64: CloudGramProfile] = [:]
    private var usernameOwners: [String: Int64] = [:]
    private var clones: [Int64: (user: TelegramUser, cached: CachedUserData?)] = [:]

    private init() {
        if let data = try? Data(contentsOf: CloudGramStore.remoteCacheUrl),
           let value = try? JSONDecoder().decode([String: CloudGramProfile].self, from: data) {
            for (key, profile) in value {
                if let id = Int64(key) {
                    self.remoteProfiles[id] = profile
                }
            }
        }
        let _ = NotificationCenter.default.addObserver(forName: cloudGramSettingsDidChangeNotification, object: nil, queue: nil) { [weak self] _ in
            self?.reloadAccounts()
        }
    }

    private static var remoteCacheUrl: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let directory = base.appendingPathComponent("CloudGram", isDirectory: true)
        let _ = try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("profiles.json")
    }

    private static func localStateKey(accountId: Int64) -> String {
        return "CloudGram.LocalState.v1.\(accountId)"
    }

    /// Called once for every account; installs the display overlay.
    public func register(accountId: Int64) {
        self.lock.lock()
        let inserted = self.accountIds.insert(accountId).inserted
        if inserted {
            if let data = UserDefaults.standard.data(forKey: CloudGramStore.localStateKey(accountId: accountId)),
               let state = try? JSONDecoder().decode(CloudGramLocalState.self, from: data) {
                self.localStates[accountId] = state
            }
            self.rebuild(accountId: accountId)
            self.rebuildUsernames()
        }
        PostboxDisplayOverlay.peer = { peer in
            return CloudGramStore.shared.overlay(peer: peer)
        }
        PostboxDisplayOverlay.cachedPeerData = { peerId, data in
            return CloudGramStore.shared.overlay(peerId: peerId, data: data)
        }
        self.lock.unlock()
    }

    private func rebuild(accountId: Int64) {
        let settings = CloudGramPanelSettings.load(accountId: accountId)
        let state = self.localStates[accountId]
        self.clones.removeValue(forKey: accountId)
        // Without a subscription the real profile is shown.
        guard CloudGramLicense.isActive(accountId: accountId), settings != nil || state != nil else {
            self.ownProfiles.removeValue(forKey: accountId)
            return
        }
        var profile = CloudGramProfile()
        settings?.apply(to: &profile)
        if let state {
            profile.emojiStatus = state.emojiStatus
            profile.emojiStatusOverridden = state.emojiStatusOverridden
            profile.nameColor = state.nameColor
            profile.backgroundEmojiId = state.backgroundEmojiId
            profile.profileColor = state.profileColor
            profile.profileBackgroundEmojiId = state.profileBackgroundEmojiId
            profile.colorsOverridden = state.colorsOverridden
            profile.collectibleColor = state.collectibleColor
            profile.gifts = state.gifts
            profile.cardStickers = state.cardStickers
            profile.cardBackground = state.cardBackground
            profile.cardPlacements = state.cardPlacements
            if let data = state.clonePeer, let user = PostboxDecoder(buffer: MemoryBuffer(data: data)).decodeRootObject() as? TelegramUser {
                let cached = state.cloneCachedData.flatMap { PostboxDecoder(buffer: MemoryBuffer(data: $0)).decodeRootObject() as? CachedUserData }
                self.clones[accountId] = (user, cached)
            }
        }
        self.ownProfiles[accountId] = profile
    }

    private func rebuildUsernames() {
        var owners: [String: Int64] = [:]
        for (id, profile) in self.remoteProfiles {
            for username in profile.usernames {
                owners[username.name.lowercased()] = id
            }
        }
        for (id, profile) in self.ownProfiles {
            for username in profile.usernames {
                owners[username.name.lowercased()] = id
            }
        }
        self.usernameOwners = owners
    }

    private func notify(_ peerIds: [Int64]) {
        if peerIds.isEmpty {
            return
        }
        NotificationCenter.default.post(name: cloudGramProfilesDidChangeNotification, object: nil, userInfo: ["peerIds": peerIds])
    }

    private func reloadAccounts() {
        self.lock.lock()
        var changed: [Int64] = []
        for accountId in self.accountIds {
            self.rebuild(accountId: accountId)
            changed.append(accountId)
        }
        self.rebuildUsernames()
        self.lock.unlock()
        self.notify(changed)
    }

    /// True once this account uses the sandbox: gifts and purchases then never reach Telegram.
    public func isSandbox(accountId: Int64) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        // Stays true after the subscription ends, so that nothing silently starts spending real Stars.
        return self.localStates[accountId] != nil || CloudGramPanelSettings.load(accountId: accountId) != nil
    }

    public func isExpired(accountId: Int64) -> Bool {
        return self.isSandbox(accountId: accountId) && !CloudGramLicense.isActive(accountId: accountId)
    }

    public func clonePeerId(accountId: Int64) -> Int64? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.clones[accountId]?.user.id.toInt64()
    }

    public func phonePrice(_ digits: String) -> String? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return (Array(self.ownProfiles.values) + Array(self.remoteProfiles.values)).first(where: { $0.phone == digits })?.phonePrice
    }

    /// Takes `amount` (Stars, or nano GRAM) from the panel balance. False if there isn't enough.
    public func charge(accountId: Int64, ton: Bool, amount: Int64) -> Bool {
        if amount <= 0 {
            return true
        }
        guard CloudGramLicense.isActive(accountId: accountId), let settings = CloudGramPanelSettings.load(accountId: accountId), let current = ton ? settings.gramNano : settings.starsBalance, current >= amount else {
            return false
        }
        var object = settings.object
        if ton {
            object["gram"] = NSDecimalNumber(mantissa: UInt64(current - amount), exponent: -9, isNegative: false).stringValue
        } else {
            object["stars"] = String(current - amount)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: object) else {
            return false
        }
        UserDefaults.standard.set(data, forKey: CloudGramPanelSettings.key(accountId: accountId))
        NotificationCenter.default.post(name: cloudGramSettingsDidChangeNotification, object: nil)
        return true
    }

    public func profile(peerId: Int64) -> CloudGramProfile? {
        self.lock.lock()
        defer { self.lock.unlock() }
        // An account of this device is described only by its own panel, never by the server.
        return self.accountIds.contains(peerId) ? self.ownProfiles[peerId] : self.remoteProfiles[peerId]
    }

    public func peerId(username: String) -> Int64? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.usernameOwners[username.lowercased()]
    }

    public func username(_ name: String) -> CloudGramUsername? {
        guard let peerId = self.peerId(username: name) else {
            return nil
        }
        return self.profile(peerId: peerId)?.usernames.first(where: { $0.name.lowercased() == name.lowercased() })
    }

    /// Whether `digits` is a display number somebody set in CloudGram.
    public func isPhone(_ digits: String) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.ownProfiles.values.contains(where: { $0.phone == digits }) || self.remoteProfiles.values.contains(where: { $0.phone == digits })
    }

    /// The panel balance as `StarsContext` needs it: whole Stars, or nano units for GRAM.
    public func balance(accountId: Int64, ton: Bool) -> StarsAmount? {
        guard CloudGramLicense.isActive(accountId: accountId), let settings = CloudGramPanelSettings.load(accountId: accountId) else {
            return nil
        }
        if ton {
            return settings.gramNano.flatMap { StarsAmount(value: $0, nanos: 0) }
        } else {
            return settings.starsBalance.flatMap { StarsAmount(value: $0, nanos: 0) }
        }
    }

    /// Changes the GRAM balance by `amount` nano units and records it in the history. False if the panel
    /// has no GRAM balance or there isn't enough of it.
    public func moveGram(accountId: Int64, amount: Int64) -> Bool {
        guard amount != 0, CloudGramLicense.isActive(accountId: accountId), let settings = CloudGramPanelSettings.load(accountId: accountId), let current = settings.gramNano else {
            return false
        }
        let (updated, overflow) = current.addingReportingOverflow(amount)
        guard !overflow, updated >= 0 else {
            return false
        }
        var object = settings.object
        object["gram"] = NSDecimalNumber(mantissa: UInt64(updated), exponent: -9, isNegative: false).stringValue
        guard let data = try? JSONSerialization.data(withJSONObject: object) else {
            return false
        }
        // The history entry is stored first: the balance notification below redraws the history.
        self.updateLocalState(accountId: accountId) { state in
            var operations = state.walletOperations ?? []
            operations.insert(CloudGramWalletOperation(id: "CloudGram-\(UUID().uuidString)", amount: amount, date: Int32(Date().timeIntervalSince1970)), at: 0)
            state.walletOperations = Array(operations.prefix(100))
        }
        UserDefaults.standard.set(data, forKey: CloudGramPanelSettings.key(accountId: accountId))
        NotificationCenter.default.post(name: cloudGramSettingsDidChangeNotification, object: nil)
        return true
    }

    /// Adds `delta` Stars to the panel balance, if the panel has one.
    public func addStars(accountId: Int64, delta: Int64) {
        guard delta != 0, let settings = CloudGramPanelSettings.load(accountId: accountId), let current = settings.starsBalance else {
            return
        }
        var object = settings.object
        object["stars"] = String(max(0, current + delta))
        if let data = try? JSONSerialization.data(withJSONObject: object) {
            UserDefaults.standard.set(data, forKey: CloudGramPanelSettings.key(accountId: accountId))
            NotificationCenter.default.post(name: cloudGramSettingsDidChangeNotification, object: nil)
        }
    }

    func localState(accountId: Int64) -> CloudGramLocalState {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.localStates[accountId] ?? CloudGramLocalState()
    }

    func updateLocalState(accountId: Int64, _ update: (inout CloudGramLocalState) -> Void) {
        self.lock.lock()
        var state = self.localStates[accountId] ?? CloudGramLocalState()
        update(&state)
        self.localStates[accountId] = state
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: CloudGramStore.localStateKey(accountId: accountId))
        }
        self.rebuild(accountId: accountId)
        var changed = [accountId]
        changed.append(contentsOf: state.sentGifts.keys.compactMap { Int64($0) })
        self.lock.unlock()
        self.notify(changed)
    }

    /// Removes the whole sandbox of an account and brings the real Telegram profile back.
    public func reset(accountId: Int64) {
        self.lock.lock()
        var changed = [accountId]
        changed.append(contentsOf: (self.localStates[accountId]?.sentGifts.keys).map { $0.compactMap { Int64($0) } } ?? [])
        self.localStates.removeValue(forKey: accountId)
        self.clones.removeValue(forKey: accountId)
        self.ownProfiles.removeValue(forKey: accountId)
        UserDefaults.standard.removeObject(forKey: CloudGramStore.localStateKey(accountId: accountId))
        UserDefaults.standard.removeObject(forKey: CloudGramPanelSettings.key(accountId: accountId))
        CloudGramGiftSchedule.save(accountId: accountId, items: [])
        CloudGramGiftSchedule.setPendingDate(accountId: accountId, timestamp: nil)
        self.rebuildUsernames()
        self.lock.unlock()
        self.notify(changed)
    }

    /// Replaces or removes (nil) profiles received from the server.
    func updateRemoteProfiles(_ updates: [Int64: CloudGramProfile?]) {
        self.lock.lock()
        var changed: [Int64] = []
        for (peerId, profile) in updates {
            if self.remoteProfiles[peerId] != profile {
                self.remoteProfiles[peerId] = profile
                if !self.accountIds.contains(peerId) {
                    changed.append(peerId)
                }
            }
        }
        if !changed.isEmpty {
            self.rebuildUsernames()
            let value = Dictionary(uniqueKeysWithValues: self.remoteProfiles.map { (String($0.key), $0.value) })
            if let data = try? JSONEncoder().encode(value) {
                let _ = try? data.write(to: CloudGramStore.remoteCacheUrl, options: .atomic)
            }
        }
        self.lock.unlock()
        self.notify(changed)
    }

    /// CloudGram gifts to show on a profile: its own ones and the ones this device sent to it.
    public func gifts(peerId: Int64) -> [CloudGramGift] {
        self.lock.lock()
        defer { self.lock.unlock() }
        var result = self.profile(peerId: peerId)?.gifts ?? []
        if !self.accountIds.contains(peerId) {
            for state in self.localStates.values {
                result.append(contentsOf: state.sentGifts[String(peerId)] ?? [])
            }
        }
        return result.sorted(by: { lhs, rhs in
            if lhs.pinned != rhs.pinned {
                return lhs.pinned
            }
            return lhs.date > rhs.date
        })
    }

    // MARK: - Overlay

    private func clone(accountId: Int64) -> (user: TelegramUser, cached: CachedUserData?)? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.clones[accountId]
    }

    /// The own account dressed as somebody else: identity stays, everything visible is theirs.
    private func dressed(_ user: TelegramUser, as other: TelegramUser) -> TelegramUser {
        var result = user.withUpdatedNames(firstName: other.firstName, lastName: other.lastName)
        result = result.withUpdatedUsername(other.username)
        result = result.withUpdatedUsernames(other.usernames)
        result = result.withUpdatedPhoto(other.photo)
        result = result.withUpdatedPhone(other.phone)
        var flags = result.flags
        flags.remove([.isPremium, .isVerified])
        flags.formUnion(other.flags.intersection([.isPremium, .isVerified]))
        result = result.withUpdatedFlags(flags)
        result = result.withUpdatedEmojiStatus(other.emojiStatus)
        if let nameColor = other.nameColor {
            result = result.withUpdatedNameColor(nameColor)
        }
        result = result.withUpdatedBackgroundEmojiId(other.backgroundEmojiId)
        result = result.withUpdatedProfileColor(other.profileColor)
        result = result.withUpdatedProfileBackgroundEmojiId(other.profileBackgroundEmojiId)
        result = result.withUpdatedVerificationIconFileId(other.verificationIconFileId)
        return result
    }

    func overlay(peer: Peer) -> Peer {
        guard var user = peer as? TelegramUser else {
            return peer
        }
        if let clone = self.clone(accountId: user.id.toInt64()) {
            user = self.dressed(user, as: clone.user)
        }
        guard let profile = self.profile(peerId: user.id.toInt64()) else {
            return user
        }
        var result = user

        var usernames = user.usernames
        let added = profile.usernames.filter { username in
            return !usernames.contains(where: { $0.username.lowercased() == username.name.lowercased() }) && user.username?.lowercased() != username.name.lowercased()
        }
        if !added.isEmpty {
            // With a username list present Telegram reads only the list, so keep the real one in it.
            if usernames.isEmpty, let username = user.username, !username.isEmpty {
                usernames.append(TelegramPeerUsername(flags: [.isEditable, .isActive], username: username))
            }
            usernames.append(contentsOf: added.map { TelegramPeerUsername(flags: [.isActive], username: $0.name) })
            result = result.withUpdatedUsernames(usernames)
        }

        var flags = result.flags
        if profile.premium {
            flags.insert(.isPremium)
        }
        if profile.check {
            flags.insert(.isVerified)
        }
        if flags != result.flags {
            result = result.withUpdatedFlags(flags)
        }

        if let phone = profile.phone {
            result = result.withUpdatedPhone(phone)
        }
        if profile.emojiStatusOverridden {
            result = result.withUpdatedEmojiStatus(profile.emojiStatus)
        }
        if profile.colorsOverridden {
            result = result.withUpdatedProfileColor(profile.profileColor.flatMap { PeerNameColor(rawValue: $0) })
            result = result.withUpdatedProfileBackgroundEmojiId(profile.profileBackgroundEmojiId)
            if let collectibleColor = profile.collectibleColor {
                result = result.withUpdatedNameColor(.collectible(collectibleColor))
            } else if let nameColor = profile.nameColor {
                result = result.withUpdatedNameColor(.preset(PeerNameColor(rawValue: nameColor)))
            }
            result = result.withUpdatedBackgroundEmojiId(profile.backgroundEmojiId)
        }

        if profile.verification == "Major" {
            result = result.withUpdatedVerificationIconFileId(CloudGramBadge.majorFileId)
        } else if profile.verification == "Hold" {
            result = result.withUpdatedVerificationIconFileId(CloudGramBadge.holdFileId)
        } else if profile.badgeFromStatus, let fileId = result.emojiStatus?.fileId {
            result = result.withUpdatedVerificationIconFileId(fileId)
        }
        return result
    }

    func overlay(peerId: PeerId, data: CachedPeerData) -> CachedPeerData {
        guard let cached = data as? CachedUserData else {
            return data
        }
        let id = peerId.toInt64()
        let profile = self.profile(peerId: id)
        let clone = self.clone(accountId: id)
        var giftCount = Int32(self.gifts(peerId: id).count)
        if profile == nil && giftCount == 0 && clone == nil {
            return data
        }
        var result = cached
        if let other = clone?.cached {
            giftCount = 0
            result = result.withUpdatedAbout(other.about)
            result = result.withUpdatedPhoto(other.photo)
            result = result.withUpdatedPersonalPhoto(other.personalPhoto)
            result = result.withUpdatedBirthday(other.birthday)
            result = result.withUpdatedBusinessHours(other.businessHours)
            result = result.withUpdatedBusinessLocation(other.businessLocation)
            result = result.withUpdatedStarRating(other.starRating)
            result = result.withUpdatedStarGiftsCount(other.starGiftsCount)
            if case let .known(channel) = other.personalChannel {
                result = result.withUpdatedPersonalChannel(channel)
            } else {
                result = result.withUpdatedPersonalChannel(nil)
            }
            result = result.withUpdatedSavedMusic(other.savedMusic)
            result = result.withUpdatedVerification(other.verification)
        }
        if giftCount > (result.starGiftsCount ?? 0) {
            result = result.withUpdatedStarGiftsCount(giftCount)
        }
        guard let profile else {
            return result
        }
        if let address = profile.address {
            result = result.withUpdatedBusinessLocation(TelegramBusinessLocation(address: address, coordinates: nil))
        }
        if let start = profile.workStartMinute, let end = profile.workEndMinute {
            var intervals: [TelegramBusinessHours.WorkingTimeInterval] = []
            for day in 0 ..< 7 {
                intervals.append(TelegramBusinessHours.WorkingTimeInterval(startMinute: day * 24 * 60 + start, endMinute: day * 24 * 60 + end))
            }
            result = result.withUpdatedBusinessHours(TelegramBusinessHours(timezoneId: TimeZone.current.identifier, weeklyTimeIntervals: intervals))
        }
        if let level = profile.ratingLevel {
            let starsPerLevel: Int64 = 1000
            let levelStars = Int64(level) * starsPerLevel
            result = result.withUpdatedStarRating(TelegramStarRating(level: level, currentLevelStars: levelStars, stars: levelStars, nextLevelStars: levelStars + starsPerLevel))
        }
        let decorations = (profile.cardStickers ?? []) + (profile.cardBackground.flatMap { [$0] } ?? [])
        if profile.gramNano != nil || !decorations.isEmpty {
            let gramNano = profile.gramNano ?? 0
            // A stable placeholder address derived from the account id.
            var body = String(UInt64(bitPattern: id), radix: 36, uppercase: true)
            while body.count < 46 {
                body += "0"
            }
            let address = result.walletCard?.address ?? ("UQ" + String(body.prefix(46)))
            var stickers: [WalletCard.Sticker] = []
            var background: WalletNftItem?
            // Fixed places around the edges, so that the balance stays readable. The background gift
            // takes the last one: it has to be on the card for its colours to apply.
            let places: [(x: Double, y: Double, rotation: Double)] = [(83.0, 27.0, 12.0), (64.0, 76.0, -10.0), (87.0, 68.0, 6.0), (47.0, 24.0, -6.0)]
            // The owner's own layout; profiles saved before there was one use the fixed places.
            var placed: [String: CloudGramCardPlacement] = [:]
            for placement in profile.cardPlacements ?? [] {
                placed[placement.slug] = placement
            }
            for gift in decorations {
                guard case let .unique(uniqueGift) = gift else {
                    continue
                }
                let nftAddress = "CG\(uniqueGift.slug)"
                let item = WalletNftItem(collectionAddress: nil, address: nftAddress, ownerAddress: address, index: "0", name: uniqueGift.title, description: nil, image: nil, imageSmall: nil, contentUrl: nil, lottie: nil, attributes: nil, extra: nil, gift: uniqueGift)
                if gift == profile.cardBackground {
                    background = item
                }
                if profile.cardPlacements != nil {
                    if let placement = placed[uniqueGift.slug], !stickers.contains(where: { $0.nft.address == nftAddress }) {
                        stickers.append(WalletCard.Sticker(coordinates: MediaArea.Coordinates(x: placement.x, y: placement.y, width: placement.width, height: placement.height, rotation: placement.rotation, cornerRadius: placement.cornerRadius), nft: item))
                    }
                } else if stickers.count < places.count && !stickers.contains(where: { $0.nft.address == nftAddress }) {
                    let place = places[stickers.count]
                    stickers.append(WalletCard.Sticker(coordinates: MediaArea.Coordinates(x: place.x, y: place.y, width: 17.0, height: 27.0, rotation: place.rotation, cornerRadius: nil), nft: item))
                }
            }
            result = result.withUpdatedGramAddress(address)
            result = result.withUpdatedWalletCard(WalletCard(address: address, balance: gramNano, stickers: stickers, backgroundNft: background))
        }
        return result
    }
}
