import Foundation

let plain = Karaoke("[00:01]星光闪烁\n[00:05]\n[00:08]尾声")
precondition(plain.frame(at: 0, duration: 10) == nil)
precondition(plain.frame(at: 3, duration: 10)?.1 == 2)
precondition(plain.frame(at: 6, duration: 10) == nil)
precondition(plain.frame(at: 9, duration: 10)?.1 == 1)
let enhanced = Karaoke("[offset:+100]\n[00:01][00:11]<00:01>天<00:02>空<00:05>")
precondition(enhanced.frame(at: 1.9, duration: 18)?.0.text == "天空")
precondition(abs(enhanced.frame(at: 3.4, duration: 18)!.1 - 1.5) < 0.001)
precondition(enhanced.frame(at: 11.9, duration: 18)?.1 == 1)
precondition(Karaoke("untimed").lines.isEmpty)
print("LRC timing checks passed")