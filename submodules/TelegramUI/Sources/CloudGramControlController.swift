import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ItemListUI
import PresentationDataUtils
import PromptUI
import UndoUI
import ConfettiEffect
import ComponentFlow
import GiftItemComponent
import GiftOptionsScreen
import SolidRoundedButtonNode
import ChatScheduleTimeController
import PeerNameColorScreen

// MARK: - Stored values

private struct CloudGramPanelUsername: Codable {
    var name: String
    var price: String
    var currency: String
    var date: Int32?
}

/// The panel's values. An empty string means "keep the real Telegram value".
private struct CloudGramPanelSettings: Codable {
    var premiumDemo = false
    var checkDemo = false
    var badgeFromStatus = false
    var verification = "Выключена"
    var level = ""
    var displayNumber = ""
    var numberPrice = ""
    var stars = ""
    var gram = ""
    var usernames: [CloudGramPanelUsername] = []
    var workingHours = ""
    var address = ""

    // The key older builds used, so that existing settings carry over.
    static let legacyKey = "DogGram.VisualSettings.v1"

    init() {
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func string(_ key: CodingKeys, unset: [String] = []) -> String {
            let value: String? = try? container.decodeIfPresent(String.self, forKey: key)
            guard let value, !unset.contains(value) else {
                return ""
            }
            return value
        }
        self.premiumDemo = (try? container.decodeIfPresent(Bool.self, forKey: .premiumDemo)) ?? false
        self.checkDemo = (try? container.decodeIfPresent(Bool.self, forKey: .checkDemo)) ?? false
        self.badgeFromStatus = (try? container.decodeIfPresent(Bool.self, forKey: .badgeFromStatus)) ?? false
        self.verification = (try? container.decodeIfPresent(String.self, forKey: .verification)) ?? "Выключена"
        // These were the placeholder values of older builds, not something the user typed.
        self.level = string(.level, unset: ["Обычный"])
        self.displayNumber = string(.displayNumber, unset: ["+888"])
        self.numberPrice = string(.numberPrice)
        self.stars = string(.stars, unset: ["33408112"])
        self.gram = string(.gram, unset: ["381.82"])
        self.usernames = (try? container.decodeIfPresent([CloudGramPanelUsername].self, forKey: .usernames)) ?? []
        self.workingHours = string(.workingHours, unset: ["Не заданы"])
        self.address = string(.address, unset: ["Не задан"])
    }

    static func load(accountId: Int64) -> CloudGramPanelSettings {
        let accountKey = "\(legacyKey).\(accountId)"
        if let data = UserDefaults.standard.data(forKey: accountKey), let value = try? JSONDecoder().decode(CloudGramPanelSettings.self, from: data) {
            return value
        }
        if let data = UserDefaults.standard.data(forKey: legacyKey), let value = try? JSONDecoder().decode(CloudGramPanelSettings.self, from: data) {
            value.save(accountId: accountId)
            UserDefaults.standard.removeObject(forKey: legacyKey)
            return value
        }
        return CloudGramPanelSettings()
    }

    func save(accountId: Int64) {
        guard let data = try? JSONEncoder().encode(self) else {
            return
        }
        UserDefaults.standard.set(data, forKey: "\(Self.legacyKey).\(accountId)")
        NotificationCenter.default.post(name: cloudGramSettingsDidChangeNotification, object: nil)
    }
}

// MARK: - List rows

private struct CloudGramRow: ItemListNodeEntry {
    enum Kind: Equatable {
        case header(String)
        case info(String)
        case title(String)
        case disclosure(String, String)
        case toggle(String, Bool)
        case action(String, Bool)
        case input(String, String)
    }

    let index: Int
    let section: ItemListSectionId
    let id: String
    let kind: Kind
    var action: () -> Void = {}
    var toggled: (Bool) -> Void = { _ in }
    var textUpdated: (String) -> Void = { _ in }

    var stableId: String {
        return self.id
    }

    static func ==(lhs: CloudGramRow, rhs: CloudGramRow) -> Bool {
        return lhs.index == rhs.index && lhs.section == rhs.section && lhs.id == rhs.id && lhs.kind == rhs.kind
    }

    static func <(lhs: CloudGramRow, rhs: CloudGramRow) -> Bool {
        return lhs.index < rhs.index
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        switch self.kind {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .title(text):
            return ItemListTextItem(presentationData: presentationData, text: .markdown("**\(text)**"), sectionId: self.section, textSize: .larger, textAlignment: .center)
        case let .disclosure(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: self.action)
        case let .toggle(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: self.toggled)
        case let .action(title, destructive):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: destructive ? .destructive : .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: self.action)
        case let .input(text, placeholder):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(), text: text, placeholder: placeholder, type: .regular(capitalization: false, autocorrection: false), sectionId: self.section, textUpdated: self.textUpdated, action: {})
        }
    }
}

private struct CloudGramRows {
    private(set) var rows: [CloudGramRow] = []
    private var section: ItemListSectionId = 0

    mutating func nextSection(_ header: String? = nil) {
        self.section += 1
        if let header {
            self.add("header\(self.section)", .header(header))
        }
    }

    mutating func add(_ id: String, _ kind: CloudGramRow.Kind, action: @escaping () -> Void = {}, toggled: @escaping (Bool) -> Void = { _ in }, textUpdated: @escaping (String) -> Void = { _ in }) {
        self.rows.append(CloudGramRow(index: self.rows.count, section: self.section, id: id, kind: kind, action: action, toggled: toggled, textUpdated: textUpdated))
    }
}

// MARK: - Panel

/// Everything the panel's screens share. Screens are native item lists that rebuild when a value changes.
private final class CloudGramPanel {
    let context: AccountContext
    let accountId: Int64
    private let revision = ValuePromise<Int>(0, ignoreRepeated: false)
    private var revisionValue = 0
    private var observers: [NSObjectProtocol] = []
    private let actionDisposable = MetaDisposable()

