# ApertureXXI : notes d'implémentation

Complète [SPEC.md](SPEC.md) ; les codes entre parenthèses y renvoient.

**Légende** : ✔ vérifié dans le SDK macOS 27.2 ou sur le Mac de développement · ⚠ à vérifier par un essai

## 1. Choix techniques

| Sujet | Choix | Raison |
|---|---|---|
| Langage | Swift | Voir ci-dessous |
| Cible | macOS 12.4 et plus, Intel et Apple Silicon | Le SDK 27.2 le permet encore ✔ ; couvre 12.7 (TRA-9) |
| Fenêtres, grille, visionneuse | AppKit (`NSSplitView`, `NSCollectionView`, `MTKView`) | Contrôle fin du clavier et de la fluidité ; SwiftUI est limité sur macOS 12 |
| Inspecteurs, réglages, préférences | SwiftUI intégré à AppKit | Rapide à écrire, performances non critiques |
| Rendu | Core Image sur Metal | Voir § 2 |
| RAW | `CIRAWFilter` | Disponible dès macOS 12 ✔ |
| Catalogue | SQLite, via GRDB (licence MIT) ⚠ version compatible macOS 12 | Fiable, rapide, ouvert |
| Appareils et cartes | ImageCaptureCore | API système (IMP-2) |
| Lecture/écriture d'images | ImageIO | Formats, profils et métadonnées |

### Pourquoi Swift plutôt qu'Objective-C

- **Sûreté** : valeurs absentes, types et, en Swift 6, accès concurrents sont contrôlés à la compilation. Important pour un import, des aperçus et un export qui tournent en parallèle.
- **API d'Apple** : SwiftUI et une bonne partie des nouveautés ne sont utilisables qu'en Swift. Objective-C reste pris en charge mais n'évolue presque plus.
- **Open source** : contributeurs plus faciles à trouver ; GRDB est une bibliothèque Swift.
- **Performances** : pas un critère, le rendu s'exécute surtout sur la carte graphique dans les deux cas.
- **Avantages d'Objective-C écartés** : compilation souvent plus rapide, langage très stable, intégration plus simple du C++. Swift appelle directement les bibliothèques C, et les deux langages peuvent cohabiter si un cas précis l'exige.

## 2. Core Image

Toujours maintenu : le SDK contient des API nouvelles dans macOS 26, 27.0 et 27.2, dont un décodeur RAW version 9 (macOS 27). ✔

- Écrire nos filtres en **Metal**. L'ancien langage de noyaux Core Image (chaînes de texte) est déprécié depuis macOS 10.14. ✔
- `CIRAWFilter.supportedCameraModels` contient les Pentax **K-5** et **K200D** sur macOS 27. ✔ Des PEF de K-5 se décodent ici ✔ (décodeurs 6 et 7). Restent à tester : K200D, et décodage réel sur 12.7. ⚠
- La récupération des hautes lumières de `CIRAWFilter` demande macOS 26 ✔ : la V1 ne doit pas en dépendre.

### Stabilité du rendu

Le décodeur RAW évolue avec macOS : une même photo peut donc changer d'aspect après une mise à jour, ou entre deux Mac.

- Enregistrer avec chaque version la version du décodeur et celle de notre chaîne de rendu.
- Ne jamais changer de décodeur sans action de l'utilisateur.
- Si le décodeur enregistré n'est pas disponible, utiliser le meilleur présent, **sans modifier la valeur enregistrée**, et le signaler.
- Par défaut, choisir pour les nouvelles images un décodeur disponible aussi sur 12.7. À confirmer après comparaison des rendus. ⚠

## 3. Découpage du code

Paquets Swift séparés, testables sans interface :

| Module | Rôle |
|---|---|
| `Catalog` | Modèle de données, SQLite, recherche, albums intelligents, annulation |
| `ApertureReader` | Lecture seule des `.aplibrary` ; ne contient aucune fonction d'écriture |
| `Companion` | Nos changements sur une bibliothèque Aperture, dans son dossier `ApertureXXI` |
| `Rendering` | Décodage, chaîne de réglages, aperçus, histogramme |
| `Ingest` | Import, copie vérifiée, doublons |
| `Browse` | Photo affichée, filtres et recherche, communs à toutes les sources |
| `Export` | Export, préréglages, noms de fichiers |
| `App` | Interface, commandes et raccourcis |
| `aplib` | Outil en ligne de commande pour inspecter une bibliothèque |

## 4. Photothèque

```
Ma photothèque.<extension>/
  catalog.sqlite
  Originals/AAAA/MM/JJ/…
  Previews/          aperçus JPEG, régénérables
  Thumbnails/        vignettes, régénérables
  Backups/           copies du catalogue
```

