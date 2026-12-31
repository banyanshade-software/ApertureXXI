# ApertureXXI : spécifications fonctionnelles

Logiciel macOS natif de tri, de classement et de retouche photo, dans l'esprit d'Aperture.

**Statut** : 📝 proposé · ✅ validé · ❌ écarté
**Priorité** : V1 (première version utilisable) · V2 · Plus tard

Tout est 📝 tant que la section n'a pas été passée en revue.

## Principes

- **P1. Pas de modules.** On trie, classe et retouche au même endroit. ✅
- **P2. Même interface partout.** Le plein écran garde la disposition, les panneaux et les commandes du mode fenêtré. Pas d'interface spécifique au plein écran, contrairement à Aperture. ✅
- **P3. Originaux intouchables.** Aucun fichier original n'est jamais modifié ; toute retouche est non destructive.
- **P4. Travailler directement dans les bibliothèques Aperture existantes**, sans import obligatoire. ✅ Les données propres à Aperture ne sont jamais modifiées : le travail est enregistré à part, dans la bibliothèque (APL-11).
- **P5. Clavier d'abord.** Toute action de tri est faisable sans la souris.

## Vocabulaire

- **Original** : le fichier issu de l'appareil.
- **Version** : un jeu de réglages et de métadonnées appliqué à un original. Un original a une ou plusieurs versions.
- **Projet** : conteneur principal. Chaque original appartient à un seul projet.
- **Album** : sélection de versions, sans duplication. Une version peut être dans plusieurs albums.
- **Pile** : groupe d'images proches, représenté par une image choisie.

## 1. Import (IMP)

| N° | Fonctionnalité | Priorité | Statut |
|---|---|---|---|
| IMP-1 | Importer depuis un dossier ou un disque, sous-dossiers compris, ou par glisser-déposer | V1 | ✅ |
| IMP-2 | Importer depuis une carte mémoire ou un appareil connecté, avec détection automatique | V1 | ✅ |
| IMP-3 | Prévisualiser en grille et cocher les images avant l'import | V1 | ✅ |
| IMP-4 | Choisir la destination : nouveau projet ou projet existant | V1 | ✅ |
| IMP-5 | Choisir le stockage : copier dans la photothèque, copier ailleurs, ou laisser en place. Par défaut : copier dans la photothèque | V1 | ✅ |
| IMP-6 | Détecter les doublons, y compris les fichiers renommés, et les décocher par défaut | V1 | ✅ |
| IMP-7 | Paires RAW+JPEG : une seule image, le RAW faisant foi, avec bascule possible vers le JPEG | V1 | ✅ |
| IMP-8 | Travailler sur les images déjà importées pendant que l'import continue | V1 | ✅ |
| IMP-9 | Vérifier les copies avant de proposer d'effacer la carte ; jamais d'effacement automatique | V1 | ✅ |
| IMP-10 | Renommer selon un modèle (date, compteur, nom du projet...) | V2 | ✅ |
| IMP-11 | Appliquer à l'import des métadonnées (auteur, copyright, mots-clés) et un préréglage de retouche | V2 | ✅ |
| IMP-12 | Copier simultanément vers un second disque de sauvegarde | V2 | ✅ |
| IMP-13 | Découper automatiquement en projets selon la date ou les écarts de temps | V2 | ✅ |
| IMP-14 | Corriger l'heure de prise de vue (fuseau, horloge mal réglée) | V2 | ✅ |
| IMP-15 | Importer les vidéos | - | ❌ |
| IMP-16 | Prise de vue connectée (tethering) | Plus tard | ✅ |
| IMP-17 | Importer une photothèque Photos d'Apple : originaux, albums, favoris et métadonnées accessibles. Import seulement, sans travailler directement dedans ; vidéos ignorées | V2 | ✅ |

### Bibliothèques Aperture

