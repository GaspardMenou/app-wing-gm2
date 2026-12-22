import SwiftUI

struct CommandPanel: View {
    @ObservedObject var desk: Desk
    @State private var showWheels = true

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
                    MAEncoders(desk: desk)
                        .frame(height: compact ? nil : min(270, area.size.height - 360))
                }
                if !compact || !showWheels {
                    Keypad(desk: desk).disabled(!desk.armed || !desk.ready)
                }
            }
        }
    }
}

struct ValuePad: View {
    let title: String
    let hint: String
    var signed = false
    var whole = false
    let accepts: (String) -> Bool
    let apply: (String) -> Void
    @State private var input = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(title).bold().lineLimit(1)
                Spacer()
                Button("Annuler") { dismiss() }
            }
            Text(hint).font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Text(input.isEmpty ? "—" : input.replacingOccurrences(of: ".", with: ","))
                .font(.title.monospacedDigit()).foregroundStyle(.yellow)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(6).background(.black, in: RoundedRectangle(cornerRadius: 5))
            ForEach(["789", "456", "123", ",0⌫"], id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(Array(row), id: \.self) { key in
                        Button(String(key)) { append(key) }
                            .disabled(key == "," && (whole || input.contains(".")))
                    }
                }
                .buttonStyle(DeskKeyStyle(emphatic: true)).frame(height: 44)
            }
            HStack {
                if signed {
                    Button("±") {
                        if input.hasPrefix("-") { input.removeFirst() } else { input = "-" + input }
                    }.frame(width: 76)
                }
                Button("Appliquer") {
                    guard accepts(input) else { return }
                    apply(input)
                    dismiss()
                }
                .disabled(!accepts(input))
            }.buttonStyle(DeskKeyStyle(selected: accepts(input), emphatic: true)).frame(height: 46)
        }
        .padding(16).frame(width: 300).presentationCompactAdaptation(.popover)
    }

    private func append(_ key: Character) {
        if key == "⌫" {
            if !input.isEmpty { input.removeLast() }
        } else if key == "," {
            if input.isEmpty || input == "-" { input += "0" }
            input += "."
        } else if input.count < 10 {
            input.append(key)
        }
    }
}
