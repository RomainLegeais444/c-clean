import SwiftUI

// MARK: - Gros fichiers

struct BigFilesView: View {
    @ObservedObject var vm: BigVM
    @State private var confirm = false

    var body: some View {
        Page(title: "Gros fichiers", subtitle: "Les fichiers les plus lourds de ton dossier personnel, du plus gros au plus petit.") {
            if vm.scanning { Button("Arrêter") { vm.stop() } }
            else { Button { Task { await vm.scan() } } label: { Label("Analyser", systemImage: "arrow.clockwise") }}
        } content: {
          VStack(spacing: 0) {
            HStack(spacing: 16) {
                Picker("Taille minimale", selection: $vm.minMB) {
                    Text("50 Mo").tag(50); Text("100 Mo").tag(100); Text("500 Mo").tag(500); Text("1 Go").tag(1000)
                }.fixedSize()
                Toggle("Inclure la Bibliothèque", isOn: $vm.includeLibrary).toggleStyle(.checkbox)
                Spacer()
            }.padding(.horizontal, 20).padding(.bottom, 10).disabled(vm.scanning)
            if vm.scanning { Busy(text: "\(vm.seen) éléments parcourus") }
            else if !vm.scanned { EmptyHint(icon: "doc.badge.arrow.up", title: "Trouve ce qui pèse lourd", text: "Vidéos oubliées, archives, machines virtuelles, modèles d'IA. Tout part à la corbeille, donc récupérable.", action: "Analyser") { Task { await vm.scan() } } }
            else if vm.files.isEmpty { EmptyHint(icon: "checkmark.circle", title: "Rien au-dessus de ce seuil", text: "Baisse la taille minimale pour voir plus de fichiers.") }
            else {
                VStack(spacing: 0) {
                    List { ForEach($vm.files) { $f in FileRow(selected: $f.selected, url: f.url, size: f.size, subtitle: "\(FS.pretty(f.url.deletingLastPathComponent())), modifié \(FS.ago(f.modified))") } }
                        .listStyle(.inset)
                    ActionBar {
                        Text(vm.message.isEmpty ? "\(vm.files.count) fichiers affichés" : vm.message).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Button { confirm = true } label: { Label("Mettre à la corbeille (\(FS.fmt(vm.selectedTotal)))", systemImage: "trash") }
                            .buttonStyle(.borderedProminent).controlSize(.large).disabled(vm.selectedTotal == 0)
                    }
                }
                .confirmationDialog("Mettre \(FS.fmt(vm.selectedTotal)) à la corbeille ?", isPresented: $confirm) {
                    Button("Mettre à la corbeille", role: .destructive) { Task { await vm.trashSelected() } }
                    Button("Annuler", role: .cancel) {}
                } message: { Text("Les fichiers restent récupérables tant que la corbeille n'est pas vidée.") }
            }
          }
        }
    }
}

// MARK: - Explorateur d'espace

@MainActor
final class ExplorerVM: ObservableObject {
    @Published var path: [URL] = [FS.home]
    @Published var nodes: [DiskNode] = []
    @Published var loading = false
    private var cache: [URL: [DiskNode]] = [:]

    var current: URL { path.last ?? FS.home }
    var total: Int64 { nodes.reduce(0) { $0 + $1.size } }

    func load(force: Bool = false) async {
        let dir = current
        if !force, let c = cache[dir] { nodes = c; return }
        loading = true
        let r = await Task.detached(priority: .userInitiated) { DiskExplorer.children(of: dir) }.value
        cache[dir] = r
        if current == dir { nodes = r }
        loading = false
    }

    func enter(_ u: URL) async { path.append(u); await load() }
    func go(to index: Int) async { path = Array(path.prefix(index + 1)); await load() }

    func trash(_ n: DiskNode) async {
        _ = await Task.detached { Remover.remove([(url: n.url, size: n.size)], mode: .trash, reason: "Explorateur") }.value
        cache = [:]
        await load(force: true)
    }
}

struct ExplorerView: View {
    @StateObject private var vm = ExplorerVM()
    @State private var toTrash: DiskNode?
    @State private var selected: DiskNode.ID?

