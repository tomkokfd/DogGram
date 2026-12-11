import Foundation
import SwiftSignalKit
import Postbox

public extension TelegramEngine {
    final class Payments {
        private let account: Account
        
        init(account: Account) {
            self.account = account
        }
        
        public func getBankCardInfo(cardNumber: String) -> Signal<BankCardInfo?, NoError> {
            return _internal_getBankCardInfo(account: self.account, cardNumber: cardNumber)
        }

        public func currencyRates() -> Signal<[CurrencyRate]?, NoError> {
            return _internal_currencyRates(account: self.account)
        }

        public func getOnrampProviders(cryptoCurrency: String? = nil) -> Signal<[OnrampProviderInfo], OnrampError> {
            return _internal_getOnrampProviders(account: self.account, cryptoCurrency: cryptoCurrency)
        }

        public func getOnrampBaseCurrencies(provider: String, cryptoCurrency: String) -> Signal<[String], OnrampError> {
            return _internal_getOnrampBaseCurrencies(account: self.account, provider: provider, cryptoCurrency: cryptoCurrency)
        }

        public func getOnrampAvailability(provider: String, cryptoCurrency: String, baseCurrency: String? = nil) -> Signal<OnrampAvailability, OnrampError> {
            return _internal_getOnrampAvailability(account: self.account, provider: provider, cryptoCurrency: cryptoCurrency, baseCurrency: baseCurrency)
        }

        public func getOnrampLimits(provider: String, cryptoCurrency: String, baseCurrency: String, paymentMethod: String? = nil) -> Signal<OnrampLimits, OnrampError> {
            return _internal_getOnrampLimits(account: self.account, provider: provider, cryptoCurrency: cryptoCurrency, baseCurrency: baseCurrency, paymentMethod: paymentMethod)
        }

        public func getOnrampQuote(provider: String, cryptoCurrency: String, baseCurrency: String, amount: OnrampQuoteAmount, paymentMethod: String? = nil) -> Signal<OnrampQuote, OnrampError> {
            return _internal_getOnrampQuote(account: self.account, provider: provider, cryptoCurrency: cryptoCurrency, baseCurrency: baseCurrency, amount: amount, paymentMethod: paymentMethod)
        }

        public func createOnrampSession(
            provider: String,
            cryptoCurrency: String,
            address: String,
            paymentMethod: String? = nil,
            baseCurrency: String? = nil,
            baseAmount: String? = nil,
            memo: String? = nil,
            theme: String? = nil,
            successReturnUrl: String? = nil,
            failReturnUrl: String? = nil
        ) -> Signal<OnrampSession, OnrampError> {
            return _internal_createOnrampSession(
                account: self.account,
                provider: provider,
                cryptoCurrency: cryptoCurrency,
                address: address,
                paymentMethod: paymentMethod,
                baseCurrency: baseCurrency,
                baseAmount: baseAmount,
                memo: memo,
                theme: theme,
                successReturnUrl: successReturnUrl,
                failReturnUrl: failReturnUrl
            )
        }
        
        public func fetchBotPaymentInvoice(source: BotPaymentInvoiceSource) -> Signal<TelegramMediaInvoice, BotPaymentFormRequestError> {
            return _internal_fetchBotPaymentInvoice(postbox: self.account.postbox, network: self.account.network, source: source)
        }
        
        public func fetchBotPaymentForm(source: BotPaymentInvoiceSource, themeParams: [String: Any]?) -> Signal<BotPaymentForm, BotPaymentFormRequestError> {
            return _internal_fetchBotPaymentForm(accountPeerId: self.account.peerId, postbox: self.account.postbox, network: self.account.network, source: source, themeParams: themeParams)
        }
        
        public func validateBotPaymentForm(saveInfo: Bool, source: BotPaymentInvoiceSource, formInfo: BotPaymentRequestedInfo) -> Signal<BotPaymentValidatedFormInfo, ValidateBotPaymentFormError> {
            return _internal_validateBotPaymentForm(account: self.account, saveInfo: saveInfo, source: source, formInfo: formInfo)
        }
        
