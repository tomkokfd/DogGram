import Foundation
import Postbox

public struct CloudGramUsername: Codable, Equatable {
    public let name: String
    public let price: String
    public let currency: String
    public let date: Int32

    public init(name: String, price: String, currency: String, date: Int32) {
        self.name = name
        self.price = price
        self.currency = currency
        self.date = date
    }
}

/// A gift that exists only in CloudGram: bought, upgraded or added from a link inside the sandbox.
public struct CloudGramGift: Codable, Equatable {
    /// Negative, so it can never collide with a server saved-gift id.
    public var id: Int64
    public var gift: StarGift
    public var date: Int32
    public var fromPeerId: Int64?
    public var text: String?
    public var hideName: Bool
    public var savedToProfile: Bool
    public var pinned: Bool
}

/// Everything about a profile that CloudGram shows on top of Telegram's own data. The same value is used
/// for the own account and, after syncing, for every other CloudGram user.
public struct CloudGramProfile: Codable, Equatable {
    public var premium: Bool = false
    public var check: Bool = false
    /// "Major", "Hold" or nil.
    public var verification: String?
    public var badgeFromStatus: Bool = false
    public var usernames: [CloudGramUsername] = []
    public var phone: String?
    public var nameColor: Int32?
    public var backgroundEmojiId: Int64?
    public var profileColor: Int32?
    public var profileBackgroundEmojiId: Int64?
    public var collectibleColor: PeerCollectibleColor?
    public var colorsOverridden: Bool = false
    public var emojiStatus: PeerEmojiStatus?
    public var emojiStatusOverridden: Bool = false
    public var address: String?
    public var workStartMinute: Int?
    public var workEndMinute: Int?
    public var ratingLevel: Int32?
    /// GRAM wallet card balance in nano units.
    public var gramNano: Int64?
    public var gifts: [CloudGramGift] = []
    public var phonePrice: String?
    /// GRAM card decoration: collectibles as stickers, and the one that colours the card.
    public var cardStickers: [StarGift]?
    public var cardBackground: StarGift?
    public var cardPlacements: [CloudGramCardPlacement]?

    public init() {
    }
}

/// Where a gift sits on the GRAM card, in the units of Telegram's `MediaArea.Coordinates`.
public struct CloudGramCardPlacement: Codable, Equatable {
    public var slug: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var rotation: Double
    public var cornerRadius: Double?

    public init(slug: String, x: Double, y: Double, width: Double, height: Double, rotation: Double, cornerRadius: Double?) {
        self.slug = slug
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.rotation = rotation
        self.cornerRadius = cornerRadius
    }
}

/// A visual top up or withdrawal of the CloudGram GRAM balance, shown in the balance history.
struct CloudGramWalletOperation: Codable, Equatable {
    var id: String
    /// Nano GRAM; negative for a withdrawal.
    var amount: Int64
    var date: Int32
}

/// The part of the sandbox that is not edited in the panel but changed from Telegram's own screens.
struct CloudGramLocalState: Codable, Equatable {
    var emojiStatus: PeerEmojiStatus?
    var emojiStatusOverridden: Bool = false
    var nameColor: Int32?
    var backgroundEmojiId: Int64?
    var profileColor: Int32?
    var profileBackgroundEmojiId: Int64?
    var collectibleColor: PeerCollectibleColor?
    var colorsOverridden: Bool = false
    var gifts: [CloudGramGift] = []
    /// Gifts this account sent to other people, keyed by the recipient. Local only.
    var sentGifts: [String: [CloudGramGift]] = [:]
    /// Real gifts that were transferred or converted inside the sandbox.
    var hiddenReferences: [StarGiftReference] = []
    /// Somebody else's profile shown in place of the own one, on this device only.
    var clonePeerId: Int64?
    var clonePeer: Data?
    var cloneCachedData: Data?
    var cardStickers: [StarGift]?
    var cardBackground: StarGift?
    var cardPlacements: [CloudGramCardPlacement]?
    var walletOperations: [CloudGramWalletOperation]?
    /// The own profile's pinned gifts in order, real and CloudGram ones alike; nil until the first pin.
    var pinnedReferences: [StarGiftReference]?
}

/// Custom emoji ids that stand for the built-in "Major" and "Hold" badges. `EmojiStatusComponent` draws
/// them itself, so every screen that shows a bot verification icon shows them too.
public enum CloudGramBadge {
    public static let majorFileId: Int64 = Int64.min + 101
    public static let holdFileId: Int64 = Int64.min + 102
}
