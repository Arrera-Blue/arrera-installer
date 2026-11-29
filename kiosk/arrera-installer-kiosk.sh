#!/bin/bash
# ==============================================================================
# Arrera Linux - Script de session Kiosque pour Calamares
# Lance Calamares dans un compositeur ultra-léger (cage sous Wayland ou openbox)
# sans démarrer l'environnement lourd GNOME sur le média d'installation Live.
# ==============================================================================

set -e

# Configuration des variables d'environnement (requis pour Wayland et Qt en root)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/0}"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 0700 "$XDG_RUNTIME_DIR"
export XDG_SESSION_TYPE="${XDG_SESSION_TYPE:-wayland}"
export QT_QPA_PLATFORM="wayland;xcb"
export GDK_BACKEND="wayland,x11"
export XDG_CURRENT_DESKTOP="GNOME"
export DESKTOP_SESSION="gnome"
export QT_QPA_PLATFORMTHEME="gnome"
export GTK_THEME="Adwaita"
export XCURSOR_THEME="Adwaita"
export XCURSOR_SIZE="24"
export MOZ_ENABLE_WAYLAND=1

# Configuration du clavier pour le compositeur Wayland (Cage / wlroots)
# Détecte la disposition configurée dans le système (ex: fr) ou applique fr par défaut
KEYMAP="$(localectl status 2>/dev/null | awk -F': ' '/X11 Layout/ {print $2}' | tr -d ' ' || true)"
if [ -z "$KEYMAP" ]; then
    KEYMAP="$(awk -F'=' '/KEYMAP/ {gsub(/["'\'' ]/, "", $2); print $2}' /etc/vconsole.conf 2>/dev/null || true)"
fi
export XKB_DEFAULT_LAYOUT="${KEYMAP:-fr}"
export XKB_DEFAULT_MODEL="pc105"

CALAMARES_BIN="$(command -v calamares || echo "/usr/bin/calamares")"

if [ ! -x "$CALAMARES_BIN" ]; then
    echo "ERREUR: Binaire Calamares non trouvé ($CALAMARES_BIN)." >&2
    exit 1
fi

# S'assurer que le répertoire QML existe (Calamares l'exige au démarrage)
mkdir -p /usr/share/calamares/qml

# Détection et application dynamique de la configuration et du branding selon l'édition installée
if [ -d /usr/share/calamares/branding/arrera-education ] && [ -f /etc/calamares/settings-education.conf ]; then
    cp -f /etc/calamares/settings-education.conf /etc/calamares/settings.conf 2>/dev/null || true
elif [ -d /usr/share/calamares/branding/arrera-enterprise ] && [ -f /etc/calamares/settings-enterprise.conf ]; then
    cp -f /etc/calamares/settings-enterprise.conf /etc/calamares/settings.conf 2>/dev/null || true
elif [ -d /usr/share/calamares/branding/arrera-server ] && [ -f /etc/calamares/settings-server.conf ]; then
    cp -f /etc/calamares/settings-server.conf /etc/calamares/settings.conf 2>/dev/null || true
elif [ -d /usr/share/calamares/branding/arrera-home ] && [ -f /etc/calamares/settings-home.conf ]; then
    cp -f /etc/calamares/settings-home.conf /etc/calamares/settings.conf 2>/dev/null || true
fi

# Neutralisation préventive du module 'bootloader' dans les settings Calamares
for conf in /etc/calamares/settings.conf /etc/calamares/settings-*.conf /usr/share/calamares/settings.conf; do
    [ -f "$conf" ] || continue
    sed -i -E '/^[[:space:]]*-[[:space:]]*bootloader[[:space:]]*$/d' "$conf" 2>/dev/null || true
done

# Configuration dynamique de la table de partition sur x86_64 selon le mode (UEFI -> gpt | BIOS -> msdos)
if [ "$(uname -m)" = "x86_64" ]; then
    for pconf in /etc/calamares/modules/partition.conf /etc/calamares/modules/partition-*.conf /usr/share/calamares/modules/partition.conf; do
        [ -f "$pconf" ] || continue
        if [ -d /sys/firmware/efi ]; then
            TARGET_PT="gpt"
        else
            TARGET_PT="msdos"
        fi
        if grep -qE '^[[:space:]]*defaultPartitionTableType:' "$pconf"; then
            sed -i -E "s/^[[:space:]]*defaultPartitionTableType:.*/defaultPartitionTableType: \"${TARGET_PT}\"/" "$pconf" 2>/dev/null || true
        else
            echo "defaultPartitionTableType: \"${TARGET_PT}\"" >> "$pconf"
        fi
        if grep -qE '^[[:space:]]*createHybridBootloaderLayout:' "$pconf"; then
            sed -i -E 's/^[[:space:]]*createHybridBootloaderLayout:.*/createHybridBootloaderLayout: false/' "$pconf" 2>/dev/null || true
        else
            echo "createHybridBootloaderLayout: false" >> "$pconf"
        fi
    done
fi