        public func sendBotPaymentForm(source: BotPaymentInvoiceSource, formId: Int64, validatedInfoId: String?, shippingOptionId: String?, tipAmount: Int64?, credentials: BotPaymentCredentials) -> Signal<SendBotPaymentResult, SendBotPaymentFormError> {
            return _internal_sendBotPaymentForm(account: self.account, formId: formId, source: source, validatedInfoId: validatedInfoId, shippingOptionId: shippingOptionId, tipAmount: tipAmount, credentials: credentials)
        }
        
        public func requestBotPaymentReceipt(messageId: MessageId) -> Signal<BotPaymentReceipt, RequestBotPaymentReceiptError> {
            return _internal_requestBotPaymentReceipt(account: self.account, messageId: messageId)
        }
        
        public func clearBotPaymentInfo(info: BotPaymentInfo) -> Signal<Void, NoError> {
            return _internal_clearBotPaymentInfo(network: self.account.network, info: info)
        }
        
        public func sendAppStoreReceipt(receipt: Data, purpose: AppStoreTransactionPurpose) -> Signal<Never, AssignAppStoreTransactionError> {
            return _internal_sendAppStoreReceipt(postbox: self.account.postbox, network: self.account.network, stateManager: self.account.stateManager, receipt: receipt, purpose: purpose)
        }
        
        public func canPurchasePremium(purpose: AppStoreTransactionPurpose) -> Signal<Bool, NoError> {
            return _internal_canPurchasePremium(postbox: self.account.postbox, network: self.account.network, purpose: purpose)
        }
        
        public func checkPremiumGiftCode(slug: String) -> Signal<PremiumGiftCodeInfo?, NoError> {
            return _internal_checkPremiumGiftCode(account: self.account, slug: slug)
        }
        
        public func applyPremiumGiftCode(slug: String) -> Signal<Never, ApplyPremiumGiftCodeError> {
            return _internal_applyPremiumGiftCode(account: self.account, slug: slug)
        }
        
        public func premiumGiftCodeOptions(peerId: EnginePeer.Id?, onlyCached: Bool = false) -> Signal<[PremiumGiftCodeOption], NoError> {
            return _internal_premiumGiftCodeOptions(account: self.account, peerId: peerId, onlyCached: onlyCached)
        }
        
        public func premiumGiveawayInfo(peerId: EnginePeer.Id, messageId: EngineMessage.Id) -> Signal<PremiumGiveawayInfo?, NoError> {
            return _internal_getPremiumGiveawayInfo(account: self.account, peerId: peerId, messageId: messageId)
        }
        
        public func launchPrepaidGiveaway(peerId: EnginePeer.Id, id: Int64, purpose: LaunchGiveawayPurpose, additionalPeerIds: [EnginePeer.Id], countries: [String], onlyNewSubscribers: Bool, showWinners: Bool, prizeDescription: String?, randomId: Int64, untilDate: Int32) -> Signal<Never, LaunchPrepaidGiveawayError> {
            return _internal_launchPrepaidGiveaway(account: self.account, peerId: peerId, purpose: purpose, id: id, additionalPeerIds: additionalPeerIds, countries: countries, onlyNewSubscribers: onlyNewSubscribers, showWinners: showWinners, prizeDescription: prizeDescription, randomId: randomId, untilDate: untilDate)
        }
        
        public func starsTopUpOptions() -> Signal<[StarsTopUpOption], NoError> {
            return _internal_starsTopUpOptions(account: self.account)
        }
        
        public func starsGiftOptions(peerId: EnginePeer.Id?) -> Signal<[StarsGiftOption], NoError> {
            return _internal_starsGiftOptions(account: self.account, peerId: peerId)
        }
        
        public func starsGiveawayOptions() -> Signal<[StarsGiveawayOption], NoError> {
            return _internal_starsGiveawayOptions(account: self.account)
        }
        
        public func peerStarsContext() -> StarsContext {
            return StarsContext(account: self.account, ton: false)
        }
        
        public func peerTonContext() -> StarsContext {
            return StarsContext(account: self.account, ton: true)
        }
        
        public func peerStarsRevenueContext(peerId: EnginePeer.Id, ton: Bool) -> StarsRevenueStatsContext {
            return StarsRevenueStatsContext(account: self.account, peerId: peerId, ton: ton)
        }
        
        public func peerStarsTransactionsContext(subject: StarsTransactionsContext.Subject, mode: StarsTransactionsContext.Mode) -> StarsTransactionsContext {
            return StarsTransactionsContext(account: self.account, subject: subject, mode: mode)
        }
        
