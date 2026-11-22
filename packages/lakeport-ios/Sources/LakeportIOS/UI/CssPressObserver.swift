#if canImport(UIKit)
import UIKit

/// Observes the primary touch without recognizing or preventing a control/scroll gesture.
/// A competing recognizer can cancel it; reset clears the CSS active source.
public final class CssPressObserver: UIGestureRecognizer {
    public var onBegin: ((UIView?) -> Void)?
    public var onEnd: (() -> Void)?
    private weak var primary: UITouch?
    public override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView=false;delaysTouchesBegan=false;delaysTouchesEnded=false
    }
    @available(*,unavailable) required init?(coder:NSCoder){fatalError("init(coder:) has not been implemented")}
    public override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent){
        if primary==nil,let touch=touches.first{primary=touch;onBegin?(touch.view)}
    }
    public override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent){
        if let touch=primary,touches.contains(touch){primary=nil;onEnd?();state = .failed}
    }
    public override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent){primary=nil;onEnd?();state = .failed}
    public override func reset(){super.reset();primary=nil;onEnd?()}
    public override func canPrevent(_ preventedGestureRecognizer:UIGestureRecognizer)->Bool{false}
}
#endif
