import Foundation
import Postbox
import SwiftSignalKit

/// A gift queued for a later send date.
public struct CloudGramScheduledGift: Codable {
    public let peerId: Int64
    public let gift: StarGift
    public let text: String
    public let hideName: Bool
    public let timestamp: Int32

    public init(peerId: Int64, gift: StarGift, text: String, hideName: Bool, timestamp: Int32) {
        self.peerId = peerId
        self.gift = gift
        self.text = text
        self.hideName = hideName
        self.timestamp = timestamp
    }
}

/// Storage for queued gifts and for the send date chosen just before picking a gift.
public enum CloudGramGiftSchedule {
    private static func queueKey(accountId: Int64) -> String {
        return "DogGram.ScheduledGifts.v1.\(accountId)"
    }

    private static func pendingKey(accountId: Int64) -> String {
        return "DogGram.PendingSendDate.v1.\(accountId)"
    }

    public static func setPendingDate(accountId: Int64, timestamp: Int32?) {
        let key = pendingKey(accountId: accountId)
        if let timestamp {
            UserDefaults.standard.set(Int(timestamp), forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    /// Reads the chosen date without clearing it.
    public static func pendingDate(accountId: Int64) -> Int32? {
        guard let value = UserDefaults.standard.object(forKey: pendingKey(accountId: accountId)) as? Int else {
            return nil
        }
        return Int32(clamping: value)
    }

    public static func queuedCount(accountId: Int64) -> Int {
        return load(accountId: accountId).count
    }

    /// Reads the chosen date and clears it, so it applies to exactly one gift.
    public static func takePendingDate(accountId: Int64) -> Int32? {
        let result = pendingDate(accountId: accountId)
        setPendingDate(accountId: accountId, timestamp: nil)
        return result
    }

    public static func load(accountId: Int64) -> [CloudGramScheduledGift] {
        guard let data = UserDefaults.standard.data(forKey: queueKey(accountId: accountId)),
              let items = try? JSONDecoder().decode([CloudGramScheduledGift].self, from: data) else {
            return []
        }
        return items
    }

    public static func save(accountId: Int64, items: [CloudGramScheduledGift]) {
        let key = queueKey(accountId: accountId)
        if items.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    public static func enqueue(accountId: Int64, item: CloudGramScheduledGift) {
        var items = load(accountId: accountId)
        items.append(item)
        save(accountId: accountId, items: items)
    }
}

private func newGiftId() -> Int64 {
    return -Int64.random(in: 1 ... Int64(Int32.max))
}

/// The local id of a CloudGram gift, if `reference` points at one.
func cloudGramGiftId(_ reference: StarGiftReference) -> Int64? {
    if case let .peer(_, id) = reference, id < 0 {
        return id
    }
    return nil
}

/// What one gift adds to the success of crafting, in permille: four gifts make it certain.
let cloudGramCraftPermille: Int32 = 250

private extension StarGift.UniqueGift {
    /// The own gift as the crafting screen needs it: with a chance, and not held on the blockchain.
    func cloudGramCraftable() -> StarGift.UniqueGift {
        return StarGift.UniqueGift(id: self.id, giftId: self.giftId, title: self.title, number: self.number, slug: self.slug, owner: self.owner, attributes: self.attributes, availability: self.availability, giftAddress: nil, resellAmounts: self.resellAmounts, resellForTonOnly: self.resellForTonOnly, releasedBy: self.releasedBy, valueAmount: self.valueAmount, valueCurrency: self.valueCurrency, valueUsdAmount: self.valueUsdAmount, flags: self.flags, themePeerId: self.themePeerId, peerColor: self.peerColor, hostPeerId: nil, minOfferStars: self.minOfferStars, craftChancePermille: cloudGramCraftPermille)
    }

    func cloudGramCopy(owner: StarGift.UniqueGift.Owner?) -> StarGift.UniqueGift {
        return StarGift.UniqueGift(id: self.id, giftId: self.giftId, title: self.title, number: self.number, slug: self.slug, owner: owner, attributes: self.attributes, availability: self.availability, giftAddress: self.giftAddress, resellAmounts: nil, resellForTonOnly: false, releasedBy: self.releasedBy, valueAmount: self.valueAmount, valueCurrency: self.valueCurrency, valueUsdAmount: self.valueUsdAmount, flags: self.flags, themePeerId: self.themePeerId, peerColor: self.peerColor, hostPeerId: self.hostPeerId, minOfferStars: nil, craftChancePermille: self.craftChancePermille)
    }
}

func cloudGramOwned(_ gift: StarGift, by peerId: EnginePeer.Id) -> StarGift {
    if case let .unique(uniqueGift) = gift {
        return .unique(uniqueGift.cloudGramCopy(owner: .peerId(peerId)))
    }
    return gift
}

/// The single place every CloudGram gift send goes through, so a chosen send date is honoured exactly
/// once. The message and the gift are local: nothing is charged and nothing reaches Telegram.
func cloudGramDeliverGift(account: Account, peerId: EnginePeer.Id, gift: StarGift, text: String, entities: [MessageTextEntity], hideName: Bool) -> Signal<Never, NoError> {
    let accountPeerId = account.peerId
    let accountId = accountPeerId.toInt64()
    let now = Int32(Date().timeIntervalSince1970)
    if let scheduledAt = CloudGramGiftSchedule.takePendingDate(accountId: accountId), scheduledAt > now {
        CloudGramGiftSchedule.enqueue(accountId: accountId, item: CloudGramScheduledGift(peerId: peerId.toInt64(), gift: gift, text: text, hideName: hideName, timestamp: scheduledAt))
        return .complete()
    }

    let gift = cloudGramOwned(gift, by: peerId)
    let stored = CloudGramGift(id: newGiftId(), gift: gift, date: now, fromPeerId: accountId, text: text.isEmpty ? nil : text, hideName: hideName, savedToProfile: true, pinned: false)
    CloudGramStore.shared.updateLocalState(accountId: accountId) { state in
        if peerId == accountPeerId {
            state.gifts.append(stored)
        } else {
            state.sentGifts[String(peerId.toInt64()), default: []].append(stored)
        }
    }

    return account.postbox.transaction { transaction -> Void in
        let action: TelegramMediaActionType
        switch gift {
        case .unique:
            action = .starGiftUnique(gift: gift, isUpgrade: false, isTransferred: false, savedToProfile: true, canExportDate: nil, transferStars: nil, isRefunded: false, isPrepaidUpgrade: false, peerId: nil, senderId: accountPeerId, savedId: nil, resaleAmount: nil, canTransferDate: nil, canResaleDate: nil, dropOriginalDetailsStars: nil, assigned: false, fromOffer: false, canCraftAt: nil, isCrafted: false, text: text.isEmpty ? nil : text, entities: entities.isEmpty ? nil : entities, nameHidden: hideName)
        case .generic:
            action = .starGift(gift: gift, convertStars: nil, text: text.isEmpty ? nil : text, entities: entities.isEmpty ? nil : entities, nameHidden: hideName, savedToProfile: true, converted: false, upgraded: false, canUpgrade: false, upgradeStars: nil, isRefunded: false, isPrepaidUpgrade: false, upgradeMessageId: nil, peerId: nil, senderId: accountPeerId, savedId: nil, prepaidUpgradeHash: nil, giftMessageId: nil, upgradeSeparate: false, isAuctionAcquired: false, toPeerId: peerId, number: nil)
        }
        let message = StoreMessage(peerId: peerId, namespace: Namespaces.Message.Local, customStableId: nil, globallyUniqueId: Int64.random(in: Int64.min ... Int64.max), groupingKey: nil, threadId: nil, timestamp: now, flags: [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: accountPeerId, text: "", attributes: [], media: [TelegramMediaAction(action: action)])
        let _ = transaction.addMessages([message], location: .Random)
        transaction.refreshDisplayOverlay(peerIds: Set([peerId, accountPeerId]))
    }
    |> ignoreValues
}

/// The service message of a gifted Premium subscription. Like every CloudGram gift it is local: nothing
/// reaches Telegram and no subscription is bought.
func cloudGramDeliverPremium(account: Account, peerId: EnginePeer.Id, months: Int32, stars: Int64, text: String, entities: [MessageTextEntity]) -> Signal<Never, NoError> {
    let accountPeerId = account.peerId
    let now = Int32(Date().timeIntervalSince1970)
    let days: Int32 = months == 12 ? 365 : months * 30
    return account.postbox.transaction { transaction -> Void in
        let action: TelegramMediaActionType = .giftPremium(currency: "XTR", amount: stars, days: days, cryptoCurrency: nil, cryptoAmount: nil, text: text.isEmpty ? nil : text, entities: entities.isEmpty ? nil : entities)
        let message = StoreMessage(peerId: peerId, namespace: Namespaces.Message.Local, customStableId: nil, globallyUniqueId: Int64.random(in: Int64.min ... Int64.max), groupingKey: nil, threadId: nil, timestamp: now, flags: [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: accountPeerId, text: "", attributes: [], media: [TelegramMediaAction(action: action)])
        let _ = transaction.addMessages([message], location: .Random)
        transaction.refreshDisplayOverlay(peerIds: Set([peerId, accountPeerId]))
    }
    |> ignoreValues
}

/// The own collectibles of one kind, for the crafting screen.
func cloudGramCraftGifts(account: Account, giftId: Int64) -> Signal<[ProfileGiftsContext.State.StarGift], NoError> {
    return cloudGramStateGifts(account: account, peerId: account.peerId)
    |> map { gifts in
        return gifts.filter { gift in
            if case let .unique(uniqueGift) = gift.gift {
                return uniqueGift.giftId == giftId
            }
            return false
        }
    }
}

/// Crafting as Telegram does it: the gifts are used up whatever happens, and with the chance they add up to
/// a new one appears, with a crafted model and the backdrop and symbol of the used ones.
func cloudGramCraftGift(account: Account, references: [StarGiftReference]) -> Signal<ProfileGiftsContext.State.StarGift, CraftStarGiftError> {
    let accountPeerId = account.peerId
    let accountId = accountPeerId.toInt64()
    let owned = CloudGramStore.shared.localState(accountId: accountId).gifts
    var used: [StarGift.UniqueGift] = []
    for reference in references {
        guard let localId = cloudGramGiftId(reference), let item = owned.first(where: { $0.id == localId }), case let .unique(uniqueGift) = item.gift else {
            return .fail(.generic)
        }
        used.append(uniqueGift)
    }
    guard let main = used.first else {
        return .fail(.generic)
    }

    return _internal_getStarGiftUpgradeAttributes(account: account, giftId: main.giftId)
    |> take(1)
    |> castError(CraftStarGiftError.self)
    |> mapToSignal { available -> Signal<ProfileGiftsContext.State.StarGift, CraftStarGiftError> in
        let chance = min(1000, cloudGramCraftPermille * Int32(used.count))
        let succeeded = Int32.random(in: 0 ..< 1000) < chance

        let inputs = used.flatMap { $0.attributes }
        let craftedModels = (available ?? []).filter { attribute in
            if case let .model(_, _, _, crafted) = attribute {
                return crafted
            }
            return false
        }
        var attributes: [StarGift.UniqueGift.Attribute] = []
        if let model = craftedModels.randomElement() ?? inputs.filter({ $0.attributeType == .model }).randomElement() {
            attributes.append(model)
        }
        if let pattern = inputs.filter({ $0.attributeType == .pattern }).randomElement() {
            attributes.append(pattern)
        }
        if let backdrop = inputs.filter({ $0.attributeType == .backdrop }).randomElement() {
            attributes.append(backdrop)
        }

        var created: CloudGramGift?
        if succeeded {
            let number = Int32.random(in: 1 ... 99999)
            let gift = StarGift.UniqueGift(id: Int64.random(in: 1 ... Int64.max), giftId: main.giftId, title: main.title, number: number, slug: "CloudGram\(Int64.random(in: 100000000 ... 999999999))", owner: .peerId(accountPeerId), attributes: attributes, availability: StarGift.UniqueGift.Availability(issued: number, total: 100000), giftAddress: nil, resellAmounts: nil, resellForTonOnly: false, releasedBy: main.releasedBy, valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil, flags: [], themePeerId: nil, peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil)
            created = CloudGramGift(id: newGiftId(), gift: .unique(gift), date: Int32(Date().timeIntervalSince1970), fromPeerId: nil, text: nil, hideName: false, savedToProfile: true, pinned: false)
        }
        CloudGramStore.shared.updateLocalState(accountId: accountId) { state in
            for reference in references {
                cloudGramRemove(state: &state, reference: reference)
            }
            if let created {
                state.gifts.append(created)
            }
        }

        let refresh = account.postbox.transaction { transaction -> Void in
            transaction.refreshDisplayOverlay(peerIds: Set([accountPeerId]))
        }
        |> castError(CraftStarGiftError.self)
        return refresh
        |> mapToSignal { _ -> Signal<ProfileGiftsContext.State.StarGift, CraftStarGiftError> in
            guard let created else {
                return .fail(.craftFailed)
            }
            return .single(cloudGramStateGift(created, ownerPeerId: accountPeerId, isOwn: true, fromPeer: nil))
        }
    }
}

/// Sends every queued gift whose time has come. Safe to call repeatedly.
func cloudGramDeliverDueGifts(account: Account) -> Signal<Never, NoError> {
    let accountId = account.peerId.toInt64()
    let now = Int32(Date().timeIntervalSince1970)
    let items = CloudGramGiftSchedule.load(accountId: accountId)
    let due = items.filter { $0.timestamp <= now }
    if due.isEmpty {
        return .complete()
    }
    CloudGramGiftSchedule.save(accountId: accountId, items: items.filter { $0.timestamp > now })
    var signal: Signal<Never, NoError> = .complete()
    for item in due {
        signal = signal
        |> then(cloudGramDeliverGift(account: account, peerId: EnginePeer.Id(item.peerId), gift: item.gift, text: item.text, entities: [], hideName: item.hideName))
    }
    return signal
}

/// Looks up the gift behind a reference, whether it is a CloudGram one or a real one.
private func cloudGramFindGift(transaction: Transaction, accountPeerId: EnginePeer.Id, reference: StarGiftReference) -> (gift: StarGift, convertStars: Int64?)? {
    if let localId = cloudGramGiftId(reference) {
        guard let found = CloudGramStore.shared.localState(accountId: accountPeerId.toInt64()).gifts.first(where: { $0.id == localId }) else {
            return nil
        }
        if case let .generic(generic) = found.gift {
            return (found.gift, generic.convertStars)
        }
        return (found.gift, nil)
    }
    if let cached = transaction.retrieveItemCacheEntry(id: giftsEntryId(peerId: accountPeerId, collectionId: nil))?.get(CachedProfileGifts.self) {
        cached.render(transaction: transaction)
        if let found = cached.gifts.first(where: { $0.reference == reference }) {
            return (found.gift, found.convertStars)
        }
    }
    if case let .message(messageId) = reference, let message = transaction.getMessage(messageId) {
        for media in message.media {
            if let action = media as? TelegramMediaAction {
                switch action.action {
                case let .starGift(gift, convertStars, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _):
                    return (gift, convertStars)
                case let .starGiftUnique(gift, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _):
                    return (gift, nil)
                default:
                    break
                }
            }
        }
    }
    return nil
}

private func cloudGramRemove(state: inout CloudGramLocalState, reference: StarGiftReference) {
    if let localId = cloudGramGiftId(reference) {
        state.gifts.removeAll(where: { $0.id == localId })
        for key in Array(state.sentGifts.keys) {
            state.sentGifts[key]?.removeAll(where: { $0.id == localId })
        }
    } else if !state.hiddenReferences.contains(reference) {
        state.hiddenReferences.append(reference)
    }
}

private func cloudGramRefresh(account: Account) -> Signal<Never, NoError> {
    return account.postbox.transaction { transaction -> Void in
        transaction.refreshDisplayOverlay(peerIds: Set([account.peerId]))
    }
    |> ignoreValues
}

/// Delete, or convert into Stars. A real gift is only hidden: the real one is never destroyed.
func cloudGramRemoveGift(account: Account, reference: StarGiftReference, convert: Bool) -> Signal<Never, NoError> {
    let accountId = account.peerId.toInt64()
    return account.postbox.transaction { transaction -> Void in
        let found = cloudGramFindGift(transaction: transaction, accountPeerId: account.peerId, reference: reference)
        CloudGramStore.shared.updateLocalState(accountId: accountId) { state in
            cloudGramRemove(state: &state, reference: reference)
        }
        if convert, let convertStars = found?.convertStars {
            CloudGramStore.shared.addStars(accountId: accountId, delta: convertStars)
        }
        transaction.refreshDisplayOverlay(peerIds: Set([account.peerId]))
    }
    |> ignoreValues
}

func cloudGramTransferGift(account: Account, reference: StarGiftReference, peerId: EnginePeer.Id) -> Signal<Never, TransferStarGiftError> {
    let accountId = account.peerId.toInt64()
    return account.postbox.transaction { transaction -> StarGift? in
        return cloudGramFindGift(transaction: transaction, accountPeerId: account.peerId, reference: reference)?.gift
    }
    |> castError(TransferStarGiftError.self)
    |> mapToSignal { gift -> Signal<Never, TransferStarGiftError> in
        guard let gift else {
            return .fail(.generic)
        }
        CloudGramStore.shared.updateLocalState(accountId: accountId) { state in
            cloudGramRemove(state: &state, reference: reference)
        }
        return cloudGramDeliverGift(account: account, peerId: peerId, gift: gift, text: "", entities: [], hideName: false)
        |> then(cloudGramRefresh(account: account))
        |> castError(TransferStarGiftError.self)
    }
}

func cloudGramMakeGift(_ gift: StarGift.Gift, attributes: [StarGift.UniqueGift.Attribute], owner: EnginePeer.Id) -> StarGift.UniqueGift {
    let number = Int32.random(in: 1 ... 99999)
    return StarGift.UniqueGift(id: Int64.random(in: 1 ... Int64.max), giftId: gift.id, title: gift.title ?? "Gift", number: number, slug: "CloudGram\(Int64.random(in: 100000000 ... 999999999))", owner: .peerId(owner), attributes: attributes, availability: StarGift.UniqueGift.Availability(issued: number, total: 100000), giftAddress: nil, resellAmounts: nil, resellForTonOnly: false, releasedBy: gift.releasedBy, valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil, flags: [], themePeerId: nil, peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil)
}

/// Puts a collectible assembled in the panel onto the own profile.
func cloudGramAddGift(account: Account, gift: StarGift.UniqueGift) -> Signal<Never, NoError> {
    let item = CloudGramGift(id: newGiftId(), gift: .unique(gift), date: Int32(Date().timeIntervalSince1970), fromPeerId: nil, text: nil, hideName: false, savedToProfile: true, pinned: false)
    CloudGramStore.shared.updateLocalState(accountId: account.peerId.toInt64()) { state in
        state.gifts.append(item)
    }
    return cloudGramRefresh(account: account)
}

func cloudGramOwnCollectibles(accountId: Int64) -> [StarGift.UniqueGift] {
    return CloudGramStore.shared.localState(accountId: accountId).gifts.compactMap { item in
        if case let .unique(gift) = item.gift {
            return gift
        }
        return nil
    }
}

/// Shows `peerId`'s profile in place of the own one, on this device only. Nil brings the own one back.
func cloudGramSetClone(account: Account, peerId: EnginePeer.Id?) -> Signal<Bool, NoError> {
    let accountPeerId = account.peerId
    return account.postbox.transaction { transaction -> Bool in
        var user: TelegramUser?
        var cached: CachedUserData?
        if let peerId, peerId != accountPeerId {
            user = transaction.getPeer(peerId) as? TelegramUser
            if user == nil {
                return false
            }
            cached = transaction.getPeerCachedData(peerId: peerId) as? CachedUserData
        }
        func encoded(_ object: PostboxCoding) -> Data {
            let encoder = PostboxEncoder()
            encoder.encodeRootObject(object)
            return encoder.makeData()
        }
        CloudGramStore.shared.updateLocalState(accountId: accountPeerId.toInt64()) { state in
            state.clonePeerId = user?.id.toInt64()
            state.clonePeer = user.flatMap { encoded($0) }
            state.cloneCachedData = cached.flatMap { encoded($0) }
        }
        transaction.refreshDisplayOverlay(peerIds: Set([accountPeerId]))
        return true
    }
}

func cloudGramSetCard(account: Account, stickers: [StarGift.UniqueGift], background: StarGift.UniqueGift?, placements: [CloudGramCardPlacement]) -> Signal<Never, NoError> {
    CloudGramStore.shared.updateLocalState(accountId: account.peerId.toInt64()) { state in
        state.cardPlacements = placements
        state.cardStickers = stickers.map { .unique($0) }
        state.cardBackground = background.flatMap { .unique($0) }
    }
    return cloudGramRefresh(account: account)
}

/// Buying from the market: the gift is read by its link and paid for from the CloudGram balance.
func cloudGramBuyGift(account: Account, slug: String, price: CurrencyAmount?, peerId: EnginePeer.Id, text: String?, entities: [MessageTextEntity]?, hideName: Bool) -> Signal<Never, BuyStarGiftError> {
    if let price, !CloudGramStore.shared.charge(accountId: account.peerId.toInt64(), ton: price.currency == .ton, amount: price.amount.value) {
        return .fail(.generic)
    }
    return _internal_getUniqueStarGift(account: account, slug: slug)
    |> mapError { _ -> BuyStarGiftError in
        return .generic
    }
    |> mapToSignal { gift -> Signal<Never, BuyStarGiftError> in
        return cloudGramDeliverGift(account: account, peerId: peerId, gift: .unique(gift), text: text ?? "", entities: entities ?? [], hideName: hideName)
        |> castError(BuyStarGiftError.self)
    }
}

/// Puts an existing collectible, found by its link, onto the own profile.
func cloudGramImportGift(account: Account, slug: String) -> Signal<Bool, NoError> {
    let accountId = account.peerId.toInt64()
    return _internal_getUniqueStarGift(account: account, slug: slug)
    |> map(Optional.init)
    |> `catch` { _ -> Signal<StarGift.UniqueGift?, NoError> in
        return .single(nil)
    }
    |> mapToSignal { gift -> Signal<Bool, NoError> in
        guard let gift else {
            return .single(false)
        }
        let item = CloudGramGift(id: newGiftId(), gift: cloudGramOwned(.unique(gift), by: account.peerId), date: Int32(Date().timeIntervalSince1970), fromPeerId: nil, text: nil, hideName: false, savedToProfile: true, pinned: false)
        CloudGramStore.shared.updateLocalState(accountId: accountId) { state in
            state.gifts.removeAll(where: { existing in
                if case let .unique(existingGift) = existing.gift {
                    return existingGift.slug == gift.slug
                }
                return false
            })
            state.gifts.append(item)
        }
        return account.postbox.transaction { transaction -> Bool in
            transaction.refreshDisplayOverlay(peerIds: Set([account.peerId]))
            return true
        }
    }
}

/// Turns a generic gift into a collectible one with a random model, pattern and backdrop taken from the
/// real upgrade preview.
func cloudGramUpgradeGift(account: Account, reference: StarGiftReference) -> Signal<ProfileGiftsContext.State.StarGift, UpgradeStarGiftError> {
    let accountPeerId = account.peerId
    let accountId = accountPeerId.toInt64()
    return account.postbox.transaction { transaction -> StarGift? in
        return cloudGramFindGift(transaction: transaction, accountPeerId: accountPeerId, reference: reference)?.gift
    }
    |> castError(UpgradeStarGiftError.self)
    |> mapToSignal { gift -> Signal<ProfileGiftsContext.State.StarGift, UpgradeStarGiftError> in
        guard let gift, case let .generic(genericGift) = gift else {
            return .fail(.generic)
        }
        return _internal_starGiftUpgradePreview(account: account, giftId: genericGift.id)
        |> castError(UpgradeStarGiftError.self)
        |> mapToSignal { preview -> Signal<ProfileGiftsContext.State.StarGift, UpgradeStarGiftError> in
            guard let preview else {
                return .fail(.generic)
            }
            var attributes: [StarGift.UniqueGift.Attribute] = []
            let types: [StarGift.UniqueGift.Attribute.AttributeType] = [.model, .pattern, .backdrop]
            for type in types {
                if let attribute = preview.attributes.filter({ $0.attributeType == type }).randomElement() {
                    attributes.append(attribute)
                }
            }
            guard CloudGramStore.shared.charge(accountId: accountId, ton: false, amount: genericGift.upgradeStars ?? 0) else {
                return .fail(.generic)
            }
            let uniqueGift = cloudGramMakeGift(genericGift, attributes: attributes, owner: accountPeerId)
            let item = CloudGramGift(id: newGiftId(), gift: .unique(uniqueGift), date: Int32(Date().timeIntervalSince1970), fromPeerId: nil, text: nil, hideName: false, savedToProfile: true, pinned: false)
            CloudGramStore.shared.updateLocalState(accountId: accountId) { state in
                cloudGramRemove(state: &state, reference: reference)
                state.gifts.append(item)
            }
            let result = cloudGramStateGift(item, ownerPeerId: accountPeerId, isOwn: true, fromPeer: nil)
            return account.postbox.transaction { transaction -> ProfileGiftsContext.State.StarGift in
                transaction.refreshDisplayOverlay(peerIds: Set([accountPeerId]))
                return result
            }
            |> castError(UpgradeStarGiftError.self)
        }
    }
}

func cloudGramStateGift(_ item: CloudGramGift, ownerPeerId: EnginePeer.Id, isOwn: Bool, fromPeer: EnginePeer?) -> ProfileGiftsContext.State.StarGift {
    var convertStars: Int64?
    var canUpgrade = false
    var transferStars: Int64?
    switch item.gift {
    case let .generic(generic):
        if isOwn {
            convertStars = generic.convertStars
            canUpgrade = generic.upgradeStars != nil
        }
    case .unique:
        if isOwn {
            transferStars = 0
        }
    }
    var gift = item.gift
    var canCraftAt: Int32?
    if isOwn, case let .unique(uniqueGift) = item.gift {
        gift = .unique(uniqueGift.cloudGramCraftable())
        canCraftAt = 0
    }
    return ProfileGiftsContext.State.StarGift(gift: gift, reference: .peer(peerId: ownerPeerId, id: item.id), fromPeer: fromPeer, date: item.date, text: item.text, entities: nil, nameHidden: item.hideName, savedToProfile: item.savedToProfile, pinnedToTop: item.pinned, convertStars: convertStars, canUpgrade: canUpgrade, canExportDate: nil, upgradeStars: nil, transferStars: transferStars, canTransferDate: nil, canResaleDate: nil, collectionIds: nil, prepaidUpgradeHash: nil, upgradeSeparate: false, dropOriginalDetailsStars: nil, number: nil, isRefunded: false, canCraftAt: canCraftAt)
}

/// The CloudGram gifts of a profile as the profile's gift list shows them.
func cloudGramStateGifts(account: Account, peerId: EnginePeer.Id) -> Signal<[ProfileGiftsContext.State.StarGift], NoError> {
    let isOwn = peerId == account.peerId
    let items = CloudGramStore.shared.gifts(peerId: peerId.toInt64()).filter { isOwn || $0.savedToProfile }
    if items.isEmpty {
        return .single([])
    }
    return account.postbox.transaction { transaction -> [ProfileGiftsContext.State.StarGift] in
        return items.map { item in
            var fromPeer: EnginePeer?
            if !item.hideName || isOwn, let fromPeerId = item.fromPeerId {
                fromPeer = transaction.getPeer(EnginePeer.Id(fromPeerId)).flatMap(EnginePeer.init)
            }
            return cloudGramStateGift(item, ownerPeerId: peerId, isOwn: isOwn, fromPeer: fromPeer)
        }
    }
}

func cloudGramSetGiftSaved(account: Account, giftId: Int64, saved: Bool) {
    CloudGramStore.shared.updateLocalState(accountId: account.peerId.toInt64()) { state in
        if let index = state.gifts.firstIndex(where: { $0.id == giftId }) {
            state.gifts[index].savedToProfile = saved
            if !saved {
                state.gifts[index].pinned = false
                state.pinnedReferences?.removeAll(where: { cloudGramGiftId($0) == giftId })
            }
        }
    }
}

func cloudGramSetPinnedGifts(account: Account, references: [StarGiftReference]) {
    let pinnedIds = Set(references.compactMap(cloudGramGiftId))
    CloudGramStore.shared.updateLocalState(accountId: account.peerId.toInt64()) { state in
        state.pinnedReferences = references
        for index in 0 ..< state.gifts.count {
            state.gifts[index].pinned = pinnedIds.contains(state.gifts[index].id)
        }
    }
}

/// Keeps the database's subscribers up to date when CloudGram values change.
func cloudGramObserveProfiles(postbox: Postbox) -> NSObjectProtocol {
    return NotificationCenter.default.addObserver(forName: cloudGramProfilesDidChangeNotification, object: nil, queue: nil) { [weak postbox] notification in
        guard let postbox, let ids = notification.userInfo?["peerIds"] as? [Int64] else {
            return
        }
        let _ = postbox.transaction { transaction -> Void in
            transaction.refreshDisplayOverlay(peerIds: Set(ids.map { EnginePeer.Id($0) }))
        }.start()
    }
}

func cloudGramSetEmojiStatus(account: Account, status: PeerEmojiStatus?, files: [TelegramMediaFile]) -> Signal<Never, NoError> {
    return account.postbox.transaction { transaction -> Void in
        for file in files {
            transaction.storeMediaIfNotPresent(media: file)
        }
        CloudGramStore.shared.updateLocalState(accountId: account.peerId.toInt64()) { state in
            state.emojiStatus = status
            state.emojiStatusOverridden = true
        }
        transaction.refreshDisplayOverlay(peerIds: Set([account.peerId]))
    }
    |> ignoreValues
}

func cloudGramSetColors(account: Account, nameColor: UpdateNameColor, profileColor: PeerNameColor?, profileBackgroundEmojiId: Int64?) -> Signal<Void, NoError> {
    return account.postbox.transaction { transaction -> Void in
        CloudGramStore.shared.updateLocalState(accountId: account.peerId.toInt64()) { state in
            state.colorsOverridden = true
            switch nameColor {
            case let .preset(color, backgroundEmojiId):
                state.nameColor = color.rawValue
                state.backgroundEmojiId = backgroundEmojiId
                state.collectibleColor = nil
            case let .collectible(color):
                state.collectibleColor = color
            }
            state.profileColor = profileColor?.rawValue
            state.profileBackgroundEmojiId = profileBackgroundEmojiId
        }
        transaction.refreshDisplayOverlay(peerIds: Set([account.peerId]))
    }
}

/// Purchase details shown for a username or number that only CloudGram knows.
func cloudGramCollectibleInfo(subject: TelegramCollectibleItemInfo.Subject, price: String, date: Int32, url: String) -> TelegramCollectibleItemInfo {
    let amount = max(0.0, min(1.0e9, Double(price.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")) ?? 0.0))
    return TelegramCollectibleItemInfo(subject: subject, purchaseDate: date, currency: "USD", currencyAmount: Int64(amount * 500.0), cryptoCurrency: "TON", cryptoCurrencyAmount: Int64(amount * 1.0e9), url: url)
}