        public func peerStarsSubscriptionsContext(starsContext: StarsContext?, missingBalance: Bool = false) -> StarsSubscriptionsContext {
            return StarsSubscriptionsContext(account: self.account, starsContext: starsContext, missingBalance: missingBalance)
        }
        
        public func sendStarsPaymentForm(formId: Int64, source: BotPaymentInvoiceSource) -> Signal<SendBotPaymentResult, SendBotPaymentFormError> {
            return _internal_sendStarsPaymentForm(account: self.account, formId: formId, source: source)
        }
        
        public func fulfillStarsSubscription(peerId: EnginePeer.Id, subscriptionId: String) -> Signal<Never, FulfillStarsSubsciptionError> {
            return _internal_fulfillStarsSubscription(account: self.account, peerId: peerId, subscriptionId: subscriptionId)
        }
        
        public func cachedStarGifts() -> Signal<[StarGift]?, NoError> {
            return _internal_cachedStarGifts(postbox: self.account.postbox)
            |> map { starGiftsList in
                return starGiftsList?.items
            }
        }
        
        public func keepStarGiftsUpdated() -> Signal<Never, NoError> {
            return _internal_keepCachedStarGiftsUpdated(postbox: self.account.postbox, network: self.account.network, accountPeerId: self.account.peerId)
        }
        
        public func convertStarGift(reference: StarGiftReference) -> Signal<Never, NoError> {
            return _internal_convertStarGift(account: self.account, reference: reference)
        }
        
        public func deleteStarGift(reference: StarGiftReference) -> Signal<Never, NoError> {
            return _internal_deleteStarGift(account: self.account, reference: reference)
        }
        
        public func updateStarGiftAddedToProfile(reference: StarGiftReference, added: Bool) -> Signal<Never, NoError> {
            return _internal_updateStarGiftAddedToProfile(account: self.account, reference: reference, added: added)
        }
        
        public func dropStarGiftOriginalDetails(reference: StarGiftReference) -> Signal<Never, DropStarGiftOriginalDetailsError> {
            return _internal_dropStarGiftOriginalDetails(account: self.account, reference: reference)
        }
        
        public func transferStarGift(prepaid: Bool, reference: StarGiftReference, peerId: EnginePeer.Id) -> Signal<Never, TransferStarGiftError> {
            return _internal_transferStarGift(account: self.account, prepaid: prepaid, reference: reference, peerId: peerId)
        }
        
        public func withdrawStarGift(reference: StarGiftReference, keepOnProfile: Bool, password: String?) -> Signal<Never, WithdrawStarGiftError> {
            return _internal_withdrawStarGift(account: self.account, reference: reference, keepOnProfile: keepOnProfile, password: password)
        }

        public func depositStarGift(peerId: EnginePeer.Id, slug: String, hideSender: Bool) -> Signal<StarGiftDepositPayload, DepositStarGiftError> {
            return _internal_depositStarGift(account: self.account, peerId: peerId, slug: slug, hideSender: hideSender)
        }

        public func displayStarGift(peerId: EnginePeer.Id?, slug: String) -> Signal<Never, DisplayStarGiftError> {
            return _internal_displayStarGift(account: self.account, peerId: peerId, slug: slug)
        }

        // DogGram sandbox: a market "buy" is a free visual send. Nothing is charged, and nothing is sent
        // to Telegram -- the gift is written as a local message, so only this client ever sees it. The gift
        // itself is looked up by slug, which is a plain read and needs no payment.
        public func dogGramSandboxSendGiftBySlug(slug: String, peerId: EnginePeer.Id, text: String?, entities: [MessageTextEntity]?, hideName: Bool) -> Signal<Never, BuyStarGiftError>? {
            guard DogGramSandbox.load(accountId: self.account.peerId.toInt64()) != nil else {
                return nil
            }
            let payments = self
            return _internal_getUniqueStarGift(account: self.account, slug: slug)
            |> map { gift -> StarGift.UniqueGift? in
                return gift
            }
            |> `catch` { _ -> Signal<StarGift.UniqueGift?, NoError> in
                return .single(nil)
            }
            |> mapToSignal { uniqueGift -> Signal<Never, NoError> in
                guard let uniqueGift else {
                    return .complete()
                }
                return payments.dogGramAddLocalGiftMessage(peerId: peerId, gift: .unique(uniqueGift), text: text ?? "", entities: entities ?? [], hideName: hideName)
            }
            |> castError(BuyStarGiftError.self)
        }
        
