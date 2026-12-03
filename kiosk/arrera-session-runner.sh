#!/bin/bash
# ==============================================================================
# Arrera Linux - Exécuteur de session Kiosque (Calamares 100 % natif & hors ligne)
# La connexion Wi-Fi et les mises à jour sont gérées au premier démarrage
# par Arrera Blue Lynx (OOBE).
# ==============================================================================
set +e

CALAMARES_BIN="$(command -v calamares || echo "/usr/bin/calamares")"

# Lancement direct de l'installateur Calamares
exec "$CALAMARES_BIN" -d -c /etc/calamares
