import AppKit
// clip save <file> | clip restore <file> | clip set <text>: whole pasteboard, every item and type.
let a = CommandLine.arguments, pb = NSPasteboard.general
switch a[1] {
case "save":
    let items = (pb.pasteboardItems ?? []).map { item in Dictionary(uniqueKeysWithValues: item.types.compactMap { t in item.data(forType: t).map { (t.rawValue, $0) } }) }
    try! PropertyListSerialization.data(fromPropertyList: items, format: .binary, options: 0).write(to: URL(fileURLWithPath: a[2]))
    print("saved \(items.count) item(s), types \(items.first?.keys.count ?? 0)")
case "restore":
    let items = try! PropertyListSerialization.propertyList(from: Data(contentsOf: URL(fileURLWithPath: a[2])), format: nil) as! [[String: Data]]
    pb.clearContents()
    pb.writeObjects(items.map { d in let i = NSPasteboardItem(); for (t, v) in d { i.setData(v, forType: .init(t)) }; return i })
    print("restored \(items.count) item(s)")
default:
    pb.clearContents(); pb.setString(a[2], forType: .string)
}