- SQLite en mode WAL. Refuser les volumes réseau (STO-12).
- Sauvegarde du catalogue par l'API de sauvegarde SQLite, jamais par copie d'un fichier ouvert (STO-6).
- Migrations de schéma numérotées, avec sauvegarde préalable.
- Chaque original garde : identifiant, chemin, signet macOS (*bookmark*), taille, date, empreinte SHA-256. Le tout sert à la reconnexion (STO-4) et aux doublons (IMP-6).

### Tables principales

`folder`, `project`, `album`, `smart_album`, `original`, `version`, `album_version`, `stack`, `keyword`, `version_keyword`, `adjustment`, `preset`, `trash`

Les réglages d'une version sont stockés en JSON avec un numéro de format. Les réglages inconnus sont conservés tels quels, pour qu'une ancienne version de l'app ne détruise rien.

## 5. Bibliothèques Aperture

### Lecture

Structure observée sur une bibliothèque Aperture 3.6 (format 110.226) ✔ :

- `Database/DataModelVersion.plist` : version du format
- `Database/apdb/` : bases SQLite. `Library.apdb` (structure, versions, réglages, piles, albums), `Properties.apdb` (EXIF, IPTC, lieux), `ImageProxies.apdb` (état des aperçus), `Faces.db`
- `Database/Versions/` : copies plist des originaux et versions ; inutiles pour nous, les bases contiennent tout ce qu'on lit
- `Masters/`, `Previews/`, `Thumbnails/` (1024 px et 360 px), `Masks/` (masques des pinceaux, TIFF)

Points utiles :

- Dates en secondes depuis 2001, en UTC, avec le fuseau à part.
- Chaque original a une version 0 cachée, sans retouche.
- Rejet = note -1. Étiquette de couleur : -1 si absente ; 1 à 7 selon l'ordre du menu d'Aperture (rouge, orange, jaune, vert, bleu, violet, gris) ; 4 = vert vérifié ✔, les autres à vérifier ⚠.
- Référencés : nom du volume et chemin relatif à ce volume.
- Aperture limite ses aperçus selon ses préférences (ici la moitié de la définition) et ne les met pas toujours à jour : `fullSizePreviewUpToDate` le dit.
- Réglages et critères des albums intelligents : archives `NSKeyedArchiver`, lisibles.
- Pas encore observés ⚠ : albums classiques et intelligents créés par l'utilisateur, paires RAW+JPEG, légendes IPTC, lieux, visages, bibliothèque de grande taille.

L'outil `aplib <bibliothèque> [--search <dossier>]` affiche le contenu lu.

Règles :

- Ouvrir une bibliothèque commence par **copier ses bases** (journaux compris) dans un dossier temporaire, puis lire la copie. SQLite peut créer ou modifier des fichiers même pour une simple lecture.
- Vérifier la version du format et refuser proprement ce qui est inconnu.
- Refuser l'ouverture si Aperture utilise la bibliothèque (APL-13) : processus en cours et fichier de verrou. ⚠

### Dossier compagnon (APL-11)

```
Ma bibliothèque.aplibrary/
  Database/ Masters/ Previews/ …     jamais modifiés
  ApertureXXI/catalog.sqlite         uniquement nos changements
```

Module `Companion` ✔. Le dossier n'est créé qu'à la première modification : parcourir une bibliothèque n'y écrit rien. Il ne contient pas une copie du catalogue d'Aperture, relu à chaque ouverture, mais seulement les valeurs qui en diffèrent, rangées par identifiant de version Aperture : note, drapeau, étiquette et mots-clés pour l'instant. Remettre la valeur d'Aperture supprime la nôtre. Journal SQLite classique plutôt que WAL : hors écriture, tout tient dans un seul fichier, que l'on peut copier sans risque.

La valeur affichée est celle d'ApertureXXI si elle existe, sinon celle d'Aperture. À la réouverture, seules les valeurs Aperture sont relues : les conflits se règlent d'eux-mêmes (APL-12). Une image supprimée est seulement marquée masquée (APL-14).

Cas à traiter : image supprimée dans Aperture alors qu'elle a été retouchée ici. La garder visible, signalée « original absent », sans rien effacer.

Essai fait avec Aperture 3.6 sur une copie ✔ : la bibliothèque s'ouvre et se modifie normalement avec le dossier compagnon, qui ressort identique à l'octet près de cet usage et d'une réparation de la base. Les changements faits dans Aperture sont bien repris. La **reconstruction** de la base n'est pas confirmée ⚠.

### Aperçus des versions retouchées (APL-5, APL-10)

Une version Aperture avec réglages est affichée avec l'aperçu d'Aperture et marquée « rendu Aperture ». Son export en V1 est limité à la définition de cet aperçu : le signaler. Retoucher crée une nouvelle version depuis l'original. Si l'aperçu manque ou n'est plus à jour, utiliser la vignette de 1024 px en le signalant, puis à défaut l'original avec un avertissement. Conseiller de régénérer les aperçus dans Aperture tant qu'il fonctionne.

