import SwiftUI
import UIKit

final class KeyboardViewController: UIInputViewController {
    let model = Composer()
    private var document: UUID?
    private(set) var connected = false
    private var field: PhoneField?
    private var comparisonField=false
    var currentID: UUID? { PhoneDocument.identifier(textDocumentProxy as AnyObject) }
    private var lastPreference: Engine?
    private var boardHeight: NSLayoutConstraint?
    private var markedIn: UUID?
    private var lostMark = false
    private var applyingTranslation = false
    private var insertingFromKeyboard = false

    // Never erase a host prefix to update a translation. UIKit manages the
    // temporary range. If the host changes selection, stop automatic writes.
    private func markEnglish(_ value: String) -> Bool {
        guard !applyingTranslation, model.phoneSync, !lostMark, checkDocument(), field?.privateInput != true,
              let id = document, currentID == id, textDocumentProxy.selectedText?.isEmpty != false else { return false }
        if value.isEmpty { cancelEnglish(); return false }
        applyingTranslation = true
        defer { applyingTranslation = false }
        textDocumentProxy.setMarkedText(value, selectedRange: NSRange(location: value.utf16.count, length: 0))
        markedIn = id
        return true
    }

    private func cancelEnglish() {
        defer { markedIn = nil }
        guard connected, !applyingTranslation, let id = markedIn, id == currentID,
              textDocumentProxy.selectedText?.isEmpty != false else { return }
        applyingTranslation = true
        defer { applyingTranslation = false }
        textDocumentProxy.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
        textDocumentProxy.unmarkText()
    }

