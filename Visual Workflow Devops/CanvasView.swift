import FlowOpsCore
import SwiftUI

/// Il canvas: nodi trascinabili, connessioni e selezione.
///
/// Le coordinate dei nodi sono quelle salvate nel file (`position`), in uno
/// spazio infinito; `pan` e `zoom` sono solo il punto di vista.
struct CanvasView: View {
    let document: WorkflowDocument
    let runner: WorkflowRunner
    /// True se i log e gli stati del runner riguardano questo workflow.
    let showsRunState: Bool

    @Binding var pan: CGSize
    @Binding var zoom: CGFloat
    /// Avvisa che la vista l'ha mossa l'utente: da lì in poi non si
    /// reinquadra più da sola.
    var vistaMossaDallUtente: () -> Void = {}
    /// Chiesto l'output di un nodo: lo apre chi ospita il canvas.
    var mostraOutput: (String) -> Void = { _ in }

    static let cardSize = CGSize(width: 168, height: 64)
    private static let canvasSpace = "flowops.canvas"

    @State private var panStart: CGSize?
    @State private var zoomStart: CGFloat?
    @State private var dragging: (nodeID: String, grab: CGSize)?
    @State private var linking: (from: String, point: CGPoint)?

    var body: some View {
        ZStack(alignment: .topLeading) {
            // I gesture dello sfondo stanno sullo sfondo: così un click su un
            // nodo resta del nodo, e solo quello che lo manca arriva qui.
            DotGrid(spacing: 20 * zoom, offset: pan)
                .ignoresSafeArea()
                .contentShape(.rect)
                .gesture(panGesture)
                .gesture(
                    // Doppio click: nuovo nodo lì dove hai cliccato.
                    // Click singolo, solo se non è un doppio: deseleziona.
                    ExclusiveGesture(
                        SpatialTapGesture(count: 2).onEnded { value in
                            document.addNode(ofType: "shell", at: canvasPoint(from: value.location))
                        },
                        SpatialTapGesture(count: 1).onEnded { _ in document.selection = nil }
                    )
                )

            content
                .offset(pan)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background.secondary)
        .simultaneousGesture(zoomGesture)
    }

    // MARK: - Contenuto in coordinate canvas

    private var content: some View {
        ZStack(alignment: .topLeading) {
            ForEach(document.workflow.connections, id: \.self) { connection in
                connectionShape(connection)
            }

            if let linking, let from = node(linking.from) {
                curve(from: scaled(outPoint(of: from)), to: scaled(linking.point))
                    .stroke(
                        Color.accentColor,
                        style: StrokeStyle(lineWidth: 2, dash: [5, 4])
                    )
            }

            ForEach(document.workflow.nodes, id: \.id) { node in
                nodeCard(node)
                Button {
                    let origin = position(of: node)
                    let x = origin.x + Self.cardSize.width + 80
                    var y = origin.y
                    while document.workflow.nodes.contains(where: {
                        abs(position(of: $0).x - x) < Self.cardSize.width + 32 &&
                        abs(position(of: $0).y - y) < Self.cardSize.height + 16
                    }) { y += Self.cardSize.height + 32 }
                    document.addNode(ofType: "shell", at: CanvasPoint(x: x, y: y), after: node)
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.indigo)
                        .font(.system(size: 19 * zoom))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Aggiungi script dopo " + node.name)
                .help("Aggiungi uno script collegato")
                .offset(x: (outPoint(of: node).x + 10) * zoom, y: (outPoint(of: node).y - 10) * zoom)
            }
        }
        .coordinateSpace(name: Self.canvasSpace)
    }

    // MARK: - Nodi

    private func nodeCard(_ node: WorkflowNode) -> some View {
        NodeCardView(
            node: node,
            zoom: zoom,
            isSelected: document.selection == .node(node.id),
            state: showsRunState ? runner.state(of: node.id) : nil,
            isRunning: showsRunState && runner.runningNodeID == node.id,
            hasIncoming: document.workflow.connections.contains { $0.to == node.id },
            haOutput: showsRunState
                && (runner.runningNodeID == node.id
                    || !runner.lines(for: node.id).isEmpty
                    || runner.state(of: node.id) != nil),
            mostraOutput: { mostraOutput(node.id) },
            onUpdateLink: { location in
                linking = (from: node.id, point: CGPoint(x: location.x / zoom, y: location.y / zoom))
            },
            onEndLink: { location in
                if let target = nodeID(at: CGPoint(x: location.x / zoom, y: location.y / zoom)), target != node.id {
                    document.connect(from: node.id, to: target)
                }
                linking = nil
            }
        )
        .frame(width: Self.cardSize.width * zoom, height: Self.cardSize.height * zoom)
        .contentShape(Rectangle())
        .onTapGesture { document.selection = .node(node.id) }
        .simultaneousGesture(dragGesture(for: node))
        .contextMenu {
            Button("Duplica", systemImage: "plus.square.on.square") {
                document.duplicateNode(node.id)
            }
            Divider()
            Button("Elimina", systemImage: "trash", role: .destructive) {
                document.selection = .node(node.id)
                document.deleteSelection()
            }
        }
        .offset(x: position(of: node).x * zoom, y: position(of: node).y * zoom)
    }

