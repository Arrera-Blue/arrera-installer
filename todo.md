# TODO — `arrera-installer` : Nouvel Écran Graphique de Fin d'Installation (3 Boutons + Retrait du Support style Ubuntu)

Ce document détaille les modifications à apporter dans `arrera-installer` pour remplacer la page de fin par défaut de Calamares (avec ses boutons *Précédent*, *Suivant*, *Terminé* puis le menu texte sur `tty1`) par un **écran graphique de fin d'installation sur-mesure** avec retrait du média d'installation à la Ubuntu.

---

## 1. Objectif UX

À la fin de l'installation (100 %), à la place de la page `finished` standard de Calamares (qui affiche encore la barre inférieure *Précédent / Suivant / Terminé* puis bascule sur le menu texte `tty1`) :
1. **Plus aucun bouton *Précédent*, *Suivant* ou *Terminé***.
2. **À la place, 3 boutons d'action directs** :
   - **Redémarrer sur le nouveau système** -> bascule sur un écran à la Ubuntu demandant de **retirer le disque / la clé USB d'installation puis d'appuyer sur Entrée** avant de redémarrer.
   - **Éteindre le système** -> (avec demande de retrait du support ou extinction directe) éteint la machine.
   - **Ouvrir le terminal** -> ouvre un terminal pour inspecter le système ou déboguer, tout en permettant de revenir ensuite redémarrer ou éteindre.

---

## 2. Modifications à effectuer dans `arrera-installer`

