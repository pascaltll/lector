#!/usr/bin/env bash
# Activa los ganchos de git del proyecto (viven en tools/ganchos, versionados). Se hace una vez por clon.
cd "$(dirname "$(readlink -f "$0")")/.." || exit 1
chmod +x tools/ganchos/*
git config core.hooksPath tools/ganchos
echo "Ganchos activados: pre-push (corre las pruebas) y commit-msg (sin coautoría de Claude)."
echo "Quitarlos: git config --unset core.hooksPath"
