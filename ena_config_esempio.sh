# Configurazione per ena_prepare.sh: copiala, compilala e lancia
#   bash ena_prepare.sh mia_config.sh
# È un file bash: testo tra virgolette, niente spazi attorno a "=".

# --- Study (registrato dal portale Webin) -----------------------------------
STUDY="PRJEB_DA_INSERIRE"

# --- Sample -------------------------------------------------------------------
# template TSV scaricato dal portale (Register Samples > Download spreadsheet template)
TEMPLATE="/percorso/Checklist_ERC000011.tsv"
# metadati: TSV (o CSV senza virgole nei valori), una riga per campione.
# Più file separati da virgola: le righe con lo stesso ID vengono unite. Possono essere
# anche i manifest QIIME stessi, se contengono colonne di metadati (Time, Treatment...).
METADATA="/percorso/metadata.tsv"
# colonna dei metadati con il nome del campione, uguale al sample-id dei manifest QIIME
ID_COL="sample-id"
# prefisso per gli alias ENA (devono essere unici in tutto il tuo account Webin)
ALIAS_PREFIX="PROGETTO_"

# valori fissi ("campo ENA=valore"); {COLONNA} viene sostituito dal valore nei metadati
SAMPLE_SET=(
  "tax_id=410658"
  "scientific_name=soil metagenome"
  "sample_title=Soil sample {sample-id}"
  "geographic location (country and/or sea)=Italy"
  "collection date=2024-05"
)
# colonne dei metadati da copiare in un campo ENA ("COLONNA=campo ENA")
SAMPLE_MAP=(
  # "Cultivar=host cultivar"
)
# colonne dei metadati da aggiungere come campi personalizzati (separate da virgola)
SAMPLE_EXTRA=""

# --- Marcatori -----------------------------------------------------------------
# una riga per marcatore:  "etichetta|manifest QIIME|strumento|insert size|descrizione"
# più manifest per lo stesso marcatore: separali con una virgola (file1.tsv,file2.txt).
# Vanno bene tsv/csv/txt, con colonne in più e fine riga Windows o Mac.
MARKERS=(
  "16S|/percorso/manifest_16S.tsv|Illumina MiSeq|450|16S rRNA gene V3-V4 amplicon, primers ...F/...R"
  "ITS2|/percorso/manifest_ITS.tsv|Illumina MiSeq|350|fungal ITS2 amplicon, primers ITS3/ITS4"
)
LIBRARY_SOURCE="METAGENOMIC"
LIBRARY_SELECTION="PCR"
LIBRARY_STRATEGY="AMPLICON"

# --- Altro ---------------------------------------------------------------------
OUTDIR="ENA_out"
# 1 = controlla che i fastq esistano (metti 1 sulla macchina dove ci sono i file)
CHECK_FILES=1
# facoltativo, dopo aver registrato i Sample: file "alias<TAB>accession" (dalla ricevuta
# del portale); se vuoto, nei manifest SAMPLE resta l'alias, che Webin-CLI accetta
SAMPLE_ACCESSIONS=""
