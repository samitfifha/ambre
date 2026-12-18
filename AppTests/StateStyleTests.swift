import AppKit
import AmbreKit
import SwiftUI
import Testing

struct StateStyleTests {
    private let states: [SessionStatus] = [.waiting, .error, .working, .done]

    @Test func everyStateHasItsOwnShape() {
        let symbols = states.map { StateStyle.of($0).symbol }
        #expect(Set(symbols).count == states.count)
        for symbol in symbols {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }

    @Test func labelsAndColors() {
        #expect(states.map { StateStyle.of($0).label } == ["attend ta réponse", "erreur", "travaille", "terminé"])
        #expect(states.map { StateStyle.of($0).color } == [.orange, .red, .green, .gray])
    }
}
