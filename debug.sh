#!/usr/bin/env bash
# ==============================================================================
# Arrera Linux - Lanceur DEBUG 100 % SÉCURISÉ (Mode Simulation Uniquement)
#
# Garanties de sécurité :
#   - Ne modifie PAS /etc/calamares, /usr/share/calamares ni /usr/bin (dossier /tmp isolé)
#   - Neutralise TOUS les modules d'exécution système/disque (partition, mount,
#     unpackfs, fstab, bootloader, localecfg, services-systemd, postinstall, umount)
#   - Remplace l'étape d'installation par une simulation inoffensive (echo + sleep)
#   - Lance l'écran de fin (arrera-finish-dialog.py) en mode --demo (aucun reboot/poweroff)
#   - S'exécute sans privilèges root par défaut (option --root uniquement si besoin
#     d'afficher la liste des disques dans l'écran de partitionnement, toujours sans écriture)
# ==============================================================================

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
MAGENTA='\033[0;35m'
BOLD='\033[1m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo -e "${BLUE}${BOLD}==========================================================${NC}"
echo -e "${CYAN}${BOLD}   Arrera Linux - Mode DEBUG Sécurisé (Sans Action OS)   ${NC}"
echo -e "${BLUE}${BOLD}==========================================================${NC}"

usage() {
    echo -e "${BOLD}Usage:${NC} $0 [OPTIONS]"
    echo ""
    echo -e "${BOLD}Description:${NC}"
    echo "  Lance l'installateur Calamares (puis l'écran graphique de fin) depuis"
    echo "  un répertoire temporaire isolé en mode SIMULATION STRICT :"
    echo "  aucune écriture disque, aucun formatage, aucune modification du système."
    echo ""
    echo -e "${BOLD}Options d'édition :${NC}"
    echo -e "  ${GREEN}--edition, -e <nom>${NC}  Déclinaison à tester (si omis, un menu interactif s'affiche) :"
    echo -e "                        ${CYAN}home${NC}       : Arrera Blue Édition Home"
    echo -e "                        ${CYAN}education${NC}  : Arrera Blue Édition Éducation"
    echo -e "                        ${CYAN}enterprise${NC} : Arrera Blue Édition Entreprise"
    echo -e "                        ${CYAN}server${NC}     : Arrera Blue Édition Serveur"
    echo ""
    echo -e "${BOLD}Options d'exécution :${NC}"
    echo -e "  ${GREEN}--finish, -f${NC}         Teste uniquement l'écran de fin (arrera-finish-dialog.py --demo)"
    echo -e "  ${GREEN}--wifi, -w${NC}           Teste uniquement l'assistant Wi-Fi (arrera-wifi-setup.py --force)"
    echo -e "  ${GREEN}--no-finish${NC}          Ne lance pas l'écran de fin simulé après Calamares"
    echo -e "  ${GREEN}--kiosk, -k${NC}          Force le lancement dans Cage (Wayland plein écran)"
    echo -e "  ${GREEN}--root${NC}               Exécute Calamares via sudo (utile pour lister les disques dans"
    echo -e "                        l'écran partitionnement ; toutes les écritures restent neutralisées)"
    echo -e "  ${GREEN}--no-deps${NC}            Ignore la vérification des paquets requis"
    echo -e "  ${GREEN}--dry-run, --demo${NC}    (Actif par défaut, conservé par compatibilité)"
    echo -e "  ${GREEN}--help, -h${NC}           Affiche cette aide"
    echo ""
}

FORCE_KIOSK=0
SKIP_DEPS=0
USE_ROOT=0
RUN_FINISH=1
ONLY_FINISH=0
ONLY_WIFI=0
EDITION=""