| N° | Fonctionnalité | Priorité | Statut |
|---|---|---|---|
| APL-1 | Ouvrir une `.aplibrary` et travailler directement dedans, sans import : parcourir, classer, retoucher, exporter | V1 | ✅ |
| APL-2 | Autre possibilité : importer tout ou partie de la bibliothèque dans une photothèque ApertureXXI | V1 | ✅ |
| APL-3 | Reprendre dossiers, projets, albums, versions, piles, notes, drapeaux, étiquettes, mots-clés, légendes et IPTC | V1 | ✅ |
| APL-4 | Reprendre les originaux gérés et référencés, avec reconnexion des fichiers introuvables | V1 | ✅ |
| APL-5 | Une version retouchée dans Aperture s'affiche avec l'aperçu généré par Aperture s'il est à jour, sinon avec sa vignette (1024 px), en le signalant | V1 | ✅ |
| APL-6 | Convertir les réglages ayant un équivalent ; conserver les autres et les signaler | À revoir après la V1 | 📝 |
| APL-7 | Lire les albums intelligents d'Aperture ; signaler les critères non pris en charge | V1 | ✅ |
| APL-8 | Rapport à l'ouverture ou à l'import : repris, non repris (dont vidéos et retouches), aperçus manquants | V1 | ✅ |
| APL-9 | Écrire dans le format natif d'Aperture | - | ❌ |
| APL-10 | Retoucher une image déjà retouchée dans Aperture crée une nouvelle version à partir de l'original ; l'ancien rendu reste visible | V1 | ✅ |
| APL-11 | Enregistrer le travail (classement, retouches, nouvelles photos) dans un dossier compagnon à l'intérieur de la `.aplibrary`. Aperture continue de voir sa version d'origine | V1 | ✅ |
| APL-12 | Si la bibliothèque a changé dans Aperture depuis la dernière ouverture, reprendre ces changements. En cas de conflit sur une même information, la valeur ApertureXXI l'emporte | V1 | ✅ |
| APL-13 | Refuser d'ouvrir une bibliothèque déjà ouverte dans Aperture | V1 | ✅ |
| APL-14 | Supprimer une image d'une `.aplibrary` la retire d'ApertureXXI seulement ; le fichier reste en place et l'espace disque n'est pas libéré | V1 | ✅ |
| APL-15 | Conserver les données de lieux et de visages d'Aperture, même tant qu'elles ne sont pas affichées | V1 | ✅ |

**Limite connue** : les algorithmes d'Aperture sont propriétaires. Un réglage converti donnera un rendu proche, pas identique. Version visée : Aperture 3. Le format sera étudié sur de vraies bibliothèques, petites et grosses, fournies le moment venu (disque externe).

**À vérifier sur une copie** : Aperture ouvre normalement une bibliothèque contenant le dossier compagnon, et ses fonctions de réparation et de reconstruction ne le suppriment pas.

## 2. Stockage (STO)

