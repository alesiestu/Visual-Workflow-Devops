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

    static let cardSize = CGSize(width: 168, height: 64)
    private static let canvasSpace = "flowops.canvas"

    @State private var panStart: CGSize = .zero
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
                .scaleEffect(zoom, anchor: .topLeading)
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
                curve(from: outPoint(of: from), to: linking.point)
                    .stroke(
                        Color.accentColor,
                        style: StrokeStyle(lineWidth: 2, dash: [5, 4])
                    )
            }

            ForEach(document.workflow.nodes, id: \.id) { node in
                nodeCard(node)
            }
        }
        .coordinateSpace(name: Self.canvasSpace)
    }

    // MARK: - Nodi

    private func nodeCard(_ node: WorkflowNode) -> some View {
        NodeCardView(
            node: node,
            isSelected: document.selection == .node(node.id),
            state: showsRunState ? runner.state(of: node.id) : nil,
            isRunning: showsRunState && runner.runningNodeID == node.id,
            hasIncoming: document.workflow.connections.contains { $0.to == node.id },
            onUpdateLink: { location in
                linking = (from: node.id, point: location)
            },
            onEndLink: { location in
                if let target = nodeID(at: location), target != node.id {
                    document.connect(from: node.id, to: target)
                }
                linking = nil
            }
        )
        .frame(width: Self.cardSize.width, height: Self.cardSize.height)
        .offset(x: position(of: node).x, y: position(of: node).y)
        .onTapGesture { document.selection = .node(node.id) }
        .gesture(dragGesture(for: node))
    }

    private func dragGesture(for node: WorkflowNode) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.canvasSpace))
            .onChanged { value in
                let origin = position(of: node)
                if dragging?.nodeID != node.id {
                    dragging = (
                        node.id,
                        CGSize(
                            width: value.startLocation.x - origin.x,
                            height: value.startLocation.y - origin.y
                        )
                    )
                    document.selection = .node(node.id)
                }
                guard let grab = dragging?.grab else { return }
                document.move(
                    nodeID: node.id,
                    to: CanvasPoint(
                        x: value.location.x - grab.width,
                        y: value.location.y - grab.height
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
            return curve(from: outPoint(of: from), to: inPoint(of: to))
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
            let distance = max(50, abs(to.x - from.x) * 0.5)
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
                pan = CGSize(
                    width: panStart.width + value.translation.width,
                    height: panStart.height + value.translation.height
                )
            }
            .onEnded { _ in panStart = pan }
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
    let isSelected: Bool
    let state: NodeRunStatus?
    let isRunning: Bool
    let hasIncoming: Bool
    let onUpdateLink: (CGPoint) -> Void
    let onEndLink: (CGPoint) -> Void

    private static let canvasSpace = "flowops.canvas"

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(.background)
                .shadow(color: .black.opacity(0.18), radius: 3, y: 1)

            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(borderColor, lineWidth: isSelected || state != nil ? 2 : 1)

            HStack(spacing: 9) {
                ZStack {
                    Image(systemName: symbolName)
                        .font(.system(size: 17))
                        .foregroundStyle(isRunning ? .clear : .secondary)
                    if isRunning {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(width: 22)

                VStack(alignment: .leading, spacing: 2) {
                    Text(node.name)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    Text(node.type)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                if let state, !isRunning {
                    Image(systemName: stateSymbol(state))
                        .foregroundStyle(borderColor)
                }
            }
            .padding(.horizontal, 12)

            // Porte: ingresso a sinistra, uscita a destra.
            HStack {
                Circle()
                    .fill(hasIncoming ? Color.secondary : Color.secondary.opacity(0.35))
                    .frame(width: 9, height: 9)
                    .offset(x: -4)
                Spacer()
                outputPort
            }
        }
    }

    /// Dalla pallina d'uscita si trascina per collegare il nodo a un altro.
    private var outputPort: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: 11, height: 11)
            .overlay(Circle().strokeBorder(.background, lineWidth: 1.5))
            .offset(x: 5)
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