        public func buyStarGift(slug: String, peerId: EnginePeer.Id, price: CurrencyAmount?, hideName: Bool = true, text: String? = nil, entities: [MessageTextEntity]? = nil) -> Signal<Never, BuyStarGiftError> {
            if let sandboxSend = self.dogGramSandboxSendGiftBySlug(slug: slug, peerId: peerId, text: text, entities: entities, hideName: hideName) {
                return sandboxSend
            }
            return _internal_buyStarGift(account: self.account, slug: slug, peerId: peerId, price: price, hideName: hideName, text: text, entities: entities)
        }
        
        // DogGram sandbox: turn a generic gift into a unique (NFT) one locally, paid with the panel's
        // visual Stars. The attributes come from the real upgrade preview, which is a plain read, so the
        // result looks like a genuine upgrade without any real payment. Returns nil off the sandbox.
        public func dogGramSandboxUpgradeGift(gift: StarGift, reference: StarGiftReference, keepOriginalInfo: Bool) -> Signal<ProfileGiftsContext.State.StarGift, UpgradeStarGiftError>? {
            guard DogGramSandbox.load(accountId: self.account.peerId.toInt64()) != nil else {
                return nil
            }
            guard case let .generic(genericGift) = gift else {
                return nil
            }
            let account = self.account
            let accountPeerId = account.peerId
            if let upgradeStars = genericGift.upgradeStars {
                dogGramDeductDemoStars(accountId: accountPeerId.toInt64(), amount: upgradeStars)
            }
            return _internal_starGiftUpgradePreview(account: account, giftId: genericGift.id)
            |> castError(UpgradeStarGiftError.self)
            |> map { preview -> ProfileGiftsContext.State.StarGift in
                let uniqueGift = StarGift.UniqueGift(
                    id: Int64.random(in: 1 ... Int64.max),
                    giftId: genericGift.id,
                    title: genericGift.title ?? "Gift",
                    number: 1,
                    slug: "doggram\(Int64.random(in: 100000 ... 999999))",
                    owner: .peerId(accountPeerId),
                    attributes: preview?.attributes ?? [],
                    availability: StarGift.UniqueGift.Availability(issued: 1, total: 1),
                    giftAddress: nil,
                    resellAmounts: nil,
                    resellForTonOnly: false,
                    releasedBy: genericGift.releasedBy,
                    valueAmount: nil,
                    valueCurrency: nil,
                    valueUsdAmount: nil,
                    flags: [],
                    themePeerId: nil,
                    peerColor: nil,
                    hostPeerId: nil,
                    minOfferStars: nil,
                    craftChancePermille: nil
                )
                return ProfileGiftsContext.State.StarGift(
                    gift: .unique(uniqueGift),
                    reference: reference,
                    fromPeer: nil,
                    date: Int32(Date().timeIntervalSince1970),
                    text: nil,
                    entities: nil,
                    nameHidden: false,
                    savedToProfile: true,
                    pinnedToTop: false,
                    convertStars: nil,
                    canUpgrade: false,
                    canExportDate: nil,
                    upgradeStars: nil,
                    transferStars: nil,
                    canTransferDate: nil,
                    canResaleDate: nil,
                    collectionIds: nil,
                    prepaidUpgradeHash: nil,
                    upgradeSeparate: false,
                    dropOriginalDetailsStars: nil,
                    number: nil,
                    isRefunded: false,
                    canCraftAt: nil
                )
            }
        }
        
        public func upgradeStarGift(formId: Int64?, reference: StarGiftReference, keepOriginalInfo: Bool) -> Signal<ProfileGiftsContext.State.StarGift, UpgradeStarGiftError> {
            return _internal_upgradeStarGift(account: self.account, formId: formId, reference: reference, keepOriginalInfo: keepOriginalInfo)
        }
        
        public func starGiftUpgradePreview(giftId: Int64) -> Signal<StarGiftUpgradePreview?, NoError> {
            return _internal_starGiftUpgradePreview(account: self.account, giftId: giftId)
        }
        
        public func checkCanSendStarGift(giftId: Int64) -> Signal<CanSendGiftResult, NoError> {
            return _internal_checkCanSendStarGift(account: self.account, giftId: giftId)
        }
        
