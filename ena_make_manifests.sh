#!/usr/bin/env bash
# Crea un manifest Webin-CLI (context "reads") per ogni campione, partendo da
# un manifest QIIME2 (sample-id <TAB> forward-absolute-filepath <TAB>
# reverse-absolute-filepath). Webin-CLI calcola da solo gli md5 e carica i
# file: il "run file" del portale non serve.
#
# Esempio (16S):
#   bash ena_make_manifests.sh --qiime-manifest manifest_16S.tsv \
#       --study PRJEB12345 --marker 16S --instrument "Illumina MiSeq" \
#       --insert-size 460 --description "16S rRNA V3-V4, primers 341F/785R" \
#       --sample-prefix PROGETTO_ --outdir manifests_16S
#
# Opzioni:
#   --qiime-manifest FILE   (obbligatorio)
#   --study PRJEB...        (obbligatorio) accession o alias dello Study
#   --marker ETICHETTA      (obbligatorio) finisce nel NAME, es. 16S, ITS2
#   --instrument "..."      (obbligatorio) valore permesso da ENA, es. "Illumina MiSeq"
#   --insert-size N         (obbligatorio) lunghezza attesa dell'amplicone
#   --outdir DIR            (obbligatorio)
#   --description "..."     primer, regione
#   --sample-prefix P       stesso --alias-prefix usato per il foglio Sample
#   --name-prefix P         prefisso per NAME (deve essere unico nell'account)
#   --sample-map FILE       alias <TAB/,> accession (ERS.../SAMEA...) dalla ricevuta
#                           del portale; senza, SAMPLE è l'alias
#   --library-source / --library-selection / --library-strategy
#                           default METAGENOMIC / PCR / AMPLICON
#   --check-files           verifica che i fastq esistano (da usare sulla WS)
set -euo pipefail

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 1; }

QM="" STUDY="" MARKER="" INSTR="" INSERT="" OUTDIR="" DESC="" SPREFIX="" NPREFIX="" SMAP=""
LSOURCE=METAGENOMIC LSEL=PCR LSTRAT=AMPLICON CHECK=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --qiime-manifest)    QM=$2;      shift 2;;
    --study)             STUDY=$2;   shift 2;;
    --marker)            MARKER=$2;  shift 2;;
    --instrument)        INSTR=$2;   shift 2;;
    --insert-size)       INSERT=$2;  shift 2;;
    --outdir)            OUTDIR=$2;  shift 2;;
    --description)       DESC=$2;    shift 2;;
    --sample-prefix)     SPREFIX=$2; shift 2;;
    --name-prefix)       NPREFIX=$2; shift 2;;
    --sample-map)        SMAP=$2;    shift 2;;
    --library-source)    LSOURCE=$2; shift 2;;
    --library-selection) LSEL=$2;    shift 2;;
    --library-strategy)  LSTRAT=$2;  shift 2;;
    --check-files)       CHECK=1;    shift;;
    -h|--help)           usage;;
    *) echo "Opzione sconosciuta: $1" >&2; usage;;
  esac
done
[[ -n $QM && -n $STUDY && -n $MARKER && -n $INSTR && -n $INSERT && -n $OUTDIR ]] || usage
[[ $INSERT =~ ^[0-9]+$ ]] || { echo "ERRORE: --insert-size deve essere un numero" >&2; exit 1; }
[[ -f $QM ]] || { echo "ERRORE: file non trovato: $QM" >&2; exit 1; }

# accession dei Sample (opzionale)
declare -A ACC=()
if [[ -n $SMAP ]]; then
  while IFS=$'\t,' read -r alias acc _; do
    alias=${alias//$'\r'/}; acc=${acc//$'\r'/}
    [[ $acc =~ ^(ERS|SAMEA|SRS|DRS) ]] && ACC[$alias]=$acc
  done < "$SMAP"
fi

mkdir -p "$OUTDIR"
n=0; warn=0
# separatore: tab oppure virgola, deciso dalla prima riga
if head -1 "$QM" | grep -q $'\t'; then SEP=$'\t'; else SEP=','; fi

while IFS="$SEP" read -r sid fwd rev _; do
  sid=${sid//$'\r'/}; fwd=${fwd//$'\r'/}; rev=${rev//$'\r'/}
  [[ -z $sid || $sid == \#* || $sid == sample-id ]] && continue
  if (( CHECK )); then
    for f in "$fwd" "$rev"; do
      [[ -f $f ]] || { echo "ATTENZIONE: $sid: file assente $f" >&2; warn=$((warn+1)); }
    done
  fi
  alias="$SPREFIX$sid"
  sample=${ACC[$alias]:-${ACC[$sid]:-$alias}}
  if [[ -n $SMAP && $sample == "$alias" ]]; then
    echo "ATTENZIONE: $sid: nessuna accession in --sample-map, uso l'alias" >&2; warn=$((warn+1))
  fi
  name="${NPREFIX}${sid}_${MARKER}"
  {
    printf 'STUDY\t%s\n'             "$STUDY"
    printf 'SAMPLE\t%s\n'            "$sample"
    printf 'NAME\t%s\n'              "$name"
    printf 'INSTRUMENT\t%s\n'        "$INSTR"
    printf 'INSERT_SIZE\t%s\n'       "$INSERT"
    printf 'LIBRARY_NAME\t%s\n'      "$name"
    printf 'LIBRARY_SOURCE\t%s\n'    "$LSOURCE"
    printf 'LIBRARY_SELECTION\t%s\n' "$LSEL"
    printf 'LIBRARY_STRATEGY\t%s\n'  "$LSTRAT"
    [[ -n $DESC ]] && printf 'DESCRIPTION\t%s\n' "$DESC"
    printf 'FASTQ\t%s\n'             "$fwd"
    printf 'FASTQ\t%s\n'             "$rev"
  } > "$OUTDIR/$name.txt"
  n=$((n+1))
done < "$QM"

echo "Scritti $n manifest in $OUTDIR ($warn avvisi)" >&2
