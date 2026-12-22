import SwiftUI
import Foundation

private enum ConsolePaint {
    static let gold = Color(red: 0.87, green: 0.67, blue: 0.05)
    static let bg = Color(white: 0.098)
    static let edge = Color(white: 0.35)
}

struct DeskKeyStyle: ButtonStyle {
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
    @State private var showMaster = false
    @State private var blackout = false
    @State private var help = false
    @State private var helpEdit = false
    private var writable: Bool { desk.ready && desk.armed }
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
            if !ready { confirm = false; editor = false; chosen = nil; blackout = false; message = "" }
        }
        .onChange(of: desk.armed) { _, armed in
            if !armed { showMaster = false; confirm = false; editor = false; chosen = nil; blackout = false; message = "" }
        }
        .alert("Confirmer dans grandMA2", isPresented: $confirm) {
            Button("Annuler", role: .cancel) {}
            Button("Exécuter", role: .destructive) {
                guard writable, desk.line == dialogLine else { return }
                desk.submit(program: true)
            }
        } message: { Text(dialogLine) }

        .alert("Encodage", isPresented: $help) {
            Button("Fermer") {}
        } message: {
            Text("La connexion commence en lecture seule. Touche Activer pour commander. En mode MA2, les touches sont envoyées directement. At ×2 appelle Normal, Full donne 100 %. Assign ×2 renomme, ×3 colore. Touche ensuite un objet dans Sélection ou un bouton E sous les encodeurs. Esc annule la ligne.")
        }
    }

    private func openLibrary(_ kind: String) {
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
        guard !desk.line.isEmpty, !desk.canAssignKey else { return nil }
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
            Text("[\(desk.usingPanel ? "MA2" : desk.nativeKeys ? "Édition" : desk.modeTitle)]> \(prompt)").font(.system(.subheadline, design: .monospaced))
                .lineLimit(1).truncationMode(.head).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            if !desk.usingPanel {
                Button("⌫") { tap("⌫") }.frame(width: 42).buttonStyle(DeskKeyStyle())
                    .disabled(!writable || desk.line.isEmpty)
            }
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
        desk.select(Bank(page: desk.bank.page, first: desk.bank.first + 6 * step, count: 6))
    }

    private var right: some View {
        GeometryReader { area in
            let x = area.size.width / 9.5
            let y = area.size.height / 15
            ZStack(alignment: .topLeading) {
                Color.clear
                matrix([["Blind","Freeze","Prvw"],["Fix","Select","Off"],["Temp","Top","On"],
                        ["Time","Learn","Esc"],["Go −","Pause","Go +"]], x, y)
                    .offset(y: y)
                key("Réseau", x*2, y).offset(x: 4*x)
                key("Aide", x, y).offset(x: 6*x)
                matrix([["Assign","Align","Edit"],
                        ["View","Effect","Goto"],["Page","Macro","Preset"],
                        ["Sequ","Cue","Exec"],["Channel","Fixture","Group"]], x, y)
                    .offset(x: 4*x, y: y)
                key("Clear", x*2, y).offset(y: 6.15*y)
                key("Clear\nSel.", x*2, y).offset(y: 7.15*y)
                key("Update", x*2, y).offset(y: 8.15*y)
                matrix([["7","8","9","+"],["4","5","6","Thru"],
                        ["1","2","3","−"],["0",".","If","At"]], x, y)
                    .offset(x: x*3, y: y*6.15)
                key("Store", x*2, y).offset(y: y*9.45)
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
                key("Page +", x, y*1.6).offset(y: 11.4*y)
                key("Page −", x, y*1.6).offset(y: 13*y)
                Text(desk.connectionLabel)
                    .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.55)
                    .foregroundStyle(desk.ready ? Color.mint : Color.orange)
                    .frame(width: 3*x, height: y)
                VStack(spacing: 0) {
                    key("Masters", x*1.28, y*2)
                    key("Group", x*1.28, y*2, panel: true)
                    key("Fixture", x*1.28, y*2, panel: true)
                    key("Preset", x*1.28, y*2, panel: true)
                    key("Effect", x*1.28, y*2, panel: true)
                    key("Live\n6", x*1.28, y*2.5)
                    key("Live\n15", x*1.28, y*2.5)
                }
                .offset(x: x*8.22)
            }
        }
        .alert("Mettre le master à zéro ?", isPresented: $blackout) {
            Button("Annuler", role: .cancel) {}
            Button("Mettre à zéro", role: .destructive) {
                if masterEnabled { desk.setMaster(0, initial: true) }
            }
        } message: { Text("Le Grand Master de la console passera à 0 %. Pour le remonter, utilise le fader Grand.") }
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
        let local = ["Aide","Réseau","Masters","Live\n6","Live\n15","Page +","Page −"]
        let selected = !panel && desk.line.split(separator: " ").last.map(String.init) == title
        let big = title == "Please" || title.first?.isNumber == true
        let unavailable = (["B.O.", "Masters"].contains(title) && !masterEnabled) || (title == "Page −" && desk.bank.page == 0)
            || (title == "Page +" && desk.bank.page == 998) || (panel && !desk.ready)
        let shown = title == "Masters" ? "Grand\nMaster" : title == "Assign" && ["Label", "Appearance"].contains(desk.line) ? desk.line : title
        return Button(shown) {
            if panel {
                openLibrary(title.lowercased())
            } else { tap(title) }
        }
        .font(.system(size: min(big ? 20 : 15, w * (big ? 0.39 : 0.29)), design: .rounded))
        .buttonStyle(DeskKeyStyle(selected: selected, emphatic: big || title == "Clear"))
        .disabled(unavailable || (!writable && !local.contains(title) && !panel))
        .padding(1.3).frame(width: w, height: h)
    }

    private func tap(_ title: String) {
        message = ""
        switch title {
        case "Aide": help = true
        case "Réseau": desk.lock(); settings()
        case "Masters": showMaster = true
        case "B.O.": if masterEnabled { blackout = true }
        case "Live\n6": live(6)
        case "Live\n15": live(15)
        case "Clear\nSel.": desk.clearSelection()
        case "Page +", "Page −":
            let next = desk.bank.page + (title == "Page +" ? 1 : -1)
            if (0...998).contains(next) {
                desk.select(Bank(page: next, first: desk.bank.first, count: 6))
            }
        case "Please": validate()
        case "Esc": desk.press("Esc"); desk.last = ""
        default:
            let aliases = ["Go −":"GoBack","Go +":"Go","Highlt":"Highlight","Prvw":"Preview",
                           "Prev":"Previous","Sequ":"Sequence","−":"-"]
            desk.press(aliases[title] ?? title)
        }
    }

    private func validate(targeted: Bool = false) {
        guard writable else { return }
        let line = desk.line
        if desk.resolveAssignment() { return }
        if DeskLine.editor(line) {
            guard desk.panelVersion >= 1 else {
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
            desk.submit()
        }
    }

    private var masterEnabled: Bool { writable && desk.directValues && desk.line.isEmpty }

    private var masterFader: some View {
        VStack(spacing: 4) {
            Text("Grand").font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.55)
            Button(desk.masterRequest.map { "\($0) %" } ?? "Régler") { showMaster = true }
                .buttonStyle(DeskKeyStyle(selected: desk.masterRequest != nil)).frame(height: 44)
                .accessibilityLabel("Régler le Grand Master")
                .popover(isPresented: $showMaster) {
                    ValuePad(title: "Grand Master", hint: "Agit sur toute la console. Le fader affiche la dernière demande, sans retour de niveau MA2.",
                             whole: true, accepts: { Int($0).map { (0...100).contains($0) } ?? false }) {
                        if let value = Int($0) { desk.setMaster(value, initial: true) }
                    }
                }
            FaderTrack(level: desk.masterRequest.map { Double($0) / 100 }, running: false) {
                desk.setMaster(Int(($0 * 100).rounded()))
            }
            .disabled(desk.masterRequest == nil)
            Text(desk.masterRequest == nil ? "—" : "Demandé")
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.55)
        }
        .disabled(!masterEnabled)
        .onChange(of: masterEnabled) { _, enabled in if !enabled { showMaster = false; blackout = false } }
    }

    private var levelWheel: some View {
        DimmerWheel(desk: desk)
            .disabled(!writable || !desk.line.isEmpty)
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

private struct DimmerWheel: View {
    @ObservedObject var desk: Desk
    @State private var editing = false
    @State private var lastStep = 0
    @GestureState private var dragging = false

    var body: some View {
        VStack(spacing: 4) {
            Button("Dimmer  ·  At") { editing = true }
                .buttonStyle(DeskKeyStyle()).frame(height: 36)
                .popover(isPresented: $editing) {
                    ValuePad(title: "Dimmer", hint: "Niveau de la sélection MA2 · 0 à 100 %",
                             accepts: { Desk.validDimmer($0) }) {
                        desk.dimmer($0)
                    }
                }
            Text(desk.fine ? "＋   Fin   −" : "＋   ↕   −")
                .font(.headline).minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(ConsolePaint.gold)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(ConsolePaint.gold))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 3)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { event in
                        let step = Int(-event.translation.height / (desk.fine ? 15 : 3))
                        let delta = step - lastStep
                        lastStep = step
                        if delta != 0 { desk.nudgeDimmer(delta) }
                    })
                .onChange(of: dragging) { _, active in if !active { lastStep = 0 } }
                .accessibilityLabel("Glisser verticalement pour ajuster le dimmer")
        }
        .onChange(of: desk.armed) { _, armed in if !armed { editing = false } }
    }
}

