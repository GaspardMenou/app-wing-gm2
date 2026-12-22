import SwiftUI

struct CommandPanel: View {
    @ObservedObject var desk: Desk
    @State private var fine = false
    @State private var showWheels = true
    private let groups = ["Position", "Dimmer", "Gobo", "Color", "Beam",
                          "Focus", "Control", "Shapers", "Video"]

    var body: some View {
        GeometryReader { area in
            let compact = area.size.height < 550
            VStack(spacing: 8) {
                if compact {
                    Picker("Command Wing", selection: $showWheels) {
                        Text("Encodeurs").tag(true)
                        Text("Clavier").tag(false)
                    }
                    .pickerStyle(.segmented)
                }
                if !compact || showWheels {
                    wheels(stacked: compact)
                        .frame(height: compact ? nil : min(226, area.size.height - 368))
                }
                if !compact || !showWheels {
                    Keypad(desk: desk).disabled(!desk.armed)
                }
            }
        }
    }

    private func wheels(stacked: Bool) -> some View {
        VStack(spacing: 6) {
            HStack {
                Menu {
                    ForEach(groups, id: \.self) { group in
                        Button {
                            desk.selectEncoderGroup(group)
                        } label: {
                            if group == desk.encoderGroup {
                                Label(group, systemImage: "checkmark")
                            } else {
                                Text(group)
                            }
                        }
                    }
                } label: {
                    HStack {
                        Image(systemName: "dial.medium")
                        Text(desk.encoderGroup).bold()
                        Image(systemName: "chevron.down").font(.caption)
                    }
                    .padding(.horizontal, 6)
                    .frame(minHeight: 44)
                }
                .disabled(!desk.armed)
                Spacer()
                Menu {
                    ForEach(["Value", "Fade", "Delay", "EffectForm", "EffectSpeed", "EffectSpeedgroup",
                             "EffectLow", "EffectHigh", "EffectPhase", "EffectWidth", "EffectFade",
                             "EffectDelay", "EffectAttack", "EffectDecay", "EffectID"], id: \.self) { layer in
                        Button(layer) { desk.selectLayer(layer) }
                    }
                } label: {
                    Text(desk.layer.replacingOccurrences(of: "Effect", with: "FX "))
                        .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.65)
                        .frame(minHeight: 44)
                }
                .disabled(!desk.armed)
                Picker("Précision", selection: $fine) {
                    Text("×1").tag(false)
                    Text("Fin").tag(true)
                }.pickerStyle(.segmented).frame(width: 100)
            }
            if desk.encoders.isEmpty {
                Text("Aucun attribut disponible")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Grid(horizontalSpacing: 4, verticalSpacing: 6) {
                    ForEach(0..<(stacked ? 2 : 1), id: \.self) { row in
                        GridRow {
                            ForEach(0..<(stacked ? 2 : 4), id: \.self) { column in
                                let slot = row * 2 + column
                                if slot < desk.encoders.count {
                                    let item = desk.encoders[slot]
                                    RotaryKnob(name: item.name, reading: item.value, fine: fine) { delta in
                                        desk.turn(item.id, steps: delta, fine: fine)
                                    }
                                    .id("\(desk.encoderGroup)-\(item.id)-\(item.name)-\(desk.armed)-\(fine)")
                                    .disabled(!desk.armed || item.name.isEmpty)
                                } else {
                                    Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
        .background(Color(white: 0.105), in: RoundedRectangle(cornerRadius: 10))
    }
}

// Relative encoders have no absolute end stops. Starting on the hub chooses
// vertical scrubbing. Starting on the ring chooses continuous angular motion.
private struct RotaryKnob: View {
    let name: String
    let reading: String
    let fine: Bool
    let turn: (Int) -> Void
    @Environment(\.isEnabled) private var enabled
    @GestureState private var touched = false
    @State private var previous: CGPoint?
    @State private var vertical = false
    @State private var fraction = 0.0
    @State private var phase = 0.0

    var body: some View {
        let tint = fine ? Color.mint : Color.orange
        VStack(spacing: 3) {
            Text(name).font(.subheadline.weight(.semibold))
            GeometryReader { geo in
                let size = min(geo.size.width, geo.size.height, 140)
                ZStack {
                    Circle().fill(Color(white: 0.045))
                    Circle()
                        .strokeBorder(tint.opacity(touched ? 1 : 0.65),
                                      style: StrokeStyle(lineWidth: 4, dash: [2, 4]))
                    Circle()
                        .fill(LinearGradient(colors: [Color(white: 0.32), Color(white: 0.125)],
                                             startPoint: .top, endPoint: .bottom))
                        .overlay(Circle().strokeBorder(.white.opacity(0.2)))
                        .padding(7)
                    Capsule().fill(tint)
                        .frame(width: 4, height: size * 0.16)
                        .offset(y: -size * 0.28)
                        .rotationEffect(.radians(phase))
                    Circle().fill(.black.opacity(0.42)).frame(width: size * 0.29, height: size * 0.29)
                }
                .frame(width: size, height: size)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(drag(center: CGPoint(x: geo.size.width / 2, y: geo.size.height / 2),
                              radius: size / 2))
                .onChange(of: touched) { _, active in if !active { reset() } }
            }
            Text(reading.isEmpty ? "—" : reading)
                .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                .foregroundStyle(tint)
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(enabled ? 1 : 0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(reading)
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            switch direction {
            case .increment: turn(1)
            case .decrement: turn(-1)
            @unknown default: break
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
                if previous == nil { vertical = hypot(a.dx, a.dy) < radius * 0.5 }
                previous = new
                let delta: Double
                if vertical {
                    delta = Double(old.y - new.y) / 3
                } else {
                    guard min(hypot(a.dx, a.dy), hypot(b.dx, b.dy)) > radius * 0.24 else { return }
                    // Signed shortest angle keeps the motion continuous through ±π.
                    delta = angularSteps(x0: a.dx, y0: a.dy, x1: b.dx, y1: b.dy)
                }
                fraction += delta
                let steps = Int(fraction)
                fraction -= Double(steps)
                if steps != 0 {
                    phase += Double(steps) * .pi / 50
                    turn(steps)
                }
            }
            .onEnded { _ in reset() }
    }
}

private func angularSteps(x0: CGFloat, y0: CGFloat, x1: CGFloat, y1: CGFloat) -> Double {
    let angle = atan2(x0 * y1 - y0 * x1, x0 * x1 + y0 * y1)
    guard abs(angle) < .pi / 2 else { return 0 }
    return Double(angle) * 50 / .pi
}
