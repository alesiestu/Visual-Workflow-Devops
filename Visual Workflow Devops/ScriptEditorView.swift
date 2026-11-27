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
struct ScriptEditorView: NSViewRepresentable {
    @Binding var text: String
    var fontSize: CGFloat = 12
    var showsLineNumbers = true

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        context.coordinator.text = $text
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }

        // Toccare layoutManager porta la text view in TextKit 1, che serve
        // per sapere dove cade ogni riga quando si disegnano i numeri.
        _ = textView.layoutManager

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

        if showsLineNumbers {
            let righello = LineNumberRulerView(textView: textView)
            scrollView.wantsLayer = true
            scrollView.layer?.masksToBounds = true
            scrollView.verticalRulerView = righello
            scrollView.hasVerticalRuler = true
            scrollView.rulersVisible = true
            scrollView.contentView.postsBoundsChangedNotifications = true
            context.coordinator.attach(ruler: righello, scrollView: scrollView)
        }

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
            context.coordinator.ruler?.needsDisplay = true
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        private(set) var ruler: LineNumberRulerView?
        private var osservatore: NSObjectProtocol?

        init(text: Binding<String>) {
            self.text = text
        }

        deinit {
            if let osservatore {
                NotificationCenter.default.removeObserver(osservatore)
            }
        }

        func attach(ruler: LineNumberRulerView, scrollView: NSScrollView) {
            self.ruler = ruler
            osservatore = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak ruler] _ in
                ruler?.needsDisplay = true
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
            ruler?.needsDisplay = true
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

/// Numeri di riga a sinistra dell'editor.
///
/// Un numero per riga logica: se una riga va a capo da sola, il numero resta
/// sul primo frammento, come in un editor di codice.
final class LineNumberRulerView: NSRulerView {
    init(textView: NSTextView) {
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 36
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) non supportato")
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView = clientView as? NSTextView,
              let layoutManager = textView.layoutManager,
              let container = textView.textContainer
        else { return }

        let testo = textView.string as NSString
        let visibile = scrollView?.contentView.bounds ?? .zero
        let glifiVisibili = layoutManager.glyphRange(forBoundingRect: visibile, in: container)
        let caratteriVisibili = layoutManager.characterRange(
            forGlyphRange: glifiVisibili,
            actualGlyphRange: nil
        )

        var numeroRiga = 1
        testo.enumerateSubstrings(
            in: NSRange(location: 0, length: caratteriVisibili.location),
            options: [.byLines, .substringNotRequired]
        ) { _, _, _, _ in
            numeroRiga += 1
        }

        let attributi: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.tertiaryLabelColor,
        ]

        func disegna(_ numero: Int, a y: CGFloat) {
            let etichetta = "\(numero)" as NSString
            let dimensione = etichetta.size(withAttributes: attributi)
            etichetta.draw(
                at: NSPoint(x: ruleThickness - dimensione.width - 6, y: y + 1),
                withAttributes: attributi
            )
        }

        var indice = caratteriVisibili.location
        let fine = NSMaxRange(caratteriVisibili)

        while indice <= fine, testo.length > 0 {
            let riga = testo.lineRange(for: NSRange(location: min(indice, testo.length - 1), length: 0))
            let glifo = layoutManager.glyphIndexForCharacter(at: riga.location)
            let frammento = layoutManager.lineFragmentRect(forGlyphAt: glifo, effectiveRange: nil)
            disegna(numeroRiga, a: frammento.minY + textView.textContainerInset.height - visibile.minY)

            numeroRiga += 1
            if riga.length == 0 { break }
            indice = NSMaxRange(riga)
            if indice >= testo.length { break }
        }

        // Riga vuota in fondo (dopo l'ultimo a capo) o documento vuoto.
        if testo.length == 0 || testo.hasSuffix("\n") {
            let frammento = layoutManager.extraLineFragmentRect
            disegna(numeroRiga, a: frammento.minY + textView.textContainerInset.height - visibile.minY)
        }
    }
}