### [ ] A. Désactiver la page `finished` native de Calamares (`config/settings*.conf`)
- **Fichiers** :
  - [config/settings.conf](file:///Users/baptistep/Documents/arrera-blue/arrera-installer/config/settings.conf)
  - [config/settings-home.conf](file:///Users/baptistep/Documents/arrera-blue/arrera-installer/config/settings-home.conf)
  - [config/settings-education.conf](file:///Users/baptistep/Documents/arrera-blue/arrera-installer/config/settings-education.conf)
  - [config/settings-enterprise.conf](file:///Users/baptistep/Documents/arrera-blue/arrera-installer/config/settings-enterprise.conf)
  - [config/settings-server.conf](file:///Users/baptistep/Documents/arrera-blue/arrera-installer/config/settings-server.conf)
- **Actions** :
  1. Supprimer le bloc final :
     ```yaml
     - show:
         - finished
     ```
     de la section `sequence:`.
  2. Passer **`quit-at-end: true`** (au lieu de `false`) pour que Calamares se ferme automatiquement dès la fin de l'étape `umount` (100 %), sans jamais afficher sa barre *Précédent / Suivant / Terminé*.
  3. Supprimer `config/modules/finished.conf` s'il n'est plus utilisé.

---

### [ ] B. Créer l'écran graphique de fin d'installation (`kiosk/arrera-finish-dialog.py`)
- **Nouveau fichier** : `kiosk/arrera-finish-dialog.py` (installé dans `/usr/bin/arrera-finish-dialog.py` via le `Makefile` et `rpm/arrera-installer.spec`).
- **Fonctionnement** (exécuté directement dans la session Wayland `cage` par `arrera-session-runner.sh` dès la fermeture de Calamares) :
  1. **Détection automatique du thème et de l'édition** depuis `/etc/calamares/settings.conf` (`branding:` -> `arrera-home` bleu `#3584e4`, `arrera-education` vert émeraude `#21a48c`, `arrera-enterprise` violet `#9141ac`, `arrera-server` noir `#303030`) et chargement du logo correspondant dans `/usr/share/calamares/branding/<edition>/arrera-logo.png`.
  2. **Vue 1 — Page « Installation terminée »** (sans barre *Précédent / Suivant / Terminé*) :
     - Logo de l'édition, titre **« Installation terminée »** et message de confirmation.
     - **3 boutons** :
       1. **« Redémarrer sur le nouveau système »** (bouton principal coloré selon l'édition) -> passe à la **Vue 2 (Retrait du média à la Ubuntu)**.
       2. **« Éteindre le système »** -> passe à la **Vue 2** en mode extinction (`poweroff`).
       3. **« Ouvrir le terminal »** ->
          - Si un émulateur de terminal graphique est présent sur le Live (`ptyxis`, `kgx`, `gnome-terminal`, `xfce4-terminal`, `xterm`), le lance par-dessus la fenêtre (et revient à la fenêtre de fin dès que le terminal est fermé).
          - Sinon (ex: ISO Serveur minimale sans terminal GUI), intègre un terminal / invite de commande interactive directement dans une vue dédiée de la fenêtre GTK avec un bouton *« Retour »* pour revenir aux boutons *Redémarrer / Éteindre*.
  3. **Vue 2 — Écran « Retirez le support d'installation » (style Ubuntu)** :
     - Tente de déverrouiller/éjecter automatiquement le lecteur CD/ISO Live (`eject /dev/sr0 2>/dev/null || true`).
     - Affiche au centre :
       **« Veuillez retirer le disque d'installation, puis appuyez sur ENTRÉE »** (avec également un bouton *« Redémarrer maintenant (Entrée) »*).
     - Dès l'appui sur la touche **`Entrée`** (ou le clic sur le bouton), crée `/run/arrera-power-action` (`reboot` ou `poweroff`) et déclenche immédiatement `systemctl reboot` ou `systemctl poweroff`.

---

### [ ] C. Intégration dans `kiosk/arrera-session-runner.sh` et `kiosk/arrera-installer-kiosk.sh`
- **Fichier** : [kiosk/arrera-session-runner.sh](file:///Users/baptistep/Documents/arrera-blue/arrera-installer/kiosk/arrera-session-runner.sh)
  - Après `"$CALAMARES_BIN" -d -c /etc/calamares`, lancer `/usr/bin/arrera-finish-dialog.py` tant que l'on est dans `cage`.
- **Fichier** : [kiosk/arrera-installer-kiosk.sh](file:///Users/baptistep/Documents/arrera-blue/arrera-installer/kiosk/arrera-installer-kiosk.sh)
  - Si `/run/arrera-power-action` contient `reboot` ou `poweroff`, exécuter directement `systemctl reboot` / `systemctl poweroff` en sortie de `cage` sans afficher l'ancien menu texte `on_exit_prompt` sur `tty1`.

---

### [ ] D. Redémarrage systématique à la fin de l'OOBE graphique (`kiosk/arrera-oobe.sh`)
- **Fichier** : [kiosk/arrera-oobe.sh](file:///Users/baptistep/Documents/arrera-blue/arrera-installer/kiosk/arrera-oobe.sh)
- **Action** :
  - À la fin de l'assistant de premier démarrage (`arrera-blue-lynx`), une fois que l'utilisateur a cliqué sur **« Commencer »**, après la suppression de `arrera-oobe.service` et l'activation de `graphical.target` + `gdm.service` (sur les éditions graphiques `home`, `education`, `enterprise`), déclencher **systématiquement** un redémarrage (`systemctl reboot || reboot`) au lieu d'un simple `systemctl isolate graphical.target`.
  - Garantit que le nouveau noyau (Fedora mis à jour par `abpm update` ou CachyOS), les pilotes Mesa, la locale, le hostname et les applications Flatpak sont 100 % chargés dès la première ouverture de session GDM.

---

### [ ] E. Mise à jour du `Makefile` et de `rpm/arrera-installer.spec`
- **Fichiers** :
  - [Makefile](file:///Users/baptistep/Documents/arrera-blue/arrera-installer/Makefile) : ajouter la validation `python3 -m py_compile kiosk/arrera-finish-dialog.py` dans `validate` et l'installation `install -m 0755 kiosk/arrera-finish-dialog.py $(DESTDIR)$(BINDIR)/arrera-finish-dialog.py` dans `install`.
  - [rpm/arrera-installer.spec](file:///Users/baptistep/Documents/arrera-blue/arrera-installer/rpm/arrera-installer.spec) : ajouter `%{_bindir}/arrera-finish-dialog.py` dans `%files`, supprimer `finished.conf` si retiré, et incrémenter `Release` à `24%{?dist}` (`2026.beta.1-24`).
