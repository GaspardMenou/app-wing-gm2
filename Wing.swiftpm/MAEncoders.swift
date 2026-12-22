import SwiftUI

struct MAEncoders: View {
    @ObservedObject var desk: Desk
    private var fine: Bool { desk.fine }
    @State private var editing: EncoderState?
    private let groups = Array(Desk.categories.dropFirst())
    private let layers = ["Value", "Fade", "Delay", "EffectSpeed", "EffectLow", "EffectHigh",
                          "EffectPhase", "EffectForm", "EffectSpeedgroup", "EffectWidth",
                          "EffectFade", "EffectDelay", "EffectAttack", "EffectDecay", "EffectID"]
    private var writable: Bool { desk.armed && desk.ready }

    var body: some View {
        GeometryReader { area in
            let h = area.size.height
            let gap = max(2, h * 0.015)
            let lamp = area.size.width * 0.05
            let fontSize = min(15, max(10, area.size.width / 60))
            HStack(alignment: .top, spacing: 0) {
                Circle()
                    .fill(RadialGradient(colors: [.white, .yellow, MAWheel.gold, .black],
                                         center: .init(x: 0.34, y: 0.29), startRadius: 0, endRadius: lamp * 0.49))
                    .frame(width: lamp * 0.61, height: lamp * 0.61)
                    .frame(width: lamp, height: max(30, h * 0.18))
                    .opacity(writable ? 1 : 0.3)
                    .accessibilityHidden(true)
                VStack(spacing: gap) {
                    HStack(spacing: gap) {
                        ForEach(groups.indices, id: \.self) { i in
                            groupKey(i, size: fontSize)
                        }
                    }
                    .frame(height: max(30, h * 0.18))
                    .disabled(!writable)
                    HStack(spacing: gap * 0.75) {
                        layerMenu
                            .frame(width: area.size.width * 0.155)
                        ForEach(layers.prefix(7), id: \.self) { layer in
                            layerKey(layer)
                        }
                        Button { desk.fine.toggle() } label: {
                            keyFace(fine ? "Fin\n÷5" : "Fin", active: fine)
                        }
                        .accessibilityLabel("Réglage fin")
                        .accessibilityValue(fine ? "Activé" : "Désactivé")
                    }
                    .frame(height: max(28, h * 0.165))
                    HStack(spacing: gap) {
                        ForEach(0..<4, id: \.self) { slot in
                            let item = desk.encoders.indices.contains(slot) ? desk.encoders[slot] : nil
                            MAWheel(item: item, fine: fine, labelHeight: max(40, h * 0.2), gap: gap,
                                    editable: editable, edit: { editing = item }) { delta in
                                if let item { desk.turn(item.id, steps: delta, fine: fine) }
                            }
                            .id("\(slot):\(item?.token ?? ""):\(desk.encoderGroup):\(desk.layer):\(fine):\(writable)")
                            .disabled(!writable || item == nil)
                        }
                    }
                }
            }
            .font(.system(size: fontSize, weight: .medium))
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.7)
            .buttonStyle(.plain)
        }
        .background(Color(white: 25.0 / 255))
        .popover(item: $editing) { item in
            let group = desk.encoderGroup
            ValuePad(title: item.name, hint: group == "Dimmer" ? "Valeur de 0 à 100 %" : "Valeur dans l’unité MA2 · " + item.value,
                     signed: group != "Dimmer", accepts: { item.accepts($0, group: group) }) { number in
                desk.setValue(number, for: item.token, group: group)
            }
        }
        .onChange(of: desk.encoders.map(\.token)) { _, _ in editing = nil }
        .onChange(of: desk.encoderGroup) { _, _ in editing = nil }
        .onChange(of: editable) { _, allowed in if !allowed { editing = nil } }
    }

    private var editable: Bool {
        writable && desk.directValues && desk.line.isEmpty && (desk.layer == "Value" || desk.layer == "Suivi MA")
    }

    private func groupKey(_ index: Int, size: CGFloat) -> some View {
        let name = groups[index]
        let active = desk.followPresets ? desk.presetType == index + 1 : desk.encoderGroup == name
        let outline = RoundedRectangle(cornerRadius: 4)
        return Button {
            desk.selectEncoderGroup(name)
        } label: {
            Text(name).lineLimit(1).padding(.horizontal, 2).padding(.top, size * 0.55)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topLeading) {
                    Text("\(index + 1)").font(.system(size: size * 0.8)).padding(.leading, 4).padding(.top, 1)
                }
                .overlay(alignment: .topTrailing) {
                    Rectangle().fill(Color(white: 0.51)).frame(width: size * 0.65, height: size * 0.65)
                        .padding(.trailing, 5).padding(.top, 1)
                }
                .foregroundStyle(active ? Color.yellow : Color(white: 0.78))
                .background(active ? Color(red: 0.18, green: 0.22, blue: 0.16) : .black, in: outline)
                .overlay(outline.strokeBorder(active ? Color(red: 0.72, green: 0.86, blue: 0.73)
                                                     : Color(white: 0.34), lineWidth: active ? 2 : 1))
                .contentShape(Rectangle())
        }
        .accessibilityLabel(name)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var layerMenu: some View {
        Menu {
            ForEach(layers, id: \.self) { layer in
                Button {
                    desk.selectLayer(layer)
                } label: {
                    let name = layer.replacingOccurrences(of: "Effect", with: "Effect ")
                    if desk.layer == layer { Label(name, systemImage: "checkmark") }
                    else { Text(name) }
                }
            }
        } label: {
            let label = desk.layer.replacingOccurrences(of: "Effect", with: "Effect\n")
            Text(desk.layer.hasPrefix("Effect") ? label : "Layer\n" + label)
                .lineLimit(2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(.white)
                .background(Color(red: 0.49, green: 0.25, blue: 0.50), in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color(red: 0.89, green: 0.46, blue: 0.89)))
        }
        .accessibilityLabel("Couche \(desk.layer)")
        .disabled(!writable)
    }

    private func layerKey(_ name: String) -> some View {
        Button {
            desk.selectLayer(name)
        } label: {
            keyFace(name.replacingOccurrences(of: "Effect", with: "FX\n"), active: desk.layer == name)
        }
        .accessibilityAddTraits(desk.layer == name ? .isSelected : [])
        .disabled(!writable)
    }

    private func keyFace(_ name: String, active: Bool) -> some View {
        Text(name).lineLimit(2).padding(.horizontal, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(active ? Color.yellow : Color(white: 0.8))
            .background(active ? MAWheel.gold.opacity(0.13) : Color.black, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(MAWheel.gold, lineWidth: active ? 2 : 1))
            .contentShape(Rectangle())
    }
}

