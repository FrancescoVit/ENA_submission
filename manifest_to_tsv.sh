#!/usr/bin/env bash
# Legge uno o più manifest QIIME2 e li riscrive in un formato unico e pulito:
#   sample-id <TAB> forward-absolute-filepath <TAB> reverse-absolute-filepath
#
# Accetta:
#   - separatore tab o virgola, qualsiasi estensione (.tsv, .csv, .txt)
#   - fine riga Linux, Windows (CRLF) o vecchio Mac (solo CR)
#   - colonne in qualsiasi ordine e colonne in più (es. Time, Treatment): cerca
#     sample-id, forward-absolute-filepath, reverse-absolute-filepath per nome
#   - anche il vecchio formato QIIME (sample-id,absolute-filepath,direction)
#   - valori tra virgolette
#
# Uso:  bash manifest_to_tsv.sh manifest1 [manifest2 ...] > manifest_unico.tsv
# Si ferma se un campione compare due volte o se mancano colonne.
set -euo pipefail

if [[ $# -eq 0 || $1 == -h || $1 == --help ]]; then
  sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 1
fi
for f in "$@"; do [[ -f $f ]] || { echo "ERRORE: file non trovato: $f" >&2; exit 1; }; done

TMP=$(mktemp); trap 'rm -f "$TMP"' EXIT
for f in "$@"; do
  sed 's/\r$//' "$f" | tr '\r' '\n' | awk -v fname="$f" '
    function clean(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); gsub(/^"|"$/, "", s); return s }
    NR == 1 { sub(/^\xef\xbb\xbf/, "") }
    /^[ \t,]*$/ { next }
    !hdr {
      if ($0 ~ /^#/ && tolower($0) !~ /filepath/) next
      sep = (gsub(/\t/, "\t") >= gsub(/,/, ",")) ? "\t" : ","
      n = split($0, h, sep)
      for (i = 1; i <= n; i++) {
        c = tolower(clean(h[i])); sub(/^#/, "", c)
        if (c ~ /^(sample-id|sampleid|sample_id|sample-name|id)$/ && !cs) cs = i
        if (c == "forward-absolute-filepath") cf = i
        if (c == "reverse-absolute-filepath") cr = i
        if (c == "absolute-filepath") ca = i
        if (c == "direction") cd = i
      }
      if (!cs) cs = 1
      if (!(cf && cr) && !(ca && cd)) {
        print "ERRORE: " fname ": non trovo le colonne forward-absolute-filepath / reverse-absolute-filepath (intestazione: " $0 ")" > "/dev/stderr"
        bad = 1; exit 1
      }
      hdr = 1; next
    }
    /^#/ { next }
    {
      split($0, v, sep); s = clean(v[cs])
      if (s == "") next
      if (cf) { print s "\t" clean(v[cf]) "\t" clean(v[cr]); next }
      d = tolower(clean(v[cd]))
      if (d == "forward") F[s] = clean(v[ca]); else if (d == "reverse") R[s] = clean(v[ca])
      if (!(s in seen)) { seen[s] = 1; order[++no] = s }
    }
    END {
      if (bad) exit 1
      if (!hdr) { print "ERRORE: " fname ": file vuoto o senza intestazione" > "/dev/stderr"; exit 1 }
      for (k = 1; k <= no; k++) {
        s = order[k]
        if (F[s] == "" || R[s] == "") { print "ERRORE: " fname ": " s " non ha sia forward sia reverse" > "/dev/stderr"; exit 1 }
        print s "\t" F[s] "\t" R[s]
      }
    }' >> "$TMP"
done

if grep -q '\$' "$TMP"; then
  echo "ATTENZIONE: alcuni percorsi contengono \$ (es. \$PWD): qui non vengono espansi, usa percorsi assoluti" >&2
fi
dup=$(cut -f1 "$TMP" | sort | uniq -d)
if [[ -n $dup ]]; then
  echo "ERRORE: campioni presenti più volte: $(echo "$dup" | tr '\n' ' ')" >&2; exit 1
fi
printf 'sample-id\tforward-absolute-filepath\treverse-absolute-filepath\n'
cat "$TMP"
echo "manifest_to_tsv: $(wc -l < "$TMP") campioni da $# file" >&2
