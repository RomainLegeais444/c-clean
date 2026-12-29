import SwiftUI
import AppKit

// MARK: - Applications

struct AppsView: View {
    @ObservedObject var vm: AppsVM
    @State private var tab = 0
    @State private var query = ""
    @State private var confirm = false
    @State private var confirmOrphans = false

    var filtered: [AppInfo] { query.isEmpty ? vm.apps : vm.apps.filter { $0.name.localizedCaseInsensitiveContains(query) } }

    var body: some View {
        Page(title: "Applications", subtitle: "Désinstalle une appli avec tous ses restes, ou retrouve les restes d'applis déjà supprimées.") {
            Picker("", selection: $tab) { Text("Installées").tag(0); Text("Restes orphelins").tag(1) }.pickerStyle(.segmented).frame(width: 260)
        } content: {
            VStack(spacing: 0) {
                if tab == 0 { installed } else { orphans }
                if !vm.message.isEmpty {
                    ActionBar { Text(vm.message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true); Spacer() }
                }
            }
            .task { if vm.apps.isEmpty { await vm.load() } }
        }
    }

    private var installed: some View {
        HSplitView {
            VStack(spacing: 0) {
                if vm.loading && vm.apps.isEmpty { Busy(text: "Mesure des applications") }
                else {
                    List(filtered, selection: Binding(get: { vm.selected?.id }, set: { id in
                        if let app = vm.apps.first(where: { $0.id == id }) { Task { await vm.select(app) } }
                    })) { app in
                        HStack(spacing: 10) {
                            FileIcon(url: app.url, size: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(app.name).lineLimit(1)
                                Text(app.lastUsed == nil ? "jamais ouverte ou inconnue" : "ouverte \(FS.ago(app.lastUsed))").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(FS.fmt(app.size)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }.listStyle(.inset)
                }
            }.frame(minWidth: 330).searchable(text: $query, placement: .toolbar, prompt: "Rechercher une appli")
            Group {
                if let app = vm.selected { detail(app) }
                else { EmptyHint(icon: "square.grid.2x2", title: "Choisis une appli", text: "Tu verras tout ce qu'elle a laissé dans ta Bibliothèque avant de décider.") }
            }.frame(minWidth: 380)
        }
    }

    private func detail(_ app: AppInfo) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                FileIcon(url: app.url, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.title2.weight(.semibold))
                    Text(app.bundleID).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    Text("\(FS.fmt(app.size)) et \(FS.fmt(vm.leftovers.reduce(0) { $0 + $1.size })) de données").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(16)
            Divider()
            if app.protected {
                EmptyHint(icon: "lock", title: "Appli protégée par macOS", text: "Les applis système d'Apple ne se désinstallent pas.")
            } else {
                List {
                    SwiftUI.Section("Restes dans la Bibliothèque (\(vm.leftovers.count))") {
                        ForEach($vm.leftovers) { $l in FileRow(selected: $l.selected, url: l.url, size: l.size) }
                        if vm.leftovers.isEmpty { Text("Aucun reste trouvé.").foregroundStyle(.secondary) }
                    }
                }.listStyle(.inset)
                ActionBar {
                    Spacer()
                    Button { confirm = true } label: { Label("Désinstaller", systemImage: "trash") }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
                .confirmationDialog("Désinstaller \(app.name) ?", isPresented: $confirm) {
                    Button("Désinstaller", role: .destructive) { Task { await vm.uninstall() } }
                    Button("Annuler", role: .cancel) {}
                } message: { Text("L'appli et les restes cochés partent à la corbeille, donc récupérables.") }
            }
        }
    }

    private var orphans: some View {
        VStack(spacing: 0) {
            if vm.loading { Busy(text: "Recherche des restes") }
            else if !vm.orphansScanned {
                EmptyHint(icon: "shippingbox", title: "Restes d'applis désinstallées",
                          text: "Dossiers de la Bibliothèque dont l'appli n'existe plus. Règle prudente : tout éditeur encore présent sur le Mac est ignoré. Rien n'est coché d'office.",
                          action: "Chercher les restes") { Task { await vm.scanOrphans() } }
            }
            else if vm.orphans.isEmpty { EmptyHint(icon: "checkmark.circle", title: "Aucun reste", text: "Pas de dossier orphelin de plus de 1 Mo.") }
            else {
                List { ForEach($vm.orphans) { $o in FileRow(selected: $o.selected, url: o.url, size: o.size) } }.listStyle(.inset)
                ActionBar {
                    Text("Vérifie chaque ligne (bouton IA) : un outil en ligne de commande peut ressembler à un reste.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button { confirmOrphans = true } label: { Label("Mettre à la corbeille", systemImage: "trash") }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(!vm.orphans.contains { $0.selected })
                }
                .confirmationDialog("Mettre les restes cochés à la corbeille ?", isPresented: $confirmOrphans) {
                    Button("Mettre à la corbeille", role: .destructive) { Task { await vm.trashOrphans() } }
                    Button("Annuler", role: .cancel) {}
                }
            }
        }
    }
}

// MARK: - Démarrage

struct StartupView: View {
    @ObservedObject var vm: SecurityVM
    @State private var toDisable: LaunchItem?

    var body: some View {
        Page(title: "Démarrage", subtitle: "Programmes lancés automatiquement en arrière-plan. Un élément non signé ou dont le programme a disparu mérite un coup d'œil.") {
            Button("Éléments d'ouverture") { openSettings(Pane.loginItems) }
            Button { Task { await vm.scanStartup() } } label: { Label("Analyser", systemImage: "arrow.clockwise") }.disabled(vm.startupScanning)
        } content: {
            if vm.startupScanning { Busy(text: "Vérification des signatures") }
            else if !vm.startupScanned { EmptyHint(icon: "power", title: "Ce qui démarre sans toi", text: "Liste les agents et services installés par tes applis, avec leur éditeur vérifié par signature.", action: "Analyser") { Task { await vm.scanStartup() } } }
            else {
                VStack(spacing: 0) {
                    List(vm.launchItems) { it in
                        HStack(spacing: 10) {
                            Image(systemName: it.suspicious ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").foregroundStyle(it.suspicious ? Theme.warn : Theme.good)
                                .accessibilityLabel(it.suspicious ? "À vérifier" : "Rien à signaler")
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 6) {
                                    Text(it.label).lineLimit(1)
                                    Badge(text: it.scope)
                                    if !it.exists { Badge(text: "programme introuvable", color: Theme.warn) }
                                }
                                Text(it.program.isEmpty ? "aucun programme déclaré" : it.program).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            Text(it.signer).font(.callout).foregroundStyle(it.signer == "non signé" ? Theme.warn : .secondary).lineLimit(1)
                            RevealButton(url: it.plist)
                            Button("Désactiver") { toDisable = it }.disabled(!it.userOwned)
                                .help(it.userOwned ? "Arrête l'élément et met son fichier à la corbeille" : "Élément système : à retirer depuis le Finder avec ton mot de passe")
                        }.padding(.vertical, 2)
                    }.listStyle(.inset)
                    if !vm.message.isEmpty { ActionBar { Text(vm.message).foregroundStyle(.secondary); Spacer() } }
                }
                .confirmationDialog("Désactiver « \(toDisable?.label ?? "") » ?", isPresented: Binding(get: { toDisable != nil }, set: { if !$0 { toDisable = nil } })) {
                    Button("Désactiver", role: .destructive) { if let it = toDisable { Task { await vm.disable(it) } } }
                    Button("Annuler", role: .cancel) {}
                } message: { Text("Le fichier part à la corbeille : remets-le en place pour réactiver.") }
            }
        }
    }
}

// MARK: - Antivirus à la demande

private struct AVCard: View {
    @ObservedObject var vm: AVScanVM
    @State private var copied = false
    static let install = """
    brew install clamav
    cp "$(brew --prefix)/etc/clamav/freshclam.conf.sample" "$(brew --prefix)/etc/clamav/freshclam.conf"
    sed -i '' '/^Example/d' "$(brew --prefix)/etc/clamav/freshclam.conf"
    freshclam
    """

    var body: some View {
        Group {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Antivirus à la demande").font(.headline)
                    Spacer()
                    if vm.running {
                        Button(vm.stopping ? "Arrêt en cours" : "Arrêter") { vm.stop() }.disabled(vm.stopping)
                    } else if AVScan.binary != nil {
                        Button("Analyser Téléchargements") { Task { await vm.run() } }.disabled(vm.signatures == nil)
                    }
                }
                if AVScan.binary == nil {
                    Text("ClamAV, l'antivirus gratuit qu'utilise C Clean, n'est pas installé : aucune analyse n'est faite. Colle ces commandes dans le Terminal (il faut Homebrew).").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .top) {
                        Text(Self.install).font(.caption.monospaced()).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(copied ? "Copié" : "Copier") {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(Self.install, forType: .string); copied = true
                        }
                    }.padding(10).background(.quinary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    Text("Cherche les logiciels malveillants connus dans le dossier Téléchargements. Ce n'est pas une protection en continu.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    signatureLine
                }
                if let start = vm.startedAt {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Analyse en cours depuis \(Text(start, style: .timer).monospacedDigit()). Elle peut durer plusieurs minutes et continue si tu changes d'écran.")
                            .font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !vm.message.isEmpty {
                    Text(vm.message).font(.callout).foregroundStyle(vm.alert ? Theme.warn : Color.primary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear { vm.refreshSignatures() }
    }

    @ViewBuilder private var signatureLine: some View {
        if let d = vm.signatures {
            let day = d.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "fr_FR")))
            Text(vm.signaturesOld ? "Signatures du \(day), trop anciennes : lance freshclam dans le Terminal avant d'analyser." : "Signatures du \(day).")
                .font(.callout).foregroundStyle(vm.signaturesOld ? Theme.warn : Color.secondary).fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Signatures absentes : lance freshclam dans le Terminal, puis reviens sur cet écran.")
                .font(.callout).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Sécurité

struct SecurityView: View {
    @ObservedObject var vm: SecurityVM

    var body: some View {
        Page(title: "Sécurité", subtitle: "") {
            Button { Task { await vm.scan() } } label: { Label("Vérifier", systemImage: "arrow.clockwise") }.disabled(vm.scanning)
        } content: {
            if vm.scanning { Busy(text: "Vérification des protections") }
            else if !vm.scanned { EmptyHint(icon: "lock.shield", title: "Contrôle de sécurité", text: "Chiffrement, pare-feu, verrouillage, partages ouverts, mises à jour, signature des applis.", action: "Vérifier") { Task { await vm.scan() } } }
            else {
                Form {
                    SwiftUI.Section {
                        HStack(spacing: 16) {
                            Gauge(value: Double(vm.score), in: 0...100) { Text("Score") } currentValueLabel: { Text("\(vm.score)").monospacedDigit() }
                                .gaugeStyle(.accessoryCircularCapacity).tint(Theme.score(vm.score))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Score de sécurité sur 100").font(.headline)
                                Text(vm.issues.isEmpty ? "Aucun problème trouvé dans les réglages vérifiés." : "\(plural(vm.issues.count, "point", "points")) à traiter.").foregroundStyle(.secondary)
                            }
                        }
                    }
                    group("À traiter", vm.issues.sorted { $0.status == .bad && $1.status != .bad })
                    group("Impossible à vérifier", vm.checks.filter { $0.status == .unknown })
                    SwiftUI.Section("Analyses") {
                        AVCard(vm: vm.av)
                        appSignatures
                    }
                    group("En place", vm.checks.filter { $0.status == .ok })
                }.formStyle(.grouped)
            }
        }
    }

    @ViewBuilder private func group(_ title: String, _ checks: [SecCheck]) -> some View {
        if !checks.isEmpty { SwiftUI.Section(title) { ForEach(checks) { row($0) } } }
    }

    private func row(_ c: SecCheck) -> some View {
        HStack(spacing: 12) {
            Image(systemName: c.status == .ok ? "checkmark.circle.fill" : c.status == .unknown ? "questionmark.circle" : "exclamationmark.triangle.fill")
                .font(.title3).foregroundStyle(Theme.color(c.status)).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.title)
                Text(c.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if c.status != .ok && !c.advice.isEmpty { Text(c.advice).font(.callout).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer()
            if c.status != .ok, let p = c.pane { Button("Ouvrir le réglage") { openSettings(p) } }
        }
    }

    private var appSignatures: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Signature des applications installées").font(.headline)
                Spacer()
                Button(vm.sigScanning ? "Vérification en cours" : "Vérifier les applis") { Task { await vm.scanSignatures() } }.disabled(vm.sigScanning)
            }
            if vm.signatures.isEmpty {
                Text("Repère les applis que macOS n'accepterait pas aujourd'hui (non signées ou non notariées).").font(.callout).foregroundStyle(.secondary)
            } else {
                let rejected = vm.signatures.filter { !$0.accepted }
                Text("\(plural(vm.signatures.count, "appli vérifiée", "applis vérifiées")), \(plural(rejected.count, "non validée", "non validées")) par macOS.").font(.callout).foregroundStyle(.secondary)
                ForEach(rejected) { s in
                    HStack { FileIcon(url: s.url); Text(s.url.deletingPathExtension().lastPathComponent); Spacer(); Text(s.source).foregroundStyle(Theme.warn); RevealButton(url: s.url) }
                }
            }
        }
    }
}

// MARK: - Moniteur

struct MonitorView: View {
    @ObservedObject var stats: SystemStats

    var body: some View {
        Page(title: "Moniteur", subtitle: "Charge du Mac en direct et programmes les plus gourmands.") { EmptyView() } content: {
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 14) {
                        gauge("Processeur", stats.cpu, "\(ProcessInfo.processInfo.activeProcessorCount) cœurs")
                        gauge("Mémoire", stats.memRatio, "\(FS.fmtMem(stats.memUsed)) sur \(FS.fmtMem(stats.memTotal))")
                        gauge("Disque", stats.diskUsedRatio, "\(FS.fmt(stats.diskFree)) libres")
                    }
                    if let b = stats.battery {
                        Card {
                            HStack(spacing: 30) {
                                Label("Batterie", systemImage: "battery.75percent").font(.headline)
                                Text("Santé \(b.health) %").foregroundStyle(b.health >= 80 ? Color.primary : Theme.warn)
                                Text("\(b.cycles) cycles").foregroundStyle(.secondary)
                                Spacer()
                                Text("Allumé depuis \(stats.uptime)").foregroundStyle(.secondary)
                            }
                        }
                    }
                    Card {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Programmes les plus gourmands").font(.headline).padding(.bottom, 4)
                            ForEach(stats.top) { p in
                                HStack {
                                    Text(p.name == "Eclat" ? "C Clean" : p.name).lineLimit(1)
                                    Spacer()
                                    Text(String(format: "%.1f %%", p.cpu)).monospacedDigit().frame(width: 70, alignment: .trailing)
                                    Text(FS.fmtMem(p.mem)).monospacedDigit().foregroundStyle(.secondary).frame(width: 90, alignment: .trailing)
                                    Button("Quitter") { NSRunningApplication(processIdentifier: p.id)?.terminate() }
                                        .disabled(NSRunningApplication(processIdentifier: p.id)?.activationPolicy != .regular || p.name.lowercased().contains("claude"))
                                        .help(p.name.lowercased().contains("claude") ? "Claude : ferme-le toi-même pour ne rien perdre" : "Quitter ce programme")
                                }
                                if p.id != stats.top.last?.id { Divider() }
                            }
                        }
                    }
                }.padding(.horizontal, 20).padding(.bottom, 20)
            }
            .onAppear { stats.detailed = true; stats.refresh() }
            .onDisappear { stats.detailed = false }
        }
    }

