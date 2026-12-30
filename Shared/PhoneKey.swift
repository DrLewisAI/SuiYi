#if os(iOS)
import SwiftUI
import UIKit

/// Space is a tap until a deliberate horizontal slide. Hysteresis prevents
/// tiny thumb movements and a wobble at the threshold from committing twice.
struct PhoneSpaceGesture {
    private(set) var moved = false
    private(set) var cancelled = false
    private var position = 0
    mutating func update(x:CGFloat,y:CGFloat) -> Int {
        guard x.isFinite, y.isFinite, abs(x)<10000, abs(y)<10000 else {
            cancelled=true
            return 0
        }
        if !moved && abs(y) > 27 && abs(y) > abs(x) { cancelled = true }
        guard !cancelled else { return 0 }
        if !moved {
            guard abs(x) >= 15 && abs(x) > abs(y) else { return 0 }
            moved = true
        }
        // Keep a dead band around the last step. A finger wobbling around
        // the midpoint should not step left, right, left on successive events.
        guard abs(x - CGFloat(position)*15) >= 10 else { return 0 }
        let next = Int((x/15).rounded())
        let step = next-position
        position = next
        return step
    }
    var isTap: Bool { !moved && !cancelled }
}

/// Keep the first hit through small thumb movements. Once the fingertip
/// moves deliberately into a different letter, follow it until release.
enum PhoneLetterHit {
    /// Initial thumb roll should not change a key when a touch started
    /// just inside its edge. A deliberate slide to the next key still wins.
    static func movedBeyondSlop(from origin:CGPoint,to point:CGPoint,width:CGFloat) -> Bool {
        let minimum = max(7, min(11,width * 0.24))
        let dx = point.x - origin.x, dy = point.y - origin.y
        return dx * dx + dy * dy >= minimum * minimum
    }
    static func stay(on rect:CGRect, at point:CGPoint) -> Bool {
        rect.insetBy(dx:-3.5,dy:-4).contains(point)
    }
    /// Preserve the downstroke through a quick thumb flick. When the user
    /// distinctly drags into a second key, keep slide-to-correct available.
    static func roll(from start:CGPoint,to end:CGPoint,in box:CGRect,elapsed:TimeInterval,burst:Bool=false)->Bool {
        guard elapsed>=0,elapsed<=(burst ? 0.115:0.10),box.width>0,box.height>0 else{return false}
        let x=(end.x-start.x)/box.width,y=(end.y-start.y)/box.height
        if burst {
            // Movement to the core of a neighbouring key must win for the
            // entire contact, including the transition between time bands.
            guard box.insetBy(dx:-box.width*0.29,dy:-box.height*0.27).contains(end) else {return false}
            if elapsed<=0.09 {return abs(x)<0.57 && abs(y)<0.51 && x*x+y*y<0.33}
        }
        return abs(x)<0.49 && abs(y)<0.46 && x*x+y*y<0.255
    }
    static func landing(start:CGPoint,end:CGPoint,width:CGFloat,height:CGFloat,elapsed:TimeInterval,burst:Bool=false)->CGPoint {
        guard width>0,height>0,elapsed>0,elapsed<=0.22 else{return start}
        let x=(end.x-start.x)/width, y=(end.y-start.y)/height
        // Average only small settling motions, not a deliberate slide.
        guard abs(x)<=0.24,abs(y)<=0.24 else {return start}
        let settle:CGFloat=burst ? 0.12:0.32
        return CGPoint(x:start.x+(end.x-start.x)*settle,y:start.y+(end.y-start.y)*settle)
    }
    static func canRelease(from rect:CGRect, at point:CGPoint) -> Bool {
        rect.insetBy(dx:-12,dy:-14).contains(point)
    }
}
struct PhoneKey: UIViewRepresentable {
    enum Kind: Equatable { case letter(String), space, backspace }
    let model: Composer
    let kind: Kind
    let label: String
    let compact: Bool