    private func dragGesture(for node: WorkflowNode) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.canvasSpace))
            .onChanged { value in
                let origin = position(of: node)
                if dragging?.nodeID != node.id {
                    dragging = (
                        node.id,
                        CGSize(
                            width: value.startLocation.x / zoom - origin.x,
                            height: value.startLocation.y / zoom - origin.y
                        )
                    )
                    document.selection = .node(node.id)
                }
                guard let grab = dragging?.grab else { return }
                document.move(
                    nodeID: node.id,
                    to: CanvasPoint(
                        x: value.location.x / zoom - grab.width,
                        y: value.location.y / zoom - grab.height
                    ),
                    save: false
                )
            }
            .onEnded { _ in
                dragging = nil
                document.save()
            }
    }

    // MARK: - Connessioni

    private func connectionShape(_ connection: Connection) -> some View {
        let path: Path = {
            guard let from = node(connection.from), let to = node(connection.to) else {
                return Path()
            }
            return curve(from: scaled(outPoint(of: from)), to: scaled(inPoint(of: to)))
        }()

        let isSelected = document.selection == .connection(connection)

        return path
            .stroke(
                isSelected ? Color.accentColor : Color.secondary,
                style: StrokeStyle(lineWidth: isSelected ? 3 : 2, lineCap: .round)
            )
            .contentShape(path.strokedPath(StrokeStyle(lineWidth: 14)))
            .onTapGesture { document.selection = .connection(connection) }
    }

    private func curve(from: CGPoint, to: CGPoint) -> Path {
        Path { path in
            path.move(to: from)
            let distance = max(50 * zoom, abs(to.x - from.x) * 0.5)
            path.addCurve(
                to: to,
                control1: CGPoint(x: from.x + distance, y: from.y),
                control2: CGPoint(x: to.x - distance, y: to.y)
            )
        }
    }

    // MARK: - Gesture del canvas

    private var panGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                vistaMossaDallUtente()
                let start = panStart ?? pan
                panStart = start
                pan = CGSize(
                    width: start.width + value.translation.width,
                    height: start.height + value.translation.height
                )
            }
            .onEnded { _ in panStart = nil }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                vistaMossaDallUtente()
                let base = zoomStart ?? zoom
                if zoomStart == nil { zoomStart = zoom }
                zoom = min(2.5, max(0.3, base * value.magnification))
            }
            .onEnded { _ in zoomStart = nil }
    }

    // MARK: - Geometria

    private func node(_ id: String) -> WorkflowNode? {
        document.workflow.nodes.first { $0.id == id }
    }

    /// Dal punto cliccato nella vista al punto nel workflow, centrando la card.
    private func canvasPoint(from location: CGPoint) -> CanvasPoint {
        CanvasPoint(
            x: (location.x - pan.width) / zoom - Self.cardSize.width / 2,
            y: (location.y - pan.height) / zoom - Self.cardSize.height / 2
        )
    }

    private func scaled(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * zoom, y: point.y * zoom)
    }

    private func position(of node: WorkflowNode) -> CGPoint {
        CGPoint(x: node.position?.x ?? 0, y: node.position?.y ?? 0)
    }

    private func outPoint(of node: WorkflowNode) -> CGPoint {
        let origin = position(of: node)
        return CGPoint(x: origin.x + Self.cardSize.width, y: origin.y + Self.cardSize.height / 2)
    }

    private func inPoint(of node: WorkflowNode) -> CGPoint {
        let origin = position(of: node)
        return CGPoint(x: origin.x, y: origin.y + Self.cardSize.height / 2)
    }

    /// Quale nodo si trova sotto un punto del canvas (per chiudere una connessione).
    private func nodeID(at point: CGPoint) -> String? {
        document.workflow.nodes.first { node in
            let origin = position(of: node)
            return point.x >= origin.x - 12
                && point.x <= origin.x + Self.cardSize.width + 12
                && point.y >= origin.y
                && point.y <= origin.y + Self.cardSize.height
        }?.id
    }
}

