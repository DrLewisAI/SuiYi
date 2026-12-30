// Deterministic release geometry. "Intended" is set before simulating the
// motion; these are not recordings of a user and are not used to train.
import XCTest
@testable import SuiYi

@MainActor final class ThumbMotionTests:XCTestCase {
    func testRollingAndIntentionalSlide(){
        let rect=CGRect(x:0,y:0,width:42,height:56)
        var state:UInt64=0xfc1b8733
        func uniform()->Double {
            state=state &* 6364136223846793005 &+ 1442695040888963407
            return (Double(state>>32)+0.5)/4294967296
        }
        for mode in 0..<4 {
            let count=512
            var hits=0
            for _ in 0..<count {
                let positive=uniform()>0.5
                let dir=positive ? 1.0:-1.0
                let x=0.5+dir*uniform()*0.44
                let y=0.32+uniform()*0.36
                let start=CGPoint(x:x*rect.width,y:y*rect.height)
                let duration=(mode==2 ? 0.18:0.035)+uniform()*(mode==2 ? 0.20:0.07)
                let move=mode==0 ? uniform()*0.30:uniform()*0.68
                let dest=mode<2 ? x+dir*move:0.5+dir*(0.85+0.30*uniform())
                let finish=CGPoint(x:dest*rect.width,y:(y+uniform()*0.3-0.15)*rect.height)
                let kept=PhoneLetterHit.stay(on:rect,at:finish) ||
                    !PhoneLetterHit.movedBeyondSlop(from:start,to:finish,width:rect.width) ||
                    PhoneLetterHit.roll(from:start,to:finish,in:rect,elapsed:duration,burst:mode != 2)
                if kept==(mode<2) {hits+=1}
            }
            print("SYMOTION|\(mode)|\(hits)|\(count)")
            if mode==2 || mode==3 {XCTAssertEqual(hits,count)}
        }
    }
    func testFastSlideNeverSnapsBackAfterTimingThreshold(){
        let box=CGRect(x:0,y:0,width:42,height:56)
        for t in [0.06,0.09,0.091,0.1,0.11,0.15] {
            XCTAssertFalse(PhoneLetterHit.roll(from:.init(x:39,y:26),to:.init(x:57,y:27),
                                             in:box,elapsed:t,burst:true))
        }
    }
}
