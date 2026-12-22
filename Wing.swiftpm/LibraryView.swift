import SwiftUI

struct LibraryView: View {
    @ObservedObject var desk: Desk
    var target: ((String, String) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var numberPad = false

    private let categories = Desk.categories
    private var writable: Bool {
        desk.armed && desk.ready && (desk.libraryKind != "preset" || !desk.followPresets || desk.presetType != nil)
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Picker("Sélection", selection: Binding(
                    get: { desk.libraryKind },
                    set: { desk.browse($0, page: 0, category: desk.libraryCategory) }
                )) {
                    Text("Fixtures").tag("fixture")
                    Text("Groupes").tag("group")
                    Text("Presets").tag("preset")
                    Text("Effets").tag("effect")
                }
                .pickerStyle(.segmented)
                Button("Retour") { dismiss() }
                    .frame(minHeight: 44)
            }
            HStack {
                if desk.libraryKind == "preset" {
                    Menu {
                        ForEach(categories.indices, id: \.self) { category in
                            Button {
                                desk.choosePresetType(category)
                            } label: {
                                if category == desk.libraryCategory {
                                    Label(categories[category], systemImage: "checkmark")
                                } else {
                                    Text(categories[category])
                                }
                            }
                        }
                    } label: {
                        Label(categoryTitle, systemImage: desk.armed ? "chevron.down" : "lock")
                            .frame(minHeight: 44)
                    }
                    .disabled(!desk.armed || !desk.ready)
                } else {
                    Text(target == nil ? "Sélection" : desk.line).font(.headline).lineLimit(1)
                }
                Spacer()
                Button {
                    desk.browse(desk.libraryKind, page: desk.libraryPage - 1, category: desk.libraryCategory)
                } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Page précédente")
                .disabled(desk.libraryPage <= 0)
                Text("Page \(desk.libraryPage + 1)").monospacedDigit()
                Button {
                    desk.browse(desk.libraryKind, page: desk.libraryPage + 1, category: desk.libraryCategory)
                } label: {
                    Image(systemName: "chevron.right").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Page suivante")
                .disabled(desk.libraryPage >= 415)
            }
            GeometryReader { area in
                let columns = area.size.width >= 630 || area.size.height < 330 ? 6 : 4
                let rows = 24 / columns
                let height = max(44, (area.size.height - 6 * CGFloat(rows - 1)) / CGFloat(rows))
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns),
                              spacing: 6) {
                        ForEach(0..<24, id: \.self) { slot in
                            cell(slot, height: height)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .id("\(desk.libraryKind)-\(desk.libraryCategory)-\(desk.libraryPage)")
            }
            HStack {
                if !writable { Label("Lecture seule", systemImage: "lock").foregroundStyle(.mint) }
                Text(desk.libraryStatus).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 0)
            }.font(.caption)
            HStack {
                Button {
                    desk.clearSelection()
                } label: {
                    Label("Vider la sélection", systemImage: "xmark.circle")
                        .frame(minHeight: 32)
                }.buttonStyle(.bordered)
                Spacer()
                Button {
                    numberPad = true
                } label: {
                    Label("Par numéro", systemImage: "number").frame(minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .popover(isPresented: $numberPad) {
                    PoolNumberPad(title: targetTitle) { number in
                        if writable { choose(number: String(number)) }
                        numberPad = false
                    }
                }
            }
            .disabled(!writable)
        }
        .padding(14)
        .tint(.orange)
        .onAppear {
            desk.browse(desk.libraryKind, page: desk.libraryPage, category: desk.libraryCategory)
        }
        .onChange(of: writable) { _, allowed in
            if !allowed { numberPad = false }
        }
        .onChange(of: desk.libraryCategory) { _, _ in numberPad = false }
    }

    private func choose(number: String, slot: Int? = nil) {
        guard writable else { return }
        if let target {
            let prefix = desk.libraryKind == "preset" && !number.contains(".") ? "\(desk.libraryCategory)." : ""
            target(desk.libraryKind.capitalized, prefix + number)
            dismiss()
        } else if let slot { desk.pick(slot) }
        else if let n = Int(number) { desk.pickNumber(n) }
    }

    private var categoryTitle: String {
        if desk.followPresets && desk.presetType == nil { return "En attente de MA2" }
        let category = desk.libraryCategory
        guard categories.indices.contains(category) else { return "Catégorie" }
        return "\(category) · \(categories[category])"
    }

    private var targetTitle: String {
        switch desk.libraryKind {
        case "fixture": return "Fixture"
        case "group": return "Groupe"
        case "effect": return "Effet"
        case "preset": return "Preset \(categoryTitle)"
        default: return "Sélection"
        }
    }

    @ViewBuilder
    private func cell(_ slot: Int, height: CGFloat) -> some View {
        if let item = desk.libraryItems.first(where: { $0.slot == slot }) {
            Button {
                if writable { choose(number: item.number, slot: slot) }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(item.number).font(.caption.monospacedDigit().bold())
                        Spacer(minLength: 0)
                        if item.selected { Image(systemName: "checkmark.circle.fill").font(.caption) }
                    }.foregroundStyle(item.selected ? Color.black : Color.orange)
                    if !item.name.isEmpty {
                        Text(item.name).font(.subheadline.weight(.semibold))
                            .lineLimit(height < 66 ? 1 : 2).minimumScaleFactor(0.75)
                            .multilineTextAlignment(.leading)
                    }
                }
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading)
                .foregroundStyle(item.selected ? Color.black : Color.white)
                .background(item.selected ? Color.mint : Color(white: 0.18), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .disabled(!writable)
            .accessibilityAddTraits(item.selected ? .isSelected : [])
        } else if desk.libraryKind == "effect" || (target != nil && desk.libraryKind != "fixture") {
            let n = desk.libraryPage * 24 + slot + 1
            Button { choose(number: String(n)) } label: {
                Text("\(desk.libraryKind == "effect" ? "FX " : "")\(n)")
                    .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                    .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain).disabled(!writable || n > 9999)
        } else {
            RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.10))
                .frame(height: height).accessibilityHidden(true)
        }
    }
}

private struct PoolNumberPad: View {
    let title: String
    let onPick: (Int) -> Void
    @State private var digits = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.headline)
            HStack {
                Button("Annuler") { dismiss() }.frame(minHeight: 44)
                Spacer()
                Text(digits.isEmpty ? "1 – 9999" : digits).font(.title2.monospacedDigit())
            }
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(0..<4, id: \.self) { row in
                    GridRow {
                        ForEach(0..<3, id: \.self) { col in
                            let index = row * 3 + col
                            if index == 9 {
                                Button {
                                    if !digits.isEmpty { digits.removeLast() }
                                } label: {
                                    Image(systemName: "delete.left").frame(width: 52, height: 42)
                                }
                                .accessibilityLabel("Effacer le dernier chiffre")
                                .disabled(digits.isEmpty)
                            } else if index == 11 {
                                Button {
                                    if let number = Int(digits), (1...9999).contains(number) { onPick(number) }
                                } label: {
                                    Text("OK").frame(width: 52, height: 42)
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(digits.isEmpty)
                            } else {
                                let digit = index == 10 ? "0" : String(index + 1)
                                Button {
                                    digits += digit
                                } label: {
                                    Text(digit).font(.title3.bold()).frame(width: 52, height: 42)
                                }.disabled(digits.count >= 4 || (digit == "0" && digits.isEmpty))
                            }
                        }
                    }
                }
            }.buttonStyle(.bordered)
        }.padding(16).frame(width: 306)
    }
}
