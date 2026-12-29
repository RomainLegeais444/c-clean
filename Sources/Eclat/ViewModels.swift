import Foundation
import AppKit

@MainActor
final class CleanVM: ObservableObject {
    @Published var cats: [JunkCategory] = []
    @Published var scanning = false
    @Published var scanned = false
    @Published var status = ""
    @Published var lastResult: RemoveResult?
    /// Ce que macOS a refusé de supprimer au dernier nettoyage : décoché et signalé à l'analyse suivante.
    private var refused = Set<String>()

    var total: Int64 { cats.reduce(0) { $0 + $1.total } }
    var selectedTotal: Int64 { cats.reduce(0) { $0 + $1.selectedTotal } }
    /// Trouvé mais pas proposé : caches lourds à retélécharger, applis ouvertes, catégories à vérifier, refus.
    var keptTotal: Int64 { total - selectedTotal }
    var definitiveTotal: Int64 { cats.filter { $0.mode == .delete }.reduce(0) { $0 + $1.selectedTotal } }

    func scan() async {
        guard !scanning else { return }
        scanning = true
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
        let r = await Task.detached(priority: .userInitiated) {
            CleanEngine.scan(running: running) { s in Task { @MainActor in self.status = s } }
        }.value
        var marked = r
        for c in marked.indices {
            for i in marked[c].items.indices where refused.contains(marked[c].items[i].url.path) {
                marked[c].items[i].selected = false
                marked[c].items[i].note = "suppression refusée par macOS"
            }
        }
        cats = marked
        scanning = false
        scanned = true
        status = ""
    }

    func clean() async {
        let jobs = cats.map { c in (c.title, c.mode, c.items.filter { $0.selected }.map { (url: $0.url, size: $0.size) }) }.filter { !$0.2.isEmpty }
        scanning = true
        status = "Nettoyage en cours"
        let res = await Task.detached(priority: .userInitiated) { () -> RemoveResult in
            var all = RemoveResult()
            for j in jobs {
                let r = Remover.remove(j.2, mode: j.1, reason: j.0)
                all.freed += r.freed; all.count += r.count; all.errors += r.errors; all.failed += r.failed
            }
            return all
        }.value
        scanning = false
        lastResult = res
        refused = Set(res.failed.map { $0.path })
        await scan()
    }
}

@MainActor
final class BigVM: ObservableObject {
    @Published var files: [BigFile] = []
    @Published var scanning = false
    @Published var scanned = false
    @Published var seen = 0
    @Published var minMB = 100
    @Published var includeLibrary = false
    @Published var message = ""
    private var cancel = CancelFlag()

    var selectedTotal: Int64 { files.filter { $0.selected }.reduce(0) { $0 + $1.size } }

    func scan() async {
        guard !scanning else { return }
        scanning = true; seen = 0
        cancel = CancelFlag()
        let c = cancel, min = Int64(minMB) * 1_000_000, lib = includeLibrary
        files = await Task.detached(priority: .userInitiated) {
            BigFileScanner.scan(root: FS.home, minSize: min, includeLibrary: lib, cancel: c) { n in Task { @MainActor in self.seen = n } }
        }.value
        scanning = false; scanned = true
    }

    func stop() { cancel.cancel() }

    func trashSelected() async {
        let sel = files.filter { $0.selected }.map { (url: $0.url, size: $0.size) }
        let r = await Task.detached { Remover.remove(sel, mode: .trash, reason: "Gros fichiers") }.value
        let gone = Set(sel.map { $0.url }.filter { !FS.exists($0) })
        files.removeAll { gone.contains($0.url) }
        message = "\(plural(r.count, "élément", "éléments")) à la corbeille, \(FS.fmt(r.freed))" + (r.errors.isEmpty ? "" : ". \(r.errors.count) refus : \(r.errors.first ?? "")")
    }
}

