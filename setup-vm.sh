#!/usr/bin/env bash
# ==============================================================================
# Arrera Linux - Préparation de la VM de compilation et de test
# Installe l'ensemble des outils requis sur Fedora pour :
#   1. Valider, compiler les paquets RPM/SRPM et publier sur COPR (build.sh / Makefile)
#   2. Lancer les tests graphiques sécurisés de l'installateur (debug.sh / Cage / GTK)
# ==============================================================================

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
BOLD='\033[1m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo -e "${BLUE}${BOLD}==========================================================${NC}"
echo -e "${CYAN}${BOLD}   Arrera Installer - Installation Environnement VM       ${NC}"
echo -e "${BLUE}${BOLD}==========================================================${NC}"

usage() {
    echo -e "${BOLD}Usage:${NC} $0 [OPTION]"
    echo ""
    echo -e "${BOLD}Options disponibles :${NC}"
    echo -e "  ${GREEN}(sans argument)${NC}  Installe tous les outils (compilation RPM/COPR + tests debug.sh)"
    echo -e "  ${GREEN}--build-only${NC}     Installe uniquement les outils de validation, compilation RPM et COPR"
    echo -e "  ${GREEN}--test-only${NC}      Installe uniquement les outils de test graphique (Calamares, Cage, GTK)"
    echo -e "  ${GREEN}--help, -h${NC}       Affiche cette aide"
    echo ""
}

INSTALL_BUILD=1
INSTALL_TEST=1

case "${1:-}" in
    --help|-h)
        usage
        exit 0
        ;;
    --build-only)
        INSTALL_TEST=0
        ;;
    --test-only)
        INSTALL_BUILD=0
        ;;
    "")
        ;;
    *)
        echo -e "${RED}Option inconnue : $1${NC}"
        usage
        exit 1
        ;;
esac

# Détection du gestionnaire de paquets Fedora
PKG_MGR=""
if command -v dnf5 >/dev/null 2>&1; then
    PKG_MGR="dnf5"
elif command -v dnf >/dev/null 2>&1; then
    PKG_MGR="dnf"
else
    echo -e "${RED}Erreur : dnf / dnf5 introuvable. Ce script est prévu pour Fedora / Arrera Blue.${NC}"
    exit 1
fi

# Gestion des privilèges root/sudo
SUDO=""
if [ "$(id -u)" -ne 0 ]; then
    if command -v sudo >/dev/null 2>&1; then
        SUDO="sudo"
    else
        echo -e "${RED}Erreur : exécutez ce script en root ou avec sudo.${NC}"
        exit 1
    fi
fi

# ==============================================================================
# Listes de paquets
# ==============================================================================
BUILD_PKGS=(
    make
    rpm-build
    rpmdevtools
    rpmlint
    desktop-file-utils
    systemd-rpm-macros
    python3
    python3-pyyaml
    copr-cli
    git
    tar
    gzip
)

TEST_PKGS=(
    calamares
    cage
    qt6-qtdeclarative
    qt6-qtwayland
    python3-gobject
    gtk4
    gtk3
    libadwaita
    abattis-cantarell-fonts
    adwaita-cursor-theme
    adwaita-icon-theme
    NetworkManager
    util-linux
)

OPTIONAL_PKGS=(
    qt6-qtwayland-adwaita-decoration
    dbus-tools
    xhost
)

PKGS_TO_INSTALL=()
[ "$INSTALL_BUILD" -eq 1 ] && PKGS_TO_INSTALL+=("${BUILD_PKGS[@]}")
[ "$INSTALL_TEST" -eq 1 ] && PKGS_TO_INSTALL+=("${TEST_PKGS[@]}")

echo -e "${CYAN}--> [1/3] Installation des paquets principaux via ${PKG_MGR}...${NC}"
$SUDO "$PKG_MGR" install -y "${PKGS_TO_INSTALL[@]}"
echo -e "${GREEN}✓ Paquets principaux installés.${NC}"

