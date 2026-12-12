import Foundation
import UIKit
import Display
import AsyncDisplayKit
import TelegramBaseController
import AccountContext
import TelegramCore
import SwiftSignalKit
import ChatScheduleTimeController
import TelegramPresentationData
import PeerNameColorScreen

private struct CloudGramPanelUsername: Codable {
    var name: String
    var price: String
    var currency: String
    var date: Int32?
}

private struct CloudGramPanelAsset: Codable {
    var name: String
    var quantity: String
    var currency: String
    var displayedValue: String
}

/// The panel's values. An empty string means "keep the real Telegram value".
private struct CloudGramPanelSettings: Codable {
    var premiumDemo = false
    var checkDemo = false
    var badgeFromStatus = false
    var sendDate = "Сейчас"
    var verification = "Выключена"
    var level = ""
    var displayNumber = ""
    var stars = ""
    var gram = ""
    var usernames: [CloudGramPanelUsername] = []
    var demoAssets: [CloudGramPanelAsset] = []
    var demoOperations: [String] = []
    var workingHours = ""
    var address = ""

    // The key older builds used, so that existing settings carry over.
    static let legacyKey = "DogGram.VisualSettings.v1"

    init() {
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func string(_ key: CodingKeys, unset: [String] = []) -> String {
            let value = (try? container.decodeIfPresent(String.self, forKey: key)) ?? nil
            guard let value, !unset.contains(value) else {
                return ""
            }
            return value
        }
        self.sendDate = (try? container.decodeIfPresent(String.self, forKey: .sendDate)) ?? "Сейчас"
        self.premiumDemo = (try? container.decodeIfPresent(Bool.self, forKey: .premiumDemo)) ?? false
        self.checkDemo = (try? container.decodeIfPresent(Bool.self, forKey: .checkDemo)) ?? false
        self.badgeFromStatus = (try? container.decodeIfPresent(Bool.self, forKey: .badgeFromStatus)) ?? false
        self.verification = (try? container.decodeIfPresent(String.self, forKey: .verification)) ?? "Выключена"
        // These were the placeholder values of older builds, not something the user typed.
        self.level = string(.level, unset: ["Обычный"])
        self.displayNumber = string(.displayNumber, unset: ["+888"])
        self.stars = string(.stars, unset: ["33408112"])
        self.gram = string(.gram, unset: ["381.82"])
        self.usernames = (try? container.decodeIfPresent([CloudGramPanelUsername].self, forKey: .usernames)) ?? []
        self.demoAssets = (try? container.decodeIfPresent([CloudGramPanelAsset].self, forKey: .demoAssets)) ?? []
        self.demoOperations = (try? container.decodeIfPresent([String].self, forKey: .demoOperations)) ?? []
        self.workingHours = string(.workingHours, unset: ["Не заданы"])
        self.address = string(.address, unset: ["Не задан"])
    }

