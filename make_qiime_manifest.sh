#!/usr/bin/env bash
# Crea un manifest QIIME2 (PairedEndFastqManifestPhred33V2) dai *.fastq.gz paired-end
# di una cartella (default: la cartella corrente). I percorsi sono assoluti.
#
# Uso:
#   bash ~/ENA_submission/make_qiime_manifest.sh [opzioni] [CARTELLA]
#   (o solo make_qiime_manifest.sh se la cartella degli script è nel PATH)
#
# Opzioni:
#   -o FILE     file di uscita (default: manifest.tsv nella cartella corrente)
#   -p FILTRO   tiene solo i file che contengono questo testo (es. -p ITS)
#   -f N        sample-id = N-esimo campo del nome del file (separatore "_", cambialo con -d)
#   -d SEP      separatore dei campi per -f (default "_")
#   -h          aiuto
#
# Senza -f il sample-id è il nome del file senza la parte R1/R2 e senza .fastq.gz.
# Coppie riconosciute: _R1_/_R2_ (es. _R1_001.fastq.gz), _R1/_R2, _1/_2, .R1/.R2, .1/.2
#
# Esempi:
#   cd /dati/consegna && bash ~/ENA_submission/make_qiime_manifest.sh
#   make_qiime_manifest.sh -p ITS -f 3 -o manifest_ITS.tsv     # ORD01_ITS_S001_L1_1.fastq.gz -> S001
set -euo pipefail

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit "${1:-1}"; }

OUT="manifest.tsv" FILTER="" FIELD="" SEP="_"
while getopts "o:p:f:d:h" opt; do
  case $opt in
    o) OUT=$OPTARG;; p) FILTER=$OPTARG;; f) FIELD=$OPTARG;; d) SEP=$OPTARG;;
    h) usage 0;; *) usage;;
  esac
done
shift $((OPTIND - 1))
DIR=${1:-.}
[[ -d $DIR ]] || { echo "ERRORE: cartella non trovata: $DIR" >&2; exit 1; }
[[ -z $FIELD || $FIELD =~ ^[0-9]+$ ]] || { echo "ERRORE: -f vuole un numero" >&2; exit 1; }
DIR=$(cd "$DIR" && pwd)

# per un file R1 restituisce "nome_R2 base_senza_read"; vuoto se non è un R1
mate_of() {
  local f=$1
  if   [[ $f =~ ^(.*)_R1(_[0-9]+)?\.(fastq|fq)\.gz$ ]]; then echo "${BASH_REMATCH[1]}_R2${BASH_REMATCH[2]}.${BASH_REMATCH[3]}.gz ${BASH_REMATCH[1]}"
  elif [[ $f =~ ^(.*)\.R1\.(fastq|fq)\.gz$ ]];        then echo "${BASH_REMATCH[1]}.R2.${BASH_REMATCH[2]}.gz ${BASH_REMATCH[1]}"
  elif [[ $f =~ ^(.*)_1\.(fastq|fq)\.gz$ ]];          then echo "${BASH_REMATCH[1]}_2.${BASH_REMATCH[2]}.gz ${BASH_REMATCH[1]}"
  elif [[ $f =~ ^(.*)\.1\.(fastq|fq)\.gz$ ]];         then echo "${BASH_REMATCH[1]}.2.${BASH_REMATCH[2]}.gz ${BASH_REMATCH[1]}"
  fi
}

TMP=$(mktemp); trap 'rm -f "$TMP"' EXIT
n=0; nomate=0; skipped=0
shopt -s nullglob
for path in "$DIR"/*.fastq.gz "$DIR"/*.fq.gz; do
  f=$(basename "$path")
  [[ -n $FILTER && $f != *"$FILTER"* ]] && continue
  m=$(mate_of "$f")
  if [[ -z $m ]]; then
    # è un R2 (verrà preso col suo R1) oppure un nome non riconosciuto
    [[ $f =~ (_R2|\.R2|_2|\.2)(_[0-9]+)?\.(fastq|fq)\.gz$ ]] || { echo "ATTENZIONE: nome non riconosciuto, salto: $f" >&2; skipped=$((skipped+1)); }
    continue
  fi
  r2=${m% *}; base=${m#* }
  if [[ ! -f $DIR/$r2 ]]; then
    echo "ATTENZIONE: manca l'R2 di $f (cercavo $r2)" >&2; nomate=$((nomate+1)); continue
  fi
  if [[ -n $FIELD ]]; then
    sid=$(echo "$f" | cut -d"$SEP" -f"$FIELD")
    [[ -n $sid ]] || { echo "ERRORE: il campo $FIELD di $f è vuoto" >&2; exit 1; }
  else
    sid=$base
  fi
  printf '%s\t%s\t%s\n' "$sid" "$DIR/$f" "$DIR/$r2" >> "$TMP"
  n=$((n+1))
done

(( n )) || { echo "ERRORE: nessuna coppia R1/R2 trovata in $DIR${FILTER:+ con filtro '$FILTER'}" >&2; exit 1; }

dup=$(cut -f1 "$TMP" | sort | uniq -d)
if [[ -n $dup ]]; then
  echo "ERRORE: sample-id ripetuti (stesso campione in più file? prova un altro -f):" >&2
  echo "$dup" | tr '\n' ' ' >&2; echo >&2; exit 1
fi

{ printf 'sample-id\tforward-absolute-filepath\treverse-absolute-filepath\n'; sort -V "$TMP"; } > "$OUT"
msg="Scritto $OUT: $n campioni"
(( nomate ))  && msg+=", $nomate R1 senza R2"
(( skipped )) && msg+=", $skipped file non riconosciuti"
echo "$msg" >&2
