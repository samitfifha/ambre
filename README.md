# Ambre

Une app de barre de menus pour macOS qui montre l'état de tes sessions Claude Code.

![Les états dans la barre de menus](docs/captures/etats-clair.png)

| Symbole | Sens |
|---|---|
| 🟠 2 (bulle « ! ») | deux sessions attendent ta réponse |
| 🔴 (octogone ✕) | une réponse s'est arrêtée sur une erreur |
| 🟢 (indicateur de progression) | Claude travaille |
| ⚪ (coche) | terminé ou prêt |

Chaque état a aussi sa propre forme, pour rester lisible sans les couleurs.

**Ouvrir** affiche le terminal de la session (l'onglet exact avec Terminal et iTerm2,
la fenêtre du projet avec VS Code, Cursor, Windsurf et Zed, l'application sinon).
**Reprendre** relance une session fermée avec `claude --resume`.

## Installer

Il faut macOS 26 ou plus récent et Claude Code. Aucun outil Apple n'est nécessaire.

1. Télécharge `Ambre.zip` depuis la [dernière Release](https://github.com/samitfifha/ambre/releases/latest).
2. Décompresse-le (double-clic).
3. Glisse « Ambre » dans le dossier Applications.
4. Ouvre l'app. macOS la bloque, car elle n'est pas notarisée : va dans
   Réglages Système → Confidentialité et sécurité, descends jusqu'au message sur
   « Ambre » et clique sur « Ouvrir quand même ».
5. Clique sur l'icône dans la barre de menus, puis sur « Brancher Ambre à Claude Code ».
6. Relance tes sessions Claude Code déjà ouvertes.
7. Au premier clic sur « Ouvrir », macOS demande l'autorisation de contrôler ton
   terminal : accepte (une seule fois).

Si tu ne vois pas l'icône, ton gestionnaire de barre de menus (Thaw, Ice, Bartender)
la cache sans doute : fais-la apparaître dans ses réglages.
Avec Thaw, si elle reste invisible même placée dans « Visible », passe
« Hiding method » sur « Natif » (réglages de Thaw, page Disposition).

« Brancher » refuse de s'exécuter tant que l'app n'est pas dans Applications
(`/Applications` ou `~/Applications`).

Pour mettre à jour : quitte Ambre, remplace l'app dans Applications par celle de la
nouvelle Release, puis rouvre-la. Tes réglages et ton historique sont conservés.

## Codex et Gemini CLI

Si Codex CLI (`~/.codex`) ou Gemini CLI (`~/.gemini`) est installé, « Brancher » les branche aussi :
leurs sessions apparaissent dans la liste avec une pastille « Codex » ou « Gemini ».

- Codex n'exécute un hook ajouté qu'après ton approbation : approuve celui de Ambre dans Codex
  la première fois (et à nouveau si l'app change de place).
- Pas de coûts, de limites ni de « Reprendre » pour ces outils.
- Un outil installé plus tard est branché au prochain lancement de l'app.

## Venir du prototype

Si tu utilisais l'ancienne version, « Brancher » fait le
ménage :

- les anciens hooks sont remplacés par les nouveaux ;
- ta barre d'état personnelle est conservée ;
- l'ancien moteur est supprimé, et l'ancienne app est quittée puis supprimée ;
- il faudra autoriser le contrôle du terminal une nouvelle fois ;
- vérifie une fois Réglages Système → Général → Ouverture : l'ancienne entrée peut y rester, retire-la.

## Venir de « Claude Feu »

Ambre s'appelait Claude Feu. Au premier lancement d'Ambre, si Claude Feu était branché :

- `~/.claude-feu` devient `~/.ambre` (sessions, historique, réglages) ;
- les hooks `claude-feu-hook` sont remplacés par `ambre-hook` ;
- Claude Feu est quitté puis supprimé de `/Applications` ;
- ajoute à nouveau le widget, et autorise une nouvelle fois le contrôle du terminal ;
- retire l'ancienne entrée « Claude Feu » de Réglages Système → Général → Ouverture.

## Ce que l'app change

- `~/.ambre` : l'état des sessions.
- `~/.codex/hooks.json` et `~/.gemini/settings.json` (si ces outils sont installés) : des hooks,
  avec la même sauvegarde datée.
- `~/.claude/settings.json` : des hooks et la barre d'état, après une sauvegarde
  datée (`settings.json.ambre-AAAAMMJJ-HHMMSS`). Ta barre d'état personnelle
  continue de s'afficher. Si le fichier n'est pas du JSON valide, l'app n'y touche pas.
- L'app peut s'ouvrir au démarrage du Mac (option dans son menu).
- « Brancher » retire la marque de quarantaine du téléchargement sur l'app elle-même.

## Vie privée

Rien n'est envoyé sur Internet. L'app lance `git` (lecture seule, `status`) dans tes dossiers de projet.
Elle pilote Terminal ou iTerm2 par AppleScript seulement quand tu cliques sur Ouvrir ou Reprendre, et ne demande jamais de mot de passe. Le début de ta dernière demande (200 caractères),
le chemin du projet et la branche git sont gardés en clair dans `~/.ambre`,
lisible par ton compte seul. Les sessions fermées sont effacées après 14 jours.

## Historique

Le menu d'engrenage propose « Historique… » : une fenêtre avec deux onglets, « Semaines »
(bilan de chaque fenêtre de 7 jours) et « Projets » (coût par projet).
Le menu montre aussi un aperçu de la semaine : le % actuel, les 5 semaines passées, le rythme
et les projets en tête. Un clic ouvre la fenêtre.

Pour poser un widget (« Limite » ou « Limites et projets ») : clic droit sur le bureau → Modifier les widgets → Ambre.

![Le widget « Limites et projets »](docs/captures/widget-moyen-clair.png)

Tout est gardé dans `~/.ambre/historique/` (dossier en 0700, fichiers en 0600) :

- `limites-AAAA-MM.jsonl` : les limites 5 h et semaine. Le hook de la barre d'état ajoute
  une ligne seulement quand le pourcentage entier ou la fenêtre change.
- `couts-AAAA-MM.jsonl` : un coût par réponse de Claude. L'app lit tes conversations
  (`~/.claude/projects`) au lancement, puis toutes les heures, en reprenant où elle s'était
  arrêtée (position gardée dans `couts.state`). Au premier lancement, elle lit tout
  l'historique existant, en arrière-plan. Claude Code supprime les conversations après
  environ 30 jours : le premier lancement ne récupère donc que les coûts encore sur le disque.

Les montants sont des équivalents API, pas ce que tu paies avec ton abonnement. La part de
chaque projet dans une semaine est estimée au prorata du coût. Les semaines antérieures au
premier relevé de limite affichent « % inconnu ».

Rien n'est envoyé sur le réseau. Ni tes demandes ni les réponses de Claude ne sont gardées :
seulement des nombres, des dates et les dossiers de projet. Ce dossier fait partie de
`~/.ambre` (voir Désinstaller).

## Désinstaller

Dans le menu de l'app, clique sur « Débrancher de Claude Code » (les hooks sont retirés
de `~/.claude/settings.json`), désactive « Ouvrir au démarrage du Mac », puis mets « Ambre » à la corbeille.
`~/.ambre` (qui contient tes dernières demandes en clair) et les sauvegardes datées de
`~/.claude/settings.json` restent : supprime-les à la main si tu veux.

## Limites connues

- Après ton accord, la session reste orange jusqu'à la fin de l'outil autorisé :
  Claude Code ne signale pas le moment de l'accord.
- Les limites 5 h et semaine viennent de la barre d'état de Claude Code. Elles
  apparaissent après la première réponse, avec un abonnement Claude.

## Développer

```bash
swift test --package-path Packages/AmbreKit
open Ambre.xcodeproj
```

Le moteur est dans `Packages/AmbreKit`, l'app dans `App/`, le hook dans `Hook/`.

### Créer le certificat « Claude Feu »

Les versions publiées sont signées avec un certificat auto-signé, créé une fois.
Garder le même certificat d'une version à l'autre permet à macOS de conserver les
autorisations (contrôle du terminal) et l'ouverture au démarrage à chaque mise à jour.

1. Ouvre Trousseau d'accès, puis dans le menu : Trousseau d'accès → Assistant de
   certification → Créer un certificat…
2. Nom : `Claude Feu`. Identité : « Racine auto-signée ». Type de certificat :
   « Signature de code ».
3. Clique sur « Créer », puis « Continuer » et termine.
4. Vérifie : `security find-identity -v -p codesigning` doit lister `"Claude Feu"`.
   Sinon, ouvre le certificat dans Trousseau d'accès → Se fier → Signature de code :
   « Toujours approuver ».

### Publier une version

```bash
bash scripts/release.sh
```

Le script lance les tests (moteur et app), archive l'app, la signe et crée `build/Ambre.zip`.
Il s'arrête avec un message si le certificat manque.

## Licence

[MIT](LICENSE). Code source : <https://github.com/samitfifha/ambre>.
