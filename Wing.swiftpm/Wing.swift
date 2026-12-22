import SwiftUI
import Network

@main
struct WingApp: App {
    var body: some Scene {
        WindowGroup { Surface().preferredColorScheme(.dark) }
    }
}

private let amber = Color(red: 1, green: 0.69, blue: 0.28)
private let mint = Color(red: 0.40, green: 0.91, blue: 0.75)
private let panel = Color(white: 0.105)

struct Surface: View {
    @StateObject private var desk = Desk()
    @State private var programming = true
    @State private var setup = false
    @State private var library = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        GeometryReader { geo in
            if !desk.validated {
                ConnectionSheet(desk: desk)
            } else if geo.size.width < 830 || geo.size.height < 500 {
                ContentUnavailableView("Agrandir Wing", systemImage: "ipad.landscape",
                                       description: Text("Utilise l’iPad en paysage et en plein écran."))
                    .onAppear { desk.lock() }
            } else if programming {
                EncodingDesk(desk: desk, settings: { setup = true }) { count in
                    if desk.bank.count != count {
                        desk.select(Bank(page: desk.bank.page, first: desk.bank.first / count * count, count: count))
                    }
                    programming = false
                }
            } else {
                VStack(spacing: 12) {
                    toolbar
                    HStack(spacing: 12) {
                        HStack(spacing: 5) {
                            ForEach(desk.bank.indices, id: \.self) { id in
                                if let strip = desk.strips.first(where: { $0.id == id }) {
                                    Channel(desk: desk, strip: strip)
                                } else {
                                    Text("—").frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .background(panel)
                                }
                            }
                        }
                        .id("\(desk.bank.page)-\(desk.bank.first)-\(desk.bank.count)-\(desk.armed)")
                        .disabled(!desk.armed)
                        if desk.bank.count == 6 {
                            CommandPanel(desk: desk)
                                .frame(width: geo.size.width * 0.45)
                        }
                    }
                    navigation
                }
                .padding(14)
            }
        }
        .background(Color(white: 0.045).ignoresSafeArea())
        .statusBarHidden(desk.validated)
        .tint(amber)
        .sheet(item: $desk.assignment) { target in
            AssignmentMenu(desk: desk, target: target)
        }
        .sheet(isPresented: $setup) {
            NavigationStack {
                Form {
                    LabeledContent("Relais", value: desk.ready ? desk.modeTitle : desk.status)
                    LabeledContent("Commandes", value: "Lecture seule")
                    Button("Déconnecter et changer de PC", role: .destructive) {
                        desk.close()
                    }
                }
                .navigationTitle("Connexion")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Fermer") { setup = false } }
            }
            .presentationDetents([.medium])
        }
        .onChange(of: desk.validated) { _, connected in
            if !connected {
                programming = true
                library = false
                setup = false
            }
        }
        .fullScreenCover(isPresented: $library, onDismiss: { desk.endBrowsing() }) {
            LibraryView(desk: desk)
        }
        .onChange(of: phase) { _, value in
            if value == .active { desk.resume() }
            else if value == .background { desk.suspend() }
            else { desk.pauseInput() }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 16) {
            Button {
                if desk.bank.count != 6 {
                    desk.select(Bank(page: desk.bank.page, first: desk.bank.first / 6 * 6, count: 6))
                }
                programming = true
            } label: {
                Label("Encodage", systemImage: "keyboard").font(.headline)
            }.foregroundStyle(amber)
            Picker("Surface", selection: Binding(get: { desk.bank.count }, set: { count in
                desk.select(Bank(page: desk.bank.page, first: desk.bank.first / count * count, count: count))
            })) {
                Text("Command Wing").tag(6)
                Text("Fader Wing").tag(15)
            }.pickerStyle(.segmented).frame(width: 290)
            Spacer()
            Button {
                desk.lock()
                setup = true
            } label: {
                Label(desk.connectionLabel, systemImage: desk.connected ? "wifi" : "network")
                    .lineLimit(1).minimumScaleFactor(0.7)
            }.foregroundStyle(desk.connected && desk.ready ? mint : amber)
            Button {
                if desk.armed { desk.lock() } else { desk.arm() }
            } label: {
                Label(desk.armed ? "Verrouiller" : "Activer", systemImage: desk.armed ? "lock.open" : "lock")
                    .frame(minWidth: 112, minHeight: 32)
            }.buttonStyle(.borderedProminent).tint(desk.armed ? panel : amber)
                .foregroundStyle(desk.armed ? Color.white : Color.black)
                .disabled(!desk.ready)
        }
    }

    private var navigation: some View {
        let bank = desk.bank
        return HStack {
            Stepper("Page \(bank.page + 1)", value: Binding(get: { bank.page }, set: {
                desk.select(Bank(page: $0, first: bank.first, count: bank.count))
            }), in: 0...998).frame(width: 205)
            Spacer()
            Button { library = true } label: {
                Label("Sélection", systemImage: "square.grid.3x3")
                    .frame(minHeight: 32)
            }
            .buttonStyle(.bordered)
            Text(desk.armed ? "COMMANDES ACTIVES" : "LECTURE SEULE")
                .font(.caption.bold()).foregroundStyle(desk.armed ? amber : mint)
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            Stepper("Exec \(bank.first + 1) – \(bank.first + bank.count)", value: Binding(get: {
                bank.first / bank.count
            }, set: {
                desk.select(Bank(page: bank.page, first: $0 * bank.count, count: bank.count))
            }), in: 0...(90 / bank.count - 1)).frame(width: 248)
        }.monospacedDigit()
    }
}

