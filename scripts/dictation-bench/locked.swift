import CoreGraphics
let d = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
print("locked=\((d["CGSSessionScreenIsLocked"] as? Bool) == true ? 1 : 0)")