@MainActor
final class DevVM: ObservableObject {
    @Published var items: [DevArtifact] = []
    @Published var scanning = false
    @Published var scanned = false
    @Published var message = ""
    private var cancel = CancelFlag()

    var selectedTotal: Int64 { items.filter { $0.selected }.reduce(0) { $0 + $1.size } }
    var total: Int64 { items.reduce(0) { $0 + $1.size } }

    func scan() async {
        guard !scanning else { return }
        scanning = true
        cancel = CancelFlag()
        let c = cancel
        items = await Task.detached(priority: .userInitiated) { DevPurge.scan(roots: DevPurge.defaultRoots, cancel: c) }.value
        scanning = false; scanned = true
    }

    func purge() async {
        let sel = items.filter { $0.selected }.map { (url: $0.url, size: $0.size) }
        scanning = true
        let r = await Task.detached { Remover.remove(sel, mode: .delete, reason: "Projets de dev") }.value
        scanning = false
        items.removeAll { !FS.exists($0.url) }
        message = "\(FS.fmt(r.freed)) libérés" + (r.errors.isEmpty ? "" : ". \(r.errors.count) refus : \(r.errors.first ?? "")")
    }
}

@MainActor
final class DupVM: ObservableObject {
    @Published var groups: [DupGroup] = []
    @Published var scanning = false
    @Published var scanned = false
    @Published var status = ""
    @Published var message = ""
    @Published var roots: [URL] = ["Downloads", "Documents", "Desktop", "Pictures", "Movies"].map(FS.h).filter(FS.isDir)
    private var cancel = CancelFlag()

    var wasted: Int64 { groups.reduce(0) { $0 + $1.wasted } }
    var selectedTotal: Int64 { groups.reduce(0) { t, g in t + g.size * Int64(g.files.filter { $0.selected }.count) } }

    func scan() async {
        guard !scanning else { return }
        scanning = true
        cancel = CancelFlag()
        let c = cancel, r = roots
        groups = await Task.detached(priority: .userInitiated) {
            DupScanner.scan(roots: r, minSize: 1_000_000, cancel: c) { s in Task { @MainActor in self.status = s } }
        }.value
        scanning = false; scanned = true; status = ""
    }

    func stop() { cancel.cancel() }

    func trashSelected() async {
        // Garde-fou : on garde toujours au moins un exemplaire par groupe.
        var sel: [(url: URL, size: Int64)] = []
        for g in groups {
            let chosen = g.files.filter { $0.selected }
            let keepOne = chosen.count == g.files.count ? Array(chosen.dropFirst()) : chosen
            sel += keepOne.map { (url: $0.url, size: g.size) }
        }
        let r = await Task.detached { Remover.remove(sel, mode: .trash, reason: "Doublons") }.value
        for i in groups.indices { groups[i].files.removeAll { !FS.exists($0.url) } }
        groups.removeAll { $0.files.count < 2 }
        message = "\(plural(r.count, "doublon", "doublons")) à la corbeille, \(FS.fmt(r.freed))" + (r.errors.isEmpty ? "" : ". \(r.errors.count) refus")
    }
}

@MainActor
final class AppsVM: ObservableObject {
    @Published var apps: [AppInfo] = []
    @Published var loading = false
    @Published var selected: AppInfo?
    @Published var leftovers: [JunkItem] = []
    @Published var orphans: [JunkItem] = []
    @Published var orphansScanned = false
    @Published var message = ""

    func load() async {
        guard !loading else { return }
        loading = true
        apps = await Task.detached(priority: .userInitiated) { AppsEngine.list() }.value
        loading = false
    }

    func select(_ app: AppInfo) async {
        selected = app
        leftovers = []
        let l = await Task.detached { AppsEngine.leftovers(for: app) }.value
        if selected?.id == app.id { leftovers = l }
    }

