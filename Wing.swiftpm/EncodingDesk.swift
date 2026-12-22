import SwiftUI
import Foundation

private enum ConsolePaint {
    static let gold = Color(red: 0.87, green: 0.67, blue: 0.05)
    static let bg = Color(white: 0.098)
    static let edge = Color(white: 0.35)
}

private struct DeskKeyStyle: ButtonStyle {
    var selected = false
    var emphatic = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let active = configuration.isPressed || selected
        return configuration.label
            .fontWeight(emphatic ? .bold : .medium)
            .lineLimit(2).minimumScaleFactor(0.55).multilineTextAlignment(.center)
            .padding(.horizontal, 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(configuration.isPressed ? Color.black : selected ? Color.yellow : Color(white: 0.84))
            .background(configuration.isPressed ? ConsolePaint.gold : selected ? Color(white: 0.18) : Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(active ? .yellow : ConsolePaint.gold, lineWidth: 1))
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.48)
    }
}

struct EncodingDesk: View {
    @ObservedObject var desk: Desk
    let settings: () -> Void
    let live: (Int) -> Void
    @State private var library = false
    @State private var chosen: String?
    @State private var editor = false
    @State private var dialogLine = ""
    @State private var confirm = false
    @State private var message = ""
    @State private var master: Int?
    @State private var masterName = ""
    @State private var showMaster = false
    @State private var blackout = false
    @State private var help = false
    @State private var helpEdit = false
    private var writable: Bool { desk.ready && desk.armed }
    private let pools = ["group", "fixture", "preset", "effect"]
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width - 14
            let height = geo.size.height - 8
            HStack(spacing: 6) {
                left(height: height).frame(width: width * 0.59, height: height)
                right.frame(width: width * 0.41, height: height)
            }
            .padding(4)
            .font(.system(size: min(16, max(11, width / 83)), design: .rounded))
        }
        .background(ConsolePaint.bg.ignoresSafeArea())
        .fullScreenCover(isPresented: $library, onDismiss: {
            desk.endBrowsing()
            if let chosen, writable, !desk.line.isEmpty { useTarget(chosen) }
            chosen = nil
        }) {
            LibraryView(desk: desk, target: desk.line.isEmpty ? nil : choose)
        }
        .sheet(isPresented: $editor) {
            ObjectEditor(command: dialogLine) { suffix in
                guard writable, desk.line == dialogLine else { return }
                desk.line = dialogLine + " " + suffix
                desk.submit(program: true)
            }
        }
        .onChange(of: desk.ready) { _, ready in
            if !ready { master = nil; confirm = false; editor = false; chosen = nil; blackout = false; message = "" }
        }
        .onChange(of: desk.armed) { _, armed in
            if !armed { confirm = false; editor = false; chosen = nil; blackout = false; message = "" }
        }
        .alert("Confirmer dans grandMA2", isPresented: $confirm) {
            Button("Annuler", role: .cancel) {}
            Button("Exécuter", role: .destructive) {
                guard writable, desk.line == dialogLine else { return }
                desk.submit(program: true)
            }
        } message: { Text(dialogLine) }
        .sheet(isPresented: $showMaster) { masterSelection }
        .alert("Encodage", isPresented: $help) {
            Button("Fermer") {}
        } message: {
            Text("Réseau puis Activer. En mode MA2, les touches sont envoyées directement. At ×2 appelle Normal, Full donne 100 %. Assign ×2 renomme, ×3 colore. Touche ensuite un objet dans Sélection ou un bouton E sous les encodeurs. Esc annule la ligne.")
        }
    }

    private func openLibrary(_ kind: String) {
        if desk.usingPanel && !desk.line.isEmpty { desk.editLocally(desk.line) }
        if desk.libraryKind != kind { desk.libraryPage = 0 }
        desk.libraryKind = kind
        library = true
    }

    private func choose(_ kind: String, _ id: String) {
        chosen = DeskLine.targeting(kind, id, after: desk.line)
    }

    private func left(height: CGFloat) -> some View {
        let row = max(34, min(46, height * 0.058))
        return VStack(spacing: 4) {
            MAEncoders(desk: desk).frame(height: height * 0.302)
            HStack(spacing: 5) {
                Button("‹") { pageBank(-1) }.frame(width: 48).disabled(desk.bank.first == 0)
                Text("PAGE \(desk.bank.page+1)   ·   EXEC \(desk.bank.first+1) – \(desk.bank.first+6)")
                    .font(.subheadline.monospacedDigit().bold()).lineLimit(1).minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity)
                Button("›") { pageBank(1) }.frame(width: 48).disabled(desk.bank.first >= 84)
                Button { openLibrary("group") } label: {
                    Label("Sélection", systemImage: "square.grid.3x3")
                }.frame(maxWidth: 134)
            }
            .buttonStyle(DeskKeyStyle()).frame(height: row)
            HStack(spacing: 3) {
                ForEach(desk.bank.indices, id: \.self) { id in
                    if let strip = desk.strips.first(where: { $0.id == id }) {
                        Channel(desk: desk, strip: strip, compact: true, target: target(for: id))
                    } else {
                        Text("\(id+1)").foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(ConsolePaint.edge))
                    }
                }
            }
            .id("\(desk.bank.page)-\(desk.bank.first)-\(desk.armed)")
            .disabled(!writable)
            commandBar.frame(height: row)
        }
    }

    private func target(for id: Int) -> (() -> Void)? {
        guard !desk.line.isEmpty else { return nil }
        return {
            guard writable, !desk.line.isEmpty else { return }
            useTarget(DeskLine.targeting("Exec", "\(desk.bank.page+1).\(id+1)", after: desk.line))
        }
    }

    private func useTarget(_ command: String) {
        desk.editLocally(command)
        let first = command.split(separator: " ").first
        if ["Assign","Move","Copy"].contains(first.map(String.init) ?? "") &&
            !DeskLine.validEdit(command) { return }
        validate(targeted: true)
    }

    private var commandBar: some View {
        let status = message.isEmpty ? desk.last : message
        let prompt = desk.line.isEmpty ? status : desk.line
        return HStack(spacing: 6) {
            Circle().fill(writable ? Color.yellow : Color.gray).frame(width: 12, height: 12)
            Text("[\(desk.nativeKeys ? "MA2" : desk.demo ? "Démo" : "Local")]> \(prompt)").font(.system(.subheadline, design: .monospaced))
                .lineLimit(1).truncationMode(.head).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Button("⌫") { tap("⌫") }.frame(width: 42).buttonStyle(DeskKeyStyle())
            Button(desk.status) { desk.lock(); settings() }
                .frame(maxWidth: 102).buttonStyle(DeskKeyStyle(selected: desk.connected))
            Button(desk.armed ? "Verrouiller" : "Activer") {
                if desk.armed { desk.lock() } else { desk.arm() }
            }
            .frame(width: 84).buttonStyle(DeskKeyStyle(selected: !desk.armed, emphatic: true))
            .disabled(!desk.ready)
        }
        .padding(.leading, 7)
        .background(LinearGradient(colors: [Color(red: 0, green: 0.24, blue: 0.21), Color(red: 0, green: 0.38, blue: 0.34)], startPoint: .top, endPoint: .bottom))
    }

    private func pageBank(_ step: Int) {
        master = nil
        desk.select(Bank(page: desk.bank.page, first: desk.bank.first + 6 * step, count: 6))
    }

    private var right: some View {
        GeometryReader { area in
            let x = area.size.width / 9.5
            let y = area.size.height / 15
            ZStack(alignment: .topLeading) {
                Color.clear
                matrix([["Blind","Freeze","Prvw"],["Fix","Select","Off"],["Temp","Top","On"],
                        ["<<<","Learn",">>>"],["Go −","Pause","Go +"]], x, y)
                    .offset(y: y)
                matrix([["Tools","Setup","Help"],["Assign","Align","Edit"],
                        ["View","Effect","Goto"],["Page","Macro","Preset"],
                        ["Sequ","Cue","Exec"],["Channel","Fixture","Group"]], x, y)
                    .offset(x: 4*x)
                matrix([["Time","Esc"],["Edit","⌫"],["Update","Clear"]], x, y)
                    .offset(y: y*6.15)
                matrix([["7","8","9","+"],["4","5","6","Thru"],
                        ["1","2","3","−"],["0",".","If","At"]], x, y)
                    .offset(x: x*3, y: y*6.15)
                key("Store", x, y).offset(y: y*9.45)
                key("Full", x, y).offset(x: x*3, y: y*10.15)
                key("Please", x*2, y).offset(x: x*5, y: y*10.15)
                matrix([["Highlt","Solo","Up"],["Prev","Set","Next"]], x, y)
                    .offset(x: x*4, y: y*11.55)
                key("Down", x, y).offset(x: x*5, y: y*13.65)
                matrix([["Delete"],["Copy"],["Move"]], x, y*1.15)
                    .offset(x: 7.18*x, y: 1.95*y)
                key("B.O.", x, y).offset(x: 7.18*x, y: y*6.15)
                masterFader.frame(width: x-2, height: y*7.45)
                    .offset(x: x*7.18, y: y*7.35)
                levelWheel.frame(width: x*2.7, height: y*2.85)
                    .offset(x: 1.12*x, y: 11.6*y)
                key("List", x, y).offset(y: 13.65*y)
                key("Clear\nSel.", x, y).offset(y: 10.65*y)
                key("Page +", x, y).offset(y: 11.65*y)
                key("Page −", x, y).offset(y: 12.65*y)
                key(desk.armed ? "Lock" : "Activer", x*2, y).offset(x: x)
                Circle().fill(writable ? Color.yellow : Color.gray)
                    .frame(width: x*0.36, height: x*0.36)
                    .position(x: x/2, y: y/2)
                VStack(spacing: 0) {
                    key("Masters", x*1.28, y*1.5)
                    key("Group", x*1.28, y*1.5, panel: true)
                    key("Fixture", x*1.28, y*1.5, panel: true)
                    key("Preset", x*1.28, y*1.5, panel: true)
                    key("Effect", x*1.28, y*1.5, panel: true)
                    key("Live\n6", x*1.28, y*1.5)
                    key("Live\n15", x*1.28, y*1.5)
                    key("Page\n\(desk.bank.page+1)", x*1.28, y*1.5)
                    key("Réseau", x*1.28, y*1.5)
                    key(desk.demo ? "Démo" : desk.ready ? "onPC" : "Hors ligne", x*1.28, y*1.5)
                }
                .offset(x: x*8.22)
            }
        }
        .alert("Mettre le master à zéro ?", isPresented: $blackout) {
            Button("Annuler", role: .cancel) {}
            Button("Mettre à zéro", role: .destructive) {
                if let strip = mapped, writable { desk.move(strip.id, to: 0) }
            }
        } message: { Text("Cette action ramène l’exécuteur associé à 0 %. Pour le remonter, utilise le fader.") }
    }

    private func matrix(_ rows: [[String]], _ x: CGFloat, _ y: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(rows[r], id: \.self) { title in
                        key(title, x, y)
                    }
                }
            }
        }
    }

    private func key(_ title: String, _ w: CGFloat, _ h: CGFloat, panel: Bool = false) -> some View {
        let local = ["Activer","Lock","Tools","Setup","Help","Réseau","Masters","Live\n6","Live\n15",
                     "List","Démo","onPC","Hors ligne","Page +","Page −","Esc","⌫"]
        let selected = panel ? library && title.lowercased() == desk.libraryKind :
            title == "Activer" || title == "onPC" || title == "Démo" || desk.line.split(separator: " ").last.map(String.init) == title
        let big = title == "Please" || title.first?.isNumber == true
        let unavailable = title == "B.O." && mapped == nil || title == "Activer" && !desk.ready
        let shown = title == "Assign" && ["Label", "Appearance"].contains(desk.line) ? desk.line : title
        return Button(shown) {
            if panel {
                openLibrary(title.lowercased())
            } else { tap(title) }
        }
        .font(.system(size: min(big ? 20 : 15, w * (big ? 0.39 : 0.29)), design: .rounded))
        .buttonStyle(DeskKeyStyle(selected: selected, emphatic: big || title == "Clear"))
        .disabled(unavailable || (!writable && !local.contains(title) && !panel && !title.hasPrefix("Page\n")))
        .padding(1.3).frame(width: w, height: h)
    }

    private func tap(_ title: String) {
        message = ""
        switch title {
        case "Tools", "Help": help = true
        case "Setup", "Réseau", "Démo", "onPC", "Hors ligne": desk.lock(); settings()
        case "Lock": desk.lock()
        case "Activer": desk.arm()
        case "Masters": showMaster = true
        case "B.O.": if mapped != nil { blackout = true }
        case "Live\n6": live(6)
        case "Live\n15": live(15)
        case "List": openLibrary("group")
        case "Clear\nSel.": desk.clearSelection()
        case "Page +", "Page −":
            let next = desk.bank.page + (title == "Page +" ? 1 : -1)
            if (0...998).contains(next) {
                master = nil
                desk.select(Bank(page: next, first: desk.bank.first, count: 6))
            }
        case "Please": validate()
        case "Esc": desk.press("Esc"); desk.last = ""
        default:
            if title.hasPrefix("Page\n") { message = "Page + / Page −"; return }
            let aliases = ["Go −":"GoBack","Go +":"Go","Highlt":"Highlight","Prvw":"Preview",
                           "Prev":"Previous","Sequ":"Sequence","<<<":"GoBack",">>>":"Go","−":"-"]
            desk.press(aliases[title] ?? title)
        }
    }

    private func validate(targeted: Bool = false) {
        guard writable else { return }
        let line = desk.line
        if DeskLine.editor(line) {
            guard desk.demo || desk.panelVersion >= 1 else {
                desk.editLocally("")
                message = "Relais 0.5 requis"
                return
            }
            dialogLine = line
            editor = true
        } else if !targeted && desk.usingPanel {
            desk.press("Please")
        } else if DeskLine.isEdit(line) {
            guard DeskLine.validEdit(line) else { helpEdit = true; return }
            if line.hasPrefix("Delete ") {
                dialogLine = line
                confirm = true
            } else { desk.submit(program: true) }
        } else {
            if desk.demo {
                let parts = line.split(separator: " ")
                if parts.count == 2, let first = parts.first, let number = Int(parts[1]),
                   pools.contains(first.lowercased()), (1...9999).contains(number) {
                    desk.browse(first.lowercased(), page: min(415, (number-1)/24), category: desk.libraryCategory)
                    desk.pickNumber(number)
                    desk.endBrowsing()
                }
            }
            desk.submit()
        }
    }

    private var mapped: Strip? {
        guard let id = master else { return nil }
        return desk.strips.first { $0.id == id && $0.name == masterName && $0.level != nil }
    }

    private var masterSelection: some View {
        NavigationStack {
            List {
                Section {
                    Button("Aucun exécuteur associé") { master = nil; showMaster = false }
                    ForEach(desk.strips) { s in
                        Button {
                            master = s.id
                            masterName = s.name
                            showMaster = false
                        } label: {
                            HStack {
                                Text("Exec \(desk.bank.page+1).\(s.id+1)   \(s.name)")
                                Spacer()
                                if s.id == mapped?.id { Image(systemName: "checkmark") }
                            }
                        }.disabled(s.level == nil)
                    }
                } header: {
                    Text("Exécuteur de la banque visible")
                } footer: {
                    Text("Sur onPC, affecte d’abord le Grand Master à un exécuteur. Vérifie son numéro avant de le choisir ici. Le fader et B.O. pilotent uniquement cet exécuteur. L’association est effacée à la déconnexion ou au changement de banque.")
                }
            }
            .navigationTitle("Grand Master")
            .toolbar { Button("Fermer") { showMaster = false } }
        }
    }

    @ViewBuilder private var masterFader: some View {
        if let s = mapped, let level = s.level {
            VStack(spacing: 4) {
                Button("Exec\n\(s.id+1)") { showMaster = true }
                    .buttonStyle(DeskKeyStyle(selected: true)).frame(height: 40)
                Text(String(format: "%.0f%%", level * 100)).monospacedDigit().minimumScaleFactor(0.55).lineLimit(1)
                MasterSlide(level: level) { desk.move(s.id, to: $0) }
                    .id(s.id).disabled(!writable)
                Text("Master").lineLimit(1).minimumScaleFactor(0.55)
            }
        } else {
            Button { showMaster = true } label: {
                VStack(spacing: 8) {
                    Text("Grand")
                    Text("—")
                    Image(systemName: "plus.circle")
                    Text("Master")
                    Capsule().fill(Color(white: 0.28)).frame(width: 4)
                }
                .minimumScaleFactor(0.55).lineLimit(1).padding(.vertical, 8)
            }.buttonStyle(DeskKeyStyle())
        }
    }

    private var levelWheel: some View {
        AtWheel { level in
            guard writable else { return }
            let prefix = desk.line.components(separatedBy: " At ").first ?? ""
            let selection = prefix.hasPrefix("At ") || prefix == "At" ? "" :
                prefix.hasSuffix(" At") ? String(prefix.dropLast(3)) : prefix
            desk.editLocally(DeskLine.appending("At \(level)", to: selection))
        }
        .disabled(!writable)
        .alert("Commande incomplète", isPresented: $helpEdit) {
            Button("Fermer") {}
        } message: { Text("Précise l’objet et son numéro. Exemples possibles · Store Cue 1, Copy Group 1 At 2, Assign Sequence 1 At Exec 1.3.") }
    }
}