    var body: some View {
        Page(title: "Explorateur d'espace", subtitle: "Descends dossier par dossier pour voir où part la place.") {
            Button { Task { await vm.load(force: true) } } label: { Label("Recalculer", systemImage: "arrow.clockwise") }.disabled(vm.loading)
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(vm.path.enumerated()), id: \.offset) { i, u in
                            if i > 0 { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                            Button(i == 0 ? "Dossier personnel" : u.lastPathComponent) { Task { await vm.go(to: i) } }
                                .buttonStyle(.borderless).fontWeight(i == vm.path.count - 1 ? .semibold : .regular)
                        }
                        Spacer()
                        Text(FS.fmt(vm.total)).monospacedDigit().foregroundStyle(.secondary)
                    }.padding(.horizontal, 20).padding(.vertical, 10)
                }
                Divider()
                if vm.loading { Busy(text: "Mesure de \(vm.current.lastPathComponent)") }
                else if vm.nodes.isEmpty { EmptyHint(icon: "folder", title: "Dossier vide ou illisible", text: "macOS peut bloquer certains dossiers tant que l'accès complet au disque n'est pas accordé.") }
                else {
                    List(vm.nodes, selection: $selected) { n in
                        HStack(spacing: 10) {
                            FileIcon(url: n.url)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(n.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                                SizeBar(ratio: Double(n.size) / Double(max(1, vm.nodes.first?.size ?? 1)))
                            }
                            Text(FS.fmt(n.size)).monospacedDigit().foregroundStyle(.secondary).frame(width: 90, alignment: .trailing)
                            ExplainButton(url: n.url, size: n.size)
                            RevealButton(url: n.url)
                            Button { toTrash = n } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                                .disabled(!Remover.allowed(n.url)).help("Mettre à la corbeille")
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(n.isDir ? Color.secondary : Color.clear)
                        }
                        .padding(.vertical, 3)
                    }
                    .listStyle(.inset)
                    .contextMenu(forSelectionType: DiskNode.ID.self) { ids in
                        if let n = vm.nodes.first(where: { ids.contains($0.id) }) {
                            if n.isDir { Button("Ouvrir ici") { Task { await vm.enter(n.url) } } }
                            Button("Afficher dans le Finder") { FS.reveal(n.url) }
                            Divider()
                            Button("Mettre à la corbeille…") { toTrash = n }.disabled(!Remover.allowed(n.url))
                        }
                    } primaryAction: { ids in
                        if let n = vm.nodes.first(where: { ids.contains($0.id) }), n.isDir { Task { await vm.enter(n.url) } }
                    }
                    Text("Double-clic sur un dossier pour y entrer.").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.vertical, 8)
                }
            }
            .task { if vm.nodes.isEmpty { await vm.load() } }
            .confirmationDialog("Mettre « \(toTrash?.url.lastPathComponent ?? "") » à la corbeille ?", isPresented: Binding(get: { toTrash != nil }, set: { if !$0 { toTrash = nil } })) {
                Button("Mettre à la corbeille", role: .destructive) { if let n = toTrash { Task { await vm.trash(n) } } }
                Button("Annuler", role: .cancel) {}
            } message: { Text("\(FS.fmt(toTrash?.size ?? 0)), récupérable depuis la corbeille.") }
        }
    }
}

// MARK: - Doublons

struct DuplicatesView: View {
    @ObservedObject var vm: DupVM
    @State private var confirm = false