    init(context: AccountContext) {
        self.context = context
        self.accountId = context.account.peerId.toInt64()
        for name in [cloudGramSettingsDidChangeNotification, cloudGramProfilesDidChangeNotification] {
            self.observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refresh()
            })
        }
    }

    deinit {
        for observer in self.observers {
            NotificationCenter.default.removeObserver(observer)
        }
        self.actionDisposable.dispose()
    }

    func refresh() {
        self.revisionValue += 1
        self.revision.set(self.revisionValue)
    }

    private var settings: CloudGramPanelSettings {
        return CloudGramPanelSettings.load(accountId: self.accountId)
    }

    // Only an actual change is saved: merely opening a screen must not turn the sandbox on.
    private func update(_ change: (inout CloudGramPanelSettings) -> Void) {
        var settings = self.settings
        change(&settings)
        settings.save(accountId: self.accountId)
    }

    private var presentationData: PresentationData {
        return self.context.sharedContext.currentPresentationData.with { $0 }
    }

    // MARK: Screens and alerts

    private func listController(title: String, rows: @escaping (CloudGramPanel, ViewController) -> [CloudGramRow]) -> ViewController {
        // The screen owns the panel, so the panel lives exactly as long as any of its screens.
        weak var weakController: ItemListController?
        let signal = combineLatest(self.context.sharedContext.presentationData, self.revision.get())
        |> deliverOnMainQueue
        |> map { [self] presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
            let entries = weakController.map { rows(self, $0) } ?? []
            let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
            let nodeState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
            return (controllerState, (nodeState, ()))
        }
        let controller = ItemListController(context: self.context, state: signal)
        weakController = controller
        controller.didAppear = { [weak self] _ in
            self?.refresh()
        }
        return controller
    }

    private func toast(_ controller: ViewController, _ text: String) {
        controller.present(UndoOverlayController(presentationData: self.presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), action: { _ in return false }), in: .current)
    }

    private func prompt(_ controller: ViewController, title: String, value: String, placeholder: String, apply: @escaping (String) -> Void) {
        controller.present(promptController(context: self.context, text: title, value: value, placeholder: placeholder, apply: { text in
            if let text {
                apply(text.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }), in: .window(.root))
    }

    private func actionSheet(_ controller: ViewController, title: String? = nil, _ options: [(String, Bool, () -> Void)]) {
        let presentationData = self.presentationData
        let actionSheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = []
        if let title {
            items.append(ActionSheetTextItem(title: title))
        }
        for (text, destructive, action) in options {
            items.append(ActionSheetButtonItem(title: text, color: destructive ? .destructive : .accent, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                action()
            }))
        }
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, font: .bold, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
            })])
        ])
        controller.present(actionSheet, in: .window(.root))
    }

    private func normalizedNumber(_ value: String) -> String {
        return value.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")
    }

    private func dateText(_ timestamp: Int32) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMMM yyyy, HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: Double(timestamp)))
    }

    // MARK: Main screen

    func mainController() -> ViewController {
        return self.listController(title: "CloudGram", rows: { panel, controller in
            return panel.mainRows(controller)
        })
    }

    private func mainRows(_ controller: ViewController) -> [CloudGramRow] {
        let settings = self.settings
        let peerId = self.context.account.peerId
        let isActive = CloudGramLicense.isActive(peerId: peerId)

        var result = CloudGramRows()
        result.nextSection()
        result.add("logo", .title("☁️ CloudGram"))

        result.nextSection("ПОДПИСКА")
        let status: String
        if CloudGramLicense.isAdmin(peerId: peerId) {
            status = "Администратор"
        } else if isActive, let until = CloudGramLicense.expiresAt {
            status = until >= 2_100_000_000 ? "Навсегда" : "до " + self.dateText(until)
        } else {
            status = "Не активна"
        }
        result.add("status", .disclosure("Статус", status), action: { [weak self] in
            self?.refresh()
        })
        result.add("activate", .action("Ввести код активации", false), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            self.activate(controller)
        })
        result.add("buy", .action("Получить доступ в боте", false), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            self.openBot(controller)
        })
        if !isActive {
            result.add("locked", .info("Первая неделя бесплатно: возьмите пробный код в боте CloudGram и введите его здесь."))
            return result.rows
        }

        result.nextSection("ПРОФИЛЬ")
        let cloneId = self.context.engine.payments.cloudGramClonePeerId
        result.add("who", .disclosure("Чей профиль", cloneId == nil ? "Мой" : "Другой пользователь"), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            self.chooseProfile(controller)
        })
        result.add("appearance", .disclosure("Оформление профиля", ""), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            controller.push(self.appearanceController())
        })
        result.add("number", .disclosure("Номер телефона", settings.displayNumber.isEmpty ? "Настоящий" : settings.displayNumber), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            controller.push(self.numberController())
        })
        result.add("usernames", .disclosure("NFT-юзернеймы", "\(settings.usernames.count)"), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            controller.push(self.usernamesController())
        })

        result.nextSection("ПОДАРКИ")
        result.add("create", .disclosure("Создать свой NFT", ""), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            self.createGift(controller)
        })
        result.add("sendNft", .disclosure("Отправить NFT", ""), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            self.send(controller, nft: true)
        })
        result.add("sendGift", .disclosure("Отправить обычный подарок", ""), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            self.send(controller, nft: false)
        })
        result.add("link", .disclosure("Добавить NFT по ссылке", ""), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            self.addByLink(controller)
        })

        result.nextSection("БАЛАНС")
        result.add("stars", .disclosure("Звёзды", settings.stars.isEmpty ? "Настоящий" : settings.stars), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            self.editBalance(controller, ton: false)
        })
        result.add("gram", .disclosure("GRAM", settings.gram.isEmpty ? "Настоящий" : settings.gram), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            self.editBalance(controller, ton: true)
        })
        result.add("card", .disclosure("Карточка GRAM", ""), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            controller.push(self.cardController())
        })
        result.add("balanceInfo", .info("Подарки и покупки на маркете оплачиваются с этих балансов."))

        result.nextSection()
        result.add("reset", .action("Очистить всё оформление", true), action: { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            self.actionSheet(controller, title: "Всё оформление и подарки CloudGram этого аккаунта будут удалены.", [("Очистить", true, { [weak self] in
                guard let self else {
                    return
                }
                CloudGramStore.shared.reset(accountId: self.accountId)
                NotificationCenter.default.post(name: cloudGramSettingsDidChangeNotification, object: nil)
            })])
        })
        return result.rows
    }

    // MARK: Subscription

    private func activate(_ controller: ViewController) {
        self.prompt(controller, title: "Код активации", value: "", placeholder: "XXXX-XXXX-XXXX") { [weak self, weak controller] code in
            guard let self, !code.isEmpty else {
                return
            }
            self.actionDisposable.set((CloudGramLicense.activate(code: code, peerId: self.context.account.peerId)
            |> deliverOnMainQueue).startStrict(next: { [weak self, weak controller] result in
                guard let self, let controller else {
                    return
                }
                switch result {
                case let .success(until):
                    controller.view.addSubview(ConfettiView(frame: controller.view.bounds))
                    self.toast(controller, until >= 2_100_000_000 ? "Подписка активна навсегда." : "Подписка активна до " + self.dateText(until))
                case .invalidCode:
                    self.toast(controller, "Такого кода нет.")
                case .usedOnAnotherDevice:
                    self.toast(controller, "Этот код уже активирован на другом устройстве.")
                case .trialAlreadyUsed:
                    self.toast(controller, "Пробный период на этом устройстве уже использован.")
                case .expired:
                    self.toast(controller, "Срок этого кода закончился.")
                case .blocked:
                    self.toast(controller, "Ваш аккаунт заблокирован в CloudGram.")
                case .network:
                    self.toast(controller, "Нет связи с сервером CloudGram. Попробуйте ещё раз.")
                }
                self.refresh()
            }))
        }
    }

    private func openBot(_ controller: ViewController) {
        guard let bot = CloudGramLicense.botUsername, let navigationController = controller.navigationController as? NavigationController else {
            self.toast(controller, "Бот пока не настроен.")
            return
        }
        self.context.sharedContext.openExternalUrl(context: self.context, urlContext: .generic, url: "https://t.me/\(bot)", forceExternal: false, presentationData: self.presentationData, navigationController: navigationController, dismissInput: {})
    }

    // MARK: Whose profile

    private func chooseProfile(_ controller: ViewController) {
        self.actionSheet(controller, title: "Чей профиль показывать в настройках и «Моём профиле». Видно только вам.", [
            ("Мой профиль", false, { [weak self] in
                guard let self else {
                    return
                }
                let _ = self.context.engine.payments.cloudGramShowProfile(of: nil).startStandalone()
            }),
            ("Ввести юзернейм…", false, { [weak self, weak controller] in
                guard let self, let controller else {
                    return
                }
                self.prompt(controller, title: "Юзернейм пользователя", value: "", placeholder: "@username") { [weak self, weak controller] value in
                    guard let self, let controller else {
                        return
                    }
                    self.showProfile(controller, username: value)
                }
            })
        ])
    }

    private func resolve(_ username: String) -> Signal<EnginePeer?, NoError> {
        let name = username.trimmingCharacters(in: CharacterSet(charactersIn: " @\t\n"))
        return self.context.engine.peers.resolvePeerByName(name: name, referrer: nil)
        |> mapToSignal { result -> Signal<EnginePeer?, NoError> in
            switch result {
            case .progress:
                return .complete()
            case let .result(peer):
                return .single(peer)
            }
        }
        |> take(1)
    }

    private func showProfile(_ controller: ViewController, username: String) {
        let context = self.context
        let signal = self.resolve(username)
        |> mapToSignal { peer -> Signal<Bool, NoError> in
            guard let peer, case .user = peer else {
                return .single(false)
            }
            return context.engine.peers.fetchAndUpdateCachedPeerData(peerId: peer.id)
            |> take(1)
            |> mapToSignal { _ -> Signal<Bool, NoError> in
                return context.engine.payments.cloudGramShowProfile(of: peer.id)
            }
        }
        self.actionDisposable.set((signal |> deliverOnMainQueue).startStrict(next: { [weak self, weak controller] shown in
            guard let self, let controller else {
                return
            }
            self.toast(controller, shown ? "Теперь в настройках и профиле показывается этот пользователь." : "Такой пользователь не найден.")
        }))
    }

    // MARK: Appearance

    private func appearanceController() -> ViewController {
        return self.listController(title: "Оформление", rows: { panel, controller in
            let settings = panel.settings
            var result = CloudGramRows()
            result.nextSection("ЗНАЧКИ")
            result.add("premium", .toggle("Telegram Premium", settings.premiumDemo), toggled: { [weak panel] value in
                panel?.update { $0.premiumDemo = value }
            })
            result.add("check", .toggle("Галочка Telegram", settings.checkDemo), toggled: { [weak panel] value in
                panel?.update { $0.checkDemo = value }
            })
            result.add("status", .toggle("Значок у ника из эмодзи-статуса", settings.badgeFromStatus), toggled: { [weak panel] value in
                panel?.update { $0.badgeFromStatus = value }
            })
            result.add("verification", .disclosure("Верификация", settings.verification), action: { [weak panel, weak controller] in
                guard let panel, let controller else {
                    return
                }
                panel.actionSheet(controller, ["Major", "Hold", "Выключена"].map { value -> (String, Bool, () -> Void) in
                    return (value, value == "Выключена", { [weak panel] in
                        panel?.update { $0.verification = value }
                    })
                })
            })

            result.nextSection("ПРОФИЛЬ")
            result.add("colors", .disclosure("Цвет, фон и эмодзи-статус", ""), action: { [weak panel, weak controller] in
                guard let panel, let controller else {
                    return
                }
                controller.push(UserAppearanceScreen(context: panel.context))
            })
            result.add("level", .disclosure("Уровень рейтинга", settings.level.isEmpty ? "Настоящий" : settings.level), action: { [weak panel, weak controller] in
                guard let panel, let controller else {
                    return
                }
                panel.prompt(controller, title: "Уровень рейтинга", value: settings.level, placeholder: "Пусто — настоящий") { [weak panel, weak controller] value in
                    if value.isEmpty {
                        panel?.update { $0.level = "" }
                    } else if let level = Int32(value), level > 0, level <= 100000 {
                        panel?.update { $0.level = String(level) }
                    } else if let panel, let controller {
                        panel.toast(controller, "Введите уровень числом от 1 до 100000.")
                    }
                }
            })
            result.add("hours", .disclosure("Часы работы", settings.workingHours.isEmpty ? "Нет" : settings.workingHours), action: { [weak panel, weak controller] in
                guard let panel, let controller else {
                    return
                }
                panel.prompt(controller, title: "Часы работы", value: settings.workingHours, placeholder: "09:00-18:00") { [weak panel] value in
                    panel?.update { $0.workingHours = value }
                }
            })
            result.add("address", .disclosure("Адрес", settings.address.isEmpty ? "Нет" : settings.address), action: { [weak panel, weak controller] in
                guard let panel, let controller else {
                    return
                }
                panel.prompt(controller, title: "Адрес профиля", value: settings.address, placeholder: "Город, улица") { [weak panel] value in
                    panel?.update { $0.address = value }
                }
            })
            return result.rows
        })
    }

    // MARK: Phone number

    private func formattedNumber(_ number: String) -> String {
        let digits = number.filter { $0.isNumber }
        if digits.hasPrefix("888") && digits.count > 3 {
            var result = "+888"
            var rest = String(digits.dropFirst(3))
            while !rest.isEmpty {
                result += " " + String(rest.prefix(4))
                rest = String(rest.dropFirst(4))
            }
            return result
        }
        return digits.isEmpty ? "" : "+" + digits
    }

    private func numberController() -> ViewController {
        final class Draft {
            var number = ""
            var price = ""
        }
        let draft = Draft()
        draft.number = self.settings.displayNumber
        draft.price = self.settings.numberPrice

        return self.listController(title: "Номер телефона", rows: { panel, controller in
            let settings = panel.settings
            var result = CloudGramRows()
            result.nextSection()
            result.add("preview", .title(settings.displayNumber.isEmpty ? "Настоящий номер" : settings.displayNumber))
            result.add("previewInfo", .info(settings.numberPrice.isEmpty ? "Номер виден в настройках и профиле." : "Коллекционный номер · куплен за \(settings.numberPrice) TON"))

            result.nextSection("НОМЕР")
            result.add("number", .input(draft.number, "+888 0000 0000"), textUpdated: { value in
                draft.number = value
            })
            result.add("random", .action("Случайный номер +888", false), action: { [weak panel] in
                draft.number = panel?.formattedNumber("888" + String(format: "%08d", Int.random(in: 0 ... 99_999_999))) ?? ""
                panel?.refresh()
            })

            result.nextSection("ЦЕНА, TON")
            result.add("price", .input(draft.price, "Например 500"), textUpdated: { value in
                draft.price = value
            })
            result.add("priceInfo", .info("Цена показывается в карточке номера при нажатии на него."))

            result.nextSection()
            result.add("save", .action("Сохранить", false), action: { [weak panel, weak controller] in
                guard let panel, let controller else {
                    return
                }
                controller.view.endEditing(true)
                let digits = draft.number.filter { $0.isNumber }
                guard digits.count >= 4 && digits.count <= 15 else {
                    panel.toast(controller, "Введите номер из 4–15 цифр, например +888 0123 4567.")
                    return
                }
                let price = panel.normalizedNumber(draft.price)
                if !price.isEmpty {
                    guard let amount = Double(price), amount >= 0.0, amount <= 1.0e9 else {
                        panel.toast(controller, "Введите цену числом, например 500.")
                        return
                    }
                }
                let number = panel.formattedNumber(digits)
                panel.update { settings in
                    settings.displayNumber = number
                    settings.numberPrice = price
                }
                controller.view.addSubview(ConfettiView(frame: controller.view.bounds))
                panel.toast(controller, "Номер \(number) установлен.")
            })
            result.add("remove", .action("Вернуть настоящий номер", true), action: { [weak panel] in
                draft.number = ""
                draft.price = ""
                panel?.update { settings in
                    settings.displayNumber = ""
                    settings.numberPrice = ""
                }
            })
            return result.rows
        })
    }

    // MARK: Usernames

    private func usernamesController() -> ViewController {
        return self.listController(title: "NFT-юзернеймы", rows: { panel, controller in
            var result = CloudGramRows()
            result.nextSection()
            result.add("add", .action("Добавить юзернейм", false), action: { [weak panel, weak controller] in
                guard let panel, let controller else {
                    return
                }
                panel.addUsername(controller)
            })
            let usernames = panel.settings.usernames
            if !usernames.isEmpty {
                result.nextSection("МОИ ЮЗЕРНЕЙМЫ")
                for username in usernames {
                    let name = username.name
                    result.add("username:\(name)", .disclosure("@\(name)", "\(username.price) TON"), action: { [weak panel, weak controller] in
                        guard let panel, let controller else {
                            return
                        }
                        panel.actionSheet(controller, title: "@\(name)", [("Изменить цену", false, { [weak panel, weak controller] in
                            guard let panel, let controller else {
                                return
                            }
                            panel.choosePrice(controller, name: name, current: username.price, apply: { [weak panel] price in
                                panel?.update { settings in
                                    if let index = settings.usernames.firstIndex(where: { $0.name == name }) {
                                        settings.usernames[index].price = price
                                    }
                                }
                            })
                        }), ("Удалить", true, { [weak panel] in
                            panel?.update { $0.usernames.removeAll(where: { $0.name == name }) }
                        })])
                    })
                }
            }
            return result.rows
        })
    }

    private func addUsername(_ controller: ViewController) {
        self.prompt(controller, title: "Новый юзернейм", value: "", placeholder: "username") { [weak self, weak controller] value in
            guard let self, let controller else {
                return
            }
            let name = value.trimmingCharacters(in: CharacterSet(charactersIn: " @"))
            guard name.count >= 4, name.count <= 32, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) else {
                self.toast(controller, "Юзернейм: 4–32 латинских букв, цифр или «_».")
                return
            }
            guard !self.settings.usernames.contains(where: { $0.name.lowercased() == name.lowercased() }) else {
                self.toast(controller, "Такой юзернейм уже добавлен.")
                return
            }
            // The next screen opens after this prompt has finished dismissing.
            Queue.mainQueue().after(0.35, { [weak self, weak controller] in
                guard let self, let controller else {
                    return
                }
                self.choosePrice(controller, name: name, current: "", apply: { [weak self] price in
                    self?.update { $0.usernames.append(CloudGramPanelUsername(name: name, price: price, currency: "TON", date: Int32(Date().timeIntervalSince1970))) }
                })
            })
        }
    }

    /// What fragment.com shows for the username: its sale price, highest or minimum bid, in TON.
    private func fragmentPrice(_ name: String) -> Signal<String?, NoError> {
        return Signal { subscriber in
            guard let url = URL(string: "https://fragment.com/username/\(name.lowercased())") else {
                subscriber.putNext(nil)
                subscriber.putCompletion()
                return EmptyDisposable
            }
            var request = URLRequest(url: url, timeoutInterval: 8.0)
            request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            let task = URLSession.shared.dataTask(with: request, completionHandler: { data, _, _ in
                var price: String?
                // Only the block with the name's own price counts: the rest of the page lists other names.
                if let data, let page = String(data: data, encoding: .utf8), let start = page.range(of: "tm-section-bid-info"), let end = page.range(of: "tm-section-auction-info", range: start.upperBound ..< page.endIndex) {
                    let block = page[start.upperBound ..< end.lowerBound]
                    if let value = block.range(of: "icon-ton\">[0-9][0-9,]*", options: .regularExpression) {
                        price = block[value].components(separatedBy: ">").last?.replacingOccurrences(of: ",", with: "")
                    }
                }
                subscriber.putNext(price)
                subscriber.putCompletion()
            })
            task.resume()
            return ActionDisposable {
                task.cancel()
            }
        }
    }

    private func choosePrice(_ controller: ViewController, name: String, current: String, apply: @escaping (String) -> Void) {
        let loading = OverlayStatusController(theme: self.presentationData.theme, type: .loading(cancelled: nil))
        controller.present(loading, in: .window(.root))
        self.actionDisposable.set((self.fragmentPrice(name)
        |> deliverOnMainQueue).startStrict(next: { [weak self, weak controller, weak loading] price in
            loading?.dismiss()
            guard let self, let controller else {
                return
            }
            var options: [(String, Bool, () -> Void)] = []
            if let price {
                options.append(("Цена с Fragment — \(price) TON", false, {
                    apply(price)
                }))
            }
            options.append(("Своя цена…", false, { [weak self, weak controller] in
                guard let self, let controller else {
                    return
                }
                self.prompt(controller, title: "Цена @\(name) в TON", value: current.isEmpty ? (price ?? "") : current, placeholder: "25") { [weak self, weak controller] value in
                    guard let self, let controller else {
                        return
                    }
                    let normalized = self.normalizedNumber(value)
                    guard let amount = Double(normalized), amount >= 0.0, amount <= 1.0e9 else {
                        self.toast(controller, "Введите цену числом, например 25.")
                        return
                    }
                    apply(normalized)
                }
            }))
            self.actionSheet(controller, title: price == nil ? "На Fragment нет цены для @\(name)." : "Цена @\(name)", options)
        }))
    }

    // MARK: Balances and card

    private func editBalance(_ controller: ViewController, ton: Bool) {
        let current = ton ? self.settings.gram : self.settings.stars
        self.prompt(controller, title: ton ? "Баланс GRAM" : "Баланс звёзд", value: current, placeholder: "Пусто — настоящий") { [weak self, weak controller] value in
            guard let self else {
                return
            }
            let normalized = self.normalizedNumber(value)
            var result: String?
            if normalized.isEmpty {
                result = ""
            } else if ton {
                if let amount = Double(normalized), amount >= 0.0, amount < 9.0e9 {
                    result = normalized
                }
            } else if let amount = Int64(normalized), amount >= 0, amount <= 1_000_000_000_000 {
                result = String(amount)
            }
            if let result {
                self.update { settings in
                    if ton {
                        settings.gram = result
                    } else {
                        settings.stars = result
                    }
                }
            } else if let controller {
                self.toast(controller, ton ? "Введите неотрицательное число, например 12.5." : "Введите целое неотрицательное число.")
            }
        }
    }

    private func cardController() -> ViewController {
        final class Selection {
            var stickers: [String] = []
            var background: String?
        }
        let selection = Selection()
        let current = CloudGramStore.shared.profile(peerId: self.accountId)
        for gift in current?.cardStickers ?? [] {
            if case let .unique(uniqueGift) = gift {
                selection.stickers.append(uniqueGift.slug)
            }
        }
        if case let .unique(uniqueGift) = current?.cardBackground {
            selection.background = uniqueGift.slug
        }

        return self.listController(title: "Карточка GRAM", rows: { panel, controller in
            let gifts = panel.context.engine.payments.cloudGramCollectibles()
            let apply: () -> Void = { [weak panel] in
                guard let panel else {
                    return
                }
                let stickers = selection.stickers.compactMap { slug in gifts.first(where: { $0.slug == slug }) }
                let background = gifts.first(where: { $0.slug == selection.background })
                let _ = panel.context.engine.payments.cloudGramDecorateCard(stickers: stickers, background: background).startStandalone()
                panel.refresh()
            }
            func name(_ gift: StarGift.UniqueGift) -> String {
                return "\(gift.title) #\(gift.number)"
            }

            var result = CloudGramRows()
            result.nextSection("БАЛАНС НА КАРТОЧКЕ")
            let gram = panel.settings.gram
            result.add("balance", .disclosure("GRAM", gram.isEmpty ? "Не задан" : gram), action: { [weak panel, weak controller] in
                guard let panel, let controller else {
                    return
                }
                panel.editBalance(controller, ton: true)
            })

            if gifts.isEmpty {
                result.nextSection()
                result.add("empty", .info("Чтобы украсить карточку, сначала добавьте NFT: «Создать свой NFT» или «Добавить NFT по ссылке»."))
                return result.rows
            }

            result.nextSection("ФОН")
            let backgroundGift = gifts.first(where: { $0.slug == selection.background })
            result.add("background", .disclosure("Фон карточки", backgroundGift.map(name) ?? "Обычный"), action: { [weak panel, weak controller] in
                guard let panel, let controller else {
                    return
                }
                var options: [(String, Bool, () -> Void)] = gifts.prefix(12).map { gift -> (String, Bool, () -> Void) in
                    return (name(gift), false, {
                        selection.background = gift.slug
                        apply()
                    })
                }
                options.append(("Обычный фон", true, {
                    selection.background = nil
                    apply()
                }))
                panel.actionSheet(controller, title: "Карточка получит цвета фона подарка", options)
            })

            result.nextSection("НАКЛЕЙКИ (ДО ТРЁХ)")
            for gift in gifts.prefix(50) {
                let slug = gift.slug
                result.add("sticker:\(slug)", .toggle(name(gift), selection.stickers.contains(slug)), toggled: { [weak panel, weak controller] value in
                    selection.stickers.removeAll(where: { $0 == slug })
                    if value {
                        if selection.stickers.count >= 3 {
                            if let panel, let controller {
                                panel.toast(controller, "На карточке помещается не больше трёх наклеек.")
                                panel.refresh()
                            }
                            return
                        }
                        selection.stickers.append(slug)
                    }
                    apply()
                })
            }
            result.add("cardInfo", .info("Карточка видна в вашем профиле."))
            return result.rows
        })
    }

    // MARK: Gifts

    private func addByLink(_ controller: ViewController) {
        self.prompt(controller, title: "Ссылка на NFT", value: "", placeholder: "t.me/nft/PlushPepe-1") { [weak self, weak controller] value in
            guard let self, let controller else {
                return
            }
            var slug = value
            if let range = slug.range(of: "nft/") {
                slug = String(slug[range.upperBound...])
            }
            slug = String(slug.prefix(while: { $0 != "?" && $0 != "/" }))
            guard !slug.isEmpty else {
                self.toast(controller, "Вставьте ссылку вида t.me/nft/PlushPepe-1.")
                return
            }
            self.actionDisposable.set((self.context.engine.payments.cloudGramAddGiftBySlug(slug: slug)
            |> deliverOnMainQueue).startStrict(next: { [weak self, weak controller] added in
                if let self, let controller {
                    self.toast(controller, added ? "Подарок добавлен в профиль." : "Не удалось найти такой NFT.")
                }
            }))
        }
    }

    // When to send, then whom to, then Telegram's own gift screens.
    private func send(_ controller: ViewController, nft: Bool) {
        CloudGramGiftSchedule.setPendingDate(accountId: self.accountId, timestamp: nil)
        self.actionSheet(controller, title: "Когда отправить?", [
            ("Отправить сейчас", false, { [weak self, weak controller] in
                guard let self, let controller else {
                    return
                }
                self.chooseRecipient(controller, nft: nft)
            }),
            ("Выбрать дату и время", false, { [weak self, weak controller] in
                guard let self, let controller else {
                    return
                }
                let picker = ChatScheduleTimeController(context: self.context, mode: .reminders, style: .default, completion: { [weak self, weak controller] time in
                    guard let self, let controller else {
                        return
                    }
                    if time > Int32(Date().timeIntervalSince1970) {
                        CloudGramGiftSchedule.setPendingDate(accountId: self.accountId, timestamp: time)
                    }
                    self.chooseRecipient(controller, nft: nft)
                })
                controller.present(picker, in: .window(.root))
            })
        ])
    }

    private func chooseRecipient(_ controller: ViewController, nft: Bool) {
        self.actionSheet(controller, title: "Кому отправить?", [
            ("Себе", false, { [weak self, weak controller] in
                guard let self, let controller else {
                    return
                }
                self.openGifts(controller, peerId: self.context.account.peerId, nft: nft)
            }),
            ("Выбрать из чатов", false, { [weak self, weak controller] in
                guard let self, let controller else {
                    return
                }
                let selection = self.context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: self.context, filter: [.onlyPrivateChats, .excludeSecretChats], title: "Получатель"))
                selection.peerSelected = { [weak self, weak controller, weak selection] peer, _ in
                    selection?.dismiss()
                    if let self, let controller {
                        self.openGifts(controller, peerId: peer.id, nft: nft)
                    }
                }
                controller.push(selection)
            }),
            ("Ввести юзернейм…", false, { [weak self, weak controller] in
                guard let self, let controller else {
                    return
                }
                self.prompt(controller, title: "Юзернейм получателя", value: "", placeholder: "@username") { [weak self, weak controller] value in
                    guard let self else {
                        return
                    }
                    self.actionDisposable.set((self.resolve(value) |> deliverOnMainQueue).startStrict(next: { [weak self, weak controller] peer in
                        guard let self, let controller else {
                            return
                        }
                        if let peer {
                            self.openGifts(controller, peerId: peer.id, nft: nft)
                        } else {
                            self.toast(controller, "Пользователь не найден.")
                        }
                    }))
                }
            })
        ])
    }

    private func openGifts(_ controller: ViewController, peerId: EnginePeer.Id, nft: Bool) {
        let market: () -> Void = { [weak self, weak controller] in
            guard let self, let controller else {
                return
            }
            if nft {
                controller.push(self.context.sharedContext.makeGiftCollectiblesController(context: self.context, peerId: peerId))
            } else {
                let giftOptions = self.context.sharedContext.makeGiftOptionsController(context: self.context, peerId: peerId, premiumOptions: [], hasBirthday: false, completion: nil)
                (giftOptions as? GiftOptionsScreen)?.cloudGramRegularOnly = true
                controller.push(giftOptions)
            }
        }
        // A gift sent from the panel must never spend real Stars, so the sandbox has to be on.
        self.update { _ in }
        let own = self.context.engine.payments.cloudGramCollectibles()
        guard nft, !own.isEmpty else {
            market()
            return
        }
        var options: [(String, Bool, () -> Void)] = [("Выбрать на маркете", false, market)]
        for gift in own.suffix(10).reversed() {
            options.append(("\(gift.title) #\(gift.number)", false, { [weak self, weak controller] in
                guard let self, let controller else {
                    return
                }
                let _ = self.context.engine.payments.cloudGramSendGift(peerId: peerId, gift: .unique(gift), text: "", entities: [], hideName: false).startStandalone()
                controller.view.addSubview(ConfettiView(frame: controller.view.bounds))
                self.toast(controller, "Подарок отправлен.")
            }))
        }
        self.actionSheet(controller, title: "Какой NFT отправить?", options)
    }

    // MARK: Custom gift: collection, model, backdrop, symbol

    private func createGift(_ controller: ViewController) {
        self.toast(controller, "Загружаю коллекции…")
        let _ = self.context.engine.payments.keepStarGiftsUpdated().startStandalone()
        self.actionDisposable.set((self.context.engine.payments.cachedStarGifts()
        |> filter { $0?.isEmpty == false }
        |> take(1)
        |> deliverOnMainQueue).startStrict(next: { [weak self, weak controller] gifts in
            guard let self, let controller else {
                return
            }
            var collections: [StarGift.Gift] = []
            for gift in gifts ?? [] {
                if case let .generic(value) = gift, value.availability != nil || value.upgradeStars != nil {
                    collections.append(value)
                }
            }
            let items = collections.map { gift -> CloudGramGridItem in
                return CloudGramGridItem(subject: .preview(attributes: [.model(name: gift.title ?? "", file: gift.file, rarity: .permille(0), crafted: false)], rarity: nil), caption: gift.title ?? "Подарок")
            }
            controller.push(CloudGramGridController(context: self.context, title: "Подарок", items: items, selected: { [weak self] grid, index in
                self?.chooseModel(grid, gift: collections[index])
            }))
        }))
    }

    private func chooseModel(_ grid: ViewController, gift: StarGift.Gift) {
        self.actionDisposable.set((self.context.engine.payments.getStarGiftUpgradeAttributes(giftId: gift.id)
        |> take(1)
        |> deliverOnMainQueue).startStrict(next: { [weak self, weak grid] attributes in
            guard let self, let grid else {
                return
            }
            var models: [StarGift.UniqueGift.Attribute] = []
            var backdrops: [StarGift.UniqueGift.Attribute] = []
            var patterns: [StarGift.UniqueGift.Attribute] = []
            var modelNames: [String] = []
            var backdropNames: [String] = []
            var patternNames: [String] = []
            for attribute in attributes ?? [] {
                switch attribute {
                case let .model(name, _, _, _):
                    models.append(attribute)
                    modelNames.append(name)
                case let .backdrop(name, _, _, _, _, _, _):
                    backdrops.append(attribute)
                    backdropNames.append(name)
                case let .pattern(name, _, _):
                    patterns.append(attribute)
                    patternNames.append(name)
                default:
                    break
                }
            }
            guard !models.isEmpty, !backdrops.isEmpty, !patterns.isEmpty else {
                self.toast(grid, "У этого подарка нет коллекционных моделей.")
                return
            }
            let items = models.enumerated().map { index, model in
                return CloudGramGridItem(subject: .preview(attributes: [model, backdrops[0], patterns[0]], rarity: nil), caption: modelNames[index])
            }
            grid.push(CloudGramGridController(context: self.context, title: "Модель", items: items, selected: { [weak self] modelGrid, modelIndex in
                guard let self else {
                    return
                }
                let model = models[modelIndex]
                let items = backdrops.enumerated().map { index, backdrop in
                    return CloudGramGridItem(subject: .preview(attributes: [model, backdrop, patterns[0]], rarity: nil), caption: backdropNames[index])
                }
                modelGrid.push(CloudGramGridController(context: self.context, title: "Фон", items: items, selected: { [weak self] backdropGrid, backdropIndex in
                    guard let self else {
                        return
                    }
                    let backdrop = backdrops[backdropIndex]
                    let items = patterns.enumerated().map { index, pattern in
                        return CloudGramGridItem(subject: .preview(attributes: [model, backdrop, pattern], rarity: nil), caption: patternNames[index])
                    }
                    backdropGrid.push(CloudGramGridController(context: self.context, title: "Узор", items: items, selected: { [weak self] patternGrid, patternIndex in
                        self?.confirmGift(patternGrid, gift: gift, attributes: [model, patterns[patternIndex], backdrop])
                    }))
                }))
            }))
        }))
    }

    private func confirmGift(_ grid: ViewController, gift: StarGift.Gift, attributes: [StarGift.UniqueGift.Attribute]) {
        let preview = self.context.engine.payments.cloudGramPreviewGift(gift, attributes: attributes)
        let item = CloudGramGridItem(subject: .preview(attributes: attributes, rarity: nil), caption: "\(preview.title) #\(preview.number)")
        grid.push(CloudGramGridController(context: self.context, title: "Ваш подарок", items: [item], selected: { _, _ in }, buttonTitle: "Получить подарок", buttonAction: { [self] confirm in
            self.update { _ in }
            let _ = self.context.engine.payments.cloudGramAddCustomGift(preview).startStandalone()
            guard let navigationController = confirm.navigationController as? NavigationController else {
                return
            }
            // Back to the panel, past the four steps.
            let controllers = navigationController.viewControllers.filter { !($0 is CloudGramGridController) }
            navigationController.setViewControllers(controllers, animated: true)
            navigationController.view.addSubview(ConfettiView(frame: navigationController.view.bounds))
            if let last = controllers.last as? ViewController {
                Queue.mainQueue().after(0.5, {
                    self.toast(last, "\(preview.title) #\(preview.number) теперь в вашем профиле.")
                })
            }
        }))
    }
}