while [ $# -gt 0 ]; do
    case "$1" in
        --edition|-e)
            if [ -n "${2:-}" ] && [[ ! "$2" =~ ^- ]]; then
                EDITION="$2"
                shift 2
            else
                echo -e "${RED}Erreur : --edition requiert un argument (home, education, enterprise, server).${NC}"
                exit 1
            fi
            ;;
        --finish|-f)
            ONLY_FINISH=1
            shift
            ;;
        --wifi|-w)
            ONLY_WIFI=1
            shift
            ;;
        --no-finish)
            RUN_FINISH=0
            shift
            ;;
        --kiosk|-k)
            FORCE_KIOSK=1
            shift
            ;;
        --root)
            USE_ROOT=1
            shift
            ;;
        --no-deps)
            SKIP_DEPS=1
            shift
            ;;
        --dry-run|--demo)
            # Toujours actif dans debug.sh
            shift
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            echo -e "${RED}Option inconnue : $1${NC}"
            usage
            exit 1
            ;;
    esac
done

# Menu interactif de sélection d'édition si --edition n'a pas été fourni
select_edition_menu() {
    echo ""
    echo -e "${BOLD}Quelle édition souhaitez-vous tester ?${NC}"
    echo -e "  ${GREEN}1)${NC} ${BLUE}${BOLD}Arrera Blue Édition Home${NC}        (Bleu)"
    echo -e "  ${GREEN}2)${NC} ${CYAN}${BOLD}Arrera Blue Édition Éducation${NC}   (Turquoise)"
    echo -e "  ${GREEN}3)${NC} ${MAGENTA}${BOLD}Arrera Blue Édition Entreprise${NC}  (Violet)"
    echo -e "  ${GREEN}4)${NC} ${BOLD}Arrera Blue Édition Serveur${NC}     (Noir)"
    echo -e "  ${YELLOW}0)${NC} Quitter"
    echo ""

    while true; do
        read -r -p "Votre choix [1-4, 0 pour quitter] (défaut: 1) : " CHOICE || exit 0
        case "${CHOICE:-1}" in
            1)
                EDITION="home"
                break
                ;;
            2)
                EDITION="education"
                break
                ;;
            3)
                EDITION="enterprise"
                break
                ;;
            4)
                EDITION="server"
                break
                ;;
            0|q|Q)
                echo -e "${YELLOW}Annulé.${NC}"
                exit 0
                ;;
            *)
                echo -e "${RED}Choix invalide '$CHOICE'. Entrez 1, 2, 3, 4 ou 0.${NC}"
                ;;
        esac
    done
}

if [ -z "$EDITION" ] && [ "$ONLY_WIFI" -eq 0 ]; then
    if [ -t 0 ]; then
        select_edition_menu
    else
        EDITION="home"
    fi
fi

# Normalisation de l'édition
EDITION="${EDITION:-home}"
case "$EDITION" in
    home|default)
        EDITION="home"
        EDITION_TITLE="Arrera Blue Édition Home 2026"
        SETTINGS_SRC="config/settings-home.conf"
        ;;
    education|edu)
        EDITION="education"
        EDITION_TITLE="Arrera Blue Édition Éducation 2026"
        SETTINGS_SRC="config/settings-education.conf"
        ;;
    enterprise|ent|pro)
        EDITION="enterprise"
        EDITION_TITLE="Arrera Blue Édition Entreprise 2026"
        SETTINGS_SRC="config/settings-enterprise.conf"
        ;;
    server|srv)
        EDITION="server"
        EDITION_TITLE="Arrera Blue Édition Serveur 2026"
        SETTINGS_SRC="config/settings-server.conf"
        ;;
    *)
        echo -e "${RED}Édition inconnue : '$EDITION'. Choix possibles : home, education, enterprise, server${NC}"
        exit 1
        ;;
esac

echo -e "${MAGENTA}${BOLD}--> Déclinaison sélectionnée : ${EDITION_TITLE}${NC}"
echo -e "${GREEN}${BOLD}--> Mode SIMULATION STRICT actif : aucune action possible sur le système.${NC}"

