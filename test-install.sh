#!/usr/bin/env bash
# Tests para script/install: las descargas opcionales (diccionarios de vim) no
# cortan el install, y la descarga obligatoria (vim-plug) sí.
# Reemplaza curl por un doble que falla o responde según la URL, y corre el
# install sobre una copia del repo y un HOME temporal. No toca la red ni el
# repo real.
# Uso: bash test-install.sh [-v|--verbose]

set -uo pipefail

VERBOSE=0
for arg in "$@"; do [[ "$arg" == "-v" || "$arg" == "--verbose" ]] && VERBOSE=1; done

PASS=0
FAIL=0
pass() { echo "  ✔ PASS $1"; PASS=$((PASS + 1)); }
fail() { echo "  ✘ FAIL $1"; FAIL=$((FAIL + 1)); }
section() { printf '\n%s\n' "$1"; }

SRC=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# El doble de curl. Lee de CURL_FAIL (patrones separados por espacio) qué URLs
# fallan, y con qué código sale (CURL_RC, 35 por defecto: error de SSL, el que
# se vio en la red de producción de un cliente). Registra cada URL en CURL_LOG.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/curl" <<'SHIM'
#!/usr/bin/env bash
out=""
url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o | -sfLo | -fsLo) out=$2; shift ;;
    -*o) out=$2; shift ;;
    --retry | --max-time) shift ;;
    -*) ;;
    *) url=$1 ;;
  esac
  shift
done
echo "$url" >> "$CURL_LOG"
for p in ${CURL_FAIL:-}; do
  if [[ "$url" == *"$p"* ]]; then
    echo "curl: (${CURL_RC:-35}) simulado para $url" >&2
    exit "${CURL_RC:-35}"
  fi
done
[ -n "$out" ] && { mkdir -p "$(dirname "$out")"; echo "contenido de $url" > "$out"; }
exit 0
SHIM
chmod +x "$TMP/bin/curl"

# run_install <CURL_FAIL> [HOME existente]: copia el repo, corre el install con
# ese HOME y deja la salida en $TMP/salida.log. Devuelve el código del install.
run_install() {
  export CURL_FAIL="$1"
  export CURL_LOG="$TMP/curl.log"
  : > "$CURL_LOG"
  export HOME="${2:-$TMP/home-$RANDOM}"
  mkdir -p "$HOME"
  rm -rf "$TMP/repo"
  mkdir "$TMP/repo"
  tar -C "$SRC" --exclude=.git --exclude=backup -cf - . | tar -C "$TMP/repo" -xf -
  PATH="$TMP/bin:$PATH" bash "$TMP/repo/script/install" > "$TMP/salida.log" 2>&1 < /dev/null
  local rc=$?
  [[ $VERBOSE -eq 1 ]] && { echo "    rc=$rc"; sed 's/^/    | /' "$TMP/salida.log"; }
  return $rc
}


# ── 1. Todo responde ──────────────────────────────────────────────────────────
section "Todas las descargas responden"
run_install ""; rc=$?
[[ $rc -eq 0 ]] && pass "El install termina bien" || fail "El install salió con rc=$rc"
for f in es.latin1.spl es.latin1.sug es.utf-8.spl es.utf-8.sug; do
  [[ -s "$HOME/.vim/spell/$f" ]] && pass "Se descargó $f" || fail "Falta $f"
done
[[ -s "$HOME/.vim/autoload/plug.vim" ]] && pass "Se descargó plug.vim" || fail "Falta plug.vim"

# ── 2. Los diccionarios fallan (ftp.nluug.nl corta la conexión) ───────────────
section "Los diccionarios de vim fallan con curl rc=35"
run_install "nluug.nl"; rc=$?
[[ $rc -eq 0 ]] && pass "El install termina bien igual" || fail "Un diccionario que falla cortó el install (rc=$rc)"
[[ -s "$HOME/.vim/autoload/plug.vim" ]] && pass "vim-plug se instaló" || fail "Falta plug.vim"
[[ -L "$HOME/.vimrc" ]] && pass "Los symlinks del home quedaron" || fail "Falta el symlink ~/.vimrc"
[[ -L "$HOME/.ssh/config" ]] && pass "El symlink de ssh/config quedó" || fail "Falta el symlink ~/.ssh/config"
if grep -q "es.utf-8.spl" "$CURL_LOG" && [[ $(grep -c nluug "$CURL_LOG") -eq 4 ]]; then
  pass "Intentó los 4 diccionarios, sin cortar en el primero"
else
  fail "No intentó los 4 diccionarios: $(grep -c nluug "$CURL_LOG") intentos"
fi
if compgen -G "$HOME/.vim/spell/*" > /dev/null; then
  fail "Quedaron archivos de diccionario a medias: $(ls "$HOME/.vim/spell" | tr '\n' ' ')"
else
  pass "No quedaron archivos a medias"
fi
grep -v "^curl:" "$TMP/salida.log" | grep -qi "omiti.*diccionario" && pass "Avisa que se omitieron los diccionarios" || fail "No avisa que se omitieron"

# ── 3. Un diccionario que ya estaba no se pisa si la descarga falla ───────────
section "Un diccionario existente se conserva si la descarga falla"
H="$TMP/home-previo"
mkdir -p "$H/.vim/spell"
echo "version anterior" > "$H/.vim/spell/es.utf-8.spl"
run_install "nluug.nl" "$H"; rc=$?
[[ $rc -eq 0 ]] && pass "El install termina bien" || fail "El install salió con rc=$rc"
[[ "$(cat "$H/.vim/spell/es.utf-8.spl" 2>/dev/null)" == "version anterior" ]] \
  && pass "El diccionario anterior sigue igual" || fail "El diccionario anterior se pisó o se borró"

# ── 4. Solo falla uno de los diccionarios ─────────────────────────────────────
section "Solo falla un diccionario"
run_install "es.latin1.sug"; rc=$?
[[ $rc -eq 0 ]] && pass "El install termina bien" || fail "El install salió con rc=$rc"
[[ -s "$HOME/.vim/spell/es.utf-8.sug" ]] && pass "Los demás se descargan" || fail "Falta es.utf-8.sug"
[[ -e "$HOME/.vim/spell/es.latin1.sug" ]] && fail "Quedó el archivo que falló" || pass "El que falló no queda"

# ── 5. vim-plug es obligatorio ────────────────────────────────────────────────
section "vim-plug es obligatorio: si falla, el install falla"
run_install "vim-plug"; rc=$?
[[ $rc -ne 0 ]] && pass "El install falla (rc=$rc)" || fail "El install no falló sin vim-plug"

printf '\n%s\n' "$(printf '─%.0s' {1..50})"
echo "Resultados: ${PASS} PASS  ${FAIL} FAIL"
printf '%s\n' "$(printf '─%.0s' {1..50})"
[[ $FAIL -eq 0 ]]