// MARK: - Gift grid

private struct CloudGramGridItem {
    let subject: GiftItemComponent.Subject
    let caption: String
}

private final class CloudGramGridTile: UIControl {
    let gift = ComponentView<Empty>()
    let label = UILabel()

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.25, delay: 0.0, options: [.allowUserInteraction, .beginFromCurrentState], animations: {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.95, y: 0.95) : .identity
            })
        }
    }
}

/// A grid of Telegram's own gift cells. Only the visible ones exist: collections have hundreds of variants.
private final class CloudGramGridController: ViewController, UIScrollViewDelegate {
    private let context: AccountContext
    private let items: [CloudGramGridItem]
    private let selected: (ViewController, Int) -> Void
    private let buttonAction: ((ViewController) -> Void)?
    private let presentationData: PresentationData
    private let scrollView = UIScrollView()
    private var button: SolidRoundedButtonNode?
    private var tiles: [Int: CloudGramGridTile] = [:]
    private var layout: ContainerViewLayout?

    init(context: AccountContext, title: String, items: [CloudGramGridItem], selected: @escaping (ViewController, Int) -> Void, buttonTitle: String? = nil, buttonAction: ((ViewController) -> Void)? = nil) {
        self.context = context
        self.items = items
        self.selected = selected
        self.buttonAction = buttonAction
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        super.init(navigationBarPresentationData: NavigationBarPresentationData(theme: NavigationBarTheme(rootControllerTheme: self.presentationData.theme), strings: NavigationBarStrings(presentationStrings: self.presentationData.strings)))
        self.title = title
        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        if let buttonTitle {
            let button = SolidRoundedButtonNode(title: buttonTitle, theme: SolidRoundedButtonTheme(theme: self.presentationData.theme), height: 52.0, cornerRadius: 26.0)
            button.pressed = { [weak self] in
                if let self {
                    self.buttonAction?(self)
                }
            }
            self.button = button
        }
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        self.displayNodeDidLoad()
        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.scrollView.alwaysBounceVertical = true
        self.scrollView.delegate = self
        self.displayNode.view.addSubview(self.scrollView)
        if let button = self.button {
            self.displayNode.addSubnode(button)
        }
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.layout = layout
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        var bottom = layout.intrinsicInsets.bottom
        if let button = self.button {
            let width = layout.size.width - 32.0 - layout.safeInsets.left - layout.safeInsets.right
            let height = button.updateLayout(width: width, transition: transition)
            transition.updateFrame(node: button, frame: CGRect(x: layout.safeInsets.left + 16.0, y: layout.size.height - bottom - height - 16.0, width: width, height: height))
            bottom += height + 32.0
        }
        self.scrollView.frame = CGRect(origin: CGPoint(), size: layout.size)
        self.scrollView.contentInset = UIEdgeInsets(top: top, left: 0.0, bottom: bottom, right: 0.0)
        self.scrollView.verticalScrollIndicatorInsets = self.scrollView.contentInset
        if self.tiles.isEmpty {
            self.scrollView.contentOffset = CGPoint(x: 0.0, y: -top)
        }
        self.updateTiles()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        self.updateTiles()
    }

