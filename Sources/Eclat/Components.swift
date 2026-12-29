import SwiftUI
import AppKit

/// Couleurs du système : elles suivent le réglage d'accentuation et le mode clair ou sombre de l'utilisateur.
enum Theme {
    static let accent = Color.accentColor
    static let good = Color.green
    static let warn = Color.orange
    static let bad = Color.red
    static func color(_ s: SecStatus) -> Color {
        switch s { case .ok: return good; case .warn: return warn; case .bad: return bad; case .unknown: return .secondary }
    }
    static func score(_ n: Int) -> Color { n >= 85 ? good : n >= 60 ? warn : bad }
    static func load(_ r: Double) -> Color { r > 0.9 ? bad : r > 0.75 ? warn : accent }
}

/// « 1 point », « 2 points » : évite les « (s) » à l'écran.
func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n > 1 ? many : one)" }

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quinary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Écran standard : titre dans la barre de la fenêtre, actions dans la barre d'outils, phrase d'aide en tête.
struct Page<Trailing: View, Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !subtitle.isEmpty {
                Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 10)
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        // Minimum à 0 : sinon la hauteur du texte replié dépasse la fenêtre et tout glisse sous la barre d'outils.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .navigationTitle(title)
        .toolbar {
            if Trailing.self != EmptyView.self {
                ToolbarSpacer(.fixed, placement: .primaryAction)
                ToolbarItemGroup(placement: .primaryAction) { trailing.labelStyle(.titleAndIcon) }
            }
        }
    }
}

struct Badge: View {
    let text: String
    var color: Color = .secondary
    var body: some View {
        Text(text).font(.caption2.weight(.medium)).padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.16), in: Capsule()).foregroundStyle(color)
    }
}

struct SizeBar: View {
    let ratio: Double
    var color: Color = Theme.accent
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(color).frame(width: max(3, g.size.width * min(1, max(0, ratio))))
            }
        }.frame(height: 5)
    }
}

struct FileIcon: View {
    let url: URL
    var size: CGFloat = 22
    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: size, height: size)
    }
}

struct EmptyHint: View {
    let icon: String
    let title: String
    let text: String
    var action: String = ""
    var run: () -> Void = {}
    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: icon)
        } description: {
            Text(text).frame(maxWidth: 440)
        } actions: {
            if !action.isEmpty { Button(action, action: run).buttonStyle(.borderedProminent).controlSize(.large) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Busy: View {
    let text: String
    var body: some View {
        VStack(spacing: 12) { ProgressView(); Text(text).font(.callout).foregroundStyle(.secondary) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Bouton « avis de l'IA » : explique un fichier ou dossier, en local.
struct ExplainButton: View {
    let url: URL
    let size: Int64
    @State private var open = false
    @State private var text = ""
    var body: some View {
        Button { open = true } label: { Image(systemName: "sparkles") }
            .buttonStyle(.borderless).help("Demander à l'IA ce que c'est")
            .popover(isPresented: $open, arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Avis de l'IA locale", systemImage: "sparkles").font(.headline)
                    Text(FS.pretty(url)).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                    if text.isEmpty { ProgressView().controlSize(.small) } else { Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                    Text("Avis indicatif, à recouper avant de supprimer.").font(.caption2).foregroundStyle(.tertiary)
                }
                .padding(14).frame(width: 360, alignment: .leading)
                .task {
                    guard text.isEmpty else { return }
                    for await t in await Store.shared.ai.explain(url: url, size: size) { text = t }
                }
            }
    }
}

struct RevealButton: View {
    let url: URL
    var body: some View {
        Button { FS.reveal(url) } label: { Image(systemName: "magnifyingglass") }
            .buttonStyle(.borderless).help("Afficher dans le Finder")
    }
}

/// Ligne de fichier sélectionnable, commune à plusieurs écrans.
struct FileRow: View {
    @Binding var selected: Bool
    let url: URL
    let size: Int64
    var subtitle: String = ""
    var badge: String = ""
    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: $selected).labelsHidden().toggleStyle(.checkbox)
            FileIcon(url: url)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    if !badge.isEmpty { Badge(text: badge, color: Theme.warn) }
                }
                Text(subtitle.isEmpty ? FS.pretty(url.deletingLastPathComponent()) : subtitle)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(FS.fmt(size)).monospacedDigit().foregroundStyle(.secondary)
            ExplainButton(url: url, size: size)
            RevealButton(url: url)
        }.padding(.vertical, 3)
    }
}

struct ActionBar<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) { content }.padding(.horizontal, 24).padding(.vertical, 12)
        }.background(.bar)
    }
}

/// Avertissement d'accès au disque. `inForm` : dans une liste groupée, qui dessine déjà son propre cadre.
struct FullDiskBanner: View {
    @ObservedObject var store = Store.shared
    var inForm = false
    var body: some View {
        if !store.fullDisk {
            if inForm { SwiftUI.Section { content } } else { Card(padding: 12) { content } }
        }
    }

    private var content: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.open.trianglebadge.exclamationmark").font(.title2).foregroundStyle(Theme.warn)
            VStack(alignment: .leading, spacing: 2) {
                Text("Accès complet au disque non accordé").font(.headline)
                Text("Sans lui, la corbeille, Safari, Mail et les sauvegardes iPhone restent invisibles. Ajoute C Clean dans la liste, puis relance l'appli.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Ouvrir le réglage") { openSettings(Pane.fullDisk) }
            Button("Revérifier") { store.fullDisk = FS.hasFullDiskAccess }
        }
    }
}
