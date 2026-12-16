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
# Metadati: TSV (consigliato) o CSV semplice, senza virgole dentro i valori; qualsiasi
# estensione e fine riga. Da Excel: "Salva con nome" > "Testo (delimitato da tabulazione)".
# --metadata si può ripetere (o più file separati da virgola): le righe con lo stesso ID
# vengono unite. Vanno bene anche i manifest QIIME con colonne in più (Time, Treatment...).
# --only: file con un ID per riga (va bene anche un manifest QIIME: usa la 1a colonna).
# Serve solo bash e awk.
set -euo pipefail

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 1; }

TEMPLATE="" IDCOL="" ONLY="" PREFIX="" OUT="" EXTRA=""
MAPS=() SETS=() METAS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --template)     TEMPLATE=$2; shift 2;;
    --metadata)     IFS=',' read -ra _m <<< "$2"; METAS+=("${_m[@]}"); shift 2;;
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
[[ -n $TEMPLATE && ${#METAS[@]} -gt 0 && -n $IDCOL && -n $OUT ]] || usage
for f in "$TEMPLATE" "${METAS[@]}" ${ONLY:+"$ONLY"}; do
  [[ -f $f ]] || { echo "ERRORE: file non trovato: $f" >&2; exit 1; }
done

# copie dei file con fine riga Linux (accetta Windows CRLF e vecchio Mac CR)
WD=$(mktemp -d); trap 'rm -rf "$WD"' EXIT
unix() { sed 's/\r$//' "$1" | tr '\r' '\n' > "$2"; }
unix "$TEMPLATE" "$WD/template"
if [[ -n $ONLY ]]; then unix "$ONLY" "$WD/only"; else : > "$WD/only"; fi
MFILES=()
for i in "${!METAS[@]}"; do
  unix "${METAS[$i]}" "$WD/meta$i"; MFILES+=("$WD/meta$i")
  printf '%s\t%s\n' "$WD/meta$i" "${METAS[$i]}" >> "$WD/metanames"
done

# Le istruzioni --map/--set/--extra vanno in un file che awk legge
SPEC="$WD/spec"; : > "$SPEC"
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

awk -v spec="$SPEC" -v only="$WD/only" -v useonly="${ONLY:+1}" -v names="$WD/metanames" \
    -v tpl="$WD/template" -v idcol="$IDCOL" -v prefix="$PREFIX" '
function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
function err(msg) { print "ERRORE: " msg > "/dev/stderr"; failed = 1; exit 1 }
function addfield(f) { if (!(f in isfield)) { nf++; field[nf] = f; isfield[f] = nf } }
# sostituisce tutte le occorrenze di a con b (senza espressioni regolari)
function replace_all(s, a, b,   out, i) {
  out = ""
  while ((i = index(s, a)) > 0) { out = out substr(s, 1, i - 1) b; s = substr(s, i + length(a)) }
  return out s
}
function colist(   s, i) { s = ""; for (i = 1; i <= nall; i++) s = s (i > 1 ? ", " : "") allc[i]; return s }
{ if (FNR == 1) sub(/^\xef\xbb\xbf/, "") }

# 0) nomi originali dei file di metadati (per i messaggi)
FILENAME == names { split($0, p, "\t"); realname[p[1]] = p[2]; next }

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

# 4) metadati (uno o più file; le colonne si cercano per nome)
{
  if (FILENAME != curf) { curf = FILENAME; needh = 1 }
  if ($0 ~ /^[ \t,]*$/) next
  if (needh) {
    needh = 0
    tabs = gsub(/\t/, "\t"); commas = gsub(/,/, ",")
    sep = (tabs >= commas) ? "\t" : ","
    nc = split($0, h, sep); ic = 0
    for (i = 1; i <= nc; i++) {
      col[i] = trim(h[i]); gsub(/^"|"$/, "", col[i])
      if (col[i] != "" && !(col[i] in colidx)) { colidx[col[i]] = 1; allc[++nall] = col[i] }
      if (col[i] == idcol) ic = i
    }
    if (!ic) { s = ""; for (i = 1; i <= nc; i++) s = s (i > 1 ? ", " : "") col[i]
               err("colonna \"" idcol "\" assente in " realname[FILENAME] ". Colonne: " s) }
    next
  }
  if (sep == "," && index($0, "\"")) quoted = 1
  split($0, v, sep)
  for (i = 1; i <= nc; i++) { v[i] = trim(v[i]); gsub(/^"|"$/, "", v[i]) }
  id = v[ic]; if (id == "") next
  if (id in rowof) r = rowof[id]; else { r = ++nm; rowof[id] = r; ID[r] = id }
  for (i = 1; i <= nc; i++) {
    if (col[i] == "" || v[i] == "") continue
    if (M[r, col[i]] != "" && M[r, col[i]] != v[i])
      print "ATTENZIONE: " id ", colonna " col[i] ": valori diversi nei metadati (\"" M[r, col[i]] "\" e \"" v[i] "\"), tengo il primo" > "/dev/stderr"
    else M[r, col[i]] = v[i]
  }
  next
}

END {
  if (failed) exit 1
  if (!hdr) err("nel template non trovo la riga con i nomi dei campi")
  if (nm == 0) err("metadati vuoti")
  if (quoted) print "ATTENZIONE: virgolette nel CSV: se ci sono virgole dentro i valori le colonne si sfalsano, usa un TSV" > "/dev/stderr"
  if (!("sample_alias" in isfield)) err("il template non ha la colonna sample_alias")

  for (k = 1; k <= ns; k++) {
    if (kind[k] == "map"   && !(A[k] in colidx)) err("--map, colonna \"" A[k] "\" assente nei metadati. Colonne: " colist())
    if (kind[k] == "extra" && !(A[k] in colidx)) err("--extra, colonna \"" A[k] "\" assente nei metadati. Colonne: " colist())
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
    V[j, isfield["sample_alias"]] = prefix ID[r]
    for (k = 1; k <= ns; k++) {
      if (kind[k] == "extra") V[j, isfield[A[k]]] = M[r, A[k]]
      if (kind[k] == "map")   V[j, isfield[B[k]]] = M[r, A[k]]
    }
    for (k = 1; k <= ns; k++) if (kind[k] == "set") {
      val = B[k]
      for (i = 1; i <= nall; i++) val = replace_all(val, "{" allc[i] "}", M[r, allc[i]])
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
' "$WD/metanames" "$SPEC" "$WD/only" "$WD/template" "${MFILES[@]}" > "$OUT.tmp" || { rm -f "$OUT.tmp"; exit 1; }
mv "$OUT.tmp" "$OUT"
echo "File: $OUT" >&2