    func makeUIView(context: Context) -> KeyControl { KeyControl() }
    func updateUIView(_ view: KeyControl, context: Context) {
        view.model = model
        view.kind = kind
        view.setShape(KeyboardLook.current.prefs.form)
        view.configure(label, compact: compact)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: KeyControl, context: Context) -> CGSize? {
        guard let w = proposal.width, let h = proposal.height, w.isFinite, h.isFinite else { return nil }
        return CGSize(width: w,height: h)
    }

    /// Scoped to a single composer. Coordinates are evaluated in the input
    /// view, never by reading host text or installing a global gesture.
    @MainActor final class TouchMap {
        private let cells = NSHashTable<KeyControl>.weakObjects()
        weak var active: KeyControl?
        private weak var highlighted: KeyControl?
        private var contact: ObjectIdentifier?
        private var previousDown:TimeInterval?
        func owns(_ key: KeyControl, contact finger:AnyObject) -> Bool {
            active === key && contact == ObjectIdentifier(finger)
        }
        private var startingLayout: Composer.Layout?
        private var startingMode: InputMode?
        private let bubble: UILabel = {
            let view = UILabel()
            view.isUserInteractionEnabled = false
            view.isAccessibilityElement = false
            view.textAlignment = .center
            view.backgroundColor = UIColor(Color.jade)
            view.textColor = UIColor(Color.accentInk)
            view.font = .systemFont(ofSize:30,weight:.medium)
            view.layer.cornerRadius = 11
            view.layer.masksToBounds = true
            view.layer.borderWidth = 0
            view.layer.borderColor = UIColor(Color.jade).withAlphaComponent(0.25).cgColor
            return view
        }()
        func register(_ key:KeyControl) { cells.add(key) }
        func finishLetter() {
            if let active, case .letter = active.kind { active.finishPending() }
        }
        func cancelAll() {
            previousDown=nil
            active?.endPress(immediately:true)
            contact=nil
            highlighted?.paint(false)
            highlighted=nil
            bubble.removeFromSuperview()
        }

        func begin(_ key:KeyControl, contact finger:AnyObject? = nil,at time:TimeInterval? = nil) {
            // Track fingers rather than views. Two overlapping taps can both
            // belong to the same key. The old lift cannot end the new press.
            if let finger, owns(key,contact:finger) { return }
            if let other = active { other.finishPending() }
            active = key
            contact = finger.map(ObjectIdentifier.init)
            startingLayout = key.model?.layout
            startingMode = key.model?.mode
            key.burst=false
            if case .letter = key.kind {
                if let time, let previousDown, (0...0.13).contains(time-previousDown),
                   startingLayout == .pinyin, startingMode == .chinese {
                    key.burst=true
                }
                previousDown=time
                highlight(key)
            } else {previousDown=nil}
        }
        private func highlight(_ key:KeyControl) {
            if highlighted === key { return }
            highlighted?.paint(false)
            highlighted = key
            key.startPress()
            guard case .letter(let raw) = key.kind, let root = key.window?.rootViewController?.view,
                  key.bounds.height > 30 else { return }
            let frame = key.convert(key.bounds,to:root)
            let width = min(64,max(48,key.bounds.height + 4))
            let height = min(54,max(40,key.bounds.height))
            let x = key.letterCenter(in:root)
            bubble.text = key.model?.shift == true ? raw.uppercased() : raw
            bubble.frame = CGRect(x:min(max(2,x-width/2),root.bounds.width-width-2),
                                  y:max(0,frame.minY-height+2),width:width,height:height)
            root.addSubview(bubble)
        }
        func move(_ key:KeyControl, touch:UITouch) {
            guard active === key, let current = highlighted,
                  !PhoneLetterHit.stay(on:current.bounds,at:touch.location(in:current)) else { return }
            if current === key && key.isThumbRoll(touch) {return}
            if current === key && !PhoneLetterHit.movedBeyondSlop(from:key.origin,
                to:touch.location(in:key),width:key.bounds.width) { return }
            for cell in cells.allObjects {
                guard cell.window === key.window, cell.model === key.model,
                      case .letter = cell.kind, !cell.isHidden,
                      cell.bounds.contains(touch.location(in:cell)) else { continue }
                highlight(cell)
                return
            }
        }
        func commit(_ key:KeyControl, touch:UITouch? = nil) {
            guard active === key else { return }
            if let touch { move(key,touch:touch) }
            let selected = highlighted
            defer { clear(key) }
            guard let selected, case .letter(let c) = selected.kind,
                  let model = key.model, model.layout == startingLayout, model.mode == startingMode else { return }
            if let touch, !PhoneLetterHit.canRelease(from:selected.bounds,at:touch.location(in:selected)) {
                guard selected===key,key.isThumbRoll(touch) else {return}
            }
            if selected === key, contact != nil, key.bounds.height>0, key.bounds.width>0 {
                let offset=key.normalizedLanding(at:touch)
                model.typePhoneLetter(c,dx:offset.x,dy:offset.y)
            } else {
                // Deliberate slide-to-correct wins over touch-down inference.
                model.type(c)
            }
        }
        func clear(_ key:KeyControl) {
            guard key === active else { return }
            active = nil
            contact = nil
            highlighted?.paint(false)
            highlighted = nil
            bubble.removeFromSuperview()
        }
    }

