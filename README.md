# ENA_submission

Script bash per caricare su ENA letture ampliconiche paired-end (16S, ITS, …) con Webin-CLI,
partendo dai manifest QIIME2. Non servono sudo, Python o il "run file" con gli md5 del portale:
Webin-CLI calcola gli md5 e carica i file da solo.

| Script | A cosa serve |
|---|---|
| `make_qiime_manifest.sh` | crea un manifest QIIME dai `*.fastq.gz` di una cartella |
| `manifest_to_tsv.sh` | unisce e ripulisce uno o più manifest QIIME in qualsiasi formato |
| `ena_prepare.sh` + `ena_config_esempio.sh` | prepara tutto da una config: foglio Sample, manifest Webin-CLI, report |
| `ena_sample_sheet.sh` | (usato da `ena_prepare.sh`) riempie il template dei Sample del portale |
| `ena_make_manifests.sh` | (usato da `ena_prepare.sh`) un manifest Webin-CLI per campione |
| `ena_submit.sh` | valida o invia con Webin-CLI i manifest di una cartella |

Ogni script mostra il suo aiuto con `-h`.

## Installazione (una volta sola, sulla macchina dove stanno i fastq)

```bash
git clone https://github.com/FrancescoVit/ENA_submission.git ~/ENA_submission
# facoltativo: lanciare gli script scrivendo solo il nome
echo 'export PATH="$HOME/ENA_submission:$PATH"' >> ~/.bashrc && source ~/.bashrc
```

**Java ≥ 17**: controlla con `java -version`. Se manca o è più vecchio, installalo senza sudo, per
esempio con `conda create -n webin -c conda-forge openjdk=17`, e attivalo con `conda activate webin`
prima di inviare.

**Webin-CLI**: scarica il `.jar` dell'ultima versione da
https://github.com/enasequence/webin-cli/releases e salvalo come `~/bin/webin-cli.jar`
(oppure indica dove si trova con `export WEBIN_JAR=/percorso/webin-cli-X.Y.Z.jar`).

Aggiornare gli script: `cd ~/ENA_submission && git pull`.

## Procedura per un progetto

### 1. Cartella del progetto
```bash
mkdir -p ~/ENA_submission/Projects/mio_progetto
```
`Projects/` è esclusa da git: dati, config e manifest dei progetti non finiscono mai su GitHub.

### 2. Manifest QIIME (uno o più per ogni marcatore)
Se li hai già, copiali nella cartella del progetto. Vanno bene tsv, csv o txt, fine riga Windows o
vecchio Mac, colonne in qualsiasi ordine e colonne in più (es. Time, Treatment), anche il vecchio
formato con `direction`. Controlla che si leggano:
```bash
cd ~/ENA_submission/Projects/mio_progetto
bash ~/ENA_submission/manifest_to_tsv.sh FILE1 FILE2 ... > /dev/null    # dice quanti campioni trova
```
Altrimenti creali dai fastq, lanciando lo script dentro la cartella dei dati:
```bash
cd /cartella/con/i/fastq
bash ~/ENA_submission/make_qiime_manifest.sh -p ITS -f 3 -o ~/ENA_submission/Projects/mio_progetto/manifest_ITS.tsv
#   -p ITS: solo i file con "ITS" nel nome;  -f 3: sample-id = 3° pezzo del nome, separato da "_"
```

### 3. Study
Portale Webin (https://www.ebi.ac.uk/ena/submit/webin/) > Register Study. Annota l'accession `PRJEB…`.
Puoi tenerlo riservato fino a una data (al massimo 2 anni).

### 4. Template dei Sample
Portale > Register Samples > Download spreadsheet template. Scegli la checklist (es. ERC000011
"ENA default sample", o una MIxS come "soil") e i campi facoltativi che ti servono, poi salva il TSV
nella cartella del progetto.

### 5. Config
```bash
cp ~/ENA_submission/ena_config_esempio.sh ~/ENA_submission/Projects/mio_progetto/config.sh
```
Compilala: Study, template, metadati, valori fissi (tax_id, scientific_name, paese, data di
campionamento…), marcatori (manifest, strumento, lunghezza dell'amplicone, primer). I metadati possono
essere un file a parte oppure i manifest stessi, se contengono colonne di metadati.

### 6. Preparazione dei file
```bash
cd ~/ENA_submission/Projects/mio_progetto
bash ~/ENA_submission/ena_prepare.sh config.sh
```
Nella cartella `OUTDIR` della config (default `ENA_out/`) trovi:
- `samples_ENA.tsv`: il foglio Sample. Un campione biologico è un solo Sample, anche se ha 16S e ITS;
- `manifests_<marcatore>/`: un manifest Webin-CLI per campione;
- `manifest_QIIME_<marcatore>.tsv`: i manifest QIIME del marcatore uniti e ripuliti;
- `report.txt`: **da leggere**. Elenca campioni senza metadati, campioni con un solo marcatore, campi
  vuoti e valori ancora `DA_INSERIRE`.

Correggi config o metadati e rilancia finché il report è pulito.

### 7. Registrazione dei Sample
Portale > Register Samples > Upload filled spreadsheet template: carica `samples_ENA.tsv`.
I manifest indicano il Sample con il suo alias, che Webin-CLI accetta. Se preferisci le accession,
salva la ricevuta come `alias<TAB>accession`, indicala in `SAMPLE_ACCESSIONS` nella config e rilancia
il passo 6.

### 8. Invio delle letture
Dentro `tmux` (o `screen`), così l'invio continua anche se cade la connessione:
```bash
tmux new -s ena                      # per rientrare dopo una disconnessione: tmux attach -t ena
cd ~/ENA_submission/Projects/mio_progetto
export WEBIN_USER=Webin-XXXXX

bash ~/ENA_submission/ena_submit.sh validate ENA_out/manifests_16S     # a) solo controllo
bash ~/ENA_submission/ena_submit.sh submit   ENA_out/manifests_16S 1   # b) un solo campione
#    controlla sul portale che la run sia comparsa, poi:
bash ~/ENA_submission/ena_submit.sh submit   ENA_out/manifests_16S     # c) tutti gli altri
```
I campioni già inviati vengono saltati, quindi rilanciare è sicuro (anche dopo un errore).
Ripeti per ogni marcatore. Il log `webin_submit_*.log` nella cartella dei manifest contiene le
accession delle run; gli output di Webin-CLI sono in `webin_out/`.
Con `WEBIN_TEST=1` davanti al comando si usa il server di prova di ENA (i dati non vengono archiviati).

**Password**: `ena_submit.sh` la chiede all'avvio con `read -s`, quindi non compare a schermo, nella
history o su disco. Webin-CLI però la accetta solo come argomento, quindi mentre gira è visibile con
`ps` agli altri utenti della stessa macchina.
