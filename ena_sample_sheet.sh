#!/usr/bin/env bash
# Riempie il template TSV dei Sample scaricato dal portale Webin di ENA
# (Register Samples > Download spreadsheet template, dopo aver scelto
# checklist e campi). Le righe di intestazione del template (checklist,
# nomi dei campi, #units) restano intatte; si aggiunge una riga per campione.
#
# Come si riempie ogni colonna:
#   --map "COLONNA_METADATI=campo ENA"  valore preso dai metadati
#   --set "campo ENA=valore"            valore fisso uguale per tutti; accetta
#                                       segnaposto {COLONNA} presi dai metadati,
#                                       es. --set "sample_title=Soil {Site} {Plot}"
#   --extra COL1,COL2                   colonne dei metadati aggiunte come campi
#                                       personalizzati, con lo stesso nome
#
# Esempio:
#   bash ena_sample_sheet.sh --template Checklist_ERC000011.tsv \
#       --metadata metadata.tsv --id-col Sample_N \
#       --set "tax_id=410658" --set "scientific_name=soil metagenome" \
#       --set "sample_title=Soil {Site} {Plot}" \
#       --set "geographic location (country and/or sea)=Italy" \
#       --set "collection date=2024-05" \
#       --map "Cultivar=host cultivar" --extra Site,Plot \
#       --only lista_campioni.txt --alias-prefix PROGETTO_ -o samples_ENA.tsv
#
# Metadati: TSV (consigliato) o CSV semplice, senza virgole dentro i valori.
# Da Excel: "Salva con nome" > "Testo (delimitato da tabulazione)".
# --only: file con un ID per riga (va bene anche un manifest QIIME: usa la 1a colonna).
# Serve solo bash e awk.
set -euo pipefail

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 1; }

TEMPLATE="" METADATA="" IDCOL="" ONLY="" PREFIX="" OUT="" EXTRA=""
MAPS=() SETS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --template)     TEMPLATE=$2; shift 2;;
    --metadata)     METADATA=$2; shift 2;;
    --id-col)       IDCOL=$2;    shift 2;;
    --map)          MAPS+=("$2"); shift 2;;
    --set)          SETS+=("$2"); shift 2;;
    --extra)        EXTRA=$2;    shift 2;;
    --only)         ONLY=$2;     shift 2;;
    --alias-prefix) PREFIX=$2;   shift 2;;
    -o|--out)       OUT=$2;      shift 2;;
    -h|--help)      usage;;
    *) echo "Opzione sconosciuta: $1" >&2; usage;;
  esac
done
[[ -n $TEMPLATE && -n $METADATA && -n $IDCOL && -n $OUT ]] || usage
for f in "$TEMPLATE" "$METADATA" ${ONLY:+"$ONLY"}; do
  [[ -f $f ]] || { echo "ERRORE: file non trovato: $f" >&2; exit 1; }
done

# Le istruzioni --map/--set/--extra vanno in un file temporaneo che awk legge
SPEC=$(mktemp); trap 'rm -f "$SPEC"' EXIT
for m in "${MAPS[@]+"${MAPS[@]}"}"; do
  [[ $m == *=* ]] || { echo "ERRORE: --map '$m' deve essere COLONNA=campo" >&2; exit 1; }
  printf 'map\t%s\t%s\n' "${m%%=*}" "${m#*=}" >> "$SPEC"
done
for s in "${SETS[@]+"${SETS[@]}"}"; do
  [[ $s == *=* ]] || { echo "ERRORE: --set '$s' deve essere campo=valore" >&2; exit 1; }
  printf 'set\t%s\t%s\n' "${s%%=*}" "${s#*=}" >> "$SPEC"
done
IFS=',' read -ra EX <<< "$EXTRA"
for c in "${EX[@]+"${EX[@]}"}"; do
  c=$(echo "$c" | sed 's/^ *//; s/ *$//'); [[ -n $c ]] && printf 'extra\t%s\t\n' "$c" >> "$SPEC"
done

awk -v spec="$SPEC" -v only="${ONLY:-/dev/null}" -v useonly="${ONLY:+1}" \
    -v tpl="$TEMPLATE" -v meta="$METADATA" -v idcol="$IDCOL" -v prefix="$PREFIX" '
function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
function err(msg) { print "ERRORE: " msg > "/dev/stderr"; failed = 1; exit 1 }
function addfield(f) { if (!(f in isfield)) { nf++; field[nf] = f; isfield[f] = nf } }
# sostituisce tutte le occorrenze di a con b (senza espressioni regolari)
function replace_all(s, a, b,   out, i) {
  out = ""
  while ((i = index(s, a)) > 0) { out = out substr(s, 1, i - 1) b; s = substr(s, i + length(a)) }
  return out s
}
{ sub(/\r$/, ""); if (FNR == 1) sub(/^\xef\xbb\xbf/, "") }

# 1) istruzioni --map / --set / --extra
FILENAME == spec { ns++; kind[ns] = $0; sub(/\t.*/, "", kind[ns])
                   split($0, p, "\t"); A[ns] = p[2]; B[ns] = p[3]; next }