    var body: some View {
        Page(title: "Doublons", subtitle: "Fichiers strictement identiques (contenu comparé octet par octet). Le plus ancien est gardé par défaut.") {
            if vm.scanning { Button("Arrêter") { vm.stop() } }
            else { Button { Task { await vm.scan() } } label: { Label("Chercher", systemImage: "arrow.clockwise") }}
        } content: {
            if vm.scanning { Busy(text: vm.status.isEmpty ? "Recherche en cours" : vm.status) }
            else if !vm.scanned {
                EmptyHint(icon: "doc.on.doc", title: "Chercher les doublons",
                          text: "Dossiers analysés : " + vm.roots.map { $0.lastPathComponent }.joined(separator: ", ") + ". Fichiers de plus de 1 Mo.", action: "Chercher") { Task { await vm.scan() } }
            }
            else if vm.groups.isEmpty { EmptyHint(icon: "checkmark.circle", title: "Aucun doublon", text: "Aucun fichier identique de plus de 1 Mo dans ces dossiers.") }
            else {
                VStack(spacing: 0) {
                    List {
                        ForEach($vm.groups) { $g in
                            SwiftUI.Section("\(g.files.count) copies de \(FS.fmt(g.size)), \(FS.fmt(g.wasted)) récupérables") {
                                ForEach($g.files) { $f in
                                    FileRow(selected: $f.selected, url: f.url, size: g.size,
                                            subtitle: "\(FS.pretty(f.url.deletingLastPathComponent())), modifié \(FS.ago(f.modified))",
                                            badge: f.id == g.files.first?.id ? "original" : "")
                                }
                            }
                        }
                    }.listStyle(.inset)
                    ActionBar {
                        Text(vm.message.isEmpty ? "\(vm.groups.count) groupes, \(FS.fmt(vm.wasted)) en double" : vm.message).foregroundStyle(.secondary)
                        Spacer()
                        Button { confirm = true } label: { Label("Mettre à la corbeille (\(FS.fmt(vm.selectedTotal)))", systemImage: "trash") }
                            .buttonStyle(.borderedProminent).controlSize(.large).disabled(vm.selectedTotal == 0)
                    }
                }
                .confirmationDialog("Mettre les doublons cochés à la corbeille ?", isPresented: $confirm) {
                    Button("Mettre à la corbeille", role: .destructive) { Task { await vm.trashSelected() } }
                    Button("Annuler", role: .cancel) {}
                } message: { Text("Un exemplaire de chaque fichier est toujours conservé.") }
            }
        }
    }
}

// MARK: - Projets de développement

struct DevView: View {
    @ObservedObject var vm: DevVM
    @State private var confirm = false

    var body: some View {
        Page(title: "Projets de dev", subtitle: "Dépendances et produits de build régénérables (node_modules, .build, target, environnements Python).") {
            Button { Task { await vm.scan() } } label: { Label("Analyser", systemImage: "arrow.clockwise") }.disabled(vm.scanning)
        } content: {
            if vm.scanning { Busy(text: "Recherche dans tes dossiers de projets") }
            else if !vm.scanned {
                EmptyHint(icon: "hammer", title: "Alléger les projets endormis",
                          text: "Dossiers analysés : " + DevPurge.defaultRoots.map { $0.lastPathComponent }.joined(separator: ", ") + ". Les projets non modifiés depuis 30 jours sont cochés d'office.", action: "Analyser") { Task { await vm.scan() } }
            }
            else if vm.items.isEmpty { EmptyHint(icon: "checkmark.circle", title: "Rien à purger", text: "Aucun dossier de dépendances de plus de 5 Mo.") }
            else {
                VStack(spacing: 0) {
                    List {
                        ForEach($vm.items) { $a in
                            FileRow(selected: $a.selected, url: a.url, size: a.size,
                                    subtitle: "\(a.kind), projet \(FS.pretty(a.project)), modifié \(FS.ago(a.projectModified))")
                        }
                    }.listStyle(.inset)
                    ActionBar {
                        Text(vm.message.isEmpty ? "\(vm.items.count) dossiers, \(FS.fmt(vm.total)) au total" : vm.message).foregroundStyle(.secondary)
                        Spacer()
                        Button { confirm = true } label: { Label("Purger (\(FS.fmt(vm.selectedTotal)))", systemImage: "trash") }
                            .buttonStyle(.borderedProminent).controlSize(.large).disabled(vm.selectedTotal == 0)
                    }
                }
                .confirmationDialog("Purger \(FS.fmt(vm.selectedTotal)) ?", isPresented: $confirm) {
                    Button("Purger définitivement", role: .destructive) { Task { await vm.purge() } }
                    Button("Annuler", role: .cancel) {}
                } message: { Text("Suppression définitive. Chaque projet se réinstalle avec sa commande habituelle (npm install, swift build, etc.).") }
            }
        }
    }
}
