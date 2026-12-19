# COTW Overlay v1.0 - theHunter: Call of the Wild

Deux overlays personnels qui lisent uniquement l'ecran et tes fichiers de sauvegarde (rien n'est modifie dans le jeu) :
- **Potentiel** : sous la fiche d'un animal, les chances de bronze / argent / or / diamant.
- **Suivi** : une barre d'icones en haut de l'ecran, teintees selon ta meilleure medaille par espece, avec un compteur en pourcentage, la mise en avant de la reserve et un mode challenge.

Rien a installer : tout utilise PowerShell et le lecteur de texte (OCR) integres a Windows 10/11.

## Utilisation
1. Lance le jeu en **plein ecran fenetre (borderless)**. Teste en 1920x1080 ; les autres ecrans 16:9 (1280x720, 2560x1440, 3840x2160) sont adaptes automatiquement mais **non testes** (voir Limites).
2. Double-clique sur `COTW_Overlay.exe` (a creer avec `Creer_exe.bat`) ou sur `LancerTout.bat`.
3. Une fenetre de reglages s'ouvre (sur le 2e ecran s'il y en a un). **Quitter** arrete tout.

L'interface est en francais ou en anglais (liste en bas de la fenetre de reglages, par defaut la langue de Windows).

## Reglages du suivi
- Afficher / masquer, visible seulement en jeu, taille des icones, tri par classe, noms sous les icones.
- Tous les animaux ou une seule reserve, avec la reserve choisie mise en avant en mode « tous ».
- Compteur (pourcentage des animaux avec au moins bronze / argent / or / diamant), taille automatique ou manuelle.
- Mode challenge : ignore tes anciens trophees, seuls les nouveaux comptent (pratique pour refaire un gold challenge).

## Creer l'exe
Lance `Creer_exe.bat` : il utilise le compilateur .NET deja present dans Windows et cree un seul `COTW_Overlay.exe` qui contient tout. Windows ou l'antivirus peuvent afficher un avertissement au premier lancement (exe non signe).

## Fichiers
`suivi.txt` / `potentiel.txt` : les programmes (copies en .ps1 au lancement). `suivi.json` : especes, classes et empreintes de la sauvegarde. `especes.json`, `especes_en.json`, `great_one.json` : donnees du potentiel. `icones/` : les icones.

## Limites
- Le potentiel suppose que le score est reparti uniformement dans la plage affichee sur la fiche.
- Les empreintes de sauvegarde des especes jamais chassees sont des deductions : signale toute icone ou espece erronee.
- Teste uniquement en 1920x1080. Sur les autres ecrans 16:9 les zones de lecture sont mises a l'echelle automatiquement (non teste). Si ca ne tombe pas juste, ajoute `"facteur": 1.5` (largeur de l'ecran / 1920) dans un fichier `config.json` place dans `%LOCALAPPDATA%\COTWOverlay` (a cote des scripts extraits par l'exe). Les ecrans ultra-larges et 16:10 ne sont pas pris en charge.
- Le score est lu par comparaison de formes de chiffres (repli sur l'OCR de Windows). Si un chiffre est mal lu, envoie le dossier `debug` et `suivi_log.txt`.
- Les noms de reserve connus sont dans `suivi.json` (`noms_reserves`). Les reserves **5, 7, 15 et 18** n'ont pas encore de nom (le menu affiche « reserve n°5 », etc.) : si tu les connais, ajoute-les dans `noms_reserves` ou signale-les.
