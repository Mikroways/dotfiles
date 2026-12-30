#!/usr/bin/env zsh
# Tests para el bloque de mw-ssh-shared en zshrc.mikroways: PATH y
# autocompletado de mw-ssh-dss.
# Carga zshrc.mikroways en un zsh nuevo, con un HOME temporal y un clon de
# mentira. No toca la red ni el HOME real.
# Uso: zsh test-zshrc.sh

SRC=${0:A:h}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
pass() { echo "  ✔ PASS $1"; (( ++PASS )); }
fail() { echo "  ✘ FAIL $1"; (( ++FAIL )); }
section() { printf '\n%s\n' "$1"; }
check() { if [[ "$2" == "$3" ]]; then pass "$1"; else fail "$1: esperaba '$3' y dio '$2'"; fi; }

export HOME="$TMP/home"
CLONE="$HOME/.mikroways/tools/mw-ssh-shared"
mkdir -p "$HOME"

# Corre $1 después de cargar zshrc.mikroways y compinit, en ese orden, como
# hace zshrc. La salida incluye los avisos de la carga.
run() {
  env -i HOME="$HOME" PATH=/usr/bin:/bin TERM=xterm \
    zsh -fc "source '$SRC/zshrc.mikroways'; autoload -Uz compinit; compinit -u -d '$TMP/dump'; $1" 2>&1
}

# ── 1. Sin el clon ────────────────────────────────────────────────────────────
section "Sin el clon de mw-ssh-shared"
check "No hay avisos ni cambia el PATH" "$(run 'print -r -- ${(M)path:#*mw-ssh-shared*}${(M)fpath:#*mw-ssh-shared*}')" ""

# ── 2. Un clon anterior a mw-ssh-dss ──────────────────────────────────────────
section "Con un clon anterior a mw-ssh-dss"
mkdir -p "$CLONE/bin"
printf '#!/bin/sh\n' > "$CLONE/bin/mw-ssh-shared"
chmod +x "$CLONE/bin/mw-ssh-shared"
check "No hay avisos ni cambia el PATH" "$(run 'print -r -- ${(M)path:#*mw-ssh-shared*}${(M)fpath:#*mw-ssh-shared*}')" ""
[[ -s "$TMP/dump" ]] && pass "Quedó la caché de compinit" || fail "Falta la caché de compinit"

# ── 3. El clon actualizado, con la caché de compinit del paso anterior ────────
section "Con mw-ssh-dss y la caché de compinit anterior"
printf '#!/bin/sh\n' > "$CLONE/bin/mw-ssh-dss"
chmod +x "$CLONE/bin/mw-ssh-dss"
mkdir -p "$CLONE/completions"
printf '#compdef mw-ssh-dss\n' > "$CLONE/completions/_mw-ssh-dss"
check "mw-ssh-dss está en el PATH" "$(run 'print -r -- $commands[mw-ssh-dss]')" "$CLONE/bin/mw-ssh-dss"
check "compinit registra el autocompletado" "$(run 'print -r -- $_comps[mw-ssh-dss]')" "_mw-ssh-dss"

printf '\n%s\n' "$PASS PASS, $FAIL FAIL"
[[ $FAIL -eq 0 ]]
