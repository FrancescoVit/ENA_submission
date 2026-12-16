#!/usr/bin/env bash
# Prepara tutti i file per la sottomissione ENA partendo dai manifest QIIME:
#   - OUTDIR/samples_ENA.tsv         foglio Sample da caricare dal portale
#                                    (solo i campioni presenti in almeno un manifest)
#   - OUTDIR/manifests_<marcatore>/  un manifest Webin-CLI per campione
#   - OUTDIR/manifest_QIIME_<marcatore>.tsv  i manifest QIIME del marcatore uniti e ripuliti
#   - OUTDIR/report.txt              campioni senza metadati, campioni con un solo marcatore
#
# Uso:  bash ena_prepare.sh mia_config.sh      (modello: ena_config_esempio.sh)
# Poi:  bash ena_submit.sh validate OUTDIR/manifests_<marcatore>
set -euo pipefail

CONF=${1:?uso: bash ena_prepare.sh FILE_CONFIG}
[[ -f $CONF ]] || { echo "ERRORE: config non trovata: $CONF" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd)

LIBRARY_SOURCE=METAGENOMIC LIBRARY_SELECTION=PCR LIBRARY_STRATEGY=AMPLICON
CHECK_FILES=0 SAMPLE_ACCESSIONS="" SAMPLE_EXTRA="" ALIAS_PREFIX="" OUTDIR=ENA_out
SAMPLE_SET=() SAMPLE_MAP=() MARKERS=()
# shellcheck disable=SC1090
source "$CONF"

for v in STUDY TEMPLATE METADATA ID_COL; do
  [[ -n ${!v:-} ]] || { echo "ERRORE: $v vuoto nella config" >&2; exit 1; }
