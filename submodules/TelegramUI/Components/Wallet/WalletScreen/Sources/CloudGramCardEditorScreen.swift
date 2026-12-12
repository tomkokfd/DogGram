import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import PresentationDataUtils
import ComponentFlow
import ContextUI
import WalletContext
import WalletCardComponent

/// The CloudGram GRAM card, edited the way Telegram's wallet edits its card: hold a gift to peel it off
/// and drop it on the card, turn and resize it with a second finger, tap it for the menu. It is Telegram's
/// own card, gift grid and sticker gestures; only the result is saved locally instead of on the server.
public final class CloudGramCardEditorScreen: ViewController, UIScrollViewDelegate {
    private let context: AccountContext
    private let walletContext: WalletContext
    private var presentationData: PresentationData

    private let scrollView = UIScrollView()
    private let card = ComponentView<Empty>()
    private let footer = UILabel()
    private let emptyLabel = UILabel()
    private let grid = WalletCollectiblesGridView()
    private var coordinator: WalletGiftStickerCoordinator?

    private var collectibles: [WalletContext.Collectible] = []
    private var stickers: [WalletContext.CardSticker] = []
    private var accountName = ""
    private var nameDisposable: Disposable?
    private var validLayout: ContainerViewLayout?

    private var cardAddress: String {
        return "UQCloudGram\(UInt64(bitPattern: self.context.account.peerId.toInt64()))"
    }