    func isRunning(_ app: AppInfo) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == app.bundleID && !app.bundleID.isEmpty }
    }

    func uninstall() async {
        guard let app = selected, !app.protected else { return }
        if isRunning(app) { message = "Quitte d'abord \(app.name), puis recommence."; return }
        let items = [(url: app.url, size: app.size)] + leftovers.filter { $0.selected }.map { (url: $0.url, size: $0.size) }
        let r = await Task.detached { Remover.remove(items, mode: .trash, reason: "Désinstallation de \(app.name)") }.value
        if FS.exists(app.url) {
            message = "macOS a refusé de déplacer \(app.name) (droits administrateur). Glisse-la à la corbeille depuis le Finder, les restes sont déjà retirés."
            FS.reveal(app.url)
        } else {
            message = "\(app.name) désinstallée : \(plural(r.count, "élément", "éléments")) à la corbeille, \(FS.fmt(r.freed))."
            apps.removeAll { $0.id == app.id }
            selected = nil
        }
    }

    func scanOrphans() async {
        loading = true
        orphans = await Task.detached { AppsEngine.orphans() }.value
        loading = false
        orphansScanned = true
    }

    func trashOrphans() async {
        let sel = orphans.filter { $0.selected }.map { (url: $0.url, size: $0.size) }
        let r = await Task.detached { Remover.remove(sel, mode: .trash, reason: "Restes d'applis désinstallées") }.value
        orphans.removeAll { !FS.exists($0.url) }
        message = "\(plural(r.count, "reste", "restes")) à la corbeille, \(FS.fmt(r.freed))" + (r.errors.isEmpty ? "" : ". \(r.errors.count) refus (accès complet au disque requis)")
    }
}

/// Analyse antivirus : gardée hors de l'écran, pour continuer quand on change de page.
@MainActor
final class AVScanVM: ObservableObject {
    @Published private(set) var startedAt: Date?
    @Published private(set) var stopping = false
    @Published private(set) var message = ""
    @Published private(set) var alert = false
    @Published private(set) var signatures: Date?

    private var handle: AVScan.Handle?
    private var quitObserver: NSObjectProtocol?
    var running: Bool { startedAt != nil }
    var signaturesOld: Bool { signatures.map { Date().timeIntervalSince($0) > AVScan.maxSignatureAge } ?? false }

    func refreshSignatures() { signatures = AVScan.signatureDate() }

    func run() async {
        guard !running else { return }
        refreshSignatures()
        guard signatures != nil else { return }
        let h = AVScan.Handle(), folder = FS.h("Downloads")
        handle = h; startedAt = Date(); stopping = false; message = ""; alert = false
        // Quitter l'appli arrête aussi ClamAV, sinon il continuerait seul.
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in h.stop() }
        let r = await Task.detached { AVScan.scan(folder: folder, handle: h) }.value
        if let o = quitObserver { NotificationCenter.default.removeObserver(o) }
        quitObserver = nil; handle = nil; startedAt = nil; stopping = false
        alert = !r.infected.isEmpty || r.error != nil
        message = Self.text(r, at: Date())
    }

    func stop() { stopping = true; handle?.stop() }

    static func text(_ r: AVScan.Result, at date: Date) -> String {
        var parts: [String] = []
        if !r.infected.isEmpty {
            parts.append("Attention, \(plural(r.infected.count, "menace", "menaces")) : " + r.infected.prefix(5).joined(separator: " ; ") + ". Rien n'est supprimé, à traiter à la main.")
        }
        if r.stopped { parts.append("Analyse arrêtée avant la fin : elle ne prouve pas que le dossier est sain.") }
        else if let e = r.error { parts.append(e) }
        else {
            let day = date.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "fr_FR")))
            parts.append("Analyse du \(day) : \(plural(r.scanned, "fichier vérifié", "fichiers vérifiés"))" + (r.infected.isEmpty ? ", aucun logiciel malveillant connu trouvé." : "."))
        }
        if r.tooBig > 0 { parts.append("\(plural(r.tooBig, "fichier", "fichiers")) de plus de \(AVScan.maxFileMB) Mo sans vérification.") }
        return parts.joined(separator: " ")
    }
}