        public func getUniqueStarGift(slug: String) -> Signal<StarGift.UniqueGift, GetUniqueStarGiftError> {
            return _internal_getUniqueStarGift(account: self.account, slug: slug)
        }
        
        public func cachedUniqueStarGift(slug: String) -> Signal<StarGift.UniqueGift?, NoError> {
            return _internal_cachedUniqueStarGift(account: self.account, slug: slug)
        }
        
        public func getUniqueStarGiftValueInfo(slug: String) -> Signal<StarGift.UniqueGift.ValueInfo?, NoError> {
            return _internal_getUniqueStarGiftValueInfo(account: self.account, slug: slug)
        }
                
        public func checkStarGiftWithdrawalAvailability(reference: StarGiftReference) -> Signal<Never, RequestStarGiftWithdrawalError> {
            return _internal_checkStarGiftWithdrawalAvailability(account: self.account, reference: reference)
        }
        
        public func requestStarGiftWithdrawalUrl(reference: StarGiftReference, password: String?) -> Signal<String, RequestStarGiftWithdrawalError> {
            return _internal_requestStarGiftWithdrawalUrl(account: account, reference: reference, password: password)
        }
        
        public func toggleStarGiftsNotifications(peerId: EnginePeer.Id, enabled: Bool) -> Signal<Never, NoError> {
            return _internal_toggleStarGiftsNotifications(account: self.account, peerId: peerId, enabled: enabled)
        }
        
        public func updateStarGiftResalePrice(reference: StarGiftReference, price: CurrencyAmount?) -> Signal<Never, UpdateStarGiftPriceError> {
            return _internal_updateStarGiftResalePrice(account: self.account, reference: reference, price: price)
        }
        
        public func getGiftAuctionAcquiredGifts(giftId: Int64) -> Signal<[GiftAuctionAcquiredGift], NoError> {
            return _internal_getGiftAuctionAcquiredGifts(account: self.account, giftId: giftId)
        }
        
        public func getStarsTransaction(reference: StarsTransactionReference) -> Signal<StarsContext.State.Transaction?, NoError> {
            return _internal_getStarsTransaction(accountPeerId: self.account.peerId, postbox: self.account.postbox, network: self.account.network, transactionReference: reference)
        }
        
        public func resolveStarGiftOffer(messageId: EngineMessage.Id, accept: Bool) -> Signal<Never, ResolveStarGiftOfferError> {
            return _internal_resolveStarGiftOffer(account: self.account, messageId: messageId, accept: accept)
        }
 
        public func sendStarGiftOffer(peerId: EnginePeer.Id, slug: String, amount: CurrencyAmount, duration: Int32, allowPaidStars: Int64?) -> Signal<Never, SendStarGiftOfferError> {
            return _internal_sendStarGiftOffer(account: self.account, peerId: peerId, slug: slug, amount: amount, duration: duration, allowPaidStars: allowPaidStars)
        }
        
        public func getStarGiftUpgradeAttributes(giftId: Int64) -> Signal<[StarGift.UniqueGift.Attribute]?, NoError> {
            return _internal_getStarGiftUpgradeAttributes(account: self.account, giftId: giftId)
        }

        // DogGram-only: insert a LOCAL gift service message into the chat with `peerId`, so a visual gift
        // (paid with the demo Stars balance) appears as an outgoing gift bubble. Nothing is sent to the server.
        // Sends every queued gift whose time has come. Safe to call repeatedly.
        public func dogGramSendDueScheduledGifts() -> Signal<Never, NoError> {
            let accountId = self.account.peerId.toInt64()
            let now = Int32(Date().timeIntervalSince1970)
            let items = DogGramGiftSchedule.load(accountId: accountId)
            let due = items.filter { $0.timestamp <= now }
            guard !due.isEmpty else {
                return .complete()
            }
            DogGramGiftSchedule.save(accountId: accountId, items: items.filter { $0.timestamp > now })
            var signal: Signal<Never, NoError> = .complete()
            for item in due {
                signal = signal
                |> then(self.dogGramAddLocalGiftMessage(peerId: EnginePeer.Id(item.peerId), gift: item.gift, text: item.text, entities: [], hideName: item.hideName))
            }
            return signal
        }
        