# ==============================================================================
# Préparation de la racine LiveOS pour Calamares unpackfs (/run/rootfsbase)
# Fedora LiveOS fournit l'image racine ext4 via dracut ou device-mapper.
# ==============================================================================
mkdir -p /run/rootfsbase
if ! mountpoint -q /run/rootfsbase; then
    if [ -b /dev/mapper/live-base ]; then
        mount -o ro /dev/mapper/live-base /run/rootfsbase 2>/dev/null || true
    elif [ -b /dev/mapper/live-rw ]; then
        mount -o ro /dev/mapper/live-rw /run/rootfsbase 2>/dev/null || true
    elif [ -f /run/initramfs/live/LiveOS/rootfs.img ]; then
        mount -o loop,ro /run/initramfs/live/LiveOS/rootfs.img /run/rootfsbase 2>/dev/null || true
    elif [ -f /run/install/repo/LiveOS/rootfs.img ]; then
        mount -o loop,ro /run/install/repo/LiveOS/rootfs.img /run/rootfsbase 2>/dev/null || true
    fi
fi

# Nettoyer l'affichage TTY1 et masquer le curseur pour une transition graphique propre
clear >/dev/tty1 2>/dev/null || true
setterm -cursor off >/dev/tty1 2>/dev/null || true

# Fonction de fin d'installation / sortie (affiche le menu uniquement en cas de fermeture)
on_exit_prompt() {
    exec 1>/dev/tty1 2>&1
    setterm -cursor on >/dev/tty1 2>/dev/null || true
    clear >/dev/tty1 2>/dev/null || true

    echo ""
    echo "=========================================================="
    echo "   Session d'installation Arrera Linux terminée"
    echo "=========================================================="
    if [ -f "/root/.cache/calamares/session.log" ]; then
        echo "--- Dernières lignes du journal (/root/.cache/calamares/session.log) ---"
        tail -n 25 /root/.cache/calamares/session.log || true
        echo "-------------------------------------------------------------------------"
    fi
    echo "Que souhaitez-vous faire ?"
    echo "  1) Redémarrer l'ordinateur (reboot)"
    echo "  2) Éteindre l'ordinateur (poweroff)"
    echo "  3) Ouvrir une invite de commande (bash)"
    echo "  4) Relancer l'installateur"
    echo "=========================================================="
    read -r -p "Votre choix [1-4] (défaut: 1 dans 30s): " -t 30 CHOICE || CHOICE=1
    case "$CHOICE" in
        2)
            echo "Extinction du système..."
            systemctl poweroff || poweroff
            ;;
        3)
            echo "Ouverture du shell de secours..."
            exec /bin/bash
            ;;
        4)
            exec "$0"
            ;;
        1|*)
            echo "Redémarrage du système..."
            systemctl reboot || reboot
            ;;
    esac
}

# Gestion de sortie : exécute directement l'action demandée par l'écran graphique de fin
handle_exit() {
    if [ -f /run/arrera-power-action ]; then
        local action
        action="$(tr -d '[:space:]' < /run/arrera-power-action 2>/dev/null || true)"
        rm -f /run/arrera-power-action 2>/dev/null || true
        case "$action" in
            reboot)
                systemctl reboot || reboot
                exit 0
                ;;
            poweroff)
                systemctl poweroff || poweroff
                exit 0
                ;;
            shell)
                exec 0</dev/tty1 1>/dev/tty1 2>&1 || true
                setterm -cursor on >/dev/tty1 2>/dev/null || true
                clear >/dev/tty1 2>/dev/null || true
                exec /bin/bash
                ;;
        esac
    fi
    on_exit_prompt
}

# Nettoyer toute action d'alimentation résiduelle avant de démarrer la session
rm -f /run/arrera-power-action 2>/dev/null || true

# Quitter Plymouth juste avant de démarrer le compositeur graphique
plymouth quit 2>/dev/null || true

# Définition du lanceur de session (Wi-Fi + Calamares + écran de fin)
SESSION_RUNNER="/usr/bin/arrera-session-runner.sh"
if [ ! -x "$SESSION_RUNNER" ]; then
    SESSION_RUNNER="$SCRIPT_DIR/arrera-session-runner.sh"
    chmod +x "$SESSION_RUNNER" 2>/dev/null || true
fi

# 1. Exécution avec Cage (Compositeur Wayland Kiosque plein écran)
if command -v cage >/dev/null 2>&1; then
    cage -s -- "$SESSION_RUNNER" || true
    handle_exit
    exit 0
fi

# 2. Fallback avec Sway si présent
if command -v sway >/dev/null 2>&1; then
    sway --config /dev/null -c "$SESSION_RUNNER" || true
    handle_exit
    exit 0
fi

# 3. Fallback X11 (Openbox / xinit)
if command -v xinit >/dev/null 2>&1; then
    export DISPLAY="${DISPLAY:-:0}"
    xinit "$SESSION_RUNNER" -- :0 vt1 || true
    handle_exit
    exit 0
fi

# 4. Lancement direct (si un serveur graphique tourne déjà)
"$SESSION_RUNNER" || true
handle_exit
exit 0