@MainActor
final class SecurityVM: ObservableObject {
    let av = AVScanVM()
    @Published var checks: [SecCheck] = []
    @Published var scanning = false
    @Published var scanned = false
    @Published var launchItems: [LaunchItem] = []
    @Published var startupScanning = false
    @Published var startupScanned = false
    @Published var signatures: [AppSignature] = []
    @Published var sigScanning = false
    @Published var message = ""

    var score: Int { SecurityEngine.score(checks) }
    var issues: [SecCheck] { checks.filter { $0.status == .bad || $0.status == .warn } }
    var suspicious: [LaunchItem] { launchItems.filter { $0.suspicious } }

    func scan() async {
        guard !scanning else { return }
        scanning = true
        checks = await Task.detached { SecurityEngine.checks() }.value
        scanning = false; scanned = true
        let upd = await Task.detached { SecurityEngine.pendingUpdates() }.value
        updatesCheckedAt = Date()
        checks.removeAll { $0.id == "updates" }
        checks.append(upd)
    }

    private var updatesCheckedAt: Date?

    /// Relit les réglages de sécurité sans relancer la recherche de mises à jour (lente), sauf si elle date de plus de 30 minutes.
    /// Appelée quand C Clean revient au premier plan, par exemple au retour de Réglages Système.
    func refreshChecks() async {
        guard scanned, !scanning else { return }
        let fresh = await Task.detached { SecurityEngine.checks() }.value
        let previousUpdates = checks.first { $0.id == "updates" }
        checks = fresh + (previousUpdates.map { [$0] } ?? [])
        if (updatesCheckedAt ?? .distantPast) < Date().addingTimeInterval(-1800) {
            let upd = await Task.detached { SecurityEngine.pendingUpdates() }.value
            updatesCheckedAt = Date()
            checks.removeAll { $0.id == "updates" }
            checks.append(upd)
        }
    }

    func scanStartup() async {
        guard !startupScanning else { return }
        startupScanning = true
        launchItems = await Task.detached { StartupEngine.scan() }.value
        startupScanning = false; startupScanned = true
    }

    func scanSignatures() async {
        sigScanning = true
        signatures = await Task.detached { SignatureEngine.scan() }.value
        sigScanning = false
    }

    /// Désactive un élément de démarrage du compte : arrêt puis mise à la corbeille (récupérable).
    func disable(_ item: LaunchItem) async {
        guard item.userOwned else { return }
        let uid = getuid()
        let r = await Task.detached { () -> RemoveResult in
            Shell.run("/bin/launchctl", ["bootout", "gui/\(uid)/\(item.label)"], timeout: 8)
            return Remover.remove([(url: item.plist, size: 0)], mode: .trash, reason: "Démarrage : \(item.label)")
        }.value
        if r.errors.isEmpty { launchItems.removeAll { $0.id == item.id }; message = "\(item.label) désactivé (fichier dans la corbeille)." }
        else { message = r.errors.first ?? "" }
    }
}

