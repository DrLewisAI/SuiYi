#if SUIYI_RIME
import Foundation

/// A read-only view of the same compact grammar the keyboard already ships.
/// Reuses the published double-array layout also read by CompilePhoneGrammar.
/// Only relative evidence is used to compare competing readings of one input.
@MainActor enum PhoneContext {
    private static let bytes:Data? = {
        let url=RimeInput.directory.appendingPathComponent(RimeInput.grammar)
        guard let data=try? Data(contentsOf:url,options:.alwaysMapped),
              data.count>=48,data.starts(with:"Rime::Grammar/1.0".utf8) else{return nil}
        let ok=data.withUnsafeBytes { (buffer:UnsafeRawBufferPointer)->Bool in
            let count=Int(UInt32(littleEndian:buffer.loadUnaligned(fromByteOffset:36,as:UInt32.self)))
            let offset=UInt32(littleEndian:buffer.loadUnaligned(fromByteOffset:40,as:UInt32.self))
            return count>0 && count<(1<<28) && count%256==0 && offset==4 && data.count==44+count*4
        }
        return ok ? data:nil
    }()
    static func strength(_ text:String)->Int? {
        guard let bytes,text.utf8.count<=192 else {return nil}
        var stream=[UInt8]()
        stream.reserveCapacity(64)
        for scalar in text.unicodeScalars {
            let code=Int(scalar.value)
            guard (0x3400...0x9fff).contains(code) else{return nil}
            stream.append(UInt8(code & 255 == 0 ? 225:(code>>8)+64))
            stream.append(UInt8(code & 255 == 0 ? (code>>8)+64 : code & 255))
        }
        let chars=stream.count/2
        guard (2...64).contains(chars) else {return nil}
        return bytes.withUnsafeBytes { (raw:UnsafeRawBufferPointer)->Int in
            let size=(raw.count-44)/4
            @inline(__always) func unit(_ pos:Int)->UInt32 {
                UInt32(littleEndian:raw.loadUnaligned(fromByteOffset:44+pos*4,as:UInt32.self))
            }
            @inline(__always) func base(_ node:Int,_ value:UInt32)->Int {
                node ^ (Int(value>>10) << Int((value & 512)>>6))
            }
            var result = -10*max(0,chars-2)
            for start in 0..<(chars-1) {
                var node=0,word=unit(0)
                for pos in 2*start..<min(2*(start+4),stream.count) {
                    let edge=stream[pos]
                    let next=base(node,word) ^ Int(edge)
                    guard next<size else {break}
                    word=unit(next)
                    guard (word & 0x800000ff)==UInt32(edge) else {break}
                    node=next
                    guard pos%2==1,pos>=2*start+3,word & 256 != 0 else {continue}
                    let terminal=base(node,word)
                    guard terminal<size else {break}
                    let entry=unit(terminal)
                    guard entry>>31==1 else {continue}
                    let weight=min(2300,Int(entry & 0x7fffffff)/100)
                    switch pos/2-start+1 {
                    case 2:result+=2+max(0,weight-1075)/25
                    case 3:result+=weight>=1500 ? 10:5
                    case 4:result+=6+max(0,weight-1600)/50
                    default:break
                    }
                }
            }
            return result
        }
    }
}
#endif
