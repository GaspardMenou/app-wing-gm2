import SwiftUI
import Foundation

// Commands are composed locally. The relay checks the same restricted edit syntax.
enum DeskLine {
    static let edits: Set<String> = ["Store", "Update", "Assign", "Move", "Copy", "Delete", "Macro"]
    static func needsConfirmation(_ line: String) -> Bool {
        guard let first = line.split(separator: " ").first else { return false }
        return edits.contains(String(first))
    }
    static func validEdit(_ line: String) -> Bool {
        let n = #"[0-9]{1,5}(?:\.[0-9]{1,5}){0,2}"#
        let obj = "(?:Group|Preset|Exec|Sequence|Cue|Effect|View)"
        let pattern = "^(?:(?:Store|Update|Delete) \(obj) \(n)|Update|Macro \(n)|(?:Assign|Copy|Move) \(obj) \(n) At (?:\(obj) )?\(n))$"
        return line.range(of: pattern, options: .regularExpression) != nil
    }
    static func appending(_ token: String, to line: String) -> String {
        if token == "Esc" { return "" }
        if token == "⌫" {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.last?.isLetter == true {
                return text.split(separator: " ").dropLast().joined(separator: " ")
            }
            return String(text.dropLast()).trimmingCharacters(in: .whitespaces)
        }
        let join = (token.first?.isNumber == true || token == ".")
            && (line.last?.isNumber == true || line.last == ".")
        let updated = line + (line.isEmpty || join ? "" : " ") + token
        return updated.count <= 120 ? updated : line
    }
}