    private func updateTiles() {
        guard let layout = self.layout else {
            return
        }
        let columns = self.items.count == 1 ? 1 : 3
        let spacing: CGFloat = 10.0
        let side = layout.safeInsets.left + 16.0
        let contentWidth = layout.size.width - side - layout.safeInsets.right - 16.0
        let width = self.items.count == 1 ? min(240.0, contentWidth) : floor((contentWidth - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        let height = width + 24.0
        let originX = self.items.count == 1 ? floor((layout.size.width - width) / 2.0) : side
        let rows = (self.items.count + columns - 1) / columns
        self.scrollView.contentSize = CGSize(width: layout.size.width, height: 16.0 + CGFloat(rows) * (height + spacing))

        let visible = CGRect(origin: self.scrollView.contentOffset, size: layout.size).insetBy(dx: 0.0, dy: -height)
        var visibleIndices = Set<Int>()
        for index in 0 ..< self.items.count {
            let frame = CGRect(x: originX + CGFloat(index % columns) * (width + spacing), y: 16.0 + CGFloat(index / columns) * (height + spacing), width: width, height: height)
            if !frame.intersects(visible) {
                continue
            }
            visibleIndices.insert(index)
            let tile: CloudGramGridTile
            if let current = self.tiles[index] {
                tile = current
            } else {
                tile = CloudGramGridTile()
                tile.tag = index
                tile.addTarget(self, action: #selector(self.tileTapped(_:)), for: .touchUpInside)
                self.tiles[index] = tile
                self.scrollView.addSubview(tile)
                tile.alpha = 0.0
                UIView.animate(withDuration: 0.25, animations: {
                    tile.alpha = 1.0
                })
            }
            tile.bounds = CGRect(origin: CGPoint(), size: frame.size)
            tile.center = CGPoint(x: frame.midX, y: frame.midY)

            let item = self.items[index]
            let _ = tile.gift.update(
                transition: .immediate,
                component: AnyComponent(GiftItemComponent(context: self.context, style: .glass, theme: self.presentationData.theme, strings: self.presentationData.strings, subject: item.subject, mode: .grid)),
                environment: {},
                containerSize: CGSize(width: width, height: width)
            )
            if let giftView = tile.gift.view {
                if giftView.superview == nil {
                    giftView.isUserInteractionEnabled = false
                    tile.addSubview(giftView)
                }
                giftView.frame = CGRect(origin: CGPoint(), size: CGSize(width: width, height: width))
            }
            if tile.label.superview == nil {
                tile.label.textAlignment = .center
                tile.label.font = Font.medium(13.0)
                tile.addSubview(tile.label)
            }
            tile.label.textColor = self.presentationData.theme.list.itemPrimaryTextColor
            tile.label.text = item.caption
            tile.label.frame = CGRect(x: 0.0, y: width + 4.0, width: width, height: 18.0)
        }
        for (index, tile) in self.tiles where !visibleIndices.contains(index) {
            tile.removeFromSuperview()
            self.tiles.removeValue(forKey: index)
        }
    }

    @objc private func tileTapped(_ sender: CloudGramGridTile) {
        if self.buttonAction == nil {
            self.selected(self, sender.tag)
        }
    }
}

/// The panel opened by triple-tapping the Chats tab.
public func cloudGramPanelController(context: AccountContext) -> ViewController {
    return CloudGramPanel(context: context).mainController()
}
