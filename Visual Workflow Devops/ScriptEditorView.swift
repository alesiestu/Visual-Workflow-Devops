import AppKit
import SwiftUI

/// Editor per gli script dei nodi.
///
/// `TextEditor` di SwiftUI non va bene per il codice: applica le sostituzioni
/// tipografiche di sistema, e `"$FLOW_INPUT"` diventa `"$FLOW_INPUT"` con le
/// virgolette curve — uno script che non parte più. Qui sotto c'è una
/// `NSTextView` configurata per il codice: niente sostituzioni, niente
/// correttore, tab che indenta, undo e barra di ricerca.
///
/// Nota: un righello con i numeri di riga (`NSRulerView`) è stato provato e
/// tolto — con i righelli attivi questa text view smette di disegnare il
/// testo. I numeri di riga torneranno disegnati a mano, non con NSRulerView.
struct ScriptEditorView: NSViewRepresentable {
    @Binding var text: String
    var fontSize: CGFloat = 12

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }

        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.usesFindBar = true

        textView.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.textColor = .textColor
        textView.insertionPointColor = .textColor
        textView.backgroundColor = .textBackgroundColor
        textView.drawsBackground = true
        textView.textContainerInset = NSSize(width: 8, height: 8)

        // Gli attributi vanno impostati prima del testo: `string` prende i
        // typingAttributes correnti, e il testo già inserito non li rilegge.
        textView.typingAttributes = [
            .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular),
            .foregroundColor: NSColor.textColor,
        ]
        textView.string = text

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        // Scrive solo se il testo arriva da fuori (cambio di nodo selezionato),
        // altrimenti sposterebbe il cursore a ogni tasto premuto.
        if textView.string != text {
            let selezione = textView.selectedRange()
            textView.string = text
            let limite = (text as NSString).length
            textView.setSelectedRange(
                NSRange(location: min(selezione.location, limite), length: 0)
            )
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        private let text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
        }

        /// Tab indenta invece di spostare il focus al campo successivo.
        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.insertTab(_:)) {
                textView.insertText("    ", replacementRange: textView.selectedRange())
                return true
            }
            return false
        }
    }
}