    static func load(accountId: Int64) -> CloudGramPanelSettings {
        let accountKey = "\(legacyKey).\(accountId)"
        if let data = UserDefaults.standard.data(forKey: accountKey),
           let value = try? JSONDecoder().decode(CloudGramPanelSettings.self, from: data) {
            return value
        }

        if let data = UserDefaults.standard.data(forKey: legacyKey),
           let value = try? JSONDecoder().decode(CloudGramPanelSettings.self, from: data) {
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

private final class CloudGramControlView: UIView {
    var onAction: ((String) -> Void)?
    var onInputRequested: ((String, String, @escaping (String) -> Void) -> Void)?
    var onDualInputRequested: ((String, (String, String), (String, String), @escaping (String, String) -> Void) -> Void)?
    var onOptionsRequested: ((String, [(title: String, destructive: Bool)], @escaping (String) -> Void) -> Void)?
    var onNotice: ((String) -> Void)?
    var onOpenAppearance: (() -> Void)?
    var onAddGiftLink: ((String) -> Void)?
    var onConfirmationRequested: ((String, String, @escaping (Bool) -> Void) -> Void)?
    var onPageChanged: ((String) -> Void)?
    // Opens Telegram's own gift/NFT sending flow for `recipient` (username). nftOnly opens
    // the collectibles (NFT) picker directly; otherwise the full gift picker.
    var onOpenGiftFlow: ((_ recipient: String, _ nftOnly: Bool) -> Void)?
    var onOpenWallet: ((_ ton: Bool) -> Void)?
    var onOpenSendDate: (() -> Void)?

    func applySendDate(_ display: String) {
        self.settings.sendDate = display
        self.saveSettings()
        self.render()
    }
    private let accountId: Int64
    private var settings: CloudGramPanelSettings
    private var page = "control"
    private let stack = UIStackView()
    private let scrollView = UIScrollView()

    var pageTitle: String {
        switch self.page {
        case "profile": return "Профиль"
        case "balances": return "Балансы"
        case "operations": return "Операции · Demo"
        case "gifts": return "Подарки"
        case "nft": return "NFT-юзернеймы"
        default: return "CloudGram"
        }
    }

    private let theme: PresentationTheme

    init(accountId: Int64, theme: PresentationTheme) {
        self.accountId = accountId
        self.theme = theme
        self.settings = CloudGramPanelSettings.load(accountId: accountId)
        super.init(frame: .zero)
        self.backgroundColor = theme.list.blocksBackgroundColor
        self.scrollView.alwaysBounceVertical = true
        self.addSubview(self.scrollView)
        self.stack.axis = .vertical
        self.stack.spacing = 12
        self.scrollView.addSubview(self.stack)
        self.scrollView.translatesAutoresizingMaskIntoConstraints = false
        self.stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            self.scrollView.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            self.scrollView.trailingAnchor.constraint(equalTo: self.trailingAnchor),
            self.scrollView.topAnchor.constraint(equalTo: self.topAnchor),
            self.scrollView.bottomAnchor.constraint(equalTo: self.bottomAnchor),
            self.stack.leadingAnchor.constraint(equalTo: self.scrollView.leadingAnchor, constant: 12),
            self.stack.trailingAnchor.constraint(equalTo: self.scrollView.trailingAnchor, constant: -12),
            self.stack.topAnchor.constraint(equalTo: self.scrollView.topAnchor, constant: 12),
            self.stack.bottomAnchor.constraint(equalTo: self.scrollView.bottomAnchor, constant: -28),
            self.stack.widthAnchor.constraint(equalTo: self.scrollView.widthAnchor, constant: -24)
        ])
        self.render()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // Only an actual change is saved: merely opening a page must not turn the sandbox on.
    private func update(_ change: (inout CloudGramPanelSettings) -> Void) {
        change(&self.settings)
        self.saveSettings()
        self.render()
    }

    private func requestRecipient(title: String, nftOnly: Bool) {
        self.onInputRequested?(title, "") { [weak self] recipient in
            // Gifts sent from the panel must never spend real Stars, so the sandbox is on from here.
            self?.saveSettings()
            self?.onOpenGiftFlow?(recipient.trimmingCharacters(in: .whitespacesAndNewlines), nftOnly)
        }
    }

    private func normalizedNumber(_ value: String) -> String {
        return value.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")
    }

    private func requestBalance(title: String, current: String, integer: Bool, apply: @escaping (String) -> Void) {
        self.onInputRequested?(title, current) { [weak self] value in
            guard let self else {
                return
            }
            let normalized = self.normalizedNumber(value)
            if normalized.isEmpty {
                apply("")
            } else if integer, let amount = Int64(normalized), amount >= 0, amount <= 1_000_000_000_000 {
                apply(String(amount))
            } else if !integer, let amount = Double(normalized), amount >= 0.0, amount < 9.0e9 {
                apply(normalized)
            } else {
                self.onNotice?(integer ? "Введите целое неотрицательное число." : "Введите неотрицательное число, например 12.5.")
            }
        }
    }

    func perform(_ action: String) {
        if action.hasPrefix("username:") {
            let name = String(action.dropFirst("username:".count))
            self.onOptionsRequested?("@\(name)", [("Удалить", true)]) { [weak self] _ in
                self?.update { $0.usernames.removeAll(where: { $0.name == name }) }
            }
            return
        }
        if action.hasPrefix("asset:") {
            guard let index = Int(action.dropFirst("asset:".count)), index < self.settings.demoAssets.count else {
                return
            }
            self.onOptionsRequested?(self.settings.demoAssets[index].name, [("Удалить", true)]) { [weak self] _ in
                self?.update { settings in
                    if index < settings.demoAssets.count {
                        settings.demoAssets.remove(at: index)
                    }
                }
            }
            return
        }

        switch action {
        case "profile", "profilePicker":
            self.page = "profile"
        case "balances":
            self.page = "balances"
        case "gifts":
            self.page = "gifts"
        case "nft":
            self.page = "nft"
        case "operations":
            self.page = "operations"
        case "back":
            self.page = "control"
        case "premium":
            self.update { $0.premiumDemo.toggle() }
            return
        case "check":
            self.update { $0.checkDemo.toggle() }
            return
        case "badgeFromStatus":
            self.update { $0.badgeFromStatus.toggle() }
            return
        case "access":
            self.onNotice?("Доступ к CloudGram открыт на этом устройстве.")
        case "verification":
            self.onOptionsRequested?("Верификация", [("Major", false), ("Hold", false), ("Выключить", true)]) { [weak self] value in
                self?.update { $0.verification = value == "Выключить" ? "Выключена" : value }
            }
        case "level":
            self.onInputRequested?("Уровень рейтинга (пусто — настоящий)", self.settings.level) { [weak self] value in
                guard let self else {
                    return
                }
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty {
                    self.update { $0.level = "" }
                } else if let level = Int32(trimmed), level > 0, level <= 100000 {
                    self.update { $0.level = String(level) }
                } else {
                    self.onNotice?("Введите уровень числом от 1 до 100000.")
                }
            }
        case "number":
            self.onInputRequested?("Номер профиля (пусто — настоящий)", self.settings.displayNumber) { [weak self] value in
                guard let self else {
                    return
                }
                let digits = value.filter { $0.isNumber }
                if value.trimmingCharacters(in: .whitespaces).isEmpty {
                    self.update { $0.displayNumber = "" }
                } else if digits.count >= 4 && digits.count <= 15 {
                    self.update { $0.displayNumber = "+" + digits }
                } else {
                    self.onNotice?("Введите номер из 4–15 цифр, например +888 0123 4567.")
                }
            }
        case "stars":
            self.requestBalance(title: "Баланс звёзд (пусто — настоящий)", current: self.settings.stars, integer: true) { [weak self] value in
                self?.update { $0.stars = value }
            }
        case "gram":
            self.requestBalance(title: "Баланс GRAM (пусто — настоящий)", current: self.settings.gram, integer: false) { [weak self] value in
                self?.update { $0.gram = value }
            }
        case "addStarsOperation":
            self.onInputRequested?("Изменить баланс Stars (+/-)", "+1") { [weak self] value in
                guard let self else {
                    return
                }
                guard let amount = Int64(self.normalizedNumber(value)), amount != 0 else {
                    self.onNotice?("Введите целое число, например +10 или -3.")
                    return
                }
                let balance = Int64(self.settings.stars) ?? 0
                let (updatedBalance, overflow) = balance.addingReportingOverflow(amount)
                guard !overflow, updatedBalance >= 0, updatedBalance <= 1_000_000_000_000 else {
                    self.onNotice?("Баланс Stars не может быть отрицательным или превышать лимит.")
                    return
                }
                self.update { settings in
                    settings.stars = String(updatedBalance)
                    settings.demoOperations.append("Stars · \(amount > 0 ? "+" : "")\(amount)")
                }
            }
        case "addGramOperation":
            self.onInputRequested?("Изменить баланс GRAM (+/-)", "+1") { [weak self] value in
                guard let self else {
                    return
                }
                guard let amount = Decimal(string: self.normalizedNumber(value), locale: Locale(identifier: "en_US_POSIX")), amount != 0 else {
                    self.onNotice?("Введите число, например +1.5 или -0.25.")
                    return
                }
                let currentBalance = Decimal(string: self.settings.gram, locale: Locale(identifier: "en_US_POSIX")) ?? 0
                let updatedBalance = currentBalance + amount
                guard updatedBalance >= 0, updatedBalance < 9_000_000_000 else {
                    self.onNotice?("Баланс GRAM не может быть отрицательным или превышать лимит.")
                    return
                }
                self.update { settings in
                    settings.gram = NSDecimalNumber(decimal: updatedBalance).stringValue
                    settings.demoOperations.append("GRAM · \(amount > 0 ? "+" : "")\(NSDecimalNumber(decimal: amount).stringValue)")
                }
            }
        case "gramCard":
            self.onOpenWallet?(true)
        case "addUsername":
            self.onDualInputRequested?("NFT-юзернейм", ("Имя", ""), ("Цена TON", "25")) { [weak self] name, price in
                guard let self else {
                    return
                }
                let trimmedName = name.trimmingCharacters(in: CharacterSet(charactersIn: " @\t\n"))
                let isValid = trimmedName.count >= 4 && trimmedName.count <= 32 && trimmedName.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
                guard isValid else {
                    self.onNotice?("Юзернейм: 4–32 латинских букв, цифр или «_».")
                    return
                }
                guard !self.settings.usernames.contains(where: { $0.name.lowercased() == trimmedName.lowercased() }) else {
                    self.onNotice?("Такой юзернейм уже добавлен.")
                    return
                }
                let priceValue = self.normalizedNumber(price)
                guard let amount = Double(priceValue), amount >= 0.0, amount <= 1.0e9 else {
                    self.onNotice?("Введите цену числом, например 25.")
                    return
                }
                self.update { $0.usernames.append(CloudGramPanelUsername(name: trimmedName, price: priceValue, currency: "TON", date: Int32(Date().timeIntervalSince1970))) }
            }
        case "workingHours":
            self.onInputRequested?("Часы работы, например 09:00-18:00", self.settings.workingHours) { [weak self] value in
                self?.update { $0.workingHours = value.trimmingCharacters(in: .whitespaces) }
            }
        case "address":
            self.onInputRequested?("Адрес профиля", self.settings.address) { [weak self] value in
                self?.update { $0.address = value.trimmingCharacters(in: .whitespacesAndNewlines) }
            }
        case "appearance":
            self.onOpenAppearance?()
        case "addAsset":
            self.onInputRequested?("Название актива", "My asset") { [weak self] name in
                guard let self, !name.isEmpty else {
                    return
                }
                self.onInputRequested?("Количество", "1") { [weak self] quantity in
                    self?.onInputRequested?("Валюта", "CLOUD") { [weak self] currency in
                        self?.onInputRequested?("Отображаемая стоимость", "0") { [weak self] displayedValue in
                            self?.update { $0.demoAssets.append(CloudGramPanelAsset(name: name, quantity: quantity, currency: currency, displayedValue: displayedValue)) }
                        }
                    }
                }
            }
        case "addGiftLink":
            self.onInputRequested?("Ссылка на NFT (t.me/nft/...)", "") { [weak self] value in
                var slug = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if let range = slug.range(of: "nft/") {
                    slug = String(slug[range.upperBound...])
                }
                slug = String(slug.prefix(while: { $0 != "?" && $0 != "/" }))
                if slug.isEmpty {
                    self?.onNotice?("Вставьте ссылку вида t.me/nft/PlushPepe-1.")
                } else {
                    self?.onAddGiftLink?(slug)
                }
            }
        case "addGift":
            self.requestRecipient(title: "Получатель подарка (пусто — себе)", nftOnly: false)
        case "addNFTGift":
            self.requestRecipient(title: "Получатель NFT (пусто — себе)", nftOnly: true)
        case "sendDate":
            self.onOpenSendDate?()
        case "reset":
            self.onConfirmationRequested?("Очистить всё?", "Всё оформление и подарки CloudGram этого аккаунта будут удалены.") { [weak self] confirmed in
                guard let self, confirmed else {
                    return
                }
                CloudGramStore.shared.reset(accountId: self.accountId)
                self.settings = CloudGramPanelSettings()
                NotificationCenter.default.post(name: cloudGramSettingsDidChangeNotification, object: nil)
                self.render()
            }
        default:
            break
        }
        self.render()
    }

    private func render() {
        self.onPageChanged?(self.pageTitle)
        self.stack.arrangedSubviews.forEach { view in
            self.stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        func real(_ value: String) -> String {
            return value.isEmpty ? "Настоящий" : value
        }
        switch self.page {
        case "profile":
            self.section([("Назад", "", "back")])
            self.section([("Telegram Premium", "", "premium"), ("Галочка Telegram", "", "check"), ("Значок у ника из эмодзи-статуса", "", "badgeFromStatus"), ("Верификация", self.settings.verification, "verification")])
            self.section([("NFT-юзернеймы", "\(self.settings.usernames.count)", "nft"), ("Номер профиля", real(self.settings.displayNumber), "number"), ("Уровень рейтинга", real(self.settings.level), "level")])
            self.section([("Цвет и фон профиля", "", "appearance"), ("Часы работы", real(self.settings.workingHours), "workingHours"), ("Адрес", real(self.settings.address), "address")])
        case "balances":
            self.section([("Назад", "", "back")])
            self.section([("Баланс звёзд", real(self.settings.stars), "stars"), ("Добавить операцию", "", "addStarsOperation"), ("Мои операции", "", "operations")])
            self.section([("Баланс GRAM", real(self.settings.gram), "gram"), ("Добавить операцию", "", "addGramOperation"), ("Карточка GRAM", "", "gramCard")])
            var assetRows: [(String, String, String)] = []
            for (index, asset) in self.settings.demoAssets.enumerated() {
                assetRows.append((asset.name, "\(asset.quantity) · \(asset.displayedValue) \(asset.currency)", "asset:\(index)"))
            }
            assetRows.append(("Добавить актив", "", "addAsset"))
            self.section(assetRows)
        case "operations":
            self.section([("Назад", "", "balances")])
            self.section(self.settings.demoOperations.reversed().map { ($0, "", "operations") })
        case "gifts":
            self.section([("Назад", "", "back")])
            self.section([("Добавить NFT по ссылке", "", "addGiftLink")])
            self.section([("Дата отправки", self.settings.sendDate, "sendDate"), ("Отправить NFT", "", "addNFTGift"), ("Отправить обычный подарок", "", "addGift")])
        case "nft":
            self.section([("Назад", "", "profile"), ("Добавить юзернейм", "", "addUsername")])
            self.section(self.settings.usernames.map { ("@\($0.name)", "\($0.price) \($0.currency) · NFT", "username:\($0.name)") })
        default:
            self.section([("Доступ", "Открыт", "access"), ("Выбор профиля", "Мой профиль", "profilePicker")])
            self.section([("Профиль", "", "profile"), ("Подарки", "", "gifts"), ("Балансы", "", "balances")])
            self.section([("Очистить всё оформление", "", "reset")], destructive: true)
        }
    }

    @objc private func rowTouchDown(_ sender: UIButton) {
        sender.superview?.backgroundColor = self.theme.list.itemHighlightedBackgroundColor
    }

    @objc private func rowTouchUp(_ sender: UIButton) {
        guard let rowView = sender.superview else {
            return
        }
        UIView.animate(withDuration: 0.3) {
            rowView.backgroundColor = .clear
        }
    }

    private func saveSettings() {
        self.settings.save(accountId: self.accountId)
    }

    private func section(_ rows: [(String, String, String)], destructive: Bool = false) {
        if rows.isEmpty {
            return
        }
        let card = UIStackView()
        card.axis = .vertical
        card.backgroundColor = self.theme.list.itemBlocksBackgroundColor
        card.layer.cornerRadius = 10
        card.clipsToBounds = true
        for (index, row) in rows.enumerated() {
            let rowView = UIView()
            let title = UILabel()
            title.text = row.0
            title.textColor = destructive ? self.theme.list.itemDestructiveColor : self.theme.list.itemPrimaryTextColor
            title.font = .systemFont(ofSize: 17, weight: .regular)
            title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let value = UILabel()
            value.text = row.1
            value.textColor = self.theme.list.itemSecondaryTextColor
            value.font = .systemFont(ofSize: 15)
            value.textAlignment = .right
            let arrow = UIImageView(image: UIImage(systemName: "chevron.right"))
            arrow.tintColor = self.theme.list.disclosureArrowColor
            arrow.contentMode = .scaleAspectFit
            let toggle = UISwitch()
            toggle.isUserInteractionEnabled = false
            toggle.onTintColor = self.theme.list.itemSwitchColors.positiveColor
            if row.2 == "premium" || row.2 == "check" || row.2 == "badgeFromStatus" {
                toggle.isHidden = false
                if row.2 == "premium" {
                    toggle.isOn = self.settings.premiumDemo
                } else if row.2 == "badgeFromStatus" {
                    toggle.isOn = self.settings.badgeFromStatus
                } else {
                    toggle.isOn = self.settings.checkDemo
                }
                arrow.isHidden = true
                value.isHidden = true
            } else {
                toggle.isHidden = true
            }
            let button = UIButton(type: .system)
            button.accessibilityIdentifier = row.2
            button.addTarget(self, action: #selector(self.selectedRow(_:)), for: .touchUpInside)
            button.addTarget(self, action: #selector(self.rowTouchDown(_:)), for: .touchDown)
            button.addTarget(self, action: #selector(self.rowTouchUp(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
            let childViews: [UIView] = [title, value, arrow, toggle, button]
            for child in childViews {
                child.translatesAutoresizingMaskIntoConstraints = false
                rowView.addSubview(child)
            }
            NSLayoutConstraint.activate([
                rowView.heightAnchor.constraint(equalToConstant: 44),
                title.leadingAnchor.constraint(equalTo: rowView.leadingAnchor, constant: 16),
                title.centerYAnchor.constraint(equalTo: rowView.centerYAnchor),
                title.trailingAnchor.constraint(lessThanOrEqualTo: value.leadingAnchor, constant: -8),
                title.trailingAnchor.constraint(lessThanOrEqualTo: toggle.leadingAnchor, constant: -8),
                value.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 8),
                value.centerYAnchor.constraint(equalTo: rowView.centerYAnchor),
                arrow.leadingAnchor.constraint(equalTo: value.trailingAnchor, constant: 8),
                arrow.trailingAnchor.constraint(equalTo: rowView.trailingAnchor, constant: -14),
                arrow.centerYAnchor.constraint(equalTo: rowView.centerYAnchor),
                arrow.widthAnchor.constraint(equalToConstant: 8),
                arrow.heightAnchor.constraint(equalToConstant: 14),
                toggle.trailingAnchor.constraint(equalTo: rowView.trailingAnchor, constant: -14),
                toggle.centerYAnchor.constraint(equalTo: rowView.centerYAnchor),
                button.leadingAnchor.constraint(equalTo: rowView.leadingAnchor),
                button.trailingAnchor.constraint(equalTo: rowView.trailingAnchor),
                button.topAnchor.constraint(equalTo: rowView.topAnchor),
                button.bottomAnchor.constraint(equalTo: rowView.bottomAnchor)
            ])
            card.addArrangedSubview(rowView)
            if index < rows.count - 1 {
                let dividerContainer = UIView()
                let divider = UIView()
                divider.backgroundColor = self.theme.list.itemBlocksSeparatorColor
                divider.translatesAutoresizingMaskIntoConstraints = false
                dividerContainer.addSubview(divider)
                NSLayoutConstraint.activate([
                    dividerContainer.heightAnchor.constraint(equalToConstant: 1.0 / UIScreen.main.scale),
                    divider.leadingAnchor.constraint(equalTo: dividerContainer.leadingAnchor, constant: 16.0),
                    divider.trailingAnchor.constraint(equalTo: dividerContainer.trailingAnchor),
                    divider.topAnchor.constraint(equalTo: dividerContainer.topAnchor),
                    divider.bottomAnchor.constraint(equalTo: dividerContainer.bottomAnchor)
                ])
                card.addArrangedSubview(dividerContainer)
            }
        }
        self.stack.addArrangedSubview(card)
    }

    @objc private func selectedRow(_ sender: UIButton) {
        if let action = sender.accessibilityIdentifier {
            self.onAction?(action)
        }
    }
}

public final class CloudGramControlController: TelegramBaseController {
    private var panelView: CloudGramControlView?

    private let accountId: Int64
    private let cloudGramContext: AccountContext
    private let sendGiftDisposable = MetaDisposable()
    private let addGiftDisposable = MetaDisposable()

    public init(context: AccountContext) {
        self.accountId = context.account.peerId.toInt64()
        self.cloudGramContext = context
        super.init(context: context, navigationBarPresentationData: nil)
        self.title = "CloudGram"
    }

    deinit {
        self.sendGiftDisposable.dispose()
        self.addGiftDisposable.dispose()
    }

    private func addGift(slug: String) {
        self.addGiftDisposable.set((self.cloudGramContext.engine.payments.cloudGramAddGiftBySlug(slug: slug)
        |> deliverOnMainQueue).startStrict(next: { [weak self] added in
            self?.panelView?.onNotice?(added ? "Подарок добавлен в профиль." : "Не удалось найти такой NFT.")
        }))
    }

    // Telegram's own time picker, so the date is chosen exactly the way scheduled messages are.
    // The date applies to the next gift sent: picking one afterwards queues it instead of sending now.
    private func openSendDatePicker() {
        let context = self.cloudGramContext
        let accountId = context.account.peerId.toInt64()
        let controller = ChatScheduleTimeController(context: context, mode: .reminders, style: .default, currentTime: CloudGramGiftSchedule.pendingDate(accountId: accountId), completion: { [weak self] time in
            guard let self else {
                return
            }
            if time <= Int32(Date().timeIntervalSince1970) {
                CloudGramGiftSchedule.setPendingDate(accountId: accountId, timestamp: nil)
                self.panelView?.applySendDate("Сейчас")
            } else {
                CloudGramGiftSchedule.setPendingDate(accountId: accountId, timestamp: time)
                let formatter = DateFormatter()
                formatter.dateFormat = "d MMMM, HH:mm"
                self.panelView?.applySendDate(formatter.string(from: Date(timeIntervalSince1970: Double(time))))
            }
        })
        self.present(controller, in: .window(.root))
    }

    // Opens the app's own Stars / GRAM wallet, which now shows the balance set in the panel.
    private func openWallet(ton: Bool) {
        let context = self.cloudGramContext
        guard let walletContext = ton ? context.tonContext : context.starsContext else {
            self.panelView?.onNotice?(ton ? "Кошелёк GRAM пока недоступен." : "Кошелёк звёзд пока недоступен.")
            return
        }
        self.push(context.sharedContext.makeStarsTransactionsScreen(context: context, starsContext: walletContext))
    }

    private func openGiftFlow(recipient: String, nftOnly: Bool) {
        let username = recipient.hasPrefix("@") ? String(recipient.dropFirst()) : recipient
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let context = self.cloudGramContext
        if trimmedUsername.isEmpty {
            self.pushGiftController(peerId: context.account.peerId, nftOnly: nftOnly)
            return
        }
        // Resolve the username to a peer, then open Telegram's real gift / NFT sending screen for that peer —
        // the user picks a gift there and it is sent exactly like a normal Telegram gift.
        let signal = context.engine.peers.resolvePeerByName(name: trimmedUsername, referrer: nil)
        |> mapToSignal { result -> Signal<EnginePeer?, NoError> in
            switch result {
            case .progress:
                return .complete()
            case let .result(peer):
                return .single(peer)
            }
        }
        |> take(1)
        |> deliverOnMainQueue

        self.sendGiftDisposable.set(signal.start(next: { [weak self] peer in
            guard let self else { return }
            guard let peer else {
                self.panelView?.onNotice?("Не удалось найти пользователя @\(trimmedUsername).")
                return
            }
            self.pushGiftController(peerId: peer.id, nftOnly: nftOnly)
        }))
    }

    private func pushGiftController(peerId: EnginePeer.Id, nftOnly: Bool) {
        let context = self.cloudGramContext
        let giftController: ViewController
        if nftOnly {
            giftController = context.sharedContext.makeGiftCollectiblesController(context: context, peerId: peerId)
        } else {
            giftController = context.sharedContext.makeGiftOptionsController(context: context, peerId: peerId, premiumOptions: [], hasBirthday: false, completion: nil)
        }
        self.push(giftController)
    }

    required public init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func loadDisplayNode() {
        let panel = CloudGramControlView(accountId: self.accountId, theme: self.cloudGramContext.sharedContext.currentPresentationData.with { $0 }.theme)
        panel.onAction = { [weak panel] action in
            panel?.perform(action)
        }
        panel.onPageChanged = { [weak self] title in
            self?.title = title
        }
        panel.onOpenGiftFlow = { [weak self] recipient, nftOnly in
            self?.openGiftFlow(recipient: recipient, nftOnly: nftOnly)
        }
        panel.onOpenWallet = { [weak self] ton in
            self?.openWallet(ton: ton)
        }
        panel.onOpenAppearance = { [weak self] in
            guard let self else {
                return
            }
            self.push(UserAppearanceScreen(context: self.cloudGramContext))
        }
        panel.onAddGiftLink = { [weak self] slug in
            self?.addGift(slug: slug)
        }
        panel.onOpenSendDate = { [weak self] in
            self?.openSendDatePicker()
        }
        panel.onInputRequested = { [weak self] title, value, completed in
            guard let self else {
                return
            }
            let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
            alert.addTextField { field in
                field.text = value
            }
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
            alert.addAction(UIAlertAction(title: "Сохранить", style: .default) { _ in
                completed(alert.textFields?.first?.text ?? value)
            })
            self.present(alert, animated: true)
        }
        panel.onDualInputRequested = { [weak self] title, first, second, completed in
            guard let self else {
                return
            }
            let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
            alert.addTextField { field in
                field.placeholder = first.0
                field.text = first.1
            }
            alert.addTextField { field in
                field.placeholder = second.0
                field.text = second.1
            }
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
            alert.addAction(UIAlertAction(title: "Сохранить", style: .default) { _ in
                let firstValue = alert.textFields?.first?.text ?? first.1
                let secondValue = alert.textFields?.last?.text ?? second.1
                completed(firstValue, secondValue)
            })
            self.present(alert, animated: true)
        }
        panel.onOptionsRequested = { [weak self] title, options, completed in
            guard let self else {
                return
            }
            let alert = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
            for option in options {
                alert.addAction(UIAlertAction(title: option.title, style: option.destructive ? .destructive : .default) { _ in
                    completed(option.title)
                })
            }
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
            if let popover = alert.popoverPresentationController {
                popover.sourceView = self.view
                popover.sourceRect = CGRect(x: self.view.bounds.midX, y: self.view.bounds.midY, width: 0, height: 0)
                popover.permittedArrowDirections = []
            }
            self.present(alert, animated: true)
        }
        panel.onNotice = { [weak self] message in
            let alert = UIAlertController(title: "CloudGram", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            self?.present(alert, animated: true)
        }
        panel.onConfirmationRequested = { [weak self] title, message, completed in
            guard let self else {
                return
            }
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in
                completed(false)
            })
            alert.addAction(UIAlertAction(title: "Удалить", style: .destructive) { _ in
                completed(true)
            })
            self.present(alert, animated: true)
        }
        self.panelView = panel
        self.title = panel.pageTitle
        self.displayNode = ASDisplayNode(viewBlock: { panel })
        self.displayNodeDidLoad()
    }
}
