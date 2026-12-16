# ENA_submission

Script per caricare su ENA letture ampliconiche paired-end con Webin-CLI.

**Modo rapido**: copia `ena_config_esempio.sh`, compilala e lancia `bash ena_prepare.sh mia_config.sh`.
Partendo dai manifest QIIME prepara il foglio Sample, i manifest Webin-CLI per ogni marcatore e un
`report.txt` con i problemi trovati (campioni senza metadati, campioni con un solo marcatore).
Poi segui i passi 1, 2 e 4. `ena_prepare.sh` richiama i due script dei passi 2 e 3, che si possono usare anche da soli.

**Manifest QIIME** da una cartella di fastq: `cd cartella && bash ~/ENA_submission/make_qiime_manifest.sh` (es. `-p ITS -f 3 -o manifest_ITS.tsv`: solo i file con "ITS" nel nome, sample-id = 3° campo separato da "_").

**Formati dei manifest QIIME**: tutti gli script accettano tsv, csv o txt, fine riga Linux/Windows/vecchio Mac,
colonne in qualsiasi ordine e colonne in più (es. Time, Treatment), anche il vecchio formato con `direction`.
Più manifest per lo stesso marcatore si uniscono (nella config: `file1.tsv,file2.txt`).
Per ottenere un unico manifest pulito: `bash manifest_to_tsv.sh file1 file2 ... > manifest.tsv`.

1. **Study**: registralo dal portale Webin (Register Study) e annota l'accession `PRJEB…`.
2. **Sample**: scarica dal portale il template della checklist, poi riempilo con `bash ena_sample_sheet.sh` e caricalo dal portale (Register Samples > Upload). Un campione biologico corrisponde a un solo Sample, anche se ha sia 16S sia ITS.
3. **Manifest**: crea un manifest per campione e per marcatore con `bash ena_make_manifests.sh`, partendo dal manifest QIIME2 (sample-id, forward, reverse). Il "run file" con gli md5 non serve, perché Webin-CLI li calcola da solo.
4. **Invio**, sulla macchina dove stanno i fastq, dentro tmux: prima `bash ena_submit.sh validate DIR`, poi `submit`.

Requisiti: bash e awk, Java ≥ 17 e `webin-cli.jar`
(https://github.com/enasequence/webin-cli/releases). Niente sudo.
Ogni script mostra il suo aiuto con `-h`.

Per lanciare gli script da qualunque cartella scrivendo solo il nome, aggiungi la cartella al PATH (una volta sola):
`echo 'export PATH="$HOME/ENA_submission:$PATH"' >> ~/.bashrc && source ~/.bashrc`

Password: `ena_submit.sh` la chiede con `read -s`, quindi non finisce nella history né su disco.
Webin-CLI però la accetta solo come argomento, quindi mentre gira è visibile in `ps`.

## Cartella Projects

`Projects/` è esclusa da git: mettici una sottocartella per progetto con config, manifest QIIME e
template. Esempio: `Projects/mio_progetto/config.sh`, poi `bash ena_prepare.sh Projects/mio_progetto/config.sh`.