    final class KeyControl: UIControl {
        weak var model: Composer?
        var kind: Kind = .space
        private let cap = UIView()
        private let caption = UILabel()
        private let icon = UIImageView()
        private var inset: CGFloat = 3
        fileprivate var origin = CGPoint.zero
        fileprivate var downAt:TimeInterval=0
        fileprivate(set) var burst=false
        private var lastCompact: Bool?
        private var lastKind: Kind?
        private weak var registeredModel: Composer?
        private var slide = PhoneSpaceGesture()
        private struct SpaceContext:Equatable {
            let mode:InputMode
            let layout:Composer.Layout
            let raw:String
            let draft:String
            let tail:Int
            let reading:String
            @MainActor init(_ model:Composer) {
                mode=model.mode;layout=model.layout;raw=model.roman;draft=model.draft
                tail=model.trailingCount;reading=model.reading
            }
        }
        private var spaceContext:SpaceContext?
        fileprivate func isThumbRoll(_ touch:UITouch)->Bool {
            let wide=kind == .letter("a") || kind == .letter("l")
            var box=bounds
            if wide {
                box.size.width *= 2.0/3.0
                if kind == .letter("a") {box.origin.x=bounds.maxX-box.width}
            }
            return PhoneLetterHit.roll(from:origin,to:touch.location(in:self),in:box,elapsed:touch.timestamp-downAt,burst:burst)
        }
        fileprivate func normalizedLanding(at touch:UITouch?)->CGPoint {
            let wide = kind == .letter("a") || kind == .letter("l")
            let pitch = bounds.width * (wide ? 2/3 : 1)
            let x = kind == .letter("a") ? bounds.maxX - pitch/2 : pitch/2
            let point=touch.map {PhoneLetterHit.landing(start:origin,end:$0.location(in:self),
                width:pitch,height:bounds.height,elapsed:$0.timestamp-downAt,burst:burst)} ?? origin
            return CGPoint(x:(point.x-x)/max(1,pitch),y:point.y/max(1,bounds.height)-0.5)
        }
        fileprivate func letterCenter(in view:UIView) -> CGFloat {
            convert(cap.center,to:view).x
        }
        private var repeatTask: Task<Void,Never>?
        private var releaseTask: Task<Void,Never>?
        override init(frame: CGRect) {
            super.init(frame:frame)
            isExclusiveTouch = false
            isAccessibilityElement = true
            accessibilityTraits = [.keyboardKey,.button]
            cap.isUserInteractionEnabled = false
            cap.layer.cornerRadius = 8.5
            cap.layer.cornerCurve = .continuous
            cap.layer.shadowOffset = CGSize(width:0,height:1)
            cap.layer.shadowOpacity = 0.16
            cap.layer.shadowRadius = 0.35
            caption.textAlignment = .center
            caption.minimumScaleFactor = 0.76
            caption.adjustsFontSizeToFitWidth = true
            caption.textColor = UIColor(Color.ink)
            icon.tintColor = UIColor(Color.ink)
            icon.contentMode = .center
            addSubview(cap)
            cap.addSubview(caption)
            cap.addSubview(icon)
        }
        required init?(coder: NSCoder) { nil }
        override func layoutSubviews() {
            super.layoutSubviews()
            var face = bounds
            if case .letter(let symbol) = kind, symbol == "a" || symbol == "l" {
                // Keep the QWERTY stagger, but make the outside half-keys
                // next to A and L tappable as well.
                if symbol == "a" { face.origin.x = bounds.width / 3 }
                face.size.width = 2 * bounds.width / 3
            }
            cap.frame = face.insetBy(dx:2.25,dy:inset)
            cap.layer.shadowPath = UIBezierPath(roundedRect:cap.bounds,cornerRadius:cap.layer.cornerRadius).cgPath
            caption.frame = cap.bounds.insetBy(dx:1,dy:0)
            icon.frame = cap.bounds
        }
        func configure(_ value: String, compact: Bool) {
            if registeredModel !== model {
                model?.phoneTouches.register(self)
                registeredModel = model
            }
            guard lastKind != kind || lastCompact != compact || caption.text != value else { return }
            lastKind = kind
            lastCompact = compact
            caption.text = value
            inset = compact ? 2.0 : 3.0
            switch kind {
            case .letter(let c):
                isMultipleTouchEnabled = true
                accessibilityIdentifier = "key-" + c
                let size:CGFloat = compact ? 21 : 25.5
                let descriptor = UIFont.systemFont(ofSize:size,weight:.regular).fontDescriptor
                caption.font = UIFont(descriptor:descriptor.withDesign(.rounded) ?? descriptor,size:size)
            case .space:
                isMultipleTouchEnabled = false
                accessibilityIdentifier = "space"
                caption.font = .systemFont(ofSize:15,weight:.medium)
            case .backspace:
                isMultipleTouchEnabled = false
                accessibilityIdentifier = "backspace"
                icon.image = UIImage(systemName:"delete.left",withConfiguration:UIImage.SymbolConfiguration(pointSize:compact ? 16 : 20))
            }
            accessibilityLabel = kind == .backspace ? "退格" : value
            icon.isHidden = kind != .backspace
            caption.isHidden = kind == .backspace
            if !isTracking && releaseTask == nil && model?.phoneTouches.active !== self { paint(false) }
            setNeedsLayout()
        }
        fileprivate func setShape(_ form:KeyForm){cap.layer.cornerRadius=form.radius(8.5)}
        fileprivate func startPress() {
            releaseTask?.cancel()
            releaseTask=nil
            paint(true)
        }
        fileprivate func paint(_ pressed: Bool) {
            cap.backgroundColor = UIColor(pressed ? Color.mist : (kind == .backspace ? Color.function : Color.cap))
            cap.layer.shadowOpacity = pressed ? 0 : 0.16
            caption.textColor = UIColor(pressed ? Color.jade : Color.ink)
        }
        private func input() {
            guard let model else { return }
            switch kind {
            case .letter(let c): model.type(c)
            case .space: model.space()
            case .backspace: model.pressPhoneBackspace()
            }
        }
        override func accessibilityActivate() -> Bool { input(); return true }
        // UIControl has a single tracking touch. Use the original UIKit
        // identities for letters and leave Space/Backspace on its normal path.
        override func touchesBegan(_ touches:Set<UITouch>, with event:UIEvent?) {
            guard case .letter = kind, let model else { super.touchesBegan(touches,with:event);return }
            for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
                model.phoneTouches.begin(self,contact:touch,at:touch.timestamp)
                origin = touch.location(in:self)
                downAt=touch.timestamp
            }
        }
        override func touchesMoved(_ touches:Set<UITouch>, with event:UIEvent?) {
            guard case .letter = kind else { super.touchesMoved(touches,with:event);return }
            guard let map = model?.phoneTouches, let touch = touches.first(where:{ map.owns(self,contact:$0) }) else { return }
            map.move(self,touch:touch)
        }
        override func touchesEnded(_ touches:Set<UITouch>, with event:UIEvent?) {
            guard case .letter = kind else { super.touchesEnded(touches,with:event);return }
            guard let map = model?.phoneTouches, let touch = touches.first(where:{ map.owns(self,contact:$0) }) else { return }
            finishPending(touch)
        }
        override func touchesCancelled(_ touches:Set<UITouch>, with event:UIEvent?) {
            guard case .letter = kind else { super.touchesCancelled(touches,with:event);return }
            if let map = model?.phoneTouches, touches.contains(where:{ map.owns(self,contact:$0) }) { endPress() }
        }