# 2) elenco dei campioni da tenere
FILENAME == only {
  id = $0; sub(/[\t,].*/, "", id); id = trim(id)
  if (id == "" || id ~ /^#/ || tolower(id) ~ /^sample([-_]?id)?$/ || (id in keep)) next
  keep[id] = 1; nk++; korder[nk] = id; next
}

# 3) template ENA: tengo le righe fino a #units compresa
FILENAME == tpl {
  if (tpldone || $0 ~ /^[ \t]*$/) next
  if (!hdr && $0 !~ /^#/) { hdr = 1; nh++; head[nh] = "__HEADER__"
                           n = split($0, t, "\t"); for (i = 1; i <= n; i++) addfield(trim(t[i])); next }
  if (hdr && $0 !~ /^#/) { tpldone = 1; next }    # template già compilato: ignoro i dati
  nh++; head[nh] = $0
  if ($0 ~ /^#units/) { unitsline = nh; tpldone = 1 }
  next
}

# 4) metadati
FILENAME == meta {
  if (FNR == 1) {
    tabs = gsub(/\t/, "\t"); commas = gsub(/,/, ",")
    sep = (tabs >= commas) ? "\t" : ","
    if (sep == "," && index($0, "\"")) quoted = 1
    nc = split($0, h, sep); for (i = 1; i <= nc; i++) { col[i] = trim(h[i]); colidx[col[i]] = i }
    next
  }
  if ($0 ~ /^[ \t]*$/) next
  if (sep == "," && index($0, "\"")) quoted = 1
  nm++; split($0, v, sep)
  for (i = 1; i <= nc; i++) M[nm, i] = trim(v[i])
  next
}

END {
  if (failed) exit 1
  if (!hdr) err("nel template non trovo la riga con i nomi dei campi")
  if (nm == 0) err("metadati vuoti")
  if (quoted) print "ATTENZIONE: virgolette nel CSV: se ci sono virgole dentro i valori le colonne si sfalsano, usa un TSV" > "/dev/stderr"
  if (!(idcol in colidx)) { s = ""; for (i = 1; i <= nc; i++) s = s (i > 1 ? ", " : "") col[i]
                            err("colonna \"" idcol "\" assente. Colonne: " s) }
  if (!("sample_alias" in isfield)) err("il template non ha la colonna sample_alias")

  for (k = 1; k <= ns; k++) {
    if (kind[k] == "map"   && !(A[k] in colidx)) err("--map, colonna \"" A[k] "\" assente nei metadati")
    if (kind[k] == "extra" && !(A[k] in colidx)) err("--extra, colonna \"" A[k] "\" assente nei metadati")
  }
  for (k = 1; k <= ns; k++) if (kind[k] == "extra") addfield(A[k])
  for (k = 1; k <= ns; k++) {
    f = (kind[k] == "map") ? B[k] : (kind[k] == "set") ? A[k] : ""
    if (f != "" && !(f in isfield)) {
      print "NOTA: \"" f "\" non è nel template, lo aggiungo come campo personalizzato" > "/dev/stderr"
      addfield(f)
    }
  }

  # quali righe dei metadati, e in che ordine
  ic = colidx[idcol]
  for (r = 1; r <= nm; r++) rowof[M[r, ic]] = r
  nr = 0
  if (useonly) {
    miss = ""
    for (k = 1; k <= nk; k++) { if (korder[k] in rowof) sel[++nr] = rowof[korder[k]]; else miss = miss " " korder[k] }
    if (miss != "") print "ATTENZIONE: ID di --only senza metadati:" miss > "/dev/stderr"
  } else for (r = 1; r <= nm; r++) sel[++nr] = r

  # costruzione delle righe
  for (j = 1; j <= nr; j++) {
    r = sel[j]
    for (i = 1; i <= nf; i++) V[j, i] = ""
    V[j, isfield["sample_alias"]] = prefix M[r, ic]
    for (k = 1; k <= ns; k++) {
      if (kind[k] == "extra") V[j, isfield[A[k]]] = M[r, colidx[A[k]]]
      if (kind[k] == "map")   V[j, isfield[B[k]]] = M[r, colidx[A[k]]]
    }
    for (k = 1; k <= ns; k++) if (kind[k] == "set") {
      val = B[k]
      for (i = 1; i <= nc; i++) if (col[i] != "") val = replace_all(val, "{" col[i] "}", M[r, i])
      if (val ~ /\{[^}]*\}/) err("--set \"" A[k] "\": segnaposto non riconosciuto in \"" val "\"")
      V[j, isfield[A[k]]] = val
    }
  }

  # controlli
  ia = isfield["sample_alias"]; dup = ""
  for (j = 1; j <= nr; j++) { if (seen[V[j, ia]]++ == 1) dup = dup " " V[j, ia] }
  if (dup != "") err("sample_alias duplicati:" dup)
  for (i = 1; i <= nf; i++) {
    e = 0; for (j = 1; j <= nr; j++) if (V[j, i] == "") e++
    if (e) printf "ATTENZIONE: campo \"%s\" vuoto in %d/%d campioni (se obbligatorio: valore o \"missing: not collected\")\n", field[i], e, nr > "/dev/stderr"
  }

  # scrittura: intestazioni del template (riga dei campi aggiornata, #units allungata)
  for (k = 1; k <= nh; k++) {
    if (head[k] == "__HEADER__") { line = field[1]; for (i = 2; i <= nf; i++) line = line "\t" field[i]; print line }
    else if (k == unitsline) { line = head[k]; n = split(line, t, "\t"); for (i = n + 1; i <= nf; i++) line = line "\t"; print line }
    else print head[k]
  }
  for (j = 1; j <= nr; j++) {
    line = ""
    for (i = 1; i <= nf; i++) { x = V[j, i]; gsub(/\t/, " ", x); line = line (i > 1 ? "\t" : "") x }
    print line
  }
  printf "Scritti %d campioni\n", nr > "/dev/stderr"
}
' "$SPEC" "${ONLY:-/dev/null}" "$TEMPLATE" "$METADATA" > "$OUT.tmp" || { rm -f "$OUT.tmp"; exit 1; }
mv "$OUT.tmp" "$OUT"
echo "File: $OUT" >&2
