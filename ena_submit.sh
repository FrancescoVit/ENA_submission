#!/usr/bin/env bash
# Valida o invia con Webin-CLI tutti i manifest di una cartella. Da lanciare
# sulla WS dentro tmux/screen.
#
#   bash ena_submit.sh validate manifests_16S   # controlla soltanto, non invia nulla
#   bash ena_submit.sh submit   manifests_16S   # carica i file e crea le run
#
# Variabili (opzionali): WEBIN_USER (es. Webin-12345), WEBIN_JAR (percorso del .jar),
# WEBIN_TEST=1 per usare il server di prova di ENA.
#
# La password viene chiesta una volta sola (non compare a schermo né nella history).
# Webin-CLI la accetta solo come argomento -password: mentre gira è visibile in
# "ps" agli altri utenti della stessa macchina, non in chiaro su disco.
set -euo pipefail

MODE=${1:?uso: ena_submit.sh validate|submit CARTELLA_MANIFEST}
MDIR=${2:?uso: ena_submit.sh validate|submit CARTELLA_MANIFEST}
JAR=${WEBIN_JAR:-$HOME/bin/webin-cli.jar}
case "$MODE" in validate|submit) ;; *) echo "modo sconosciuto: $MODE" >&2; exit 1;; esac
[[ -f "$JAR" ]] || { echo "Non trovo $JAR (imposta WEBIN_JAR)" >&2; exit 1; }
command -v java >/dev/null || { echo "java non trovato (serve Java >= 17)" >&2; exit 1; }

if [[ -z "${WEBIN_USER:-}" ]]; then read -rp "Utente Webin (Webin-XXXXX): " WEBIN_USER; fi
read -rsp "Password Webin: " WEBIN_PW; echo

TEST=(); [[ "${WEBIN_TEST:-0}" == 1 ]] && TEST=(-test)
OUT="$MDIR/webin_out"; mkdir -p "$OUT"
LOG="$MDIR/webin_${MODE}_$(date +%Y%m%d_%H%M%S).log"
ok=0; ko=0; skip=0

for m in "$MDIR"/*.txt; do
  name=$(basename "$m" .txt)
  done_flag="$OUT/$name.SUBMITTED"
  if [[ "$MODE" == submit && -f "$done_flag" ]]; then
    echo "[salto] $name già inviato" | tee -a "$LOG"; skip=$((skip+1)); continue
  fi
  echo "[$MODE] $name" | tee -a "$LOG"
  if java -jar "$JAR" -context reads -userName "$WEBIN_USER" -password "$WEBIN_PW" \
        -manifest "$m" -outputDir "$OUT" -"$MODE" "${TEST[@]}" >>"$LOG" 2>&1; then
    ok=$((ok+1))
    [[ "$MODE" == submit && "${WEBIN_TEST:-0}" != 1 ]] && date > "$done_flag"
  else
    ko=$((ko+1)); echo "  FALLITO: $name (dettagli in $LOG e in $OUT)" | tee -a "$LOG"
  fi
done
unset WEBIN_PW

echo "Fatto: $ok ok, $ko falliti, $skip saltati. Log: $LOG" | tee -a "$LOG"
[[ "$MODE" == submit ]] && echo "Accession delle run: grep -h -i accession $LOG"