# ==============================================================================
# Raccourcis directs (--finish / --wifi)
# ==============================================================================
if [ "$ONLY_FINISH" -eq 1 ]; then
    echo -e "\n${CYAN}--> Lancement direct de l'écran de fin (--demo)...${NC}"
    if [ "$FORCE_KIOSK" -eq 1 ] && command -v cage >/dev/null 2>&1; then
        cage -s -- python3 "$SCRIPT_DIR/kiosk/arrera-finish-dialog.py" --edition "$EDITION" --demo
    else
        python3 "$SCRIPT_DIR/kiosk/arrera-finish-dialog.py" --edition "$EDITION" --demo
    fi
    exit 0
fi

if [ "$ONLY_WIFI" -eq 1 ]; then
    echo -e "\n${CYAN}--> Test direct de l'assistant Wi-Fi Arrera...${NC}"
    if [ "$FORCE_KIOSK" -eq 1 ] && command -v cage >/dev/null 2>&1; then
        cage -s -- python3 "$SCRIPT_DIR/kiosk/arrera-wifi-setup.py" --force
    else
        python3 "$SCRIPT_DIR/kiosk/arrera-wifi-setup.py" --force
    fi
    exit 0
fi

# ==============================================================================
# 1. Vérification des dépendances (sans modifier le système automatiquement)
# ==============================================================================
if [ "$SKIP_DEPS" -eq 0 ]; then
    echo -e "\n${CYAN}--> [1/3] Vérification des outils nécessaires...${NC}"
    MISSING_TOOLS=()
    command -v calamares >/dev/null 2>&1 || MISSING_TOOLS+=("calamares")
    command -v python3 >/dev/null 2>&1 || MISSING_TOOLS+=("python3")
    if [ "$FORCE_KIOSK" -eq 1 ] || { [ -z "${WAYLAND_DISPLAY:-}" ] && [ -z "${DISPLAY:-}" ]; }; then
        command -v cage >/dev/null 2>&1 || MISSING_TOOLS+=("cage")
    fi

    if [ ${#MISSING_TOOLS[@]} -gt 0 ]; then
        echo -e "${RED}Outils manquants : ${MISSING_TOOLS[*]}${NC}"
        echo -e "${YELLOW}Pour ne pas modifier le système automatiquement, installez-les manuellement :${NC}"
        echo -e "  ${BOLD}sudo dnf install -y ${MISSING_TOOLS[*]} qt6-qtdeclarative abattis-cantarell-fonts adwaita-cursor-theme${NC}"
        exit 1
    fi
    echo -e "${GREEN}✓ Dépendances prêtes.${NC}"
fi

CALAMARES_BIN="$(command -v calamares || echo "/usr/bin/calamares")"
if [ ! -x "$CALAMARES_BIN" ]; then
    echo -e "${RED}Erreur : binaire Calamares introuvable ($CALAMARES_BIN).${NC}"
    exit 1
fi

if [ ! -f "$SCRIPT_DIR/$SETTINGS_SRC" ]; then
    echo -e "${RED}Erreur : fichier $SETTINGS_SRC introuvable.${NC}"
    exit 1
fi

# ==============================================================================
# 2. Préparation d'un environnement Calamares temporaire et 100 % isolé
# ==============================================================================
echo -e "\n${CYAN}--> [2/3] Création de la configuration de simulation isolée (/tmp)...${NC}"

TMP_DIR="$(mktemp -d /tmp/arrera-calamares-debug.XXXXXX)"
cleanup() {
    rm -rf "$TMP_DIR" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

mkdir -p "$TMP_DIR/modules" "$TMP_DIR/qml"
cp -a "$SCRIPT_DIR/config/modules/." "$TMP_DIR/modules/"
ln -sfn "$SCRIPT_DIR/branding" "$TMP_DIR/branding"

# Module de simulation totalement inoffensif (dontChroot: true, aucun accès disque/OS)
cat > "$TMP_DIR/modules/shellprocess-debugsim.conf" << 'EOF'
# Module de simulation sécurisé pour debug.sh (aucune action sur le système)
---
dontChroot: true
timeout: 30

script:
    - command: "echo '[DEBUG SAFE] 1/3 - Simulation du partitionnement (aucune écriture disque)...' && sleep 1"
    - command: "echo '[DEBUG SAFE] 2/3 - Simulation de la copie du système...' && sleep 1"
    - command: "echo '[DEBUG SAFE] 3/3 - Simulation de la finalisation...' && sleep 1"
EOF

# Génération d'un settings.conf sécurisé sans dépendre de PyYAML :
#   - conserve toutes les pages 'show' et le branding de l'édition choisie
#   - supprime TOUS les modules 'exec' réels et les remplace uniquement par shellprocess@debugsim
#   - force dont-chroot: true et quit-at-end: true
python3 - "$SCRIPT_DIR/$SETTINGS_SRC" "$TMP_DIR/settings.conf" << 'PYEOF'
import sys
from pathlib import Path

src = Path(sys.argv[1]).read_text(encoding="utf-8")
dst = Path(sys.argv[2])

lines = src.splitlines()
out = []
i = 0
in_instances = False
added_debugsim = False

while i < len(lines):
    line = lines[i]
    stripped = line.strip()

    if stripped == "instances:":
        in_instances = True
        out.append(line)
        out.append("  - id:       debugsim")
        out.append("    module:   shellprocess")
        out.append("    config:   shellprocess-debugsim.conf")
        added_debugsim = True
        i += 1
        continue

    # Remplacer tout le bloc '- exec:' par uniquement '- shellprocess@debugsim'
    if stripped == "- exec:":
        indent = line[: len(line) - len(line.lstrip())]
        out.append(f"{indent}- exec:")
        out.append(f"{indent}    - shellprocess@debugsim")
        i += 1
        while i < len(lines):
            nxt = lines[i]
            nxt_stripped = nxt.strip()
            if nxt_stripped == "" or nxt_stripped.startswith("#"):
                i += 1
                continue
            nxt_indent = len(nxt) - len(nxt.lstrip())
            if nxt_indent <= len(indent):
                break
            i += 1
        continue

    if stripped.startswith("dont-chroot:"):
        out.append("dont-chroot: true")
        i += 1
        continue

    if stripped.startswith("quit-at-end:"):
        out.append("quit-at-end: true")
        i += 1
        continue

    out.append(line)
    i += 1

if not added_debugsim:
    out.insert(0, "instances:\n  - id: debugsim\n    module: shellprocess\n    config: shellprocess-debugsim.conf")

dst.write_text("\n".join(out) + "\n", encoding="utf-8")
PYEOF

echo -e "${GREEN}✓ Configuration isolée générée : $TMP_DIR/settings.conf${NC}"
echo -e "${GREEN}✓ Tous les modules destructeurs (partition, mount, unpackfs, postinstall...) sont désactivés.${NC}"

# ==============================================================================
# 3. Lancement de la session de test (Calamares + écran de fin --demo)
# ==============================================================================
RUNNER_SCRIPT="$TMP_DIR/debug-session-runner.sh"
cat > "$RUNNER_SCRIPT" << EOF
#!/usr/bin/env bash
set +e
"$CALAMARES_BIN" -d -c "$TMP_DIR"
RC=\$?
if [ "\$RC" -eq 0 ] && [ "$RUN_FINISH" -eq 1 ]; then
    python3 "$SCRIPT_DIR/kiosk/arrera-finish-dialog.py" --edition "$EDITION" --demo || true
fi
exit "\$RC"
EOF
chmod 0755 "$RUNNER_SCRIPT"

HAS_DISPLAY=0
if [ -n "${WAYLAND_DISPLAY:-}" ] || [ -n "${DISPLAY:-}" ]; then
    HAS_DISPLAY=1
fi

CMD_PREFIX=()
if [ "$USE_ROOT" -eq 1 ] && [ "$(id -u)" -ne 0 ]; then
    if command -v sudo >/dev/null 2>&1; then
        CMD_PREFIX=(sudo)
        echo -e "${YELLOW}Option --root active : lancement via sudo (modules d'écriture toujours neutralisés).${NC}"
    else
        echo -e "${RED}Erreur : --root demandé mais sudo est introuvable.${NC}"
        exit 1
    fi
fi

if [ "$FORCE_KIOSK" -eq 1 ] || [ "$HAS_DISPLAY" -eq 0 ]; then
    echo -e "\n${CYAN}--> [3/3] Lancement plein écran dans Cage (Wayland)...${NC}\n"
    RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    [ "$USE_ROOT" -eq 1 ] && RUNTIME_DIR="/run/user/0"
    if [ ${#CMD_PREFIX[@]} -gt 0 ]; then
        "${CMD_PREFIX[@]}" mkdir -p "$RUNTIME_DIR"
        "${CMD_PREFIX[@]}" chmod 0700 "$RUNTIME_DIR"
    else
        mkdir -p "$RUNTIME_DIR"
        chmod 0700 "$RUNTIME_DIR"
    fi

    set +e
    "${CMD_PREFIX[@]}" env \
        XDG_RUNTIME_DIR="$RUNTIME_DIR" \
        XDG_SESSION_TYPE="wayland" \
        QT_QPA_PLATFORM="wayland;xcb" \
        GDK_BACKEND="wayland,x11" \
        XDG_CURRENT_DESKTOP="GNOME" \
        QT_QPA_PLATFORMTHEME="gnome" \
        GTK_THEME="Adwaita" \
        XCURSOR_THEME="Adwaita" \
        XCURSOR_SIZE="24" \
        LIBGL_ALWAYS_SOFTWARE=1 \
        WLR_LIBINPUT_NO_DEVICES=1 \
        WLR_RENDERER=pixman \
        XKB_DEFAULT_LAYOUT="fr" \
        XKB_DEFAULT_MODEL="pc105" \
        cage -s -- "$RUNNER_SCRIPT"
    EXIT_CODE=$?
    set -e
else
    echo -e "\n${CYAN}--> [3/3] Démarrage de Calamares en mode fenêtré (-d, sans action OS)...${NC}"
    echo -e "${BOLD}Configuration temporaire :${NC} $TMP_DIR/settings.conf (${EDITION_TITLE})\n"

    if [ "$USE_ROOT" -eq 1 ] && command -v xhost >/dev/null 2>&1; then
        xhost +si:localuser:root >/dev/null 2>&1 || true
        xhost +local:root >/dev/null 2>&1 || true
    fi

    set +e
    "${CMD_PREFIX[@]}" env \
        DISPLAY="${DISPLAY:-}" \
        WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-}" \
        XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
        QT_QPA_PLATFORM="wayland;xcb" \
        GDK_BACKEND="wayland,x11" \
        QT_QPA_PLATFORMTHEME="gnome" \
        GTK_THEME="Adwaita" \
        XCURSOR_THEME="Adwaita" \
        "$RUNNER_SCRIPT"
    EXIT_CODE=$?
    set -e
fi

if [ "$EXIT_CODE" -ne 0 ]; then
    echo -e "\n${RED}${BOLD}Calamares s'est arrêté avec le code : $EXIT_CODE${NC}"
    for LOG_FILE in "$HOME/.cache/calamares/session.log" "/root/.cache/calamares/session.log"; do
        if [ -f "$LOG_FILE" ]; then
            echo -e "${YELLOW}--- Dernières lignes du journal ($LOG_FILE) : ---${NC}"
            tail -n 35 "$LOG_FILE"
            echo -e "${YELLOW}------------------------------------------------${NC}"
            break
        fi
    done
    exit "$EXIT_CODE"
fi

echo -e "\n${GREEN}Session de debug sécurisée terminée avec succès (${EDITION_TITLE}).${NC}"
