import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ItemListUI
import UndoUI
import PresentationDataUtils
import OverlayStatusController

private final class CloudGramWalletArguments {
    let amountUpdated: (String) -> Void
    let addressUpdated: (String) -> Void
    let useAll: () -> Void
    let submit: () -> Void

    init(amountUpdated: @escaping (String) -> Void, addressUpdated: @escaping (String) -> Void, useAll: @escaping () -> Void, submit: @escaping () -> Void) {
        self.amountUpdated = amountUpdated
        self.addressUpdated = addressUpdated
        self.useAll = useAll
        self.submit = submit
    }
}

private struct CloudGramWalletState: Equatable {
    var amount: String = ""
    var address: String = ""
    var isSending = false
}

private enum CloudGramWalletEntry: ItemListNodeEntry {
    case amountHeader
    case amount(String)
    case available(String)
    case addressHeader
    case address(String)
    case useAll
    case submit(String, Bool)

    var section: ItemListSectionId {
        switch self {
        case .amountHeader, .amount, .available:
            return 0
        case .addressHeader, .address, .useAll:
            return 1
        case .submit:
            return 2
        }
    }

    var stableId: Int {
        switch self {
        case .amountHeader:
            return 0
        case .amount:
            return 1
        case .available:
            return 2
        case .addressHeader:
            return 3
        case .address:
            return 4
        case .useAll:
            return 5
        case .submit:
            return 6
        }
    }

    static func <(lhs: CloudGramWalletEntry, rhs: CloudGramWalletEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! CloudGramWalletArguments
        let isRussian = presentationData.strings.baseLanguageCode == "ru"
        switch self {
        case .amountHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: isRussian ? "СУММА, GRAM" : "AMOUNT, GRAM", sectionId: self.section)
        case let .amount(text):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(), text: text, placeholder: "0.00", type: .decimal, sectionId: self.section, textUpdated: arguments.amountUpdated, action: {})
        case let .available(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case .addressHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: isRussian ? "АДРЕС КОШЕЛЬКА" : "WALLET ADDRESS", sectionId: self.section)
        case let .address(text):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(), text: text, placeholder: "UQ… / name.ton", type: .regular(capitalization: false, autocorrection: false), sectionId: self.section, textUpdated: arguments.addressUpdated, action: {})
        case .useAll:
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: isRussian ? "Вывести весь баланс" : "Withdraw everything", kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: arguments.useAll)
        case let .submit(title, enabled):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: enabled ? .generic : .disabled, alignment: .center, sectionId: self.section, style: .blocks, action: arguments.submit)
        }
    }
}

private func gramText(_ nano: Int64) -> String {
    return NSDecimalNumber(mantissa: UInt64(max(0, nano)), exponent: -9, isNegative: false).stringValue
}

private func gramNano(_ text: String) -> Int64? {
    let normalized = text.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")
    guard let value = Double(normalized), value > 0.0, value < 9.0e9 else {
        return nil
    }
    return Int64((value * 1.0e9).rounded())
}

/// Visual top up and withdrawal of the CloudGram GRAM balance: nothing leaves the device.
func cloudGramWalletController(context: AccountContext, withdraw: Bool) -> ViewController {
    let statePromise = ValuePromise(CloudGramWalletState(), ignoreRepeated: true)
    let stateValue = Atomic(value: CloudGramWalletState())
    let updateState: ((CloudGramWalletState) -> CloudGramWalletState) -> Void = { f in
        statePromise.set(stateValue.modify { f($0) })
    }

    weak var weakController: ItemListController?

    let toast: (String) -> Void = { text in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        weakController?.present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), action: { _ in return false }), in: .current)
    }

    let arguments = CloudGramWalletArguments(amountUpdated: { value in
        updateState { state in
            var state = state
            state.amount = value
            return state
        }
    }, addressUpdated: { value in
        updateState { state in
            var state = state
            state.address = value
            return state
        }
    }, useAll: {
        updateState { state in
            var state = state
            state.amount = gramText(context.engine.payments.cloudGramGramBalance ?? 0)
            return state
        }
    }, submit: {
        let state = stateValue.with { $0 }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let isRussian = presentationData.strings.baseLanguageCode == "ru"
        guard !state.isSending else {
            return
        }
        guard let amount = gramNano(state.amount) else {
            toast(isRussian ? "Введите сумму, например 12.5." : "Enter an amount, for example 12.5.")
            return
        }
        if withdraw {
            guard amount <= (context.engine.payments.cloudGramGramBalance ?? 0) else {
                toast(isRussian ? "Недостаточно средств." : "Not enough funds.")
                return
            }
            guard state.address.trimmingCharacters(in: .whitespacesAndNewlines).count >= 4 else {
                toast(isRussian ? "Введите адрес кошелька." : "Enter a wallet address.")
                return
            }
        }
        updateState { state in
            var state = state
            state.isSending = true
            return state
        }
        weakController?.view.endEditing(true)

        let loading = OverlayStatusController(theme: presentationData.theme, type: .loading(cancelled: nil))
        weakController?.present(loading, in: .window(.root))
        Queue.mainQueue().after(1.2, { [weak loading] in
            loading?.dismiss()
            guard context.engine.payments.cloudGramMoveGram(amount: withdraw ? -amount : amount) else {
                updateState { state in
                    var state = state
                    state.isSending = false
                    return state
                }
                toast(isRussian ? "Не получилось. Проверьте баланс." : "Failed. Check the balance.")
                return
            }
            guard let controller = weakController, let navigationController = controller.navigationController as? NavigationController else {
                return
            }
            let _ = navigationController.popViewController(animated: true)
            let text: String
            if withdraw {
                text = isRussian ? "\(gramText(amount)) GRAM отправлено." : "\(gramText(amount)) GRAM sent."
            } else {
                text = isRussian ? "Баланс пополнен на \(gramText(amount)) GRAM." : "Added \(gramText(amount)) GRAM."
            }
            Queue.mainQueue().after(0.4, { [weak navigationController] in
                (navigationController?.topViewController as? ViewController)?.present(UndoOverlayController(presentationData: presentationData, content: .succeed(text: text, timeout: nil, customUndoText: nil), action: { _ in return false }), in: .current)
            })
        })
    })

    let signal = combineLatest(context.sharedContext.presentationData, statePromise.get())
    |> deliverOnMainQueue
    |> map { presentationData, state -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let isRussian = presentationData.strings.baseLanguageCode == "ru"
        let title = withdraw ? (isRussian ? "Вывести" : "Withdraw") : (isRussian ? "Пополнить" : "Top Up")
        let balance = gramText(context.engine.payments.cloudGramGramBalance ?? 0)

        var entries: [CloudGramWalletEntry] = [
            .amountHeader,
            .amount(state.amount),
            .available(isRussian ? "На балансе: \(balance) GRAM" : "Balance: \(balance) GRAM")
        ]
        if withdraw {
            entries.append(.addressHeader)
            entries.append(.address(state.address))
            entries.append(.useAll)
        }
        entries.append(.submit(title, !state.isSending && gramNano(state.amount) != nil))

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let nodeState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (nodeState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    weakController = controller
    return controller
}
