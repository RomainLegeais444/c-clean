<p align="center">
  <img src="docs/presentation.png" width="100%" alt="Ton Mac, en net. C Clean te montre ce qui encombre ton Mac, tu choisis ce qui part. Une raclette essuie une vitre embuée et laisse apparaître une montagne enneigée.">
</p>

<p align="center">
  <img src="docs/icone.png" width="96" alt="Icône de C Clean">
</p>

<h1 align="center">C Clean</h1>

<p align="center">
  Nettoie, range et protège ton Mac. Gratuit, open source, avec une IA qui tourne sur ta machine.
</p>

<p align="center"><a href="README.md">English version</a></p>

*English summary: C Clean is a free, open-source macOS cleaner, disk analyzer and security checker written in SwiftUI, with an assistant powered by Apple's on-device model. The interface is in French. MIT licence.*

## Pourquoi

Les nettoyeurs pour Mac sont souvent payants, sur abonnement, et suppriment parfois plus qu'on ne le voudrait. C Clean fait le même travail de fond sans compte ni abonnement. Il te montre tout ce qu'il a trouvé, puis attend ta décision. L'assistant IA utilise le modèle d'Apple, qui tourne sur ton Mac : aucun fichier, aucun chemin, aucune donnée n'est envoyé en ligne.

## Fonctionnalités

| Écran | Ce qu'il fait |
|---|---|
| **Tableau de bord** | Analyse complète en un clic : espace, sécurité, gros fichiers, démarrage. Diagnostic de l'IA classé par gain. |
| **Assistant IA** | Répond à tes questions sur ton Mac à partir des résultats d'analyse. Un bouton ✨ sur chaque fichier explique ce que c'est et si on peut le supprimer. |
| **Nettoyage** | Caches des applis et des navigateurs, journaux, Xcode, caches npm, Homebrew, pip, Yarn, Gradle, Cargo, installeurs, sauvegardes iPhone, pièces jointes Mail, corbeille. |
| **Gros fichiers** | Les fichiers les plus lourds de ton dossier personnel, avec un seuil réglable. |
| **Explorateur d'espace** | Descente dossier par dossier, triée par taille. |
| **Doublons** | Fichiers identiques comparés par empreinte SHA-256. Un exemplaire est toujours gardé. |
| **Projets de dev** | `node_modules`, `.build`, `target`, `Pods`, environnements Python des projets non touchés depuis 30 jours. |
| **Applications** | Désinstallation avec tous les restes dans la Bibliothèque, et recherche des restes d'applis déjà supprimées. |
| **Démarrage** | Agents et services lancés automatiquement, avec leur éditeur vérifié par signature. |
| **Sécurité** | FileVault, pare-feu, Gatekeeper, SIP, verrouillage d'écran, ouverture automatique, compte invité, partages ouverts, mises à jour, XProtect, signature des applis installées. Score sur 100 et lien vers le bon réglage. Analyse antivirus à la demande du dossier Téléchargements avec ClamAV, à installer à part. |
| **Moniteur** | Processeur, mémoire, disque, batterie et programmes gourmands, en direct. Aussi dans la barre de menus. |
| **Maintenance** | Cache DNS, mémoire inactive, index Spotlight, menu « Ouvrir avec », aperçus du Finder, relance du Finder et du Dock. |
| **Journal** | Chaque suppression notée avec sa date, son chemin et sa taille. |

## Les règles de sécurité de C Clean

1. Rien n'est supprimé sans une liste visible et ta confirmation.
2. Seul ce qui se régénère (caches, journaux, produits de build) est supprimé définitivement. Tout le reste part à la corbeille, donc reste récupérable.
3. Les catégories à risque (installeurs, sauvegardes iPhone, corbeille, restes orphelins) ne sont jamais cochées d'office.
4. Un garde-fou unique refuse toute suppression hors de ton dossier personnel, trop près de sa racine, ou hors d'une appli dans `/Applications`.
5. Pas de `sudo` : les tâches administrateur passent par la fenêtre de mot de passe de macOS.
6. L'IA conseille, elle ne supprime jamais rien.

## Configuration requise

1. macOS 26 ou plus récent, Mac avec puce Apple.
2. Apple Intelligence activé pour l'assistant IA. Sans lui, tout le reste fonctionne.
3. Accès complet au disque recommandé (Réglages Système, Confidentialité et sécurité). Sans lui, la corbeille, Safari, Mail et les sauvegardes iPhone restent invisibles. L'appli te l'indique et ouvre le bon réglage.

## Installation

### Télécharger

Prends `C-Clean.zip` dans la page [Releases](../../releases), décompresse-le et glisse `C Clean.app` dans Applications.

L'appli n'est pas notariée par Apple, macOS la bloque donc au premier lancement. Pour l'autoriser, essaie de l'ouvrir une fois, puis va dans Réglages Système, Confidentialité et sécurité, et clique sur « Ouvrir quand même ». Ou lance cette commande :

```bash
xattr -dr com.apple.quarantine "/Applications/C Clean.app"
```

### Antivirus (facultatif)

C Clean utilise [ClamAV](https://www.clamav.net), gratuit et open source, pour chercher les logiciels malveillants connus dans ton dossier Téléchargements. C'est une analyse à la demande, pas une protection en continu. Elle signale, elle ne supprime rien. Les fichiers de plus de 100 Mo ne sont pas vérifiés, et l'appli indique combien. Pour l'installer avec [Homebrew](https://brew.sh) :

```bash
brew install clamav
cp "$(brew --prefix)/etc/clamav/freshclam.conf.sample" "$(brew --prefix)/etc/clamav/freshclam.conf"
sed -i '' '/^Example/d' "$(brew --prefix)/etc/clamav/freshclam.conf"
freshclam
```

Relance `freshclam` de temps en temps : l'appli affiche la date des signatures et te prévient après 7 jours.

### Compiler depuis les sources

Il faut Xcode 26 ou ses outils en ligne de commande.

```bash
git clone https://github.com/RomainLegeais444/eclat.git
cd eclat
./build.sh
open "C Clean.app"
```

Tests :

```bash
swift test
```

## Organisation du code

| Fichier | Rôle |
|---|---|
| `Core.swift` | Commandes système, mesure des tailles, journal, garde-fou de suppression |
| `CleanEngine.swift`, `Scanners.swift` | Nettoyage, gros fichiers, explorateur, doublons, projets de dev |
| `AppsEngine.swift`, `SecurityEngine.swift`, `SystemStats.swift` | Applications, sécurité et démarrage, moniteur |
| `AIService.swift` | Assistant IA local (framework FoundationModels) |
| `ViewModels.swift` et les fichiers `*Views.swift` | Interface SwiftUI |

Aucune dépendance externe : seulement les frameworks d'Apple. ClamAV est facultatif et n'est pas fourni avec l'appli.

## Contribuer

Les signalements et les propositions sont les bienvenus dans les Issues. Une règle pour toute contribution : chaque suppression passe par `Remover.remove`, jamais par un appel direct.

## Avertissement

C Clean est fourni tel quel, sans garantie (voir la licence). Garde une sauvegarde Time Machine à jour, comme avec n'importe quel outil de nettoyage. C Clean est un projet indépendant, sans lien avec MacPaw ni CleanMyMac.

## Licence

[MIT](LICENSE), © 2026 Liberum Studio.