        override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            releaseTask?.cancel()
            repeatTask?.cancel()
            guard let model else { return false }
            model.phoneTouches.begin(self,contact:touch)
            startPress()
            let deletionTarget = model.phoneDeleteTarget
            if kind == .space {
                origin = touch.location(in:self)
                slide = PhoneSpaceGesture()
                spaceContext = SpaceContext(model)
                return true
            }
            if kind == .backspace {
                guard model.pressPhoneBackspace() else { endPress(); return false }
                repeatTask = Task { @MainActor [weak self] in
                    do {
                        try await Task.sleep(for:.milliseconds(390))
                        var repetitions = 0
                        while !Task.isCancelled {
                            guard let self, self.isTracking, let model = self.model else { return }
                            guard model.phoneTouches.active === self, deletionTarget != .blocked,
                                  model.phoneDeleteTarget == deletionTarget else { return }
                            guard model.pressPhoneBackspace() else { return }
                            repetitions += 1
                            let accelerate = deletionTarget == .spelling && repetitions >= 6
                            try await Task.sleep(for:.milliseconds(accelerate ? 46 : 76))
                        }
                    } catch {}
                }
            }
            return true
        }
        private func updateSlide(_ touch:UITouch) {
            let point = touch.location(in:self)
            let step = slide.update(x:point.x-origin.x,y:point.y-origin.y)
            if step != 0 { model?.slidePhoneCaret(step) }
        }
        override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            guard model?.phoneTouches.active === self else { return false }
            if kind == .space { updateSlide(touch); return true }
            if !bounds.insetBy(dx:-12,dy:-12).contains(touch.location(in:self)) { endPress(); return false }
            return true
        }
        fileprivate func finishPending(_ touch:UITouch? = nil) {
            defer { endPress() }
            guard let model, model.phoneTouches.active === self else { return }
            if case .letter = kind {
                model.phoneTouches.commit(self,touch:touch)
                return
            }
            guard kind == .space, let start = spaceContext else { return }
            if let touch { updateSlide(touch) }
            guard slide.isTap, start == SpaceContext(model) else { return }
            input()
        }
        override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
            guard touch != nil else { endPress(); return }
            finishPending(touch)
        }
        override func cancelTracking(with event: UIEvent?) { endPress() }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { endPress(immediately:true) }
        }
        fileprivate func endPress(immediately:Bool = false) {
            model?.phoneTouches.clear(self)
            spaceContext = nil
            repeatTask?.cancel()
            repeatTask = nil
            releaseTask?.cancel()
            if immediately {
                releaseTask=nil
                paint(false)
                return
            }
            releaseTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for:.milliseconds(48)) } catch { return }
                self?.paint(false)
                self?.releaseTask = nil
            }
        }
    }
}
#endif
