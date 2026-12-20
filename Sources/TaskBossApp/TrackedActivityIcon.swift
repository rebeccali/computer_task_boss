import AppKit
import SwiftUI

struct TrackedActivityIcon: View {
    let name: String

    var body: some View {
        Group {
            if let character = name.first, name.count == 1,
               character.unicodeScalars.contains(where: { $0.properties.isEmoji }),
               character.unicodeScalars.contains(where: { !$0.isASCII }) {
                Text(name)
            } else {
                Image(systemName: symbolName)
            }
        }
        .accessibilityHidden(true)
    }

    private var symbolName: String {
        guard !name.isEmpty,
              NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil else { return "clock" }
        return name
    }
}