if [ "$INSTALL_TEST" -eq 1 ]; then
    echo -e "\n${CYAN}--> [2/3] Installation des paquets complémentaires (thèmes / Wayland / VTE)...${NC}"
    if [ "$PKG_MGR" = "dnf5" ]; then
        $SUDO dnf5 install -y --skip-unavailable "${OPTIONAL_PKGS[@]}" || true
    else
        $SUDO dnf install -y --skip-broken "${OPTIONAL_PKGS[@]}" || true
    fi
    echo -e "${GREEN}✓ Paquets complémentaires vérifiés.${NC}"
fi

# Permissions d'exécution sur les scripts du dépôt (tolère les montages SMB)
chmod +x build.sh debug.sh setup-vm.sh kiosk/*.sh kiosk/*.py 2>/dev/null || true

# ==============================================================================
# Vérification finale de l'environnement
# ==============================================================================
echo -e "\n${CYAN}--> [3/3] Vérification de l'environnement installé...${NC}"

CHECK_OK=1
check_cmd() {
    local cmd="$1"
    if command -v "$cmd" >/dev/null 2>&1; then
        echo -e "  ${GREEN}✓${NC} $cmd ($(command -v "$cmd"))"
    else
        echo -e "  ${RED}✗${NC} $cmd manquant"
        CHECK_OK=0
    fi
}

if [ "$INSTALL_BUILD" -eq 1 ]; then
    for c in make rpmbuild rpmspec rpmlint desktop-file-validate copr-cli git python3; do
        check_cmd "$c"
    done
    if python3 -c "import yaml" >/dev/null 2>&1; then
        echo -e "  ${GREEN}✓${NC} python3-pyyaml (module yaml)"
    else
        echo -e "  ${RED}✗${NC} python3-pyyaml manquant"
        CHECK_OK=0
    fi
fi

if [ "$INSTALL_TEST" -eq 1 ]; then
    for c in calamares cage nmcli; do
        check_cmd "$c"
    done
    if python3 -c "import gi; gi.require_version('Gtk', '4.0'); from gi.repository import Gtk" >/dev/null 2>&1; then
        echo -e "  ${GREEN}✓${NC} PyGObject + GTK 4 (arrera-finish-dialog.py)"
    else
        echo -e "  ${YELLOW}!${NC} GTK 4 indisponible (fallback GTK 3 utilisé)"
    fi
    if python3 -c "import gi; gi.require_version('Gtk', '3.0'); from gi.repository import Gtk" >/dev/null 2>&1; then
        echo -e "  ${GREEN}✓${NC} PyGObject + GTK 3 (arrera-wifi-setup.py)"
    else
        echo -e "  ${RED}✗${NC} PyGObject / GTK 3 manquant"
        CHECK_OK=0
    fi
fi

echo ""
if [ "$CHECK_OK" -eq 1 ]; then
    echo -e "${GREEN}${BOLD}==========================================================${NC}"
    echo -e "${GREEN}${BOLD}   VM prête pour la compilation et les tests !            ${NC}"
    echo -e "${GREEN}${BOLD}==========================================================${NC}"
else
    echo -e "${YELLOW}${BOLD}Installation terminée avec des avertissements (voir ci-dessus).${NC}"
fi

echo ""
echo -e "${BOLD}Commandes utiles :${NC}"
echo -e "  ${CYAN}./build.sh --test${NC}   : Valider scripts, YAML, .desktop et .spec"
echo -e "  ${CYAN}./build.sh --srpm${NC}   : Générer le SRPM pour COPR dans output/"
echo -e "  ${CYAN}./build.sh${NC}          : Compiler RPM binaire + SRPM dans output/"
echo -e "  ${CYAN}./debug.sh${NC}          : Lancer le menu de test sécurisé (sans action OS)"
if [ "$INSTALL_BUILD" -eq 1 ] && [ ! -f "$HOME/.config/copr" ]; then
    echo ""
    echo -e "${YELLOW}Note COPR :${NC} pensez à placer votre jeton API dans ${BOLD}~/.config/copr${NC} pour utiliser ${BOLD}copr-cli build${NC}."
fi
echo ""