    private func gauge(_ name: String, _ ratio: Double, _ value: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text(name).font(.callout).foregroundStyle(.secondary)
                Text("\(Int(ratio * 100)) %").font(.system(size: 30, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                SizeBar(ratio: ratio, color: Theme.load(ratio))
                Text(value).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Maintenance

struct MaintTask: Identifiable {
    let id: String
    let title: String
    let detail: String
    let icon: String
    let admin: Bool
    let command: String
}

struct MaintenanceView: View {
    static let tasks: [MaintTask] = [
        MaintTask(id: "dns", title: "Vider le cache DNS", detail: "Règle les sites qui ne chargent plus ou pointent au mauvais endroit.", icon: "network", admin: true,
                  command: "dscacheutil -flushcache; killall -HUP mDNSResponder"),
        MaintTask(id: "ram", title: "Libérer la mémoire inactive", detail: "Utile quand le Mac rame après une grosse session.", icon: "memorychip", admin: true, command: "purge"),
        MaintTask(id: "spotlight", title: "Reconstruire l'index Spotlight", detail: "Quand la recherche ne trouve plus tes fichiers. La réindexation prend du temps.", icon: "magnifyingglass", admin: true,
                  command: "mdutil -E /"),
        MaintTask(id: "ls", title: "Réparer le menu « Ouvrir avec »", detail: "Retire les doublons et applis fantômes du menu.", icon: "list.bullet", admin: false,
                  command: "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -r -f -domain local -domain user"),
        MaintTask(id: "ql", title: "Vider le cache des aperçus", detail: "Corrige les vignettes fausses ou vides dans le Finder.", icon: "eye", admin: false, command: "qlmanage -r cache"),
        MaintTask(id: "finder", title: "Relancer le Finder et le Dock", detail: "Débloque une interface figée sans redémarrer.", icon: "macwindow", admin: false, command: "killall Finder Dock"),
    ]
    @State private var running: String?
    @State private var results: [String: String] = [:]

    var body: some View {
        Page(title: "Maintenance", subtitle: "") { EmptyView() } content: {
            Form {
                SwiftUI.Section {
                    ForEach(Self.tasks) { t in
                        HStack(spacing: 12) {
                            Image(systemName: t.icon).font(.title3).foregroundStyle(Theme.accent).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) { Text(t.title); if t.admin { Badge(text: "administrateur") } }
                                Text(t.detail).font(.callout).foregroundStyle(.secondary)
                                if let r = results[t.id] { Text(r).font(.caption).foregroundStyle(r.hasPrefix("Fait") ? Theme.good : Theme.warn).lineLimit(2) }
                            }
                            Spacer()
                            if running == t.id { ProgressView().controlSize(.small) }
                            else { Button("Lancer") { run(t) }.disabled(running != nil) }
                        }
                    }
                } footer: {
                    Text("Les réparations marquées « administrateur » demandent ton mot de passe dans une fenêtre macOS.").foregroundStyle(.secondary)
                }
            }.formStyle(.grouped)
        }
    }

    private func run(_ t: MaintTask) {
        running = t.id
        Task {
            let r = await Task.detached { () -> (out: String, code: Int32) in
                if t.admin {
                    return Shell.run("/usr/bin/osascript", ["-e", "do shell script \"\(t.command)\" with administrator privileges"], timeout: 180)
                }
                return Shell.run("/bin/sh", ["-c", t.command], timeout: 120)
            }.value
            results[t.id] = r.code == 0 ? "Fait." : "Non effectué : " + r.out.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160)
            running = nil
        }
    }
}

// MARK: - Journal

struct JournalView: View {
    @ObservedObject var journal = Journal.shared