private struct MAWheel: View {
    let item: EncoderState?
    let fine: Bool
    let labelHeight, gap: CGFloat
    let editable: Bool
    let edit: () -> Void
    let turn: (Int) -> Void
    static let gold = Color(red: 0.91, green: 0.69, blue: 0.01)
    @Environment(\.isEnabled) private var enabled
    @GestureState private var touched = false
    @State private var previous: CGPoint?
    @State private var fraction = 0.0
    @State private var phase = 0.0
    @State private var vertical = false

    var body: some View {
        let reading = item?.value ?? ""
        VStack(spacing: gap) {
            VStack(spacing: 0) {
                Text(item?.name ?? "—")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(white: 0.40))
                Text(reading.isEmpty ? "—" : reading)
                    .monospacedDigit()
                    .foregroundStyle(touched ? Self.gold : Color(white: 0.85))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(white: 0.18))
            }
            .lineLimit(1)
            .foregroundStyle(.white)
            .frame(height: labelHeight)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Self.gold, lineWidth: 1))
            .overlay(alignment: .trailing) {
                if editable && item != nil {
                    Image(systemName: "pencil").font(.caption2).foregroundStyle(Self.gold).padding(.trailing, 4)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { if enabled && editable { edit() } }
            GeometryReader { geo in
                let size = min(geo.size.width, geo.size.height)
                face(size)
                    .frame(width: size, height: size)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(drag(center: CGPoint(x: geo.size.width / 2, y: geo.size.height / 2), radius: size / 2))
                    .onChange(of: touched) { _, active in if !active { reset() } }
            }
        }
        .opacity(item == nil ? 0.32 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(item == nil)
        .accessibilityLabel(item?.name ?? "")
        .accessibilityValue(item?.value ?? "")
        .accessibilityHint("Glissez verticalement au centre ou tournez la couronne.")
        .accessibilityAction(named: "Saisir une valeur") { if enabled && editable { edit() } }
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            switch direction {
            case .increment: turn(1)
            case .decrement: turn(-1)
            @unknown default: break
            }
        }
    }

    private func face(_ size: CGFloat) -> some View {
        let gold = Self.gold
        return ZStack {
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.23), .black, .black],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().strokeBorder(gold.opacity(touched ? 1 : 0.55), lineWidth: 1.4))
            Circle().fill(.black)
                .overlay(Circle().strokeBorder(gold.opacity(0.32)))
                .padding(size * 0.11)
            Circle()
                .fill(LinearGradient(colors: [.black, Color(white: 0.21)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().strokeBorder(gold.opacity(0.30)))
                .padding(size * 0.23)
            if touched {
                Circle().trim(from: 0, to: 0.16).stroke(gold, lineWidth: 2)
                    .padding(size * 0.19).rotationEffect(.radians(phase))
            }
            ForEach(0..<4, id: \.self) { i in
                MAWheelMark(side: i % 2 == 1)
                    .fill(.black)
                    .overlay(MAWheelMark(side: i % 2 == 1).stroke(gold, lineWidth: max(0.8, size / 120)))
                    .frame(width: size * 0.115, height: size * 0.115)
                    .offset(y: -size * 0.404)
                    .rotationEffect(.degrees(Double(i * 90)))
            }
        }
    }

    private func reset() {
        previous = nil
        fraction = 0
    }

    private func drag(center: CGPoint, radius: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .local)
            .updating($touched) { _, state, _ in state = true }
            .onChanged { event in
                guard enabled, radius > 0 else { return }
                let old = previous ?? event.startLocation
                let new = event.location
                let a = CGVector(dx: old.x - center.x, dy: old.y - center.y)
                let b = CGVector(dx: new.x - center.x, dy: new.y - center.y)
                if previous == nil { vertical = hypot(a.dx, a.dy) < radius * 0.54 }
                previous = new
                if vertical {
                    fraction += EncoderState.steps(Double(old.y - new.y) / 3, fine: fine)
                } else {
                    guard min(hypot(a.dx, a.dy), hypot(b.dx, b.dy)) > radius * 0.24 else { return }
                    let angle = atan2(a.dx * b.dy - a.dy * b.dx, a.dx * b.dx + a.dy * b.dy)
                    guard abs(angle) < .pi / 2 else { return }
                    fraction += EncoderState.steps(Double(angle) * 50 / .pi, fine: fine)
                }
                let steps = Int(fraction)
                if steps != 0 {
                    fraction -= Double(steps)
                    phase += Double(steps) * .pi / 50
                    turn(steps)
                }
            }
            .onEnded { _ in reset() }
    }
}

private struct MAWheelMark: Shape {
    let side: Bool
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let inset = side ? w * 0.25 : 0
        path.move(to: CGPoint(x: rect.midX, y: 0))
        path.addLine(to: CGPoint(x: inset, y: w - 2 * inset))
        path.addLine(to: CGPoint(x: w - inset, y: w - 2 * inset))
        path.closeSubpath()
        if side { path.addRect(CGRect(x: 0, y: 0.75 * w, width: w, height: 0.20 * w)) }
        return path
    }
}