done
(( ${#MARKERS[@]} )) || { echo "ERRORE: nessun marcatore in MARKERS" >&2; exit 1; }
[[ $STUDY =~ ^PRJ ]] || echo "ATTENZIONE: STUDY=\"$STUDY\" non sembra un'accession (PRJEB...): ricordati di aggiornarla e rilanciare" >&2

grep -q 'DA_INSERIRE' "$CONF" && echo "ATTENZIONE: nella config ci sono ancora valori DA_INSERIRE" >&2

mkdir -p "$OUTDIR"
REPORT="$OUTDIR/report.txt"
ALL_IDS="$OUTDIR/.campioni_tutti.txt"; : > "$ALL_IDS"
{ echo "Preparazione ENA - $(date '+%F %T')"; echo "Config: $CONF"; echo "Study: $STUDY"; echo
  grep -q 'DA_INSERIRE' "$CONF" && echo "!! Nella config ci sono ancora valori DA_INSERIRE: non inviare così" && echo
} > "$REPORT"

# 1) elenco dei campioni di ogni marcatore
declare -A IDS_OF=()
for entry in "${MARKERS[@]}"; do
  IFS='|' read -r label qm instr ins desc <<< "$entry"
  # uno o più manifest (separati da virgola), in qualsiasi formato: li unisco in uno solo
  IFS=',' read -ra qfiles <<< "$qm"
  norm="$OUTDIR/manifest_QIIME_$label.tsv"
  echo "== Manifest QIIME $label" >&2
  bash "$HERE/manifest_to_tsv.sh" "${qfiles[@]}" > "$norm"
  ids="$OUTDIR/.campioni_$label.txt"
  tail -n +2 "$norm" | cut -f1 | sort -u > "$ids"
  IDS_OF[$label]=$ids
  cat "$ids" >> "$ALL_IDS"
  echo "$label: $(wc -l < "$ids") campioni (${qfiles[*]})" >> "$REPORT"
done
sort -u -o "$ALL_IDS" "$ALL_IDS"
echo "Totale campioni distinti: $(wc -l < "$ALL_IDS")" >> "$REPORT"

# 2) foglio Sample
args=(--template "$TEMPLATE" --metadata "$METADATA" --id-col "$ID_COL"
      --only "$ALL_IDS" --alias-prefix "$ALIAS_PREFIX" -o "$OUTDIR/samples_ENA.tsv")
for s in "${SAMPLE_SET[@]+"${SAMPLE_SET[@]}"}"; do args+=(--set "$s"); done
for m in "${SAMPLE_MAP[@]+"${SAMPLE_MAP[@]}"}"; do args+=(--map "$m"); done
[[ -n $SAMPLE_EXTRA ]] && args+=(--extra "$SAMPLE_EXTRA")
echo; echo "== Foglio Sample" >&2
bash "$HERE/ena_sample_sheet.sh" "${args[@]}" 2> >(tee "$OUTDIR/.sample_sheet.log" >&2)
wait

# campioni con letture ma senza metadati: non entrano nel foglio Sample
NOMETA="$OUTDIR/campioni_senza_metadati.txt"
col=$(sed -n '/^[^#]/{p;q}' "$OUTDIR/samples_ENA.tsv" | tr '\t' '\n' | grep -n -x sample_alias | cut -d: -f1)
grep -v '^#' "$OUTDIR/samples_ENA.tsv" | tail -n +2 | cut -f"$col" | sed "s/^${ALIAS_PREFIX}//" | sort -u > "$OUTDIR/.in_sheet.txt"
comm -23 "$ALL_IDS" "$OUTDIR/.in_sheet.txt" > "$NOMETA"
{
  echo; echo "Foglio Sample: $(wc -l < "$OUTDIR/.in_sheet.txt") campioni -> $OUTDIR/samples_ENA.tsv"
  if [[ -s $NOMETA ]]; then
    echo "!! $(wc -l < "$NOMETA") campioni con letture ma SENZA metadati (non registrabili finché non li aggiungi):"
    tr '\n' ' ' < "$NOMETA"; echo
  fi
  grep -E '^(ATTENZIONE|NOTA)' "$OUTDIR/.sample_sheet.log" || true
} >> "$REPORT"

# 3) campioni con un solo marcatore
if (( ${#MARKERS[@]} > 1 )); then
  echo >> "$REPORT"
  for label in "${!IDS_OF[@]}"; do
    miss=$(comm -23 "$ALL_IDS" "${IDS_OF[$label]}" | tr '\n' ' ')
    [[ -n $miss ]] && echo "Senza $label: $miss" >> "$REPORT"
  done
fi

# 4) manifest Webin-CLI
echo >> "$REPORT"
for entry in "${MARKERS[@]}"; do
  IFS='|' read -r label qm instr ins desc <<< "$entry"
  echo "== Manifest $label" >&2
  margs=(--qiime-manifest "$OUTDIR/manifest_QIIME_$label.tsv" --study "$STUDY" --marker "$label" --instrument "$instr"
         --insert-size "$ins" --description "$desc" --sample-prefix "$ALIAS_PREFIX"
         --library-source "$LIBRARY_SOURCE" --library-selection "$LIBRARY_SELECTION"
         --library-strategy "$LIBRARY_STRATEGY" --outdir "$OUTDIR/manifests_$label")
  (( CHECK_FILES )) && margs+=(--check-files)
  [[ -n $SAMPLE_ACCESSIONS ]] && margs+=(--sample-map "$SAMPLE_ACCESSIONS")
  rm -rf "$OUTDIR/manifests_$label"
  bash "$HERE/ena_make_manifests.sh" "${margs[@]}" 2>&1 | tee -a "$REPORT" >&2
  # i campioni senza metadati non avranno un Sample: sposto a parte i loro manifest
  if [[ -s $NOMETA ]]; then
    mkdir -p "$OUTDIR/manifests_${label}_SENZA_SAMPLE"
    while read -r id; do
      f="$OUTDIR/manifests_$label/${id}_${label}.txt"
      [[ -f $f ]] && mv "$f" "$OUTDIR/manifests_${label}_SENZA_SAMPLE/"
    done < "$NOMETA"
    rmdir "$OUTDIR/manifests_${label}_SENZA_SAMPLE" 2>/dev/null || \
      echo "   ($label: manifest dei campioni senza metadati spostati in manifests_${label}_SENZA_SAMPLE)" >> "$REPORT"
  fi
done

rm -f "$OUTDIR"/.campioni_*.txt "$OUTDIR/.in_sheet.txt" "$OUTDIR/.sample_sheet.log"
echo
echo "================ REPORT ================"
cat "$REPORT"