## 6. Chaîne de rendu

Ordre fixe, indépendant de l'ordre des clics :

1. Décodage RAW : balance des blancs, exposition, réduction du bruit
2. Taches
3. Corrections optiques (V2)
4. Hautes lumières et ombres
5. Luminosité, contraste, point noir, niveaux, courbes
6. Saturation, vibrance, couleur par teinte (V2)
7. Réglages locaux et masques (V2) : chaque réglage pourra recevoir un masque ; le prévoir dès la V1 dans le format
8. Recadrage, redressement
9. Mise à l'échelle, netteté, conversion vers le profil de sortie

- Calcul en espace linéaire étendu, **32 bits flottants par canal** (`workingFormat = .RGBAf`), voir ci-dessous.
- Un seul `CIContext` pour l'affichage, un autre pour les travaux de fond.
- Les coordonnées (recadrage, taches, masques) sont relatives à l'original, pas à l'écran.
- JPEG et TIFF suivent la même chaîne sans l'étape RAW ; exposition et balance des blancs passent alors par des filtres classiques.

### Précision : 32 bits flottants

Mesuré sur Apple M1, macOS 27 ✔ : dégradé linéaire de 16 384 niveaux (14 bits), résultats intermédiaires forcés entre les filtres.

| | 16 bits flottants | 32 bits flottants |
|---|---|---|
| Niveaux distincts après 1 filtre | 5 121 | 16 384 |
| Après 20 filtres | 817 | 16 384 |
| Erreur relative maximale après 20 filtres | 1 % | 0,00006 % |
| 4 filtres sur 16 Mpx (médiane) | 48 ms | 77 ms |
| Mémoire par image intermédiaire de 16 Mpx | 129 Mo | 257 Mo |

Les valeurs négatives et supérieures à 1 sont conservées. Le test à 20 filtres est volontairement sévère : Core Image fusionne souvent les filtres simples, sans passer par un résultat intermédiaire.

- 32 bits pour l'export et pour l'image affichée au repos.
- Mac Intel de référence : précision identique, durées environ 3 fois plus longues, soit de l'ordre de 230 ms en 32 bits et 140 ms en 16 bits pour 16 Mpx.
- Conséquence : même en 16 bits, la pleine définition est trop lente pour suivre un curseur (33 ms pour 30 images/s). **Réduire la définition** pendant le mouvement, puis affiner en 32 bits au relâchement. Le 16 bits ne sert qu'en complément, si cela ne suffit pas.
- Export TIFF en 16 bits entiers par canal ; 8 bits pour JPEG, avec tramage (*dithering*) si des bandes apparaissent.
- À vérifier ⚠ : précision de sortie de `CIRAWFilter` sur un vrai PEF.

## 7. Fluidité

Référence : le Mac Intel sous 12.7, avec 10 000 images et 1 To sur disque externe (TRA-3). Le catalogue sera aussi testé avec 100 000 fiches fictives.

Objectifs de départ, à ajuster après mesure :

| Action | Objectif |
|---|---|
| Défilement de la grille | 60 images/s |
| Image suivante, aperçu prêt | moins de 100 ms |
| Mouvement d'un curseur | au moins 30 images/s, en définition réduite |
| Filtre ou recherche | moins de 200 ms |

- Afficher dans l'ordre : vignette, aperçu, rendu complet.
- Précharger les images voisines ; annuler le travail devenu inutile.
- Pendant un réglage, rendre à la définition de l'écran, puis affiner au relâchement.
- Jamais de lecture disque ni de requête longue sur le fil principal.

Mesuré sur un PEF de K-5, Apple M1 ✔ : vignette en 25 ms grâce au JPEG inclus dans le fichier, rendu RAW en 0,2 s, que ce soit en définition réduite ou pleine. L'app garde quatre rendus en mémoire et prépare les images voisines.

Recherche de texte dans 100 000 photos : 0,75 s en version de débogage ✔. Les filtres s'appliquent en mémoire, sur les photos du projet ou de l'album affiché.

Vérifier l'interface sans enregistrer l'écran : en version de débogage, `AXXI_SNAPSHOT=<dossier> …/ApertureXXI <bibliothèque>` déroule un scénario et enregistre des images de la fenêtre.

## 8. Import et export

- **Copie vérifiée** : écrire sous un nom temporaire, relire, comparer l'empreinte, puis renommer (IMP-9).
- **RAW+JPEG** : même dossier, même nom de base et même date de prise de vue (IMP-7).
- **Reprise** : un import interrompu reprend sans doublon.
- **Export** : file d'attente en arrière-plan ; rendu par Core Image, écriture par ImageIO, ce qui permet de filtrer les métadonnées (EXP-5).
- Ne jamais remplacer un fichier existant sans le demander.