    public init(context: AccountContext, walletContext: WalletContext) {
        self.context = context
        self.walletContext = walletContext
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.presentationData = presentationData

        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: presentationData))

        self.title = "Карточка GRAM"
        self.statusBar.statusBarStyle = presentationData.theme.rootController.statusBarStyle.style

        self.nameDisposable = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
        |> deliverOnMainQueue).start(next: { [weak self] peer in
            guard let self, let peer else {
                return
            }
            self.accountName = peer.debugDisplayTitle.uppercased()
            self.updateContent()
        })
        self.loadContent()
    }

    required public init(coder aDecoder: NSCoder) {
        preconditionFailure()
    }

    deinit {
        self.nameDisposable?.dispose()
    }

    private func loadContent() {
        let gifts = self.context.engine.payments.cloudGramCollectibles()
        var bySlug: [String: WalletContext.Collectible] = [:]
        var nfts: [String: WalletNftItem] = [:]
        var collectibles: [WalletContext.Collectible] = []
        for gift in gifts {
            let nft = WalletNftItem(collectionAddress: nil, address: "CG\(gift.slug)", ownerAddress: self.cardAddress, index: "0", name: "\(gift.title) #\(gift.number)", description: nil, image: nil, imageSmall: nil, contentUrl: nil, lottie: nil, attributes: nil, extra: nil, gift: gift)
            let collectible = WalletContext.Collectible(nft: nft)
            if bySlug[gift.slug] == nil {
                bySlug[gift.slug] = collectible
                nfts[gift.slug] = nft
                collectibles.append(collectible)
            }
        }
        self.collectibles = collectibles

        let background = self.context.engine.payments.cloudGramCardBackgroundSlug
        self.stickers = self.context.engine.payments.cloudGramCardPlacements.compactMap { placement -> WalletContext.CardSticker? in
            guard let nft = nfts[placement.slug] else {
                return nil
            }
            let coordinates = MediaArea.Coordinates(x: placement.x, y: placement.y, width: placement.width, height: placement.height, rotation: placement.rotation, cornerRadius: placement.cornerRadius)
            return WalletContext.CardSticker(serverSticker: WalletCard.Sticker(coordinates: coordinates, nft: nft), backgroundNftAddress: placement.slug == background ? nft.address : nil)
        }
    }

    override public func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNodeDidLoad()
    }

    override public func displayNodeDidLoad() {
        super.displayNodeDidLoad()

        let theme = self.presentationData.theme
        self.view.backgroundColor = theme.list.blocksBackgroundColor

        self.scrollView.delegate = self
        self.scrollView.alwaysBounceVertical = true
        self.scrollView.showsVerticalScrollIndicator = false
        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.view.addSubview(self.scrollView)

        for label in [self.footer, self.emptyLabel] {
            label.numberOfLines = 0
            label.textAlignment = .center
            label.font = Font.regular(13.0)
            label.textColor = theme.list.freeTextColor
            self.scrollView.addSubview(label)
        }
        self.footer.text = self.presentationData.strings.Wallet_Sticker_GridFooter
        self.emptyLabel.text = "Чтобы украсить карточку, сначала добавьте NFT: «Создать свой NFT» или «Добавить NFT по ссылке»."
        self.scrollView.addSubview(self.grid)

        let coordinator = WalletGiftStickerCoordinator(host: self.view, scrollView: self.scrollView, grid: self.grid)
        coordinator.commitOverride = { [weak self] stickers in
            self?.save(stickers)
        }
        coordinator.limitReached = { [weak self] in
            guard let self else {
                return
            }
            let text = self.presentationData.strings.Wallet_Sticker_LimitError("\(WalletGiftStickerCoordinator.maxStickers)").string
            self.present(textAlertController(context: self.context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: self.presentationData.strings.Common_OK, action: {})]), in: .window(.root))
        }
        coordinator.showMenu = { [weak self] source, onCard, styled, canStyle, placementAction, styleAction, dismissed, passthrough in
            guard let self else {
                return nil
            }
            let menu = self.stickerMenu(source: source, onCard: onCard, styled: styled, canStyle: canStyle, placementAction: placementAction, styleAction: styleAction)
            menu.dismissed = dismissed
            menu.passthroughHitTest = passthrough
            self.presentInGlobalOverlay(menu)
            return { [weak menu] in
                menu?.dismiss(completion: nil)
            }
        }
        coordinator.presentTooltip = { [weak self] tooltip in
            self?.present(tooltip, in: .current)
        }
        self.coordinator = coordinator
        self.updateContent()
    }

    private func stickerMenu(source: UIView, onCard: Bool, styled: Bool, canStyle: Bool, placementAction: @escaping () -> Void, styleAction: @escaping () -> Void) -> ContextController {
        let strings = self.presentationData.strings
        var items: [ContextMenuItem] = []
        if canStyle || styled {
            items.append(.action(ContextMenuActionItem(
                text: styled ? strings.Wallet_Sticker_RemoveColor : strings.Wallet_Sticker_ApplyColor,
                icon: { theme in generateTintedImage(image: UIImage(bundleImageName: styled ? "Media Editor/Erase" : "Chat/Context Menu/Palette"), color: theme.contextMenu.primaryColor) },
                action: { _, dismiss in dismiss(.default); styleAction() }
            )))
        }
        items.append(.action(ContextMenuActionItem(
            text: onCard ? strings.Wallet_Sticker_RemoveFromCard : strings.Wallet_Sticker_AddToCard,
            icon: { theme in generateTintedImage(image: onCard ? UIImage(bundleImageName: "Chat/Context Menu/Clear") : UIImage(bundleImageName: "Chat/Context Menu/Card"), color: theme.contextMenu.primaryColor) },
            action: { _, dismiss in dismiss(.default); placementAction() }
        )))
        return makeContextController(presentationData: self.presentationData,
            source: .reference(CloudGramCardMenuSource(sourceView: source)),
            items: .single(ContextController.Items(content: .list(items))), gesture: nil)
    }

    /// A tap on a gift in the grid: the same actions as on Telegram's collectible screen.
    private func openCollectible(_ collectible: WalletContext.Collectible) {
        guard let coordinator = self.coordinator, let source = self.grid.stickerSourceView(address: collectible.address), let state = coordinator.stickerMenuState(collectible: collectible) else {
            return
        }
        let menu = self.stickerMenu(source: source, onCard: state.isOnCard, styled: state.isStyled, canStyle: state.canStyle, placementAction: { [weak coordinator] in
            coordinator?.performStickerAction(collectible: collectible, color: false)
        }, styleAction: { [weak coordinator] in
            coordinator?.performStickerAction(collectible: collectible, color: true)
        })
        self.presentInGlobalOverlay(menu)
    }

    private func save(_ stickers: [WalletContext.CardSticker]) {
        self.stickers = stickers
        var placements: [CloudGramCardPlacement] = []
        var gifts: [StarGift.UniqueGift] = []
        var background: StarGift.UniqueGift?
        for sticker in stickers {
            guard let gift = sticker.gift.nft?.gift else {
                continue
            }
            let coordinates = sticker.serverSticker.coordinates
            placements.append(CloudGramCardPlacement(slug: gift.slug, x: coordinates.x, y: coordinates.y, width: coordinates.width, height: coordinates.height, rotation: coordinates.rotation, cornerRadius: coordinates.cornerRadius))
            gifts.append(gift)
            if sticker.style != nil {
                background = gift
            }
        }
        let _ = self.context.engine.payments.cloudGramDecorateCard(stickers: gifts, background: background, placements: placements).startStandalone()
        // The coordinator waits to see its change in the state before it takes another one.
        Queue.mainQueue().async { [weak self] in
            self?.updateContent()
        }
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        self.grid.updateVisibleBounds(scrollView.convert(scrollView.bounds, to: self.grid), transition: .immediate)
    }

    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)

        self.validLayout = layout
        self.updateContent()
    }

    private func updateContent() {
        guard self.isNodeLoaded, let layout = self.validLayout else {
            return
        }
        let navigationHeight = self.navigationLayout(layout: layout).navigationFrame.maxY
        self.scrollView.frame = CGRect(origin: CGPoint(x: 0.0, y: navigationHeight), size: CGSize(width: layout.size.width, height: max(0.0, layout.size.height - navigationHeight)))

        let sideInset = 16.0 + max(layout.safeInsets.left, layout.safeInsets.right)
        let width = max(1.0, layout.size.width - sideInset * 2.0)
        let fiat = self.walletContext.stateValue.fiat
        let balance = self.context.engine.payments.cloudGramGramBalance ?? 0

        let cardSize = self.card.update(
            transition: .immediate,
            component: AnyComponent(WalletCardComponent(
                theme: self.presentationData.theme,
                balance: balance,
                fiatCurrency: fiat.selectedCurrency,
                fiatRate: fiat.selectedRate,
                dateTimeFormat: self.presentationData.dateTimeFormat,
                name: self.accountName,
                address: self.cardAddress,
                isVisible: true,
                qrPressed: {}
            )),
            environment: {},
            containerSize: CGSize(width: width, height: layout.size.height)
        )
        var contentHeight: CGFloat = 16.0
        if let cardView = self.card.view {
            if cardView.superview == nil {
                self.scrollView.addSubview(cardView)
            }
            cardView.frame = CGRect(origin: CGPoint(x: sideInset, y: contentHeight), size: cardSize)
        }
        contentHeight += cardSize.height + 16.0

        let label = self.collectibles.isEmpty ? self.emptyLabel : self.footer
        self.emptyLabel.isHidden = !self.collectibles.isEmpty
        self.footer.isHidden = self.collectibles.isEmpty
        let labelSize = label.sizeThatFits(CGSize(width: width - 16.0, height: 1000.0))
        label.frame = CGRect(x: sideInset + 8.0, y: contentHeight, width: width - 16.0, height: ceil(labelSize.height))
        contentHeight += ceil(labelSize.height) + 16.0

        let gridSize = self.grid.update(context: self.context, theme: self.presentationData.theme, items: self.collectibles, width: width, visibleBounds: CGRect(x: 0.0, y: self.scrollView.contentOffset.y - contentHeight, width: width, height: self.scrollView.bounds.height), transition: .immediate, openCollectible: { [weak self] collectible in
            self?.openCollectible(collectible)
        })
        self.grid.frame = CGRect(origin: CGPoint(x: sideInset, y: contentHeight), size: gridSize)
        contentHeight += gridSize.height + 16.0 + layout.intrinsicInsets.bottom
        self.scrollView.contentSize = CGSize(width: layout.size.width, height: contentHeight)

        let state = WalletContext.State(
            phase: .wallet(WalletContext.WalletInfo(address: self.cardAddress, publicKey: "")),
            balance: .value(balance, updatedAt: 0),
            transactions: WalletContext.TransactionsState(items: [], offset: 0, canLoadMore: false, isLoadingMore: false, error: nil),
            pendingTransfers: [],
            activeOperation: nil,
            fiat: fiat,
            cardStickers: self.stickers
        )
        self.coordinator?.update(context: self.context, wallet: self.walletContext, state: state, card: self.card.view as? WalletCardComponent.View, visible: true)
    }

    override public func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)

        self.coordinator?.cancel()
    }
}

private final class CloudGramCardMenuSource: ContextReferenceContentSource {
    private let sourceView: UIView

    let forceDisplayBelowKeyboard = true

    init(sourceView: UIView) {
        self.sourceView = sourceView
    }

    func transitionInfo() -> ContextControllerReferenceViewInfo? {
        return ContextControllerReferenceViewInfo(
            referenceView: self.sourceView,
            contentAreaInScreenSpace: mainWindowScreenBounds,
            actionsPosition: .bottom
        )
    }
}