    private func finishEnglish(_ text: String, placed: Bool) -> Bool {
        guard !applyingTranslation, !lostMark, checkDocument(), field?.privateInput != true,
              textDocumentProxy.selectedText?.isEmpty != false else { return false }
        applyingTranslation = true
        defer { applyingTranslation = false }
        if placed {
            guard let id = markedIn, id == document else { return false }
            textDocumentProxy.unmarkText()
            markedIn = nil
        } else {
            guard markedIn == nil else { return false }
            textDocumentProxy.insertText(text)
        }
        return true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        model.verifyPhoneField = { [weak self] in self?.checkDocument() == true }
        model.insert = { [weak self] text in
            guard let self, self.checkDocument() else { return }
            self.insertingFromKeyboard = true
            defer { self.insertingFromKeyboard = false }
            self.textDocumentProxy.insertText(text)
        }
        model.erase = { [weak self] in
            guard let self, self.checkDocument() else { return }
            self.textDocumentProxy.deleteBackward()
        }
        model.networkAllowed = { [weak self] in
            guard let self else { return false }
            return self.hasFullAccess && self.checkDocument() && self.field?.privateInput != true
        }
        model.adjustHostCaret = { [weak self] step in
            guard let self, self.checkDocument(), let id = self.document, self.currentID == id,
                  self.textDocumentProxy.selectedText?.isEmpty != false else { return }
            self.textDocumentProxy.adjustTextPosition(byCharacterOffset:step)
        }
        model.checkPhoneProvider = { [weak self] service in
            guard service != .apple else {return nil}
            guard self?.hasFullAccess == true else {return .denied}
            return Keys.read(service) == nil ? .missingKey:nil
        }
        model.expressions=ExpressionSession(.shared)
        model.shelf = .shared
        model.quickInsertion={ [weak self] text in
            guard let self,self.checkDocument(),self.field?.privateInput==false,
                  self.textDocumentProxy.isSecureTextEntry != true,
                  self.textDocumentProxy.selectedText?.isEmpty != false else {return false}
            self.insertingFromKeyboard=true
            defer {self.insertingFromKeyboard=false}
            self.textDocumentProxy.insertText(text)
            return true
        }
        model.enablePhoneTranslation()
        model.phoneLive?.present = { [weak self] in self?.markEnglish($0) ?? false }
        model.cancelPhone = { [weak self] in
            self?.cancelEnglish()
            self?.lostMark = false
        }
        model.commitPhone = { [weak self] in self?.finishEnglish($0, placed: $1) ?? false }
        let globe = GlobeButton(controller: self)
        let host = UIHostingController(rootView: KeyboardView(model:model,globe:needsInputModeSwitchKey ? AnyView(globe) : nil,
            updateHeight: { [weak self] in self?.updateBoardHeight() },
            dismissKeyboard: { [weak self] in self?.dismissKeyboard() }))
        host.safeAreaRegions = []
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        host.didMove(toParent: self)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor)
        ])
        let height = view.heightAnchor.constraint(equalToConstant:PhoneBoard.height(width:view.bounds.width,translation:model.isDraft))
        height.priority = .init(999)
        height.isActive = true
        boardHeight = height
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        do {
            model.shelf = .shared
            model.shelf?.load()
            if let prefs=try? PatternOptions.get() {model.applyWriting(prefs.writing ?? WritingSettings())}
            else {var safe=WritingSettings();safe.manual=true;model.applyWriting(safe)}
        }
        KeyboardLook.current.reload()
        let preference = Keys.preferred
        if preference != lastPreference {
            model.setEngine(preference)
            lastPreference = preference
        }
        if !connected {
            connected = true
            document = currentID
            updateField()
            restoreIfSameField()
        }
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        _ = checkDocument()
        updateReadiness()
        do {
            if model.expressions==nil { model.expressions=ExpressionSession(.shared) }
            if field?.mayLearn==true {PatternStore.shared.activate(force:true)}
            PhoneKeyboardCheck.report(access: hasFullAccess, usesRime: model.usesRime) }
    }

    private func updateReadiness() {
        model.phoneAccessProblem = model.checkPhoneProvider?(model.engine)
    }
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateBoardHeight()
    }
    private func updateBoardHeight() {
        let height = PhoneBoard.height(width:view.bounds.width,translation:model.isDraft)
        if boardHeight?.constant != height { boardHeight?.constant = height }
    }
    override func viewWillDisappear(_ animated: Bool) {
        // Do not commit an unconfirmed synchronized preview merely because
        // the host temporarily hides its keyboard.
        model.phoneTouches.cancelAll()
        cancelEnglish()
        model.phoneLearning?.saveReachIfNeeded()
        connected = false
        super.viewWillDisappear(animated)
        markedIn = nil
        lostMark = false
        storeCurrent()
        document = nil
        field = nil
    }
    private func restoreIfSameField() {
        guard field?.privateInput != true, let id = document, model.roman.isEmpty, model.draft.isEmpty,
              let pending = PhoneDraftCache.shared.take(for:id) else { return }
        model.returnToPhoneDocument(pending)
    }
    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        guard !applyingTranslation, checkDocument() else { return }
        model.cancelPendingPhoneCommit()
        if !insertingFromKeyboard, model.mode == .chinese { model.breakPhoneContext() }
        guard markedIn != nil else { return }
        // We can no longer prove the editor owns our mark. Preserve the
        // source in preview, never delete, overwrite or reinsert it on a timer.
        markedIn = nil
        model.pauseAfterCaretChange()
        model.error = "光标已移动，原文已保留。请先核对输入框。"
    }
    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        guard connected, !applyingTranslation else { return }
        if checkDocument() {updateField()}
    }

    private func storeCurrent() {
        let saved=model.leavePhoneDocument()
        guard let id=document, field?.privateInput != true else {return}
        PhoneDraftCache.shared.store(saved,for:id)
    }

    private func updateField() {
        let proxy=textDocumentProxy
        let next=PhoneField(secure:proxy.isSecureTextEntry == true,keyboard:proxy.keyboardType,
                            content:proxy.textContentType ?? nil,action:proxy.returnKeyType)
        #if SUIYI_COMMUNITY
        let comparing=false
        #else
        let comparing=(proxy.textContentType ?? nil)?.rawValue=="SuiYiOfflineComparison"
        #endif
        if model.returnTitle != next.returnTitle {model.returnTitle=next.returnTitle}
        guard field?.mayLearn != next.mayLearn || field?.privateInput != next.privateInput ||
              comparisonField != comparing else {return}
        if comparisonField != comparing {
            comparisonField=comparing
            model.expressions=ExpressionSession(.shared,writes:!comparing)
        }
        if let field, field.privateInput != next.privateInput {
            markedIn=nil
            _=model.leavePhoneDocument()
        }
        field=next
        model.privateField = !next.mayLearn
        model.sensitiveField=next.privateInput
        if !next.mayLearn {model.expressions?.boundary()}
        model.usePhoneLearning(next.mayLearn ? PhoneLearning(store:.personal,readOnly:comparing) : nil)
    }

    private func checkDocument() -> Bool {
        guard connected, viewIfLoaded?.window != nil else { return false }
        // No anchor means preview only. Never treat an absent identifier as
        // an instruction to delete or clear an active draft.
        guard let current = currentID else {
            if markedIn != nil { markedIn = nil; lostMark = true }
            // A known editor that is temporarily unavailable must not be
            // treated as an unrelated new document or cleared on teardown.
            return document == nil
        }
        if let old = document, current != old {
            markedIn = nil
            lostMark = false
            storeCurrent()
            document = current
            updateField()
            restoreIfSameField()
            return false
        }
        if document == nil {
            document = current
            updateField()
            restoreIfSameField()
        }
        return true
    }
}

private struct GlobeButton: UIViewRepresentable {
    weak var controller: UIInputViewController?
    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.tintColor = UIColor(Color.ink)
        button.setImage(UIImage(systemName: "globe"), for: .normal)
        button.accessibilityLabel = "切换键盘"
        button.addTarget(controller, action: #selector(UIInputViewController.handleInputModeList(from:with:)),
                         for: .allTouchEvents)
        return button
    }
    func updateUIView(_ uiView: UIButton, context: Context) {}
}
