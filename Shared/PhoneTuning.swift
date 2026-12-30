import Foundation

/// Positions in key pitches, shared by the key views, decoder and optional
/// calibration. The two outer home row hit areas extend half a pitch.
enum PhoneQWERTY {
    static let rows = ["qwertyuiop","asdfghjkl","zxcvbnm"]
    static let centers: [UInt8:CGPoint] = {
        var table = [UInt8:CGPoint]()
        for (i,line) in rows.enumerated() {
            let start:CGFloat = [0.5,1,2][i]
            for (j,letter) in line.utf8.enumerated() {
                table[letter] = CGPoint(x:start+CGFloat(j),y:CGFloat(i)+0.5)
            }
        }
        return table
    }()
    static func center(_ key:String) -> CGPoint? {
        guard key.utf8.count==1, let byte=key.utf8.first else {return nil}
        return centers[byte]
    }
}

#if os(iOS)
struct ThumbOffsets: Codable, Equatable, Sendable {
    struct Shift: Codable, Equatable, Sendable {
        let x:Double, y:Double
        var rowSlope:Double? = nil // absent in older calibration profiles
        var valid:Bool { abs(x)<=0.18 && abs(y)<=0.15 && abs(rowSlope ?? 0)<=0.115 }
    }
    let left:Shift, right:Shift
    var valid:Bool { left.valid && right.valid }
    func corrected(_ key:String,dx:Double,dy:Double)->(Double,Double) {
        guard valid, let center = PhoneQWERTY.center(key) else {return (dx,dy)}
        let shift = center.x<5 ? left:right
        let shiftX=shift.x+(shift.rowSlope ?? 0)*(center.y-1.5)
        return (dx-min(0.18,max(-0.18,shiftX)),dy-shift.y)
    }
}

/// Only the calibration page records these 18 instructed taps. No real
/// typing is retained or used to fit the offsets. Use a clipped median,
/// not the mean, to resist accidental far-away touches.
struct ThumbCalibration {
    static let keys=Array("fjeicmslwoxnrudkvb").map(String.init)
    private struct Sample {let error:CGPoint;let row:Double}
    private var left=[Sample]()
    private var right=[Sample]()
    var count:Int { left.count+right.count }
    var target:String? { Self.keys.indices.contains(count) ? Self.keys[count] : nil }
    mutating func sample(point:CGPoint) -> Bool {
        guard let target, let center=PhoneQWERTY.center(target) else { return false }
        let error=CGPoint(x:point.x-center.x,y:point.y-center.y)
        guard abs(error.x)<=0.85,abs(error.y)<=0.8 else {return false}
        let sample=Sample(error:error,row:center.y-1.5)
        if center.x<5 { left.append(sample) } else { right.append(sample) }
        return true
    }
    // Fit a regularised, one-feature regression per side. A small slope
    // captures thumb arc across rows. Train only on prompted calibration
    // taps; a single bad sample cannot set the direction of the correction.
    private func rowEffect(_ data:[Sample], base:Double) -> Double? {
        let ends=data.filter { $0.row != 0 }
        let estimates=ends.map { (Double($0.error.x)-base)*$0.row }
        guard estimates.count>=4 else {return nil}
        let median=estimates.sorted()[estimates.count/2]
        guard abs(median)>=0.045 else {return nil}
        let inliers=estimates.filter {abs($0-median)<=0.12 && $0*median>0}
        guard inliers.count*4>=estimates.count*3 else {return nil}
        let fitted=inliers.reduce(0,+)/(Double(inliers.count)+2.0)
        let bounded=min(0.115,max(-0.115,fitted))
        return (bounded*1000).rounded()/1000
    }
    private func shift(_ points:[Sample]) -> ThumbOffsets.Shift {
        let taps=points.map(\.error)
        func estimate(_ values:[CGFloat], limit:Double) -> Double {
            let sorted=values.sorted()
            let median=Double(sorted[sorted.count/2])
            // Ignore small and inconsistent biases. Never move a key's
            // centre into a neighbour, even on a deliberately bad run.
            let consistent=values.filter { Double($0)*median>0 }.count*3 >= values.count*2
            guard abs(median)>0.045,consistent else {return 0}
            return (min(limit,max(-limit,median*0.80))*100).rounded()/100
        }
        let base=estimate(taps.map(\.x),limit:0.18)
        return .init(x:base,y:estimate(taps.map(\.y),limit:0.15),rowSlope:rowEffect(points,base:base))
    }
    var result:ThumbOffsets? {
        guard target == nil, left.count>=7,right.count>=7 else {return nil}
        return .init(left:shift(left),right:shift(right))
    }
}
#endif
