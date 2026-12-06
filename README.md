# larp-launcher

Scripts d'installation et de lancement pour [larp](https://github.com/gamingwithhomie/larp),
la couche de compatibilite qui fait tourner un titre Xbox Series sur Windows.

**Aucun fichier de jeu ni binaire du moteur ici** : uniquement les scripts.
Le moteur (`larp.exe`) vient des releases officielles du projet, sous GPL-3.0-or-later.

## A quoi sert ce depot

Les installations existantes lisent `manifest.txt` a chaque lancement et se
mettent a jour toutes seules quand le numero de `version` augmente. Ca evite de
redistribuer le paquet complet a chaque correction.

## Contenu

| Fichier | Role |
|---|---|
| `JOUER.cmd` | point d'entree unique : installe au premier lancement, puis joue |
| `install.ps1` | detection du jeu, du GPU, de DLSS, du clavier ; generation des lanceurs |
| `update.ps1` | mise a jour du moteur et de ces scripts |
| `MAJ.cmd` | forcer une mise a jour |
| `bin/settings-default.ini` | profil d'image de depart |
| `bin/controls-azerty.ini` | touches ZQSD pour les claviers AZERTY |