## 9. Commandes et raccourcis

Chaque action est une commande nommée dans un registre unique, utilisé par les menus, la barre d'outils et les raccourcis. Les raccourcis par défaut d'Aperture 3 forment un fichier JSON, les choix de l'utilisateur un second. Gérer les conflits et les claviers AZERTY, où les chiffres demandent Majuscule : les notes doivent marcher sans elle. La liste sera établie d'après la documentation d'Aperture ou l'application elle-même. ⚠

L'annulation passe par les mêmes commandes (TRA-1).

### Apparence (TRA-13)

macOS ne connaît que les apparences claire et sombre. Le mode gris sera donc un thème à nous : apparence sombre du système pour les commandes, avec nos propres gris pour les fonds. Regrouper toutes les couleurs de l'app en un seul endroit, au lieu des valeurs actuellement écrites dans chaque vue. Les gris doivent être neutres, sans teinte, pour ne pas fausser la perception des couleurs des photos. Aujourd'hui, la fenêtre est toujours sombre.

## 10. Prévu pour la V2

- **Mots-clés par IA (CLA-14 à 17)** : interface commune « image → liste de mots-clés avec score ». Deux implémentations prévues : classificateur de Vision et modèle Core ML ajouté par l'utilisateur. Stocker modèle, version et score.
- **Sélections intelligentes (RET-16)** : interface commune « image + indication → masque ». La sélection de sujets de Vision demande macOS 14 ✔ ; sur 12.7, modèle embarqué ou fonction absente.
- **Corrections optiques (RET-14)** : `CIRAWFilter` propose une correction pour certains fichiers (`lensCorrectionSupported`), mais pas pour les PEF de K-5 essayés ✔. Il faudra donc sans doute une base de profils d'objectifs comme Lensfun (licence à examiner).
- **Import depuis Photos (IMP-17)** : deux voies à comparer ⚠. PhotoKit, l'API officielle, demande l'autorisation de l'utilisateur, se limite à la photothèque système et ne donne pas accès à toutes les métadonnées (mots-clés notamment). La lecture directe du paquet `.photoslibrary` donnerait davantage, mais son format n'est pas documenté et change avec macOS. Prévoir le téléchargement des originaux restés dans iCloud.

## 11. Tests et distribution

- Fichiers de test : petite bibliothèque Aperture, PEF des deux boîtiers. Les photos personnelles restent hors du dépôt public.
- Test systématique : l'empreinte de tous les fichiers d'une `.aplibrary`, hors compagnon, est identique avant et après usage.
- Rendu comparé à des images de référence avec tolérance, car les résultats varient selon la carte graphique.
- Distribution hors App Store ; signature et notarisation demandent un compte développeur Apple payant.
- Vérifier la licence de chaque dépendance avant ajout (TRA-11).

## 12. Ordre de réalisation

État : étapes 1 à 4 faites pour l'essentiel. Restent, pour l'étape 1, le K200D et l'essai sur 12.7 ; pour l'étape 3, le choix des images, du stockage et du projet dans l'interface d'import. Étape 5 faite : ouverture directe et dossier compagnon. Étape 6 commencée : notes, rejet, drapeau, étiquettes, mots-clés sans hiérarchie, annulation, recherche et filtres. Restent : albums, albums intelligents, piles, légendes modifiables.

1. **Décodage** : ouvrir des PEF des deux boîtiers, ici et sur 12.7.
2. **`aplib`** : lire une bibliothèque Aperture et comparer avec Aperture.
3. **Catalogue** et photothèque ; import depuis un dossier.
4. **Fenêtre principale** : grille, visionneuse, bande de vignettes, clavier.
5. **Ouverture directe des `.aplibrary`** et dossier compagnon.
6. **Classement** : notes, mots-clés, recherche, albums intelligents, piles.
7. **Retouche**, puis **export**.
8. Cartes mémoire, second écran, loupe, finitions.

Les étapes 1 et 2 attendent les fichiers ; 3 et 4 peuvent commencer sans eux, avec un schéma susceptible de bouger après l'étape 2.

## 13. Risques

| Risque | Réponse |
|---|---|
| Format Aperture : cas non encore observés | Essayer d'autres bibliothèques, dont une grosse |
| Aperçus Aperture absents ou périmés | Les régénérer dans Aperture avant de l'abandonner |
| La reconstruction par Aperture supprime le compagnon | Essai sur copie ; à défaut, compagnon à côté de la bibliothèque |
| Rendu différent entre 12.7 et 27 | Version du décodeur enregistrée, comparaison précoce |
| Mac Intel trop lent | Mesurer dès l'étape 4, rendu réduit pendant les réglages |
