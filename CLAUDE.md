# LaBrute : reprise du projet

Jeu Roblox de combats automatiques entre brutes, vus de côté. Le joueur invoque ses brutes dans un dojo, puis les envoie combattre dans une arène tirée au hasard.

État au 22 décembre 2026. Ce fichier s'appelle `CLAUDE.md` pour que Claude Code le lise tout seul quand on l'ouvre dans ce dossier.

---

## 1. Installer le PC portable

Le projet est à deux endroits : **le jeu est sur le cloud Roblox**, et **ce dossier (scripts et document) est sur GitHub**, dans le dépôt public `Teggar/LaBrute`.

1. **Avant de partir, sur le PC fixe** : ouvre « LaBrute » dans Studio, vérifie que la dernière version y est (étape 3), enregistre sur Roblox, puis ferme Studio.
2. **Sur le portable** : ouvre « LaBrute » dans Studio (place `137887534298932`).
3. **Vérifie la version** : ouvre `ServerScriptService > ArenaCombat` et cherche `FAUSSE FIN` avec Ctrl+F.
   - Trouvé : tu as la version du 21 décembre.
   - Pas trouvé : la dernière sauvegarde manque. Recolle les fichiers `.lua` dans les scripts du tableau ci-dessous.
4. **Récupère ce dossier** : installe [Git](https://git-scm.com), puis lance la commande ci-dessous. Le dépôt est public : aucun compte n'est nécessaire pour le récupérer. Pour envoyer des changements (`git push`), il faut le compte `Teggar` ou un compte invité comme collaborateur.

```powershell
git clone https://github.com/Teggar/LaBrute.git
```

5. **Pour travailler avec Claude** : installe Claude Code, ouvre-le dans le dossier `LaBrute`, puis connecte-le à Studio. Voici la commande qui reprend le réglage du PC fixe :

```powershell
claude mcp add --scope user Roblox_Studio -- cmd.exe /c "cd /d %LOCALAPPDATA%\Roblox && .\mcp.bat"
```

Studio doit être ouvert avec le jeu chargé. Si la connexion échoue, vérifie que le serveur MCP est activé dans les réglages de l'Assistant de Studio.

La conversation et la mémoire de Claude restent sur le PC fixe. Ce document les remplace.

### Passer d'un PC à l'autre

- **En commençant** : récupère la dernière version avec `git pull`.
- **En finissant** : enregistre le jeu dans Studio, puis envoie les fichiers sur GitHub (`git add -A`, `git commit -m "..."`, `git push`). Tu peux aussi demander à Claude de le faire.

GitHub ne met pas Studio à jour, et Studio ne met pas GitHub à jour : il faut enregistrer les deux.

## 2. Les fichiers

| Fichier local | Emplacement dans Studio | Type | Rôle |
|---|---|---|---|
| `ArenaCombat.server.lua` | `ServerScriptService.ArenaCombat` | Script | Décors, combats, armes, sauvegarde |
| `ArenaCatalog.module.lua` | `ReplicatedStorage.ArenaCatalog` | ModuleScript | Armes, pouvoirs, raretés, XP, liste et éclairage des arènes |
| `ArenaDojo.client.lua` | `StarterPlayer.StarterPlayerScripts.ArenaDojo` | LocalScript | Dojo d'accueil, invocation, fiche, bouton de vitesse |
| `ArenaPoses.client.lua` | `StarterPlayer.StarterPlayerScripts.ArenaPoses` | LocalScript | Applique les poses des combattants |
| `CameraCinematique.client.lua` | `StarterPlayer.StarterPlayerScripts.CameraCinematique` | LocalScript | Vue de côté, tremblements, ralenti |

Le jeu utilise la version qui est **dans Studio**. Les fichiers locaux en sont une copie : après une modification, mets les deux à jour.

## 3. Travailler sur la map

### À savoir avant de commencer

- **La map est construite par le code au lancement.** Dans l'éditeur, on ne voit ni les arènes ni le dojo : c'est normal.
- **Ce que tu déplaces pendant un test est perdu** quand tu appuies sur Stop.
- **Un objet posé à la main près de (0, 0, 0) apparaît dans toutes les arènes.**

### Voir le résultat

| Mode | Utilité |
|---|---|
| **F8 (Run)** | Regarder les décors : caméra libre, combats automatiques. Les combattants restent raides, car leurs poses sont appliquées côté joueur. |
| **F5 (Play)** | Tester le vrai jeu : dojo, caméra de côté, éclairage, animations. |

Pour rester sur une seule arène, change cette ligne dans `CONFIG`, en haut d'`ArenaCombat` :

```lua
Arena = "lagoon", -- "embers", "lagoon", "mountain" ou "desert"
```

Remets `"random"` quand tu as fini.

### Les arènes

| Id | Nom | Fonction dans `ArenaCombat` |
|---|---|---|
| `embers` | Arène des Braises | `decorEmbers` |
| `lagoon` | Lagon englouti | `decorLagoon` |
| `mountain` | Sommet enneigé | `decorMountain` |
| `desert` | Canyon du désert | `decorDesert` |

- **Éclairage, brume et couleurs** : `Catalog.ARENAS`, dans `ArenaCatalog`.
- **Tribune, point d'apparition et titre**, communs à toutes les arènes : `buildStatic`.
- **Dojo** : section `LE DOJO` d'`ArenaDojo`. Il est construit loin de l'arène, à z = 700.

### Repères de placement

- L'arène est centrée sur (0, 0, 0), avec un rayon de 32. Les combattants marchent à y = 3.
- Ils se battent le long de l'axe X, chacun partant à 13 studs du centre.
- La caméra est du côté **+Z** et regarde vers **-Z**. **Le décor visible est donc celui du côté -Z.**
- Garde le côté +Z dégagé, sinon le décor passe devant la caméra.
- Le sol extérieur des arènes a un rayon de 160 et son dessus est à y = 0.1.
- La `Baseplate` a son dessus à y = 0 : ne mets jamais un autre sol exactement à cette hauteur, sinon les textures scintillent.

### Outils de décor

| Fonction | Ce qu'elle crée |
|---|---|
| `block({ Size, CFrame, Color, Material })` | Une pièce, ancrée par défaut |
| `vcyl(pos, hauteur, diametre, couleur, materiau)` | Un cylindre vertical posé sur `pos` |
| `disc(rayon, epaisseur, hautY, couleur, materiau)` | Un disque au centre de l'arène |
| `podium({...})` | Le sol, le podium et les anneaux lumineux |
| `ringPoints(n, rayon)` | `n` positions en cercle |
| `aroundPos(rMin, rMax)` | Une position au hasard autour de l'arène, jamais entre la caméra et les combattants |
| `ridge(...)`, `torch(...)`, `glowOrb(...)` | Montagne, brasero, boule lumineuse |
| `particles(props, y, taille)` | Neige, bulles, poussière... |

### Ajouter une arène

1. Dans `ArenaCatalog`, copie une entrée de `Catalog.ARENAS`, puis change `id`, `label`, `icon` et `light`.
2. Dans `ArenaCombat`, ajoute le décor **juste après** la ligne `local DECORS = {...}` :

```lua
function DECORS.volcano()
	local M = Enum.Material
	podium({
		ground = Color3.fromRGB(45, 35, 35), groundMat = M.Basalt,
		base = Color3.fromRGB(35, 30, 32), baseMat = M.Slate,
		podium = Color3.fromRGB(60, 50, 50), podiumMat = M.Basalt,
		floor = Color3.fromRGB(75, 62, 60), floorMat = M.Basalt,
		center = Color3.fromRGB(50, 42, 42),
		ring = Color3.fromRGB(255, 90, 30), emblem = Color3.fromRGB(255, 160, 60),
	})
	for _, pos in ipairs(ringPoints(6, CONFIG.ArenaRadius + 5)) do
		torch(pos, 7, Color3.fromRGB(60, 50, 50), M.Basalt)
	end
end
```

L'`id` du catalogue et le nom après `DECORS.` doivent être identiques (ici `volcano`). L'arène entre alors dans le tirage au sort. Cet exemple n'a pas encore été testé en jeu.

### Construire un décor à la main

Autre possibilité, pas encore utilisée dans le projet : construis le décor dans l'éditeur, **ancre toutes les pièces**, puis range-le dans un modèle `ServerStorage.Decors.MonArene`. La fonction de décor n'a plus qu'à le copier :

```lua
function DECORS.monArene()
	local decor = game:GetService("ServerStorage").Decors.MonArene:Clone()
	decor.Parent = DecorParent
end
```

## 4. Règles du jeu déjà décidées

- **Combat** : environ 30 s, vue de côté (`Style = "duel"`). Durée et vue sont validées.
- **Brutes** : 3 maximum par joueur, invocation gratuite et illimitée. L'adversaire est tiré au hasard, au même niveau.
- **Progression** : départ au niveau 1, +3 XP par victoire, +1 par défaite. Chaque niveau donne un bonus au hasard : arme, pouvoir ou caractéristique.
- **Armes** : épée, lance, hache, marteau, dagues, bâton, mains nues. Une brute change d'arme en combat et peut être désarmée.
- **Vitesse** : x1 ou x2 avec le bouton ou la touche V, seulement pour le joueur qui a lancé le combat.
- **Feinte** : une fausse fin pour le spectateur. Le ralenti du coup final démarre, mais le coup est paré ou esquivé. Une fois par combat au plus, 45 % de chance (`FeintChance`).
- **Arènes** : tirées au hasard, jamais deux fois la même de suite.
- **Style** : univers original. Ne reprendre ni les personnages, ni les images, ni l'apparence d'un jeu existant.

## 5. Ce qui reste à faire

- [ ] Continuer la map et les arènes.
- [ ] Vérifier que le sol du dojo ne scintille plus. Il a été remonté de 0.05 stud, mais le résultat n'a pas été contrôlé à l'écran.
- [ ] Améliorer les animations, remises à plus tard. Hache et dagues reprennent les poses de l'épée ; marteau et bâton, celles de la lance.
- [ ] Tester la sauvegarde des brutes. L'accès aux DataStores est bloqué dans Studio, donc les brutes y disparaissent à chaque test. Pour l'essayer : publier le jeu et activer « Enable Studio Access to API Services ».

## 6. Notes pour Claude

- Répondre en français, simplement.
- Au début d'une session, faire `git pull`, puis comparer les scripts de Studio aux fichiers locaux avant de modifier. S'ils diffèrent, ne rien écraser : Studio est probablement plus récent, demander en cas de doute.
- L'identifiant de Studio change à chaque ouverture : appeler `list_roblox_studios`.
- Modifier le fichier local, reporter les mêmes changements avec `multi_edit` (Edit), puis comparer les deux contenus.
- Marquer les réglages de test avec `--TEST` et les retirer ensuite.
- `ArenaCombat` a déjà environ 160 variables locales au niveau principal, et Luau en accepte 200 au plus. Préférer les fonctions rangées dans une table, comme `DECORS.volcano`.
- `FXRemote` est créé après les fonctions de décor : elles ne peuvent pas l'utiliser.
- Avec le dojo actif, l'éclairage des arènes est appliqué par `ArenaDojo` côté joueur, pour ne pas teinter le dojo. Ne pas changer `Lighting` depuis le serveur.
- Les combattants utilisent des `AnimationConstraint`, pas des `Motor6D` : les poses passent par `Transform`, dans `ArenaPoses`.
- Les trois animations générées sont publiées sur le compte Roblox de l'utilisateur (table `CLIPS`).