struct FaderTrack: View {
    let level: Double?
    let running: Bool
    let move: (Double) -> Void
    @State private var start: Double?
    @GestureState private var moving = false
    @State private var local = 0.0

    var body: some View {
        GeometryReader { geo in
            let levelValue = moving ? local : level ?? 0
            let travel = max(1, geo.size.height - 44)
            ZStack {
                ForEach(0..<11, id: \.self) { mark in
                    Rectangle().fill(Color.white.opacity(mark % 5 == 0 ? 0.38 : 0.16))
                        .frame(width: mark % 5 == 0 ? 35 : 22, height: 1)
                        .offset(y: travel * (CGFloat(mark) / 10 - 0.5))
                }
                Capsule().fill(.black).frame(width: 9, height: travel)
                Capsule().fill(running ? mint : amber).frame(width: 3, height: travel * levelValue)
                    .offset(y: travel * (1 - levelValue) / 2)
                if level != nil {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(LinearGradient(colors: [.white, .gray, Color(white: 0.86)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(height: 42)
                        .overlay(Rectangle().fill(.black).frame(height: 3))
                        .shadow(color: .black, radius: 3, y: 3)
                        .offset(y: travel * (0.5 - levelValue))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1)
                .updating($moving) { _, state, _ in state = true }
                .onChanged { drag in
                    guard let actual = level else { return }
                    if start == nil { start = actual }
                    local = min(1, max(0, (start ?? actual) - Double(drag.translation.height / travel)))
                    move(local)
                }
                .onEnded { _ in start = nil })
            .onChange(of: moving) { _, active in if !active { start = nil } }
        }
    }
}

struct Channel: View {
    @ObservedObject var desk: Desk
    let strip: Strip
    var compact = false
    var target: (() -> Void)? = nil
    @State private var editingLevel = false

    var body: some View {
        VStack(spacing: compact ? 3 : 5) {
            Capsule().fill(strip.running ? mint : Color.white.opacity(0.14)).frame(height: 4)
            Button {
                if let target { target() } else { desk.openAssignment(strip.id) }
            } label: {
                VStack(spacing: 2) {
                    Text("E\(strip.id + 1)").font(.caption.monospacedDigit().bold()).foregroundStyle(amber)
                    stripName.font(.caption.bold())
                }
                .frame(maxWidth: .infinity, minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Affectation de l’exécuteur")
            executionKey(2)
            executionKey(1)
            Button { editingLevel = true } label: {
                levelText(strip.level ?? 0).font(.system(.subheadline, design: .monospaced, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(strip.level == nil || !desk.line.isEmpty)
            .popover(isPresented: $editingLevel) {
                ValuePad(title: "Exec \(desk.bank.page+1).\(strip.id+1)", hint: "Niveau du fader · 0 à 100 %",
                         accepts: { Double($0).map { (0...100).contains($0) } ?? false }) {
                    if desk.line.isEmpty, let value = Double($0) { desk.move(strip.id, to: value / 100) }
                }
            }
            FaderTrack(level: strip.level, running: strip.running) { desk.move(strip.id, to: $0) }
                .disabled(!desk.line.isEmpty)
            executionKey(0)
        }
        .padding(compact ? 3 : 5).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(panel, in: RoundedRectangle(cornerRadius: 6))
    }

    private var stripName: some View {
        Text(strip.name.isEmpty ? "—" : strip.name).lineLimit(1).minimumScaleFactor(0.55)
            .frame(maxWidth: .infinity)
    }

    private func levelText(_ level: Double) -> some View {
        Text(strip.level == nil ? "—" : "\(Int((level * 100).rounded()))%")
            .lineLimit(1).minimumScaleFactor(0.65)
            .foregroundStyle(strip.running ? mint : amber)
    }

    @ViewBuilder private func executionKey(_ id: Int) -> some View {
        if desk.canAssignKey {
            Button("E\(strip.id + 1) · \(id+1)") { desk.openAssignment(strip.id, key: id) }
                .buttonStyle(DeskKeyStyle(selected: true)).frame(height: 44)
        } else if let target {
            Button(action: target) {
                Text("E\(strip.id + 1)").font(.caption.bold()).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(.yellow).background(Color(white: 0.21), in: RoundedRectangle(cornerRadius: 5))
            }.buttonStyle(.plain)
        } else if !desk.line.isEmpty {
            Text(strip.keys[id].title).font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 44)
        } else {
            holdKey(id)
        }
    }

    private func holdKey(_ id: Int) -> some View {
        let key = strip.keys[id]
        return HoldKey(key: key, primary: id == 0) { down in
            desk.button(strip.id, id, down: down)
        }
    }
}

struct HoldKey: View {
    let key: Key
    let primary: Bool
    let changed: (Bool) -> Void
    @GestureState private var pressed = false

    var body: some View {
        Text(key.title.isEmpty ? "—" : key.title)
            .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(pressed || key.active ? Color.black : primary ? mint : Color.white)
            .background(pressed || key.active ? mint : Color(white: primary ? 0.23 : 0.16),
                        in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(primary ? mint.opacity(0.7) : amber.opacity(0.55)))
            .gesture(DragGesture(minimumDistance: 0).updating($pressed) { _, state, _ in state = true })
            .onChange(of: pressed) { _, value in changed(value) }
            .onDisappear { if pressed { changed(false) } }
            .allowsHitTesting(!key.title.isEmpty)
    }
}

struct Keypad: View {
    @ObservedObject var desk: Desk
    let rows = [
        ["Fixture", "Group", "Preset", "Channel", "Exec"],
        ["Select", "Go", "GoBack", "Off", "Clear"],
        ["7", "8", "9", "+", "Thru"],
        ["4", "5", "6", "−", "At"],
        ["1", "2", "3", "Full", "Time"],
        ["0", ".", "Assign", "Esc", "Please"]
    ]

    var body: some View {
        VStack(spacing: 7) {
            VStack(alignment: .leading, spacing: 6) {
                Text(desk.last.isEmpty ? "LIGNE DE COMMANDE" : desk.last)
                    .font(.caption).foregroundStyle(.secondary)
                Text(desk.line.isEmpty ? "›" : "› " + desk.line)
                    .font(.title3.monospaced()).foregroundStyle(mint)
            }.lineLimit(1).truncationMode(.head).padding(12)
                .frame(maxWidth: .infinity, alignment: .leading).background(.black, in: RoundedRectangle(cornerRadius: 8))
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(rows[row], id: \.self) { title in
                        Button { tap(title) } label: {
                            Text(title).font(.headline).minimumScaleFactor(0.6).lineLimit(1)
                        }.buttonStyle(DeskKeyStyle(selected: title == "Please", emphatic: title.first?.isNumber == true))
                    }
                }
            }
        }
    }

    private func tap(_ title: String) {
        desk.press(title == "−" ? "-" : title)
    }
}

@MainActor
final class Discovery: ObservableObject {
    @Published var services = [NWEndpoint]()
    @Published var hint = "Recherche de WingRelay…"
    private var browser: NWBrowser?

    func start() {
        stop()
        let search = NWBrowser(for: .bonjour(type: "_wing-gm2._tcp", domain: "local."), using: .tcp)
        browser = search
        search.browseResultsChangedHandler = { [weak self, weak search] results, _ in
            Task { @MainActor in
                guard let self, let search, self.browser === search else { return }
                self.services = results.map(\.endpoint).sorted { relayName($0) < relayName($1) }
                self.hint = "Aucun relais trouvé. Vérifie le Wi-Fi et WingRelay."
            }
        }
        search.stateUpdateHandler = { [weak self, weak search] state in
            Task { @MainActor in
                guard let self, let search, self.browser === search else { return }
                switch state {
                case .failed, .waiting:
                    self.services = []
                    self.hint = "Vérifie l’accès au réseau local dans Réglages."
                default: break
                }
            }
        }
        search.start(queue: .main)
    }

    func stop() {
        browser?.cancel()
        browser = nil
        services = []
    }
}

func relayName(_ endpoint: NWEndpoint) -> String {
    if case .service(let name, _, _, _) = endpoint { return name }
    return String(describing: endpoint)
}

struct ConnectionSheet: View {
    enum Field: Hashable { case ip, code }
    @FocusState private var field: Field?
    @AppStorage("wing.useBackupKeyboard") private var backup = false
    @ObservedObject var desk: Desk
    @StateObject private var discovery = Discovery()
    @State private var selected: NWEndpoint?
    @State private var previousTarget: NWEndpoint?
    @State private var manual = false
    @State private var editingIP = false
    @State private var revealed = false
    @State private var pasteError = false
    @AppStorage("relay") private var ip = ""
    @State private var code = ""

    private var target: NWEndpoint? {
        if manual {
            guard let address = IPv4Address(ip) else { return nil }
            return .hostPort(host: .ipv4(address), port: 9072)
        }
        let services = discovery.services
        if services.count == 1 { return services.first }
        if let selected, services.contains(selected) { return selected }
        return nil
    }

    private var current: Binding<String> { editingIP ? $ip : $code }
    private var canConnect: Bool { !desk.canDisconnect && target != nil && code.count == 8 && code.utf8.allSatisfy { (48...57).contains($0) } }

    var body: some View {
        NavigationStack {
            HStack(alignment: .top, spacing: 18) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Wing", systemImage: "slider.vertical.3").font(.largeTitle.bold()).foregroundStyle(amber)
                        Text("Connexion au PC").font(.title2.bold())
                        Text("Choisis le PC de régie et saisis le code affiché dans Wing Relay.")
                            .foregroundStyle(.secondary)
                        Group {
                            relayPicker
                            if backup { entry(isIP: false) } else { nativeCode }
                            Button {
                                field = nil
                                backup.toggle()
                            } label: {
                                Label(backup ? "Clavier de l’iPad" : "Utiliser le pavé de secours",
                                      systemImage: backup ? "keyboard" : "square.grid.3x3")
                            }
                            .font(.subheadline)
                            .frame(minHeight: 40)
                        }.disabled(desk.canDisconnect)
                        if desk.canDisconnect {
                            HStack {
                                ProgressView()
                                Text("En attente des niveaux…").foregroundStyle(mint)
                                Spacer()
                                Button("Annuler") { desk.close() }
                            }.frame(minHeight: 48)
                        } else {
                            if !desk.status.isEmpty && desk.status != "Déconnecté" {
                                Text(desk.status).font(.subheadline).foregroundStyle(amber)
                            }
                            connectButton
                        }
                        Text("Utilise un réseau privé. Les échanges OSC ne sont pas chiffrés.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(4)
                }
                if backup {
                    fallbackPanel.disabled(desk.canDisconnect)
                }
            }
            .frame(maxWidth: backup ? 900 : 520, maxHeight: 500)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Terminé") { field = nil }
                }
            }
            .onAppear { discovery.start() }
            .onDisappear { discovery.stop() }
            .onChange(of: manual) { _, value in
                editingIP = value
                field = nil
                code = ""
                revealed = false
                pasteError = false
            }
            .onChange(of: target) { _, next in
                guard let next else { return }
                if let previousTarget, previousTarget != next { code = ""; revealed = false }
                previousTarget = next
            }
        }
        .tint(amber)
    }

    private var nativeCode: some View {
        let digits = Binding<String>(
            get: { code },
            set: { value in
                let clean = value.filter { !$0.isWhitespace }
                guard clean.count <= 8 && clean.utf8.allSatisfy({ (48...57).contains($0) }) else { return }
                code = clean
            }
        )
        return VStack(alignment: .leading, spacing: 6) {
            Text("Code de jumelage · \(code.count)/8").font(.caption.bold())
            HStack {
                Group {
                    if revealed { TextField("8 chiffres", text: digits) }
                    else { SecureField("8 chiffres", text: digits) }
                }
                .keyboardType(.numberPad)
                .focused($field, equals: .code)
                .font(.title2.monospacedDigit())
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Code de jumelage du PC")
                Button {
                    revealed.toggle()
                    field = .code
                } label: {
                    Image(systemName: revealed ? "eye.slash" : "eye").frame(width: 44, height: 44)
                }
                .accessibilityLabel(revealed ? "Masquer le code" : "Afficher le code")
            }
        }
    }

    private var nativeAddress: some View {
        TextField("Adresse IPv4 du PC", text: $ip)
            .keyboardType(.numbersAndPunctuation)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($field, equals: .ip)
            .textFieldStyle(.roundedBorder)
            .font(.title3.monospacedDigit())
            .submitLabel(.next)
            .onSubmit { field = .code }
            .onChange(of: ip) { _, next in
                let clean = next.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: ",", with: ".")
                if clean != next { ip = clean }
            }
    }

    private var fallbackPanel: some View {
        VStack(spacing: 8) {
            keypad
            HStack {
                PasteButton(payloadType: String.self) { values in
                    if let text = values.first { paste(text) }
                }
                Spacer()
                Button("Effacer") { current.wrappedValue = ""; pasteError = false }
                    .disabled(current.wrappedValue.isEmpty)
            }.frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, maxHeight: 390)
    }

    private var connectButton: some View {
        Button {
            guard canConnect, let target else { return }
            field = nil
            revealed = false
            desk.connect(endpoint: target, code: code)
        } label: {
            Label("Se connecter en lecture seule", systemImage: "lock")
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.borderedProminent).foregroundStyle(Color.black)
        .disabled(!canConnect)
        .padding(.bottom, 8)
    }

    @ViewBuilder private var relayPicker: some View {
        Picker("Relais Windows", selection: $manual) {
            Text("Bonjour").tag(false)
            Text("Adresse IP").tag(true)
        }.pickerStyle(.segmented)
        if manual {
            if backup { entry(isIP: true) } else { nativeAddress }
            if !ip.isEmpty && target == nil {
                Text("Adresse IPv4 incomplète ou incorrecte.").font(.caption).foregroundStyle(amber)
            }
        } else if discovery.services.isEmpty {
            Text(discovery.hint).font(.subheadline).foregroundStyle(.secondary)
        } else {
            if target == nil { Text("Sélectionne le PC de régie.").font(.subheadline) }
            ForEach(discovery.services, id: \.self) { endpoint in
                Button {
                    selected = endpoint
                } label: {
                    HStack {
                        Label(relayName(endpoint), systemImage: "desktopcomputer").lineLimit(2)
                        Spacer()
                        if target == endpoint { Image(systemName: "checkmark.circle.fill") }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }.foregroundStyle(target == endpoint ? mint : Color.white)
            }
        }
    }

    private func entry(isIP: Bool) -> some View {
        let focused = isIP == editingIP
        let digits = revealed ? code : String(repeating: "•", count: code.count)
        return HStack {
            Button {
                editingIP = isIP
                pasteError = false
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(isIP ? "IPv4 du PC" : "Code iPad · \(code.count)/8")
                        .font(.caption.bold()).foregroundStyle(focused ? amber : Color.secondary)
                    Text(isIP ? (ip.isEmpty ? "192.168.1.10" : ip) : digits + String(repeating: "–", count: 8 - code.count))
                        .monospaced().font(.title3).lineLimit(1).minimumScaleFactor(0.65)
                        .foregroundStyle(isIP && ip.isEmpty ? Color.secondary : Color.white)
                }
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
            }
            if !isIP {
                Button { revealed.toggle() } label: {
                    Image(systemName: revealed ? "eye.slash" : "eye").frame(width: 44, height: 44)
                }.accessibilityLabel(revealed ? "Masquer le code" : "Afficher le code")
            }
        }
        .padding(9).background(panel, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(focused ? amber : .clear).allowsHitTesting(false))
    }

    private var keypad: some View {
        VStack(spacing: 7) {
            Text(pasteError ? "Collage invalide" : editingIP ? "Saisir l’adresse IP" : "Saisir le code du PC")
                .font(.subheadline.bold()).foregroundStyle(pasteError ? amber : Color.secondary)
            ForEach(0..<4, id: \.self) { row in
                HStack(spacing: 7) {
                    ForEach(0..<3, id: \.self) { column in
                        padKey(["1","2","3","4","5","6","7","8","9",".","0","⌫"][row * 3 + column])
                    }
                }
            }
        }
    }

    private func padKey(_ symbol: String) -> some View {
        let input = current.wrappedValue
        let dot = symbol == "."
        let erase = symbol == "⌫"
        let disabled = erase ? input.isEmpty : input.count >= (editingIP ? 15 : 8)
            || (dot && (!editingIP || input.isEmpty || input.hasSuffix(".") || input.filter { $0 == "." }.count >= 3))
        return Button {
            pasteError = false
            if erase { current.wrappedValue = String(current.wrappedValue.dropLast()) }
            else if current.wrappedValue.count < (editingIP ? 15 : 8) { current.wrappedValue += symbol }
        } label: {
            Text(symbol).font(.title2.monospacedDigit().bold())
                .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
                .foregroundStyle(disabled ? Color.secondary : erase ? amber : Color.white)
                .background(panel, in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }
        .disabled(disabled)
        .accessibilityLabel(erase ? "Supprimer le dernier caractère" : symbol)
    }

    private func paste(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let valid = editingIP ? IPv4Address(value) != nil
            : value.count == 8 && value.allSatisfy { $0.isASCII && $0.isNumber }
        pasteError = !valid
        if valid { current.wrappedValue = value }
    }
}