// MARK: - Card del nodo

struct NodeCardView: View {
    let node: WorkflowNode
    let zoom: CGFloat
    let isSelected: Bool
    let state: NodeRunStatus?
    let isRunning: Bool
    let hasIncoming: Bool
    /// C'è un output da guardare per questo nodo?
    let haOutput: Bool
    let mostraOutput: () -> Void
    let onUpdateLink: (CGPoint) -> Void
    let onEndLink: (CGPoint) -> Void

    private static let canvasSpace = "flowops.canvas"

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10 * zoom)
                .fill(.background)
                .shadow(color: .black.opacity(0.18), radius: 3, y: 1)

            RoundedRectangle(cornerRadius: 10 * zoom)
                .strokeBorder(borderColor, lineWidth: isSelected || state != nil ? 2 : 1)

            HStack(spacing: 9 * zoom) {
                ZStack {
                    Image(systemName: symbolName)
                        .font(.system(size: 17 * zoom))
                        .foregroundStyle(isRunning ? Color.clear : (node.type == "shell" ? Color.indigo : Color.orange))
                    if isRunning {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(width: 22 * zoom)

                VStack(alignment: .leading, spacing: 2 * zoom) {
                    Text(node.name)
                        .font(.system(size: 13 * zoom, weight: .medium))
                        .lineLimit(1)
                    Text(verbatim: node.parameters["script"]?.stringValue?.components(separatedBy: .newlines).first ?? "Avvio")
                        .font(.system(size: 11 * zoom, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                // Il pulsante per guardare cosa ha stampato il nodo: c'è
                // mentre gira e resta dopo, finché c'è qualcosa da leggere.
                if haOutput {
                    Button(action: mostraOutput) {
                        Image(systemName: "text.viewfinder")
                            .font(.system(size: 12 * zoom))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Guarda l'output di questo nodo")
                }

                if let state, !isRunning {
                    Image(systemName: stateSymbol(state))
                        .foregroundStyle(borderColor)
                }
            }
            .padding(.horizontal, 12 * zoom)

            // Porte: ingresso a sinistra, uscita a destra.
            HStack {
                Circle()
                    .fill(hasIncoming ? Color.secondary : Color.secondary.opacity(0.35))
                    .frame(width: 9 * zoom, height: 9 * zoom)
                    .offset(x: -4 * zoom)
                Spacer()
                outputPort
            }
        }
    }

    /// Dalla pallina d'uscita si trascina per collegare il nodo a un altro.
    private var outputPort: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: 11 * zoom, height: 11 * zoom)
            .overlay(Circle().strokeBorder(.background, lineWidth: 1.5))
            .offset(x: 5 * zoom)
            .contentShape(.circle.inset(by: -8))
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.canvasSpace))
                    .onChanged { value in onUpdateLink(value.location) }
                    .onEnded { value in onEndLink(value.location) }
            )
            .help("Trascina su un altro nodo per collegarlo")
    }

    private var borderColor: Color {
        if isRunning { return .blue }
        switch state {
        case .success: return .green
        case .failure: return .red
        case .skipped: return .orange
        case .cancelled: return .orange
        case nil: return isSelected ? .accentColor : Color.secondary.opacity(0.4)
        }
    }

    private func stateSymbol(_ state: NodeRunStatus) -> String {
        switch state {
        case .success: return "checkmark.circle.fill"
        case .failure: return "xmark.circle.fill"
        case .skipped: return "minus.circle"
        case .cancelled: return "stop.circle"
        }
    }

    private var symbolName: String {
        NodeRegistry.standard.executor(for: node.type)?.symbolName ?? "questionmark.square.dashed"
    }
}

// MARK: - Sfondo

/// La griglia di puntini, disegnata nello spazio schermo così riempie sempre la vista.
struct DotGrid: View {
    let spacing: CGFloat
    let offset: CGSize

    var body: some View {
        Canvas { context, size in
            guard spacing > 4 else { return }
            let dot = CGSize(width: 1.6, height: 1.6)
            let color = Color.secondary.opacity(0.35)

            var x = offset.width.truncatingRemainder(dividingBy: spacing)
            if x > 0 { x -= spacing }
            while x < size.width {
                var y = offset.height.truncatingRemainder(dividingBy: spacing)
                if y > 0 { y -= spacing }
                while y < size.height {
                    context.fill(
                        Path(ellipseIn: CGRect(origin: CGPoint(x: x, y: y), size: dot)),
                        with: .color(color)
                    )
                    y += spacing
                }
                x += spacing
            }
        }
    }
}