enum Section: String, CaseIterable, Identifiable {
    case dashboard = "Tableau de bord", assistant = "Assistant IA"
    case clean = "Nettoyage", big = "Gros fichiers", explorer = "Explorateur d'espace", dup = "Doublons", dev = "Projets de dev"
    case apps = "Applications", startup = "Démarrage"
    case security = "Sécurité", monitor = "Moniteur", maintenance = "Maintenance", journal = "Journal"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.50percent"
        case .assistant: return "sparkles"
        case .clean: return "wand.and.stars"
        case .big: return "doc.badge.arrow.up"
        case .explorer: return "chart.bar.doc.horizontal"
        case .dup: return "doc.on.doc"
        case .dev: return "hammer"
        case .apps: return "square.grid.2x2"
        case .startup: return "power"
        case .security: return "lock.shield"
        case .monitor: return "waveform.path.ecg"
        case .maintenance: return "wrench.and.screwdriver"
        case .journal: return "list.bullet.rectangle"
        }
    }
    static let groups: [(String, [Section])] = [
        ("", [.dashboard, .assistant]),
        ("Espace", [.clean, .big, .explorer, .dup, .dev]),
        ("Applications", [.apps, .startup]),
        ("Protection et santé", [.security, .monitor, .maintenance, .journal]),
    ]
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    let clean = CleanVM(), big = BigVM(), dev = DevVM(), dup = DupVM(), apps = AppsVM(), sec = SecurityVM()
    let stats = SystemStats(), ai = AIService()
    @Published var section: Section = .dashboard
    @Published var fullScanRunning = false
    @Published var fullDisk = FS.hasFullDiskAccess

    init() {
        // Ouverture directe d'un écran : Eclat --section security
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--section"), i + 1 < a.count,
           let s = Section.allCases.first(where: { String(describing: $0) == a[i + 1] }) { section = s }
        // Analyse complète dès l'ouverture (lecture seule) : Eclat --scan
        if a.contains("--scan") { Task { await self.fullScan() } }
        // Retour dans C Clean (depuis Réglages Système, le Finder…) : les réglages et l'espace disque ont pu changer.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.appBecameActive() }
        }
    }

    func appBecameActive() {
        fullDisk = FS.hasFullDiskAccess
        stats.refresh()
        Task { await sec.refreshChecks() }
    }

    func fullScan() async {
        guard !fullScanRunning else { return }
        fullScanRunning = true
        fullDisk = FS.hasFullDiskAccess
        async let a: Void = clean.scan()
        async let b: Void = sec.scan()
        async let c: Void = sec.scanStartup()
        async let d: Void = big.scan()
        _ = await (a, b, c, d)
        fullScanRunning = false
    }

    /// Résumé compact de l'état du Mac, donné à l'IA comme contexte.
    func summary() -> String {
        var l: [String] = []
        l.append("Disque : \(FS.fmt(stats.diskFree)) libres sur \(FS.fmt(stats.diskTotal)). Mémoire utilisée : \(Int(stats.memRatio * 100)) %. Processeur : \(Int(stats.cpu * 100)) %. Allumé depuis \(stats.uptime).")
        if clean.scanned {
            l.append("Nettoyable au total : \(FS.fmt(clean.total)). Détail : " + clean.cats.filter { $0.total > 0 }.map { "\($0.title) \(FS.fmt($0.total))" }.joined(separator: " ; ") + ".")
        } else { l.append("Analyse de nettoyage pas encore lancée.") }
        if sec.scanned {
            l.append("Score de sécurité : \(sec.score) sur 100. " + (sec.issues.isEmpty ? "Aucun problème." : "Problèmes : " + sec.issues.map { "\($0.title) (\($0.detail))" }.joined(separator: " ; ")))
        } else { l.append("Analyse de sécurité pas encore lancée.") }
        if sec.startupScanned {
            l.append("Éléments de démarrage : \(sec.launchItems.count), dont \(sec.suspicious.count) à vérifier" + (sec.suspicious.isEmpty ? "." : " : " + sec.suspicious.prefix(5).map { "\($0.label) (\($0.signer))" }.joined(separator: ", ") + "."))
        }
        if big.scanned {
            l.append("Plus gros fichiers : " + big.files.prefix(8).map { "\(FS.pretty($0.url)) \(FS.fmt($0.size)), modifié \(FS.ago($0.modified))" }.joined(separator: " ; ") + ".")
        }
        if dev.scanned { l.append("Dépendances et builds de projets : \(FS.fmt(dev.total)) dans \(dev.items.count) dossiers.") }
        if dup.scanned { l.append("Doublons : \(FS.fmt(dup.wasted)) récupérables.") }
        if !fullDisk { l.append("L'accès complet au disque n'est pas accordé à C Clean : certaines zones ne sont pas visibles.") }
        return l.joined(separator: "\n")
    }
}
