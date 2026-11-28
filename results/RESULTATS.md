# Signature Falcon-512 complète en RTL — état et résultats

Date : 28 novembre 2026. Tout ce qui est ci-dessous a été mesuré dans cet environnement (Icarus Verilog, Yosys 0.33, nextpnr-ecp5).

## 1. Contenu de l'archive

| Dossier | Contenu |
|---|---|
| `rtl/` | `falcon_sign.v` (top), `sha3_unit.v` + `keccak_round.v` (SHAKE-256 partagé), `sig_post2.v`, `fft_core.v` (port `ext_*` ajouté), `ffsampling.v` (ports `t_ld_z`, `z_rd_t`, paramètre `LSH`), `fxp_butterfly_ki.v` (entrée `cmb`, `TC`), `samplerz.v` (corrigé), `ffs_cursor.v`, `fxp_butterfly_k.v` |
| `model/` | `ccp_sign_model.py` (modèle d'origine), `hw_model.py` (modèle bit-exact du RTL), `mkvec.py` (vecteurs), clés `.pkl` |
| `sim/` | `tb_sign.v`, `run_sign.sh`, `verify_ref.py`, `sha3/` (test contre hashlib), `ffs/` (régression ffsampling), vecteurs `v16`, `v64`, `v512`, `w512_2`, `w512_3`, cas `t16_*` |
| `syn/` | `run_yosys.sh`, `gmc.hex`, résultats Yosys du top |
| `results/` | journaux de simulation n=512, synthèse, vérification PQClean |
| `ref/` | vérificateur PQClean (`pqcrypto` 0.3.4), utilisé par `verify_ref.py` |

## 2. Flot implémenté (par tentative)

nonce → hash-to-point → FFT(c) → cibles t0,t1 → ffSampling → x = t − z → s2′, s1′ (deux butterflies chaînés par sortie) → iFFT → arrondi, norme, compression de s2 → si refus, nouvelle tentative avec un nouveau nonce (8 maximum).
Le design contient **deux butterflies** (celui de `fft_core`, aussi utilisé pour les étapes point à point, et celui de `ffsampling`) et **un seul moteur SHAKE-256** (hash, nonce, PRNG, jamais simultanés).

## 3. Choix qui diffèrent du modèle d'origine (RTL et `hw_model.py` alignés)

- **ℓ10 en Q6.58** (`LSH=58`) au lieu de Q2.62. Avec Q2.62, le modèle échoue dès n=64 (0 signature valide sur 5, débordements) ; avec Q6.58, 5 sur 5. Une régression ffsampling n=16 avec `LSH=62` reste identique à l'ancien résultat (6105 cycles).
- Nonce = SHAKE256(seed‖0x01‖tentative_le32)[0:40].
- PRNG du sampler en mode compteur : SHAKE256(seed‖0x02‖bloc_le32), 7 mots de 137 bits par bloc (18 octets big-endian). Après chaque ffSampling, le flux reprend au bloc suivant.
- La compression rejette |s2| > 2047.
- Le PRNG n'est pas un ChaCha20 comme dans Falcon : la distribution des signatures n'est donc pas celle de l'implémentation de référence, mais les signatures restent valides.

## 4. Vérification fonctionnelle

| Test | Résultat |
|---|---|
| `sha3_unit` contre `hashlib` (9 cas : messages de 0 à 300 octets, n jusqu'à 512, nonce, 20 mots PRNG sur 3 blocs) | 0 écart |
| Signature n=16, messages de 0, 135 et 300 octets | identique au modèle |
| Signature n=16 avec 2 tentatives (réessai) | identique au modèle |
| Signature n=64 | identique au modèle |
| **Signature n=512 (clé 1, message de 100 octets)** | **666/666 octets identiques au modèle, 1 tentative, pas de débordement** |
| Vérificateur PQClean Falcon-padded-512 sur les octets sortis du RTL (n=512, clé 1) | **accepté** ; une copie modifiée d'un bit est **rejetée** |

### Cycles, n=512 (clé 1)

Total : **277 827 cycles**.

| Phase | Cycles |
|---|---|
| Nonce | 26 |
| Hash (absorption, hash-to-point) | 1 040 |
| Chargement de c dans le FFT | 257 |
| FFT directe | 1 132 |
| Cibles t0, t1 | 4 096 |
| ffSampling (démarrage du PRNG compris) | 256 192 |
| Calcul de s2′, s1′ | 8 192 |
| Copies et iFFT (s2 et s1) | 2 778 |
| Post-traitement (norme, compression) | 4 101 |
| Décision, autres | 11 |

Les compteurs de phase n'existent qu'en simulation ; la synthèse les supprime.

## 5. Synthèse (Yosys, top complet, n=512)

| Cible | LUT | Registres | Multiplieurs | Mémoires |
|---|---|---|---|---|
| Xilinx 7-series (`synth_xilinx`) | ≈ 28 700 | ≈ 11 900 | 114 DSP48E1 | 42 RAMB18 + 20 RAMB36 |
| ECP5 (`synth_ecp5`) | 57 525 LUT4 | 19 911 | 115 MULT18X18D | 90 DP16KD |

Sur ECP5, cela représente environ 69 % des LUT d'un 85k. Je n'ai pas fait de décomposition par module. L'état Keccak de 1600 bits avec accès par octet est une cause possible de cette surface, mais ce n'est pas mesuré.

## 6. Ce qui n'est PAS fait

- **Fréquence maximale : non mesurée.** Le placement-routage nextpnr-ecp5 (graine 1, cible 50 MHz) n'était pas terminé au moment de l'archivage. Il n'y a donc aucun fmax ni aucun temps de signature en millisecondes dans ce rapport.
- **Autres clés n=512 :** `w512_2` (message vide) et `w512_3` (message de 300 octets) sont générées et vérifiées par le modèle (valide), mais leur simulation RTL n'était pas terminée. Elles se lancent avec `sim/batch512.sh`, environ 25 min chacune sur un cœur.
- **Réessai à n=512 :** non testé en RTL (testé seulement à n=16).
- **n=1024 :** non supporté (`tr_ld_addr` fait 12 bits, l'arbre n=1024 en demande 13).
- **Mesures de surface par module** et optimisations de surface : non faites.

## 7. Reproduire

```
cd sim && python3 ../model/mkvec.py 512 1 100 1 $PWD/v512     # vecteurs (modèle + fichiers clé)
./run_sign.sh 9 $PWD/v512 100 > log.txt                        # simulation RTL (~25 min)
python3 verify_ref.py v512 log.txt                             # vérification PQClean
cd ../syn && ./run_yosys.sh falcon_sign top                    # synthèse
nextpnr-ecp5 --85k --package CABGA381 --speed 6 --json top.json --freq 50 --seed 1 --out-of-context
```
