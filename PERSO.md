Version personnelle de [MiruShin](https://github.com/emp0ry/MiruShin) (GPLv3), non officielle.

- Une affiche et une page par anime, avec ses saisons. L'épisode s'ouvre sans passer par l'écran de recherche.
- Un épisode spécial dont la vidéo n'existe plus ne bloque plus la saison suivante.
- La lecture enchaîne d'une saison à l'autre, et chaque saison garde son suivi AniList.
- Les Kai et chaque film ont leur propre fiche. Les Kai s'ouvrent aussi depuis la page de l'anime.
- Après la dernière saison sortie, l'app propose la suite en scan, au bon chapitre. Le chapitre suit chaque nouvelle saison (données de MangaUpdates).
- Recherche : le vrai titre d'abord, sans résultats sans rapport.
- Un seul catalogue, AniList : plus rien à choisir.
- Lecteur d'iOS (AVPlayer) par défaut : plus stable et plus fluide, en 1080p quand la source le permet. mpv reste en secours.
- Au lancement d'un épisode : VF ou VOSTFR, puis la meilleure source de cette langue. La source précise se choisit d'un bouton.
- Génériques : repères recalés quand la source est coupée autrement. Bouton « Épisode suivant » dès le générique de fin.
- Le nom du lecteur (AVPlayer ou mpv) s'affiche à côté de l'épisode.
- Si un lecteur vidéo échoue, le suivant démarre tout seul, dans la même langue et au même endroit.
- Si la vidéo coupe en plein épisode, elle reprend au même endroit, d'abord avec un lien neuf du même lecteur. Après une perte de réseau, elle se reconnecte toute seule.
- L'épisode à reprendre est préparé à l'avance.
- L'écran ne se verrouille plus et ne s'assombrit plus tant que l'app est ouverte, aussi avec le lecteur mpv.
- Onglet « Films & TV » : films, séries et chaînes de ton abonnement IPTV (Xtream ou lien M3U). Les catégories d'animes en sont retirées : les animes gardent leurs sources. Les codes restent sur l'appareil.
- Titres absents d'AniList : affiche, synopsis et saisons viennent des modules ; les titres enregistrés sont dans Bibliothèque > Addons.
- Sélecteur de saisons directement sur la fiche.

Source SideStore : https://github.com/eliaskinzigeri-blip/MiruShin/releases/latest/download/source.json