        public func dogGramAddLocalGiftMessage(peerId: EnginePeer.Id, gift: StarGift, text: String, entities: [MessageTextEntity], hideName: Bool) -> Signal<Never, NoError> {
            return dogGramDeliverOrQueueGift(account: self.account, peerId: peerId, gift: gift, text: text, entities: entities, hideName: hideName)
        }
    }
}

public extension TelegramEngineUnauthorized {
    final class Payments {
        private let account: UnauthorizedAccount

        init(account: UnauthorizedAccount) {
            self.account = account
        }

        public func canPurchasePremium(purpose: AppStoreTransactionPurpose) -> Signal<Bool, NoError> {
            return _internal_canPurchasePremium(postbox: self.account.postbox, network: self.account.network, purpose: purpose)
        }
        
        public func sendAppStoreReceipt(receipt: Data, purpose: AppStoreTransactionPurpose) -> Signal<Never, AssignAppStoreTransactionError> {
            return _internal_sendAppStoreReceipt(postbox: self.account.postbox, network: self.account.network, stateManager: self.account.stateManager, receipt: receipt, purpose: purpose)
        }
    }
}


/// DogGram-only. A gift the panel queued for later. The gift itself is stored, so nothing has to be
/// fetched again when its time comes, and generic and unique gifts are handled the same way.
public struct DogGramScheduledGift: Codable {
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

/// DogGram-only storage for queued gifts and for the send date chosen just before picking a gift.
public enum DogGramGiftSchedule {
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
        let key = pendingKey(accountId: accountId)
        guard let value = UserDefaults.standard.object(forKey: key) as? Int else {
            return nil
        }
        UserDefaults.standard.removeObject(forKey: key)
        return Int32(clamping: value)
    }

    public static func load(accountId: Int64) -> [DogGramScheduledGift] {
        guard let data = UserDefaults.standard.data(forKey: queueKey(accountId: accountId)),
              let items = try? JSONDecoder().decode([DogGramScheduledGift].self, from: data) else {
            return []
        }
        return items
    }

    public static func save(accountId: Int64, items: [DogGramScheduledGift]) {
        let key = queueKey(accountId: accountId)
        if items.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    public static func enqueue(accountId: Int64, item: DogGramScheduledGift) {
        var items = load(accountId: accountId)
        items.append(item)
        save(accountId: accountId, items: items)
    }
}


/// DogGram-only. The single place every visual gift send goes through, so a chosen send date is
/// honoured exactly once and every path (market, resale, setup screen, queue) behaves the same.
/// The message is local, which is why only this client ever sees the gift.
func dogGramDeliverOrQueueGift(account: Account, peerId: EnginePeer.Id, gift: StarGift, text: String, entities: [MessageTextEntity], hideName: Bool) -> Signal<Never, NoError> {
    let accountId = account.peerId.toInt64()
    if let scheduledAt = DogGramGiftSchedule.takePendingDate(accountId: accountId), scheduledAt > Int32(Date().timeIntervalSince1970) {
        DogGramGiftSchedule.enqueue(accountId: accountId, item: DogGramScheduledGift(peerId: peerId.toInt64(), gift: gift, text: text, hideName: hideName, timestamp: scheduledAt))
        return .complete()
    }
    return account.postbox.transaction { transaction -> Void in
        let accountPeerId = account.peerId
        let timestamp = Int32(Date().timeIntervalSince1970)
        let action = TelegramMediaAction(action: .starGift(gift: gift, convertStars: nil, text: text.isEmpty ? nil : text, entities: entities.isEmpty ? nil : entities, nameHidden: hideName, savedToProfile: false, converted: false, upgraded: false, canUpgrade: false, upgradeStars: nil, isRefunded: false, isPrepaidUpgrade: false, upgradeMessageId: nil, peerId: nil, senderId: accountPeerId, savedId: nil, prepaidUpgradeHash: nil, giftMessageId: nil, upgradeSeparate: false, isAuctionAcquired: false, toPeerId: peerId, number: nil))
        let message = StoreMessage(peerId: peerId, namespace: Namespaces.Message.Local, customStableId: nil, globallyUniqueId: Int64.random(in: Int64.min ... Int64.max), groupingKey: nil, threadId: nil, timestamp: timestamp, flags: [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: accountPeerId, text: "", attributes: [], media: [action])
        let _ = transaction.addMessages([message], location: .Random)
    }
    |> ignoreValues
}