struct AssignmentMenu: View {
    @ObservedObject var desk: Desk
    let target: Assignment
    @State private var part: Int
    @State private var function: String
    @State private var number = ""
    @State private var objectEditor: String?
    @Environment(\.dismiss) private var dismiss

    init(desk: Desk, target: Assignment) {
        self.desk = desk
        self.target = target
        _part = State(initialValue: target.key.map { $0 + 1 } ?? 0)
        _function = State(initialValue: target.function ?? "")
    }

    private var strip: Strip? { desk.strips.first { $0.id == target.index } }
    private var options: [String] {
        part == 0 ? Assignment.objects : part == 4 ? Assignment.faders : Assignment.buttons
    }
    private var command: String? { target.command(part: part, function: function, number: number) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Cible", selection: $part) {
                        Text("Objet").tag(0)
                        Text("Haut").tag(3)
                        Text("Milieu").tag(2)
                        Text("Bas").tag(1)
                        Text("Fader").tag(4)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: part) { _, _ in function = ""; number = "" }
                    if (1...3).contains(part), let strip {
                        LabeledContent("Bouton \(part)", value: strip.keys[part-1].title.isEmpty ? "—" : strip.keys[part-1].title)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
                        ForEach(options, id: \.self) { option in
                            Button(option) { function = option }
                                .buttonStyle(DeskKeyStyle(selected: option == function))
                                .frame(height: 44)
                        }
                    }
                    if part == 0 {
                        TextField("Numéro de l’objet", text: $number)
                            .keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                    }
                } header: {
                    Text(strip.flatMap { $0.name.isEmpty ? nil : $0.name } ?? "Exécuteur \(target.id)")
                }
                Section {
                    Button("Renommer") { objectEditor = "Label" }
                    Button("Couleur") { objectEditor = "Appearance" }
                } header: {
                    Text("Présentation")
                } footer: {
                    Text("Les fonctions disponibles dépendent de l’objet dans MA2.")
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(command ?? "Choisis une affectation").font(.body.monospaced()).lineLimit(2)
                    Text("Appliquer remplace l’affectation de la cible.").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding().background(.bar)
            }
            .navigationTitle("Assign · Exec \(target.id)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Appliquer") {
                        desk.applyAssignment(target, part: part, function: function, number: number)
                    }
                    .disabled(command == nil || strip == nil || !desk.armed || !desk.ready)
                }
            }
            .sheet(isPresented: Binding(get: { objectEditor != nil }, set: { if !$0 { objectEditor = nil } })) {
                let edit = (objectEditor ?? "Label") + " Executor " + target.id
                ObjectEditor(command: edit) { suffix in
                    guard desk.ready, desk.armed, desk.assignment?.id == target.id, strip != nil else { return }
                    desk.line = edit + " " + suffix
                    desk.submit(program: true)
                    desk.assignment = nil
                }
            }
        }
        .presentationDetents([.large])
    }
}