    var body: some View {
        Page(title: "Journal", subtitle: "Tout ce que C Clean a supprimé ou mis à la corbeille. \(FS.fmt(journal.totalFreed)) libérés depuis l'installation.") { EmptyView() } content: {
            if journal.entries.isEmpty { EmptyHint(icon: "list.bullet.rectangle", title: "Aucune opération", text: "Chaque suppression sera notée ici, avec sa date et son chemin.") }
            else {
                List(journal.entries.reversed()) { e in
                    HStack(spacing: 10) {
                        Image(systemName: e.ok ? (e.mode == "corbeille" ? "trash" : "xmark.bin") : "exclamationmark.triangle").foregroundStyle(e.ok ? Color.secondary : Theme.warn)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.path).lineLimit(1).truncationMode(.middle)
                            Text("\(e.reason), \(e.ok ? e.mode : "refusé"), \(e.date.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(FS.fmt(e.size)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }.listStyle(.inset)
            }
        }
    }
}

// MARK: - Assistant IA

struct AssistantView: View {
    @ObservedObject var ai: AIService
    @State private var input = ""
    static let ideas = ["Qu'est-ce que je peux supprimer sans risque ?", "Mon Mac est-il bien protégé ?", "Pourquoi mon disque est plein ?", "Explique-moi les éléments de démarrage à vérifier."]

    var body: some View {
        Page(title: "Assistant IA", subtitle: "Modèle d'Apple exécuté sur ce Mac : tes données ne sortent pas. Il connaît les résultats de tes analyses.") {
            Button("Nouvelle conversation") { ai.messages = [] }.disabled(ai.messages.isEmpty || ai.busy)
        } content: {
            VStack(spacing: 0) {
                if !ai.available { EmptyHint(icon: "sparkles", title: "IA locale indisponible", text: ai.unavailableReason) }
                else if ai.messages.isEmpty {
                    VStack(spacing: 14) {
                        EmptyHint(icon: "sparkles", title: "Pose ta question", text: "Lance d'abord une analyse complète depuis le tableau de bord pour des réponses précises.")
                        VStack(spacing: 8) {
                            ForEach(Self.ideas, id: \.self) { q in Button(q) { send(q) }.buttonStyle(.bordered) }
                        }.padding(.bottom, 30)
                    }
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(ai.messages) { m in
                                    HStack {
                                        if m.fromUser { Spacer(minLength: 80) }
                                        Group { if m.text.isEmpty { ProgressView().controlSize(.small) } else { Text(m.text).textSelection(.enabled) } }
                                            .padding(.horizontal, 12).padding(.vertical, 8)
                                            .background(m.fromUser ? Theme.accent.opacity(0.22) : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                                        if !m.fromUser { Spacer(minLength: 80) }
                                    }.id(m.id)
                                }
                            }.padding(24)
                        }
                        .onChange(of: ai.messages.last?.text) { if let id = ai.messages.last?.id { proxy.scrollTo(id, anchor: .bottom) } }
                    }
                }
                ActionBar {
                    TextField("Écris ta question", text: $input).textFieldStyle(.roundedBorder).onSubmit { send(input) }.disabled(!ai.available)
                    Button { send(input) } label: { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                        .buttonStyle(.borderless).disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || ai.busy || !ai.available)
                }
            }
        }
    }

    private func send(_ q: String) {
        let text = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !ai.busy else { return }
        input = ""
        Task { await ai.send(text, context: Store.shared.summary()) }
    }
}
