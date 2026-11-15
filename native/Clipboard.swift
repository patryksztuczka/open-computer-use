import AppKit

@MainActor enum Clipboard {
    static func snapshot(_ board: NSPasteboard) throws -> [[NSPasteboard.PasteboardType: Data]] {
        try (board.pasteboardItems ?? []).map { item in
            var saved: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                guard let data = item.data(forType: type) else { throw Failure("Cannot preserve clipboard representation \(type.rawValue); clipboard was not changed") }
                saved[type] = data
            }
            return saved
        }
    }

    static func paste(text: String, html: String?, sendPaste: () throws -> Void) async throws -> Bool {
        let board = NSPasteboard.general
        let original = try snapshot(board)
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if let html { item.setString(html, forType: .html) }
        board.clearContents()
        guard board.writeObjects([item]) else { throw Failure("Cannot write pasteboard") }
        let ownedChange = board.changeCount
        var sendError: Error?
        do { try sendPaste(); try await Task.sleep(nanoseconds: 300_000_000) }
        catch { sendError = error }
        // Never overwrite a clipboard update the user made while the app consumed the paste.
        var restored = false
        if board.changeCount == ownedChange {
            board.clearContents()
            let items = original.map { saved -> NSPasteboardItem in
                let item = NSPasteboardItem()
                for (type, data) in saved { item.setData(data, forType: type) }
                return item
            }
            restored = items.isEmpty || board.writeObjects(items)
            if restored { restored = (try? snapshot(board)) == original }
        }
        if let sendError { throw sendError }
        return restored
    }
}