private enum ConsolePaint {
    static let gold = Color(red: 0.87, green: 0.67, blue: 0.05)
    static let bg = Color(white: 0.098)
    static let edge = Color(white: 0.35)
    static let aqua = Color(red: 0.37, green: 0.95, blue: 0.75)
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
    @State private var kind = "group"
    @State private var page = 0
    @State private var category = 2
    @State private var keyRow = 0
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
    private let titles = ["Group", "Fixture", "Preset", "Effect"]
    private let categories = ["All", "Dimmer", "Position", "Gobo", "Color", "Beam", "Focus", "Control", "Shapers", "Video"]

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
        .onAppear { browse() }
        .onDisappear { desk.endBrowsing() }
        .onChange(of: desk.demo) { _, _ in browse() }
        .onChange(of: desk.canDisconnect) { _, _ in browse() }
        .onChange(of: desk.ready) { _, ready in
            if !ready { master = nil; confirm = false; blackout = false; message = "" }
        }
        .onChange(of: desk.armed) { _, armed in
            if !armed { confirm = false; blackout = false; message = "" }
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
            Text("Touche le bouton réseau pour jumeler le PC, puis Activer. Les touches composent une ligne à valider avec Please. Esc efface la ligne. Les cases de la grille sélectionnent directement les objets si la ligne est vide. En bas, choisis la rangée de boutons des exécuteurs. Les écrans Live donnent accès aux faders.")
        }
    }

    private func browse() {
        desk.browse(kind, page: page, category: category)
    }

    private func left(height: CGFloat) -> some View {
        let row = max(34, min(46, height * 0.052))
        return VStack(spacing: 3) {
            MAEncoders(desk: desk).frame(height: height * 0.302)
            poolHeader.frame(height: row)
            poolCells
            commandBar.frame(height: row)
            executors.frame(height: height * 0.245)
        }
    }

    private var poolHeader: some View {
        HStack(spacing: 3) {
            ForEach(pools.indices, id: \.self) { i in
                Button(titles[i]) {
                    kind = pools[i]
                    page = 0
                    browse()
                }.buttonStyle(DeskKeyStyle(selected: kind == pools[i]))
            }
            if kind == "preset" {
                Menu(categories[category]) {
                    ForEach(categories.indices, id: \.self) { n in
                        Button(categories[n]) { category = n; page = 0; browse() }
                    }
                }.buttonStyle(DeskKeyStyle(selected: true))
            }
            Button("‹") { page -= 1; browse() }
                .buttonStyle(DeskKeyStyle()).frame(width: 40).disabled(page == 0)
            Text("\(page * 24 + 1)–\(min(9999, page * 24 + 24))")
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55).frame(maxWidth: 72)
            Button("›") { page += 1; browse() }
                .buttonStyle(DeskKeyStyle()).frame(width: 40).disabled(page >= 415)
        }
    }

    private var poolCells: some View {
        VStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 3) {
                    ForEach(0..<8, id: \.self) { c in
                        poolCell(slot: r * 8 + c)
                    }
                }
            }
        }
    }

    private func poolCell(slot: Int) -> some View {
        let item = desk.libraryItems.first(where: { $0.slot == slot })
        let n = page * 24 + slot + 1
        let numbered = kind == "effect" && n <= 9999
        let selected = item?.selected == true
        let number = item?.number ?? String(n)
        let active = item != nil || numbered
        return Button {
            if !desk.line.isEmpty {
                let keyword = kind.capitalized
                if desk.line.split(separator: " ").last.map(String.init) != keyword { tap(keyword) }
                tap(number)
            } else if item != nil { desk.pick(slot) }
            else if numbered { desk.pickNumber(n) }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 1) {
                    Text(n > 9999 ? "" : number).monospacedDigit().foregroundStyle(selected ? Color.yellow : Color.secondary)
                    Spacer(minLength: 0)
                    if selected { Circle().fill(Color.yellow).frame(width: 7, height: 7) }
                }
                Text(item?.name ?? (numbered ? "FX \(n)" : ""))
                    .fontWeight(.semibold).lineLimit(2).minimumScaleFactor(0.55)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(selected ? Color(white: 0.24) : active ? Color(white: 0.145) : Color(white: 0.105))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(selected ? Color.blue : ConsolePaint.edge, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .disabled(!writable || !active)
    }

    private var commandBar: some View {
        let status = message.isEmpty ? desk.last : message
        let prompt = desk.line.isEmpty ? (status.isEmpty ? desk.libraryStatus : status) : desk.line
        return HStack(spacing: 6) {
            Circle().fill(writable ? Color.yellow : Color.gray).frame(width: 12, height: 12)
            Text("[\(kind.capitalized)]> \(prompt)").font(.system(.subheadline, design: .monospaced))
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

    private var executors: some View {
        VStack(spacing: 3) {
            HStack(spacing: 3) {
                ForEach(desk.bank.indices, id: \.self) { id in
                    executor(id)
                }
            }
            HStack(spacing: 3) {
                Button("‹") { pageBank(-1) }.disabled(desk.bank.first == 0)
                Text("Exec \(desk.bank.first+1)–\(desk.bank.first+6)").lineLimit(1).minimumScaleFactor(0.65)
                Button("›") { pageBank(1) }.disabled(desk.bank.first >= 84)
                ForEach(0..<3, id: \.self) { n in
                    Button("Key \(n+1)") { keyRow = n }.buttonStyle(DeskKeyStyle(selected: n == keyRow))
                }
            }
            .buttonStyle(DeskKeyStyle())
            .frame(height: 37)
        }
    }

    private func pageBank(_ step: Int) {
        master = nil
        desk.select(Bank(page: desk.bank.page, first: desk.bank.first + 6 * step, count: 6))
    }

    @ViewBuilder private func executor(_ id: Int) -> some View {
        if let s = desk.strips.first(where: { $0.id == id }), s.keys.indices.contains(keyRow) {
            let key = keyRow
            VStack(spacing: 1) {
                HStack(spacing: 2) {
                    Text("\(id+1)")
                    Spacer(minLength: 0)
                    Text(s.level.map { String(format: "%.0f%%", $0 * 100) } ?? "—")
                }
                .monospacedDigit().padding(.horizontal, 3)
                Text(s.name.isEmpty ? "—" : s.name).lineLimit(1).minimumScaleFactor(0.55)
                    .foregroundStyle(s.running ? ConsolePaint.aqua : Color.white)
                HoldKey(key: s.keys[key], primary: s.running) { down in desk.button(id, key, down: down) }
                    .id("\(desk.bank.page)-\(id)-\(key)-\(desk.armed)")
                    .frame(maxHeight: .infinity).disabled(!writable)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(white: 0.13))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(ConsolePaint.edge))
        } else {
            Text("\(id+1)").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(ConsolePaint.edge))
        }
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
        let selected = panel ? title.lowercased() == kind :
            title == "Activer" || title == "onPC" || title == "Démo" || desk.line.split(separator: " ").last.map(String.init) == title
        let big = title == "Please" || title.first?.isNumber == true
        let unavailable = title == "B.O." && mapped == nil || title == "Activer" && !desk.ready
        return Button(title) {
            if panel {
                kind = title.lowercased()
                page = 0
                browse()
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
        case "List": kind = "group"; page = 0; browse()
        case "Clear\nSel.": desk.clearSelection()
        case "Page +", "Page −":
            let next = desk.bank.page + (title == "Page +" ? 1 : -1)
            if (0...998).contains(next) {
                master = nil
                desk.select(Bank(page: next, first: desk.bank.first, count: 6))
            }
        case "Please": validate()
        case "Clear" where !desk.line.isEmpty: desk.line = ""; desk.last = ""
        case "Esc": desk.line = ""; desk.last = ""
        default:
            if title.hasPrefix("Page\n") { message = "Page + / Page −"; return }
            let aliases = ["Go −":"GoBack","Go +":"Go","Highlt":"Highlight","Prvw":"Preview",
                           "Prev":"Previous","Sequ":"Sequence","<<<":"GoBack",">>>":"Go","−":"-"]
            let token = aliases[title] ?? title
            if desk.line.isEmpty && ["Clear","Previous","Next","Highlight","Solo","Blind","Freeze","Preview","Align"].contains(token) {
                desk.line = token
                desk.submit()
            } else {
                desk.line = DeskLine.appending(token, to: desk.line)
            }
        }
    }

    private func validate() {
        guard writable, !desk.line.isEmpty else { return }
        if DeskLine.needsConfirmation(desk.line) {
            guard DeskLine.validEdit(desk.line) else {
                desk.last = "Objet ou numéro manquant"
                message = "Vérifie la commande"
                helpEdit = true
                return
            }
            dialogLine = desk.line
            confirm = true
        } else {
            if desk.demo {
                let parts = desk.line.split(separator: " ")
                if parts.count == 2, let first = parts.first, let number = Int(parts[1]),
                   pools.contains(first.lowercased()), (1...9999).contains(number) {
                    kind = first.lowercased()
                    page = min(415, (number-1)/24)
                    browse()
                    desk.pickNumber(number)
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
            desk.line = DeskLine.appending("At \(level)", to: selection)
        }
        .disabled(!writable)
        .alert("Commande incomplète", isPresented: $helpEdit) {
            Button("Fermer") {}
        } message: { Text("Précise l’objet et son numéro. Exemples possibles · Store Cue 1, Copy Group 1 At 2, Assign Sequence 1 At Exec 1.3.") }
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