private struct ObjectEditor: View {
    let command: String
    let send: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var color = Color.orange
    @FocusState private var focused: Bool
    private var rename: Bool { command.hasPrefix("Label ") }

    var body: some View {
        NavigationStack {
            Form {
                Section(command) {
                    if rename {
                        TextField("Nouveau nom", text: $name)
                            .focused($focused).autocorrectionDisabled().onSubmit { apply() }
                        if !name.isEmpty && !DeskLine.validName(name) {
                            Text("48 caractères maximum. Utilise des lettres, chiffres, espaces ou tirets.")
                                .foregroundStyle(.orange)
                        }
                    } else {
                        ColorPicker("Couleur du cadre", selection: $color, supportsOpacity: false)
                        HStack {
                            ForEach([Color.red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink, .white], id: \.self) { swatch in
                                Button { color = swatch } label: {
                                    Circle().fill(swatch).frame(maxWidth: 44, minHeight: 40)
                                        .overlay { if color == swatch { Image(systemName: "checkmark").foregroundStyle(.black) } }
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .navigationTitle(rename ? "Renommer" : "Apparence")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Appliquer") { apply() }.disabled(rename && !DeskLine.validName(name))
                }
            }
            .onAppear { focused = rename }
        }
        .presentationDetents([.medium, .large])
    }

    private func apply() {
        if rename {
            guard DeskLine.validName(name) else { return }
            send("\"\(name.trimmingCharacters(in: .whitespaces))\"")
        } else {
            let rgb = color.resolve(in: EnvironmentValues())
            func percent(_ value: Float) -> Int { Int((min(1, max(0, value)) * 100).rounded()) }
            send("/r=\(percent(rgb.red)) /g=\(percent(rgb.green)) /b=\(percent(rgb.blue))")
        }
        dismiss()
    }
}

private struct MasterSlide: View {
    let level: Double
    let move: (Double) -> Void
    @GestureState private var active = false
    @State private var first: Double?
    @State private var local = 0.0

    var body: some View {
        GeometryReader { geo in
            let travel = max(1, geo.size.height - 26)
            let current = active ? local : level
            ZStack(alignment: .bottom) {
                Capsule().fill(Color(white: 0.3)).frame(width: 6)
                Capsule().fill(ConsolePaint.gold).frame(width: 4, height: travel * current + 13)
                RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.8))
                    .overlay(Rectangle().fill(Color.black).frame(height: 2))
                    .frame(height: 26).offset(y: -travel * current)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1)
                .updating($active) { _, flag, _ in flag = true }
                .onChanged { v in
                    if first == nil { first = level }
                    local = min(1, max(0, (first ?? level) - Double(v.translation.height / travel)))
                    move(local)
                })
            .onChange(of: active) { _, on in if !on { first = nil } }
        }
    }
}

private struct AtWheel: View {
    let update: (Int) -> Void
    @State private var start: Int?
    @State private var level = 50
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        GeometryReader { geo in
            let diameter = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().fill(Color.black).overlay(Circle().stroke(ConsolePaint.gold))
                Circle().fill(RadialGradient(colors: [.white, .yellow, ConsolePaint.gold, .black],
                                            center: UnitPoint(x: 0.34, y: 0.3), startRadius: 2, endRadius: diameter * 0.48))
                    .padding(diameter * 0.19)
                Text("At \(level)").bold().foregroundStyle(Color.black).minimumScaleFactor(0.6)
            }
            .frame(width: diameter, height: diameter)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(enabled ? 1 : 0.5)
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { v in
                    guard enabled else { return }
                    if start == nil { start = level }
                    level = min(100, max(0, (start ?? level) - Int(v.translation.height / 2)))
                    update(level)
                }
                .onEnded { _ in start = nil })
        }
        .accessibilityLabel("Préparer un niveau At à valider avec Please")
    }
}