| N° | Fonctionnalité | Priorité | Statut |
|---|---|---|---|
| STO-1 | Photothèque unique visible comme un seul élément dans le Finder | V1 | ✅ |
| STO-2 | Originaux gérés (dans la photothèque) ou référencés (ailleurs), mélangeables | V1 | ✅ |
| STO-3 | Disque débranché : l'image reste consultable et classable grâce à son aperçu | V1 | ✅ |
| STO-4 | Retrouver et reconnecter les originaux déplacés | V1 | ✅ |
| STO-5 | Corbeille interne, avec confirmation avant suppression réelle d'un original | V1 | ✅ |
| STO-6 | Vérifier et réparer la photothèque ; sauvegarde automatique du catalogue | V1 | ✅ |
| STO-7 | Convertir géré ↔ référencé et déplacer les originaux | V2 | ✅ |
| STO-8 | Sauvegarde de la photothèque sur disque externe (les « coffres » d'Aperture) | - | ❌ |
| STO-9 | Créer et ouvrir plusieurs photothèques, une à la fois | V1 | ✅ |
| STO-10 | Synchronisation entre plusieurs Mac | Plus tard | ✅ |
| STO-11 | Exporter un projet comme photothèque ; fusionner des photothèques | V2 | ✅ |
| STO-12 | Photothèque entière sur disque externe ; disques réseau non pris en charge | V1 | ✅ |

## 3. Visualisation (VIS)

| N° | Fonctionnalité | Priorité | Statut |
|---|---|---|---|
| VIS-1 | Trois affichages : grille, image seule, image avec bande de vignettes à gauche ou en bas | V1 | ✅ |
| VIS-2 | Plein écran identique au mode fenêtré (P2) ; chaque panneau est masquable dans les deux cas | V1 | ✅ |
| VIS-3 | Zoom ajusté, 100 % et libre | V1 | ✅ |
| VIS-4 | Comparer plusieurs images côte à côte, zoom et déplacement synchronisés | V1 | ✅ |
| VIS-5 | Afficher l'original sans retouche, par une touche | V1 | ✅ |
| VIS-6 | Informations de prise de vue, histogramme, zones brûlées ou bouchées | V1 | ✅ |
| VIS-7 | Loupe | V1 | ✅ |
| VIS-8 | Second écran | V1 | ✅ |
| VIS-9 | Table lumineuse : disposition libre des images | Plus tard | ✅ |
| VIS-10 | Disposition d'Aperture : inspecteur à gauche (bibliothèque, métadonnées, réglages), barre d'outils en haut | V1 | ✅ |
| VIS-11 | Panneaux flottants (HUD) | - | ❌ |

## 4. Classement (CLA)

| N° | Fonctionnalité | Priorité | Statut |
|---|---|---|---|
| CLA-1 | Dossiers, projets et albums dans une barre latérale | V1 | ✅ |
| CLA-2 | Notes de 0 à 5 étoiles et rejet, au clavier, avec passage automatique à la suivante en option | V1 | ✅ |
| CLA-3 | Drapeau et étiquettes de couleur | V1 | ✅ |
| CLA-4 | Mots-clés hiérarchiques | V1 | ✅ |
| CLA-5 | Légende, titre, auteur, copyright (IPTC), modifiables par lot | V1 | ✅ |
| CLA-6 | Recherche et filtres combinables : note, date, mots-clés, boîtier, objectif, texte | V1 | ✅ |
| CLA-7 | Plusieurs versions d'un même original | V1 | ✅ |
| CLA-8 | Albums intelligents | V1 | ✅ |
| CLA-9 | Piles manuelles ou automatiques selon l'écart de temps, avec choix de la meilleure image | V1 | ✅ |
| CLA-10 | Lieux : carte et position GPS | V2 | ✅ |
| CLA-11 | Visages : regroupement par personne, traité localement | Plus tard | ✅ |
| CLA-12 | Recherche en langage libre par contenu (« coucher de soleil sur la plage »), traitée localement | Plus tard | ✅ |
| CLA-13 | Images rejetées masquées par défaut | V1 | ✅ |
| CLA-14 | Mots-clés automatiques par IA, avec des modèles ajoutables et remplaçables (YOLO par exemple) | V2 | ✅ |
| CLA-15 | Analyse locale en arrière-plan, sur une sélection, un projet ou toute la photothèque, ou à l'import | V2 | ✅ |
| CLA-16 | Mots-clés d'IA distincts des mots-clés manuels : modèle et score conservés, à accepter ou refuser, supprimables en bloc | V2 | ✅ |
| CLA-17 | Correspondance entre les catégories d'un modèle et les mots-clés de l'utilisateur (« dog » → « Chien ») | V2 | ✅ |

## 5. Retouche (RET)

| N° | Fonctionnalité | Priorité | Statut |
|---|---|---|---|
| RET-1 | Réglages non destructifs, activables et réinitialisables un par un | V1 | ✅ |
| RET-2 | Exposition, contraste, luminosité, point noir | V1 | ✅ |
| RET-3 | Balance des blancs, avec pipette | V1 | ✅ |
| RET-4 | Hautes lumières et ombres | V1 | ✅ |
| RET-5 | Saturation et vibrance | V1 | ✅ |
| RET-6 | Recadrage, redressement, rotation, retournement | V1 | ✅ |
| RET-7 | Copier/coller les réglages, en choisissant lesquels, sur une ou plusieurs images | V1 | ✅ |
| RET-8 | Netteté et réduction du bruit | V1 | ✅ |
| RET-9 | Niveaux et courbes | V1 | ✅ |
| RET-10 | Couleur par teinte ; noir et blanc | V2 | ✅ |
| RET-11 | Suppression des taches simples (poussières sur le capteur) | V1 | ✅ |
| RET-12 | Application au pinceau de n'importe quel réglage, avec détection des contours | V2 | ✅ |
| RET-13 | Préréglages personnels | V1 | ✅ |
| RET-14 | Correction automatique des déformations (coussinet, barillet) et des aberrations chromatiques ; méthode à définir | V2 | ✅ |
| RET-21 | Correction du vignetage | V2 | ✅ |
| RET-15 | Ouvrir dans un éditeur externe, le résultat revenant à côté de l'original | V2 | ✅ |
| RET-16 | Sélections intelligentes : sujet, ciel, arrière-plan, personnes, ou objet désigné d'un clic ou d'un cadre | V2 | ✅ |
| RET-17 | Clonage et correction au pinceau | V2 | ✅ |
| RET-18 | Une sélection intelligente produit un masque utilisable avec tout réglage, corrigeable au pinceau, inversable et combinable | V2 | ✅ |
| RET-19 | Sélection par plage de couleur ou de luminosité | V2 | ✅ |
| RET-20 | Copier une sélection intelligente vers d'autres images la recalcule sur chacune | V2 | ✅ |

## 6. Export et sorties (EXP)

| N° | Fonctionnalité | Priorité | Statut |
|---|---|---|---|
| EXP-1 | Exporter en JPEG, HEIC, TIFF ou PNG : taille, qualité, profil de couleur | V1 | ✅ |
| EXP-2 | Exporter l'original, avec métadonnées en fichier XMP en option | V1 | ✅ |
| EXP-3 | Préréglages d'export | V1 | ✅ |
| EXP-4 | Export en arrière-plan, avec progression et annulation | V1 | ✅ |
| EXP-5 | Choisir les métadonnées incluses, notamment retirer la position GPS | V1 | ✅ |
| EXP-6 | Glisser une image vers une autre app ; menu Partager de macOS | V1 | ✅ |
| EXP-7 | Modèles de nom et de sous-dossiers | V1 | ✅ |
| EXP-8 | Filigrane, nettement plus simple que dans Aperture | V2 | ✅ |
| EXP-12 | Filigrane texte créé dans l'app (police, couleur, opacité, champs comme l'auteur ou l'année), ou image importée | V2 | ✅ |
| EXP-13 | Placement du filigrane à la souris sur un aperçu réel ; taille et marges proportionnelles à l'image, quels que soient l'orientation et le format d'export | V2 | ✅ |
| EXP-14 | Filigranes enregistrés, réutilisables dans les préréglages d'export | V2 | ✅ |
| EXP-9 | Impression et planches-contact | V2 | ✅ |
| EXP-10 | Diaporama | - | ❌ |
| EXP-11 | Livres et pages web | - | ❌ |

## 7. Transversal (TRA)

| N° | Fonctionnalité | Priorité | Statut |
|---|---|---|---|
| TRA-1 | Annuler/rétablir sur toutes les actions de classement et de retouche | V1 | ✅ |
| TRA-2 | Gestion des couleurs de bout en bout, écrans large gamut compris | V1 | ✅ |
| TRA-3 | Rester fluide avec une photothèque de 1 To et 10 000 images, y compris sur disque externe | V1 | ✅ |
| TRA-4 | Reprendre par défaut les raccourcis clavier d'Aperture 3 | V1 | ✅ |
| TRA-5 | Fonctionnement entièrement local, sans compte | V1 | ✅ |
| TRA-6 | Interface en français et en anglais | V1 | ✅ |
| TRA-7 | Raccourcis configurables | V1 | ✅ |
| TRA-8 | Affichage et export HDR | Plus tard | ✅ |
| TRA-9 | Fonctionner à partir de macOS 12.7, sur Mac Intel et Apple Silicon | V1 | ✅ |
| TRA-10 | RAW pris en charge : ceux que macOS sait lire. À tester en priorité : Pentax K-5 et K200D, en PEF, y compris sur macOS 12.7 | V1 | ✅ |
| TRA-11 | Distribution en open source sous GPLv3 : dépendances et modèles d'IA à licence compatible | V1 | ✅ |
| TRA-12 | Calculs de retouche et d'export en 32 bits flottants par canal | V1 | ✅ |
| TRA-13 | Préférence d'apparence : clair, sombre, selon le réglage du système, ou « gris », qui rappelle Aperture | V1 | ✅ |

## Questions ouvertes

- Nom définitif, à choisir avant toute publication (« Aperture » est associé à Apple)
