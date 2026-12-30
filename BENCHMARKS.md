# Benchmarks

*Retrieval quality, latency, memory, stability, and methodological caveats for Platonic Search `0.0.1`.*

These benchmarks measure Platonic Search on fixed test collections and controlled benchmark harnesses, not on your specific Zotero library. Retrieval quality on a personal library depends on attachment quality, language mix, query style, and metadata completeness.

**Which encoder the figures describe.** Sections 1 to 7 were measured with the encoder that earlier builds carried, `pplx-embed-context-v1-0.6b`. Release `0.0.1` ships its successor, `pplx-embed-v2-context-0.6b`. Section 8 reports the initial December 12 test-harness run on the shipped models, and [Section 9: Final Release 0.0.1 Compiled Engine and Runtime Verification](#9-final-release-001-compiled-engine-and-runtime-verification) reports the compiled `plato-sidecar` `0.0.1` retrieval scores across the same 35 slices plus final-release runtime, scale, footprint, and offline verification.

## 1. Scope, Metric, and Summary

- **Primary retrieval metric:** `nDCG@10` (normalized discounted cumulative gain at rank 10, where `1.0000` is a perfect first page).
- **Test coverage:** The December 2026 retrieval suite spans **29 local corpora** (`33` query slices, of which `32` are scored and `qasper-q1` is excluded and reported separately below) plus **3 external benchmark slices** (`conteb_esg-q1`, `conteb_ins-q1`, and `bright_pony-q1`), yielding **35 scored slices** (`18,102` queries across `31` distinct scored corpora; `32` distinct corpora including `qasper-q1`). Thirteen additional external slices in the master suite (`2` CQADupStack slices and `10` BRIGHT slices with reference scores only, plus `peerqa-q1` with no completed run) were not evaluated in the December compiled-sidecar grid and do not enter the Section 1–9A averages; the `11` hold-out BRIGHT domains were subsequently evaluated in the post-November Python/GPU harness reported in Section 9D.
- **Reference models:** All external neural baselines ran at full `FP32` precision on GPU (`NVIDIA Tesla T4`). Platonic Search ran the local `INT8` contextual encoder it carried then (`perplexity-ai/pplx-embed-context-v1-0.6b`) fused with local lexical ranking (weighted per-field BM25 and identifier matching), plus an optional local `fp16` cross-encoder reranker (`ibm-granite/granite-embedding-reranker-english-r2`, off by default).
- **Build provenance:** The December 2026 benchmark grid ran on an early-December development build using ONNX Runtime `1.31.0`, WebGPU execution provider `0.5.0`, and Rust `1.99.1`, with the encoder and reranker files that builds carried until 12 December 2026. The `0.0.1` release build carries the successor encoder and a new conversion of the same reranker, pins ONNX Runtime `1.32.0`, WebGPU execution provider `0.6.0` across all three supported desktop platforms (Windows D3D12, Linux Vulkan, and macOS 14+ Apple silicon Metal after `adapter-check`), and Rust `1.100.0`, and adds non-Latin lexical folding (`FOLD_VERSION = 3`) and later query-handling updates. Sections 1 to 7 do not include these changes; Section 9A scores the compiled release engine, with them, on the same 35 slices.

### Mean `nDCG@10` Across the 35 Scored Slices (December 2026)

| System | Mean `nDCG@10` (35 slices) | Default higher / tied / lower of 35 | Notes |
| --- | ---: | ---: | --- |
| Platonic Search + reranker (per-slice best, benchmark-only) | 0.6632 | — | Post-hoc per-slice maximum across `23` reranked slices; reuses default on `12` slices |
| Platonic Search, default (no reranker) | 0.6499 | — | Shipped default hybrid search (`INT8` encoder + lexical fusion) |
| `pplx-embed-v2-context-0.6b` (`FP32` GPU) | 0.6452 | 12 / 1 / 22 | Leads default on `22` of `35` slices (`conteb_esg-q1` ties at `0.4980`, `0.49800` vs `0.49796` unrounded) and leads overall without `pub-q2` |
| `Qwen3-Embedding-0.6B` (`FP32` GPU) | 0.6249 | 17 / 0 / 18 | No statistically significant difference from the reranker composite (`Holm p = 0.668`) |
| `Reason-ModernColBERT` (`FP32` GPU) | 0.6017 | 23 / 0 / 12 | Late-interaction reference model (`FP32` GPU) |
| `GTE-ModernColBERT` (`FP32` GPU) | 0.5920 | 21 / 0 / 14 | Late-interaction reference model (`FP32` GPU) |
| `pplx-embed-context-v1-0.6b`, dense only (`FP32` GPU) | 0.5838 | 29 / 0 / 6 | Reference Python `FP32` harness (Platonic Search's own dense-only ablation scored `0.5954`) |
| Okapi BM25 | 0.5494 | 29 / 0 / 6 | Pure lexical reference baseline |

### Paired Significance Tests (December 2026 Aggregator)

Paired two-sided Wilcoxon signed-rank tests with Holm–Bonferroni correction were run across the `35` non-`qasper` slices (`m = 11` comparisons in the published statistical family). **Important scope note:** no paired significance test of **Platonic Search default** against `pplx-embed-v2-context-0.6b`, `Qwen3-Embedding-0.6B`, `Reason-ModernColBERT`, or `GTE-ModernColBERT` was run in the December benchmark script; only the per-slice-best reranker composite (`Platonic Search + reranker`) was tested against those four models.

| Comparison | Slices (`n`) | Mean LHS | Mean RHS | Mean Δ | Median Δ | W / T / L | Wilcoxon `p` | Holm `p` (`m = 11`) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Platonic Search default vs earlier rank-based fusion rule | 35 | 0.6499 | 0.6332 | +0.0168 | +0.0174 | 31 / 0 / 4 | `9.743e-07` | `1.072e-05` |
| Platonic Search default vs lexical-only ablation | 35 | 0.6499 | 0.5661 | +0.0838 | +0.0664 | 27 / 0 / 8 | `1.810e-06` | `1.810e-05` |
| Platonic Search default vs dense-only ablation | 35 | 0.6499 | 0.5954 | +0.0546 | +0.0174 | 30 / 0 / 5 | `2.298e-06` | `2.068e-05` |
| Platonic Search default vs Okapi BM25 | 35 | 0.6499 | 0.5494 | +0.1005 | +0.0610 | 29 / 0 / 6 | `2.156e-05` | `0.0001509` |
| Platonic Search default vs `pplx-embed-context-v1-0.6b` (`FP32`) | 35 | 0.6499 | 0.5838 | +0.0662 | +0.0232 | 29 / 0 / 6 | `2.871e-05` | `0.0001723` |
| Platonic Search + reranker vs `pplx-embed-context-v1-0.6b` (`FP32`) | 35 | 0.6632 | 0.5838 | +0.0794 | +0.0455 | 29 / 0 / 6 | `2.583e-06` | `2.068e-05` |
| Platonic Search + reranker vs `GTE-ModernColBERT` (`FP32`) | 35 | 0.6632 | 0.5920 | +0.0712 | +0.0464 | 26 / 0 / 9 | `0.0001774` | `0.0008870` |
| Platonic Search + reranker vs `Reason-ModernColBERT` (`FP32`) | 35 | 0.6632 | 0.6017 | +0.0615 | +0.0266 | 24 / 0 / 11 | `0.002088` | `0.008353` |
| Platonic Search + reranker vs `Qwen3-Embedding-0.6B` (`FP32`) | 35 | 0.6632 | 0.6249 | +0.0382 | +0.0024 | 19 / 0 / 16 | `0.3341` | `0.6682` |
| Platonic Search + reranker vs `pplx-embed-v2-context-0.6b` (`FP32`) | 35 | 0.6632 | 0.6452 | +0.0180 | -0.0064 | 16 / 0 / 19 | `0.5014` | `0.6682` |
| Platonic Search + reranker vs `Qwen3-Reranker-0.6B` (`pplx@15`) | 13 | 0.6380 | 0.5423 | +0.0957 | +0.0134 | 8 / 0 / 5 | `0.2163` | `0.6489` |

### Sensitivity Analysis: Platonic Search Default vs `pplx-embed-v2-context-0.6b`

Small changes to slice inclusion reverse the `0.0047` headline margin between Platonic Search default and `pplx-embed-v2-context-0.6b`:

| Subset | Slices | Platonic Search default | `pplx-embed-v2-context-0.6b` (`FP32`) | Difference (default − `v2`) |
| --- | ---: | ---: | ---: | ---: |
| As published (all scored non-`qasper` slices) | 35 | 0.6499 | 0.6452 | +0.0047 |
| Without `pub-q2` (project-built citation-lookup set: `294` queries, `151` DOIs) | 34 | 0.6399 | 0.6544 | -0.0145 |
| With `qasper-q1` included (duplicate-title folding is product behavior) | 36 | 0.6336 | 0.6395 | -0.0059 |
| Without MIRA language sub-splits (`mira-q1-de`, `mira-q1-en`; keeping `mira-q1-all` and `mira-q2-all`) | 33 | 0.6470 | 0.6505 | -0.0035 |
| MIRA counted once (averaging all four MIRA slices into one entry; `mira-q1-all` alone gives `0.6567` vs `0.6579`) | 32 | 0.6549 | 0.6569 | -0.0020 |

---

## 2. Complete Per-Slice Results (`nDCG@10`)

Every scored slice across the `29` local corpora (`32` scored slices; `qasper-q1` separated below) and `3` external benchmark slices is listed in full. In the **Platonic Search + reranker** column, `—` marks the `12` slices where the reranker was not evaluated (`11` slices) or is disabled by engine design (`pub-q2`); the aggregate `0.6632` mean substitutes `Platonic Search default` on those `12` slices.

### English Academic and Scientific Prose (`15` scored slices)

| Slice | `n` | Platonic Search default | Platonic Search + reranker (per-slice best, benchmark-only) | Okapi BM25 | `pplx-embed-context-v1-0.6b` (dense-only) | `pplx-embed-v2-context-0.6b` | `Qwen3-Embedding-0.6B` | `Reason-ModernColBERT` | `GTE-ModernColBERT` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `pub-q1` | 623 | 0.9290 | 0.9491 | 0.7483 | 0.8988 | 0.9555 | 0.9423 | 0.9092 | 0.8883 |
| `dorismae-q1` | 56 | 0.3949 | 0.3971 | 0.3520 | 0.3717 | 0.4802 | 0.4815 | 0.4306 | 0.3476 |
| `litqa2-q1` | 199 | 0.9060 | 0.9450 | 0.8643 | 0.8466 | 0.9315 | 0.9178 | 0.9193 | 0.9459 |
| `littrace-q1` | 55 | 0.5755 | 0.6579 | 0.5145 | 0.4980 | 0.6419 | 0.4849 | 0.4442 | 0.6333 |
| `sparbench-q1` | 50 | 0.8116 | 0.8163 | 0.6476 | 0.7410 | 0.8421 | 0.8365 | 0.7240 | 0.7572 |
| `scirepeval-q1` | 530 | 0.7064 | 0.7028 | 0.6902 | 0.6532 | 0.7328 | 0.7087 | 0.7180 | 0.7392 |
| `scirerank-q1` | 1000 | 0.9090 | — | 0.8431 | 0.8585 | 0.9245 | 0.8886 | 0.9195 | 0.9322 |
| `litsearch-q1` | 592 | 0.5577 | — | 0.4011 | 0.4741 | 0.6429 | 0.6153 | 0.5901 | 0.5819 |
| `maple-q1` | 1680 | 0.3826 | — | 0.2537 | 0.3024 | 0.4873 | 0.4706 | 0.4782 | 0.4254 |
| `scat-q1` | 894 | 0.3797 | — | 0.3223 | 0.3596 | 0.4198 | 0.4021 | 0.3853 | 0.3456 |
| `sagesf-q1` | 594 | 0.3618 | — | 0.3030 | 0.3064 | 0.3999 | 0.3969 | 0.3087 | 0.0543 |
| `arguana-q1` | 1401 | 0.7030 | — | 0.4692 | 0.7138 | 0.6927 | 0.7206 | 0.6313 | 0.5644 |
| `cpr-q1` | 490 | 0.2513 | 0.2637 | 0.2103 | 0.2380 | 0.2822 | 0.2462 | 0.2971 | 0.2725 |
| `relic-q1` | 100 | 0.1011 | 0.1049 | 0.0777 | 0.0974 | 0.1140 | 0.0787 | 0.0860 | 0.0584 |
| `wtb-q1` | 100 | 0.3277 | 0.3448 | 0.1182 | 0.2906 | 0.4966 | 0.2800 | 0.3671 | 0.1841 |

### English Long-Context and Encyclopedia (`6` scored slices)

| Slice | `n` | Platonic Search default | Platonic Search + reranker (per-slice best, benchmark-only) | Okapi BM25 | `pplx-embed-context-v1-0.6b` (dense-only) | `pplx-embed-v2-context-0.6b` | `Qwen3-Embedding-0.6B` | `Reason-ModernColBERT` | `GTE-ModernColBERT` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `squadec-q1` | 1000 | 0.9167 | 0.9689 | 0.8451 | 0.9028 | 0.9455 | 0.8885 | 0.9120 | 0.9528 |
| `narrqaec-q1` | 1000 | 0.9879 | 0.9860 | 0.9810 | 0.9710 | 0.9728 | 0.9234 | 0.8228 | 0.8960 |
| `covidec-q1` | 1000 | 0.7685 | — | 0.7258 | 0.6867 | 0.7044 | 0.6792 | 0.5723 | 0.5251 |
| `geographyec-q1` | 1000 | 0.9984 | 0.9984 | 0.9400 | 0.9923 | 0.9972 | 0.9960 | 0.9499 | 0.9897 |
| `footballec-q1` | 1000 | 0.9327 | — | 0.8822 | 0.9509 | 0.9797 | 0.9599 | 0.9383 | 0.9708 |
| `mldr-q1` | 100 | 0.9963 | 0.9963 | 1.0000 | 0.9889 | 0.9939 | 1.0000 | 0.9748 | 0.9763 |

### Multilingual (German/English) and Keyword Track (`5` scored slices)

| Slice | `n` | Platonic Search default | Platonic Search + reranker (per-slice best, benchmark-only) | Okapi BM25 | `pplx-embed-context-v1-0.6b` (dense-only) | `pplx-embed-v2-context-0.6b` | `Qwen3-Embedding-0.6B` | `Reason-ModernColBERT` | `GTE-ModernColBERT` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `mira-q1-all` | 200 | 0.6556 | 0.7261 | 0.7725 | 0.4231 | 0.5539 | 0.5513 | 0.5519 | 0.6642 |
| `mira-q1-de` | 151 | 0.6143 | 0.6989 | 0.7460 | 0.4276 | 0.5501 | 0.5487 | 0.5194 | 0.6235 |
| `mira-q1-en` | 49 | 0.7827 | 0.8098 | 0.8540 | 0.4091 | 0.5656 | 0.5592 | 0.6521 | 0.7896 |
| `mira-q2-all` | 200 | 0.3358 | 0.3545 | 0.2107 | 0.3619 | 0.4136 | 0.4342 | 0.3213 | 0.2724 |
| `pub-q2` | 294 | 0.9901 | — | 0.3388 | 0.3024 | 0.3318 | 0.3298 | 0.3424 | 0.3480 |

### Math and Code Retrieval (`6` scored slices)

| Slice | `n` | Platonic Search default | Platonic Search + reranker (per-slice best, benchmark-only) | Okapi BM25 | `pplx-embed-context-v1-0.6b` (dense-only) | `pplx-embed-v2-context-0.6b` | `Qwen3-Embedding-0.6B` | `Reason-ModernColBERT` | `GTE-ModernColBERT` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `mathlibnt-q1` | 40 | 0.8752 | 0.8789 | 0.7120 | 0.8838 | 0.9118 | 0.9510 | 0.8732 | 0.8485 |
| `proofwikintec-q1` | 1000 | 0.9111 | — | 0.8249 | 0.8889 | 0.9170 | 0.9199 | 0.8573 | 0.7924 |
| `stacksnt-q1` | 772 | 0.6947 | 0.6927 | 0.5639 | 0.6472 | 0.6082 | 0.6882 | 0.5565 | 0.4424 |
| `cosqa-q1` | 500 | 0.9141 | 0.9139 | 0.5564 | 0.9429 | 0.8637 | 0.8891 | 0.8744 | 0.8611 |
| `modup-q1` | 225 | 0.9496 | 0.9501 | 0.8253 | 0.9484 | 0.9746 | 0.9687 | 0.9235 | 0.8761 |
| `execr-q1` | 939 | 0.5335 | — | 0.2301 | 0.5256 | 0.5711 | 0.5765 | 0.5234 | 0.4944 |

### External Benchmarks: ConTEB and BRIGHT (`3` scored slices)

| Slice | `n` | Platonic Search default | Platonic Search + reranker (per-slice best, benchmark-only) | Okapi BM25 | `pplx-embed-context-v1-0.6b` (dense-only) | `pplx-embed-v2-context-0.6b` | `Qwen3-Embedding-0.6B` | `Reason-ModernColBERT` | `GTE-ModernColBERT` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `conteb_esg-q1` | 36 | 0.4980 | 0.5009 | 0.2630 | 0.4142 | 0.4980 | 0.3895 | 0.4960 | 0.4427 |
| `conteb_ins-q1` | 120 | 0.0703 | 0.1002 | 0.0963 | 0.0689 | 0.1627 | 0.1268 | 0.1635 | 0.1661 |
| `bright_pony-q1` | 112 | 0.0241 | — | 0.0450 | 0.0449 | 0.0224 | 0.0223 | 0.0256 | 0.0568 |

### Aggregate Means Across Scored Slices

| Aggregate | `n` (total queries) | Platonic Search default | Platonic Search + reranker (per-slice best, benchmark-only) | Okapi BM25 | `pplx-embed-context-v1-0.6b` (dense-only) | `pplx-embed-v2-context-0.6b` | `Qwen3-Embedding-0.6B` | `Reason-ModernColBERT` | `GTE-ModernColBERT` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Mean (all 35 scored slices)** | 18,102 | **0.6499** | **0.6632** | **0.5494** | **0.5838** | **0.6452** | **0.6249** | **0.6017** | **0.5920** |
| **Mean (34 slices, excluding `pub-q2`)** | 17,808 | **0.6399** | **0.6536** | **0.5556** | **0.5920** | **0.6544** | **0.6336** | **0.6093** | **0.5991** |

### Excluded Slice: `qasper-q1` (Duplicate-Title Folding Artifact)

| Slice | `n` | Platonic Search default | Platonic Search + reranker (per-slice best, benchmark-only) | Okapi BM25 | `pplx-embed-context-v1-0.6b` (dense-only) | `pplx-embed-v2-context-0.6b` | `Qwen3-Embedding-0.6B` | `Reason-ModernColBERT` | `GTE-ModernColBERT` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `qasper-q1` (excluded) | 283 | 0.0634 | 0.0634 | 0.2031 | 0.2406 | 0.4407 | 0.2948 | 0.3628 | 0.4301 |

**Root cause:** Across all 29 local corpora, `qasper` is the only corpus containing non-empty duplicate titles: `3,999` paragraph records share only `87` paper titles (`2.2%` unique titles, compared with `98.4%–100%` unique or empty titles across the other local corpora). Because Platonic Search folds identically titled Zotero library records into one returned work (mirroring Zotero's duplicate rule), it collapses roughly 46 paragraphs per paper into a single returned item (`4.7–7.4` returned items per query). Evaluated at the paper level, Platonic Search retrieves the relevant paper on `283 / 283` queries (`100.0%`, `R@1 = 1.0000`, `MRR@10 = 1.0000`), while paragraph-level `nDCG@10` drops to `0.0634`. Because duplicate-title folding is shipped product behavior, the sensitivity table in Section 1 also shows the 36-slice average with `qasper-q1` included (`0.6336` vs `0.6395` for `pplx-embed-v2-context-0.6b`).

---

## 3. Methodological Caveats

1. **Four overlapping MIRA slices.** `mira-q1-all` (`n = 200`), `mira-q1-de` (`n = 151`), `mira-q1-en` (`n = 49`), and `mira-q2-all` (`n = 200`) all share the same `200` MIRA topic IDs: `mira-q1-de` and `mira-q1-en` partition `mira-q1-all` by query language, and `mira-q2-all` provides English topic descriptions for those same `200` topics. Counting all four in an unweighted 35-slice average gives the MIRA corpus four entries instead of one. Dropping `mira-q1-de` and `mira-q1-en` (`33` slices) moves Platonic Search default from `0.6499` to `0.6470` against `0.6505` for `pplx-embed-v2-context-0.6b`; counting MIRA once (`32` entries) moves the comparison to `0.6549` vs `0.6569` (four-slice MIRA mean) or `0.6567` vs `0.6579` (`mira-q1-all` alone).
2. **Citation-lookup sensitivity (`pub-q2`).** Platonic Search default's `0.0047` mean lead over `pplx-embed-v2-context-0.6b` (`0.6499` vs `0.6452`) depends on a single project-built citation-lookup slice, `pub-q2` (`n = 294` keyword queries: `151` DOI lookups, `95` title fragments, and `48` author-year queries), where Platonic Search scores `0.9901` against `0.3318` for `pplx-embed-v2-context-0.6b`. Excluding `pub-q2` (`34` slices), `pplx-embed-v2-context-0.6b` leads `0.6544` to `0.6399`. Across all `35` slices, `pplx-embed-v2-context-0.6b` scores higher than Platonic Search default on `22` of `35` slices (`12` higher, `1` tied at `0.4980` on `conteb_esg-q1`, and `22` lower for default at four decimals; `0.49800` vs `0.49796` unrounded).
3. **Training and tuning overlap.** Two of the `35` slices (`pub-q1` and `pub-q2`) come from the project's own publication retrieval corpus (`3,039` papers), on which Platonic Search's prose blending weights were selected (detailed in item 5 below). Including development-tuned sets in a benchmark average favors the tuned system relative to unadapted reference models.
4. **Post-hoc reranker maximum (`0.6632`) vs shipped default (`0.7` blend).** The `0.6632` composite mean selects the highest-scoring reranker blend (`alpha = 0.5`, `0.7`, or `1.0` / override) *after* scoring each of the `23` slices where the reranker ran, and reuses `Platonic Search default` on the other `12` slices (`11` not run plus `pub-q2`, where keyword queries bypass reranking). That post-hoc figure is benchmark-only and flatters the reranker. In the shipped product, the reranker is **off by default**; when enabled, it reorders only prose-shaped queries (three words or more) over the top `15` fused candidates (`search.rerank.n = 15`) with a default `0.7` blend (`search.rerank.alpha_percent = 70`, configurable `0–100`, where `0` leaves the fused order untouched and `100` uses reranker order alone). Applying the single fixed `0.7` blend across all `23` reranked slices (and default on the remaining `12`) produces a 35-slice mean of `0.6554`. Even under the per-slice maximum, reranking scored slightly lower than default on `4` of `23` slices (`scirepeval-q1`, `narrqaec-q1`, `stacksnt-q1`, and `cosqa-q1`, by `0.0002` to `0.0036`) and tied on `2` (`geographyec-q1`, `mldr-q1`), so enabling it usually—not always—improves accuracy.
5. **Prose blending rule (English tuning vs cross-lingual trade-off).** For prose-shaped queries (three words or more) without explicit per-query weights, Platonic Search fuses lexical and dense scores using z-score convex fusion at `30%` lexical and `70%` dense (`search.rrf.prose_rule = "convex-zscore"`, `search.rrf.prose_convex_lexical_percent = 30`). Across the `35` scored December 2026 slices, this default rule improved mean `nDCG@10` from `0.6332` (earlier rank-based fusion rule, `0.01 : 1` at `k = 60`) to `0.6499` (**`+0.0168`** mean, `31 / 0 / 4` slices, Holm `p = 1.072e-05`). Because the convex weights were tuned on English academic prose, cross-lingual queries can behave differently (for example, on `mira-q2-all`, `n = 200` English topic descriptions over primarily German records, default scored `0.3358` against `0.3619` for dense-only). For multilingual or cross-lingual libraries, set `prose_rule = "rank"` under `[search.rrf]` (`search.rrf.prose_rule = "rank"`) in `config.toml` to restore rank-based blending.
6. **Dense-only reference vs Platonic Search dense ablation.** The `0.5838` row for `pplx-embed-context-v1-0.6b` measures that model inside the Python `FP32` reference harness. Inside Platonic Search's own chunking and query pipeline, the `INT8` dense-only ablation scored `0.5954` across the `35` slices (`+0.0116` above the Python harness, reflecting chunking and passage-pooling differences rather than quantization gain).
7. **Unscored external sets in the December grid.** Thirteen additional external sets in the master benchmark suite (`cqa_physics-q1`, `cqa_stats-q1`, ten BRIGHT subsets, and `peerqa-q1`) have reference scores only (`12` sets) or no completed run (`1` set) in the December compiled-sidecar grid; Section 9D reports the post-November Python/GPU evaluation across the `11` hold-out BRIGHT domains.

---

## 4. One Zotero Library: MIRA (`16,000` Scholarly Records, `200` Topics)

In December 2026 (`mira-q1-all`, graded `0–2` judgments), Platonic Search and Okapi BM25 were evaluated on `16,000` scholarly records (`15,000` MIRA publications plus `1,000` social-science books) across `200` real user topics (`151` German, `49` English).

**Plain Okapi BM25 over titles and abstracts scored highest on this library.**

| System | Overall `nDCG@10` | German (`n = 151`) | English (`n = 49`) | Notes |
| --- | ---: | ---: | ---: | --- |
| Okapi BM25 over titles and abstracts | 0.7725 | 0.7460 | 0.8540 | Highest-scoring system on this library |
| Platonic Search + reranker, reranker-only order (`alpha_percent = 100`) | 0.7261 | 0.6989 | 0.8098 | Configurable via `search.rerank.alpha_percent = 100` (not the default blend) |
| Platonic Search + reranker, shipped default `0.7` blend (`alpha_percent = 70`) | 0.6730 | 0.6327 | 0.7969 | Shipped default blend when the optional reranker is turned on |
| Platonic Search default (no reranker) | 0.6556 | 0.6143 | 0.7827 | Lexical-only ablation scored `0.6847` (`0.6327` DE / `0.8451` EN); dense-only scored `0.4342` |

**Library-comparison caveats:**

- **Model-generated relevance labels and keyword click pool:** MIRA's relevance judgments were generated by an LLM (reported `kappa = 0.86` against human annotators on a 10% sample) over publications clicked in GESIS Search, a lexical search engine; unjudged items score as non-relevant, which favors lexical rankers.
- **Harness vs Zotero add-on:** Platonic Search ran through its standalone benchmark harness against a scratch database built from the scholarly records rather than through the Zotero UI add-on.

---

## 5. Latency, Indexing Throughput, Memory, Stability, and Reproducibility

Query latency, shutdown trials, and long-running stability measurements **must be separated** between runs that loaded the semantic encoder (full hybrid search) and sidecar runs that executed without the encoder or WebGPU loaded (keyword-only).

### 5A. Full Hybrid Search and Indexing (Semantic Encoder Loaded)

| Measurement | Hardware and mode | Result | Scope and notes |
| --- | --- | --- | --- |
| Full hybrid query latency (GPU) | Laptop `RTX 2060` 6 GiB (Windows 11, WebGPU `bucket`, `first_span = 960`) | **`166.9–185.7 ms`** p50 (`226.8–233.0 ms` p95); `229.1 ms` p50 (`364.0 ms` p95) on thermally throttled repeat 2 (`89 °C`) | `304` papers, `62` prose queries (`plato_publication_benchmark`); query embedding accounts for `158.6–217.2 ms`, dense sweep `1.1–1.2 ms`, lexical `2.0–3.0 ms` |
| Full hybrid query latency (CPU) | Laptop `Core i7-9750H` (Windows 11, CPU-only) | **`2,011.5 ms`** (~**`2.0 s`**) p50 (`2,436.4 ms` p95) | Same `304`-paper / `62`-query run; query embedding accounts for `1,976.4 ms` |
| Optional reranker latency (CPU, server) | Linux `EPYC 7763` 16 vCPU (8 threads) / Windows `EPYC 7V12` 8 vCPU | **`2,197 ms`** (`p95 2,707 ms`) / **`3,123 ms`** (`p95 3,620 ms`) p50 per page | `N = 15` passages, `batch = 4`, `8` warm pages, `granite-embedding-reranker-english-r2` `fp16` (`2.2–3.1 s` server CPU range) |
| Optional reranker latency (single-laptop script, CPU) | Laptop `Core i7-9750H` (Windows 11, standalone Python ORT CPU script) | **`16,162 ms`** (~**`16 s`**) p50 (`20,447 ms` p95) | `N = 15`, `batch = 4`, `8` warm pages; standalone script timing on one laptop, not the full application |
| Optional reranker latency (shipped GPU path, `batch = 4`) | Laptop `RTX 2060` 6 GiB (Windows 11, shipped ONNX Runtime `1.32.0` + WebGPU `0.6.0`, single-pass length-sorted batching) | **`488.6 ms`** vs `3,306 ms` CPU (`6.77x` faster) on 120-token pool; **`1,208 ms`** vs `12,879 ms` CPU (`10.7x` faster) on 512-token pages | Shipped `0.0.1` default (`search.rerank.batch = 4`, `N = 15` passages), replacing the earlier `batch = 16` default on WebGPU `0.6.0` |
| Optional reranker latency (historical DirectML GPU reference, not shipped) | Windows `Tesla T4` (`onnxruntime-directml 1.24.4`, non-shipped backend) | **`720 ms`** (`p95 796 ms`) p50 per page | `N = 15` passages, `batch = 4`, `8` warm pages; historical pre-WebGPU DirectML reference timing (DirectML is not shipped in `0.0.1`) |
| Background indexing throughput (`pub300`, `304` papers) | Windows `T4` / Linux `T4` (AWS) / Linux `T4` (Kaggle) / Laptop `RTX 2060` (pre-soaked) / Laptop CPU / Linux `EPYC 7763` CPU | `720–740` (interim queue `614–634`) / `742–743` / `735` / `227.0–259.2` / `129.1` / `256` `tok/s` | GPU legs used WebGPU `bucket` cache (`first_span = 960`): `1,120–1,135 MiB` (`1.09–1.11 GiB`) dedicated VRAM on `T4` (`1,120 MiB` Kaggle, `1,126 MiB` AWS, `1,134.7 MiB` Windows), `1,389–1,395 MiB` VRAM (`1,548–1,581 MiB` private) on `RTX 2060`, `2,879 MiB` private on laptop CPU. Non-bucketed `simple` and `lazyRelease` modes climbed to `3,217` and `3,779 MiB` VRAM on `RTX 2060` and stopped at passes `18` and `52` under the headroom guard |
| Single ultra-long document (`12,480` tokens) | Windows `Tesla T4` WebGPU `bucket` (`first_span = 960`) vs Windows `EPYC 7V12` CPU | **`29.30 s`** at **`1.03 GiB`** (`1,058.7 MiB`) VRAM vs **`141.37 s`** at **`18.69 GiB`** (`19,138.1 MiB`) private commit | `4.82x` faster and `18.1x` lower memory on GPU `bucket` vs CPU (`1,110,081,536` vs `20,067,725,312` peak bytes) |
| Warm-cache preload and idle park (`168,000` vectors × `1,024` dims) | Linux `EPYC 9V74` (8 vCPU, `31 GiB` RAM, encrypted `plato.db`) | Cold first query **`3.33 ms`** p50 (keyword lane while vectors load in background); warm hybrid **`9.86 ms`** p50 after `20.6 s` preload | Idle park (`60 s`) drops resident vector cache from `837.8 MiB` to `0 MiB` and process RSS from `986.8 MiB` to `326.1 MiB` |
| Active-WebGPU teardown soak and double-reset (`0.0.1` release binary) | Laptop `RTX 2060` 6 GiB (Windows 11, ONNX Runtime `1.32.0` + WebGPU `0.6.0`, `pplx-embed-context-v1-0.6b` + `granite-r2` loaded) | **`25 / 25`** clean exit code `0` (`median 7.93 s`, `max 9.00 s`); double `search.reset` (`3 / 3` attaches on `webgpu`, `fallback: null`); `0` non-loopback sidecar sockets | Verified on Windows 11 `RTX 2060` `v0.0.1` release build; Linux Vulkan and macOS Metal active-WebGPU teardown soaks have not yet been measured |

**Shipped `0.0.1` runtime memory and GPU controls:**

- **Dense warm-cache `f32` guard:** `cache_f32` automatically disables itself above `25,000` indexed vector rows (falling back to the compact `int8` path) to bound resident RAM on large libraries while preserving fast warm dense sweeps.
- **Idle CPU query-session release and SHA-256 memoization:** On GPU-accelerated hosts, the fallback CPU query session (~`700 MiB` RAM) releases automatically `90 s` after background indexing drains settle, and the encoder's SHA-256 verification is memoized by `(canonical_path, byte_length, mtime)` across reload checks.
- **Database page cache:** `search.store.page_cache_mib` defaults to `32` MiB across the writer, background reader, and read pool (up from `0` MiB).
- **3-OS WebGPU `0.6.0` and macOS Metal memory cap:** `0.0.1` ships WebGPU `0.6.0` across Windows (D3D12), Linux (Vulkan), and macOS 14+ Apple silicon (Metal via `libonnxruntime_providers_webgpu.dylib`, gated by `adapter-check`). On macOS unified memory, WebGPU caps its working set to `min(recommendedMaxWorkingSetSize, 50% physical RAM)`. Packaged real-Mac Metal timings have not yet been measured.

### 5B. Keyword-Only Timings and Stability Runs (No Semantic Encoder or WebGPU Loaded, `200–304` Records)

In the sidecar RPC latency trials, the `75` shutdown trials, and the `23.6`-hour soak test, `plato-sidecar` ran **without the semantic encoder model beside the binary and without initializing WebGPU**, over small corpora of `200–304` records (confirmed by `105–150 MiB` resident memory across all three hosts). These measurements verify RPC framing, encrypted SQLite/TursoDB reads and writes, lexical search, and clean process teardown in keyword-only mode; they do **not** measure semantic query latency or WebGPU shutdown stability.

| Measurement | Hardware and corpus | Result | Explicit caveats |
| --- | --- | --- | --- |
| Keyword-only query latency under concurrent GPU indexing | Windows `T4` host (`304` records, `N = 1,352`, `0` errors) / Laptop `RTX 2060` host (`304` records, `N = 3,340`, `0` errors) | **`4.64 ms`** p50 (`6.26` p95 / `6.75` p99) / **`6.38 ms`** p50 (`12.47` p95 / `15.54` p99) | Sidecar served keyword-only queries while a separate process ran GPU indexing; idle warm p50 was `4.07 ms` (`T4`), `4.12 ms` (laptop), and `3.71 ms` (`EPYC 7763`, `N = 50`) |
| Cold start (`spawn` to `initialize`, `n = 10`) | Linux `EPYC 7763` / Windows `T4` / Windows 11 laptop | `8.93 ms` (`p95 12.19`) / `21.90 ms` (`p95 56.58`) / `251.38 ms` (`p95 603.54`) | Keyword-only startup without encoder model load |
| Database and idle memory footprint (`304` records) | Windows 11 laptop / Linux `EPYC 7763` / Windows `T4` | `142.4 MiB` WS (`6.11 MB` `plato.db`, `20.1 KB/item`) / `149.1 MiB` RSS / `110.4 MiB` WS | Keyword-only footprint without dense vector table or encoder weights |
| Shutdown trials (`0 / 75` abnormal exits) | `25` cycles × `3` hosts (Windows `T4`, Windows 11 laptop, Linux `EPYC 7763`) | **`0 / 75`** abnormal exits (every exit code `0`) | Each cycle enqueued `1` document, ran `1` keyword-only query, and closed stdin; **neither the semantic encoder nor WebGPU was loaded**. Active-WebGPU shutdown testing on Windows `RTX 2060` (`25 / 25` exit `0`) is recorded separately in Table 5A; Linux and macOS active-WebGPU shutdown soaks remain unmeasured |
| `23.6`-hour continuous soak | Preemptible Linux cloud VM (`200` seeded records, keyword-only) | **`23.575 h`** (`98.23%` of 24 h), `1,415` cycles, `2,776` heartbeats, **`25,470` RPCs / `0` errors** (`0.000%`); RSS `105.20` → `128.48 MiB` (**`+23.28 MiB`** final, **`+35.28 MiB`** peak vs `+50.0 MiB` budget); `VmHWM` `145,252 KiB` (**`0 KiB`** growth) and `VmSize` `2,712,056 KiB` (`0 KiB` growth); threads (`23`) and FDs (`13`) constant across `2,830` samples; query `p99` `2.774 ms` (first hour) → `2.854 ms` (last hour) | Ended cleanly when the cloud provider reclaimed the preemptible VM near 24 h; the `25,470` RPC count includes `echo`, `status`, and health calls alongside `search.query`; ran **keyword-only** without the semantic encoder or WebGPU loaded |

---

## 6. Reproducibility and CPU-vs-GPU Parity

- **Repeated `Tesla T4` GPU runs:** Across `12` duplicated legs executed on independent Linux `Tesla T4` sessions (`arguana-q1`, `cpr-q1`, `dorismae-q1`, `execr-q1`, `litsearch-q1`, `maple-q1`, `relic-q1`, `scat-q1`, `wtb-q1`, plus three reranked variants), maximum `nDCG@10` spread across sessions was **`0.000000`** (identical scores on the same GPU hardware). Exact repeatability was verified on repeated `Tesla T4` runs only; cross-vendor GPU repeatability has not been measured.
- **CPU-vs-GPU parity:** Across `14` overlapping slices evaluated on both CPU and Vulkan WebGPU, median `|Δ nDCG@10|` was **`0.0010`** and maximum `|Δ nDCG@10|` was **`0.0091`** (`cosqa-q1`, `dorismae-q1`, `mathlibnt-q1`, `modup-q1`, and `squadec-q1` differed by `0.0000`; multi-window long-document slices `narrqaec-q1` `+0.0069`, `stacksnt-q1` `+0.0078`, and `proofwikintec-q1` `+0.0091` scored slightly higher on Vulkan WebGPU).

---

## 7. Hardware and Software Inventory

### Benchmark Hosts

| Host role | CPU and RAM | GPU and driver | Operating system |
| --- | --- | --- | --- |
| Windows laptop (RTX 2060) | `Intel Core i7-9750H` (6 cores / 12 threads, 2.60 GHz) | `NVIDIA GeForce RTX 2060`, `6,144 MiB` VRAM, driver `610.62`, WDDM | Windows 11 (`10.0.26300`) |
| Windows GPU VM (Tesla T4) | `AMD EPYC 7V12` (8 vCPU, `56 GiB` RAM) | `NVIDIA Tesla T4`, `16,384 MiB` VRAM, driver `596.86`, WDDM | Windows Server 2025 Datacenter (`24H2`, build `26100.33822`) |
| Linux GPU VM (AWS `g4dn.xlarge`) | `Intel Xeon Platinum 8259CL` (4 vCPU, `15 GiB` RAM) | `NVIDIA Tesla T4`, `15,360 MiB` VRAM, driver `620.70.06`, Vulkan `1.4.357` | Linux `7.0.0-1018-aws` (`glibc 2.39`) |
| Linux GPU notebooks (Kaggle) | 4 CPU cores, `31 GiB` RAM | `2x NVIDIA Tesla T4`, `15,360 MiB` VRAM each, driver `580.178.04`, Vulkan | Linux `6.18.55+` (`glibc 2.39`) |
| Linux CPU VM (hardware and reranker) | `AMD EPYC 7763` (16 vCPU) | None (CPU-only) | Linux `7.0.0-1020-azure` (`glibc 2.39`) |
| Linux CPU VM (warm-cache `168k` test) | `AMD EPYC 9V74` (8 vCPU, `31 GiB` RAM) | None (CPU-only) | Linux x86_64 |
| Linux soak VM (`23.6 h` keyword-only) | Preemptible cloud Linux VM | None (CPU-only) | Linux x86_64 |

### Software Versions and Pinned Model Artifacts

| Component | Shipped `0.0.1` release pin | December 2026 benchmark run | Exact artifact details |
| --- | --- | --- | --- |
| ONNX Runtime | `1.32.0` | `1.31.0` (historical non-shipped DirectML reranker ref: `1.24.4`) | C API via `ort 2.0.0-rc.15`; ONNX Runtime telemetry client disabled |
| WebGPU execution provider | `0.6.0` (`onnxruntime-ep-webgpu`, 3-OS: Windows D3D12, Linux Vulkan, macOS 14+ Apple silicon Metal) | `0.5.0` (Dec retrieval grid) / `0.6.0` (RTX 2060 batch-4 reranker timing) | Dawn-backed WebGPU provider (`bucket` storage cache, `first_span = 960` tokens; `adapter-check` gated; macOS Metal capped at `50%` physical RAM) |
| Rust toolchain and database | Rust `1.100.0`, TursoDB `0.8.4`, `mimalloc` `0.1.52` (vendored upstream v3.5.3) | Rust `1.99.1` (Windows `T4`) / `1.100.0` (warm-cache `168k`) | `tokenizers 0.23.2`; AEGIS-256 encrypted `plato.db` |
| Python reference stack (`FP32` baselines) | Not shipped | PyTorch `2.11.0+cu130`, `transformers 5.3.0`, `sentence-transformers 5.3.0` | Used only for external reference baselines on `Tesla T4` |
| Semantic encoder (downloaded on first start or bundled in `plato-offline.xpi`) | `pplx-embed-v2-context-0.6b` (`INT8`; `Platoverse/pplx-embed-v2-context-0.6b-onnx-int8`) | `pplx-embed-context-v1-0.6b` (`INT8`, `706,117,632` bytes) | Shipped: `text_backbone.onnx_data`, **`698,957,824` bytes**, and `vision_tower.onnx_data`, **`200,258,560` bytes** (`899 MB` together), `1,024` dims, MIT license |
| Optional reranker (opt-in) | `granite-embedding-reranker-english-r2` (`fp16`, two graphs; `Platoverse/granite-embedding-reranker-english-r2-onnx-fp16`) | The same model as one `fp16` file (`299,879,022` bytes) | Shipped: `model.onnx_data`, **`280,347,648` bytes** (`280 MB`), `tokenizer.json`: `3,583,486` bytes, Apache-2.0 license |

---

## 8. Release 0.0.1: the successor encoder

*Run on 12 December 2026 with the models that `0.0.1` ships.*

**What was run.** The same `35` slices and `18,102` queries as Section 1, scored by a test harness on one `NVIDIA Tesla T4`. The harness has its own keyword ranking, its own way of packing passages, and its own blending. It is not the search engine that ships, and no score in this section is a score of that engine.

| System (35 slices) | Mean `nDCG@10` | Difference from the earlier default | 95% interval of the difference |
| --- | ---: | ---: | ---: |
| Platonic Search, earlier default (Section 1) | 0.6499 | — | — |
| Harness: keywords alone (BM25 with fields and DOI matching) | 0.5617 | -0.0883 | [-0.1164, -0.0597] |
| Harness: new encoder alone | 0.6490 | -0.0009 | [-0.0496, +0.0355] |
| Harness: new encoder and keywords, fixed 70:30 blend (`Exact-Union`) | 0.6830 | +0.0331 | [+0.0157, +0.0505] |
| Harness: new encoder and keywords, score-scaled blend | 0.6299 | -0.0200 | [-0.0397, -0.0013] |
| Harness: fixed blend, then the reranker at its default `0.7` | 0.6867 | +0.0368 | [+0.0189, +0.0548] |
| Harness: fixed blend, then the reranker with `AgreementPinFusion` | 0.6870 | +0.0370 | [+0.0190, +0.0550] |

### 34 Scored Slices Without `pub-q2` (Natural-Language & Metadata Queries, No DOI Lookups; `17,808` Queries)

Excluding the project-built citation-lookup slice `pub-q2` (`294` queries, including `151` DOIs) isolates natural-language and metadata queries across the remaining `34` scored slices (`17,808` queries). The Platonic Search `0.0.1` rows below come from the same test-harness run above with the shipped `0.0.1` models, not from the search engine; Section 9A reports the compiled engine on the same `34` slices (`0.6788` without the reranker, `0.6830` with the optional reranker). The reference baselines are the `34`-slice means from Section 2.

| System (`34` slices, excluding `pub-q2`) | Mean `nDCG@10` | Notes |
| --- | ---: | --- |
| Platonic Search `0.0.1` hybrid + Granite R2 reranker (`0.7` blend) | 0.6815 | Test harness; reranker is off by default and its blend is adjustable in Settings (`0.00–1.00`, default `0.70`) |
| Platonic Search `0.0.1` hybrid (`INT8` encoder + field BM25) | 0.6777 | Test harness; fixed 70:30 `Exact-Union` blend |
| `pplx-embed-v2-context-0.6b` (`FP32` GPU, dense only) | 0.6544 | Reference baseline (Section 2) |
| `Qwen3-Embedding-0.6B` (`FP32` GPU) | 0.6336 | Reference baseline (Section 2) |
| `Reason-ModernColBERT` (`FP32` GPU) | 0.6093 | Reference baseline (Section 2) |
| `GTE-ModernColBERT` (`FP32` GPU) | 0.5991 | Reference baseline (Section 2) |
| Okapi BM25 (keywords only) | 0.5556 | Pure lexical reference baseline (Section 2) |
| Platonic Search field BM25 alone | 0.5527 | Test harness lexical-only ablation |

When the optional reranker is enabled in **Settings → Platonic Search → Reranker** (off by default), its blend weight is adjustable live from `0.00` to `1.00` (default `0.70`, matching `search.rerank.alpha_percent = 70`).

### What it shows

- **The gain is in the blend.** Alone, the new encoder scored the same as the earlier default (`-0.0009`, with an interval that spans zero). Blended with keywords it scored `0.0331` higher.
- **Higher on 29 slices, lower on 6.** Below, every slice where the blend lost to the earlier default:

  | Slice | Queries | Earlier default | New encoder, blended | Difference |
  | --- | ---: | ---: | ---: | ---: |
  | `pub-q2` (citation lookup) | 294 | 0.9901 | 0.8636 | -0.1265 |
  | `cosqa-q1` (code questions) | 500 | 0.9141 | 0.8606 | -0.0535 |
  | `stacksnt-q1` (mathematics) | 772 | 0.6947 | 0.6478 | -0.0469 |
  | `bright_pony-q1` (code reasoning) | 112 | 0.0241 | 0.0105 | -0.0136 |
  | `conteb_esg-q1` (company reports) | 36 | 0.4980 | 0.4932 | -0.0048 |
  | `arguana-q1` (counter-arguments) | 1401 | 0.7030 | 0.7026 | -0.0004 |

- **Citation lookup lost more than any other slice.** The harness found every DOI (`1.0000` on `151` queries) and missed most author-and-year queries (`0.1752` on `48`).
- **German and cross-lingual queries improved.** `mira-q1-de` went from `0.6143` to `0.6867`, and `mira-q2-all` from `0.3358` to `0.3815`. On `mira-q2-all` the new encoder alone scored `0.4120`, so blending in keywords still costs accuracy when the question and the records are in different languages.
- **The reranker adds little here.** At its default blend it raised the mean by `0.0037`. It stays off by default.

### What it does not show

1. **The engine's own score.** The harness and the engine rank keywords, cut passages, and blend differently, so no score in this section is the engine's. When this run was made, no engine score with the new encoder existed; Section 9A now reports it on the same `35` slices (`0.6877`).
2. **An untouched test.** Two choices were made by looking at scores: how long documents are cut (the top-scoring of `13` settings) and the floor under the meaning score, which was removed after a floor of `0.3511` gave `0.6765`. Choosing on the data that is then reported flatters the result, and the intervals above do not allow for it.
3. **A corrected significance test.** The intervals are for paired differences over the `35` slices. Counting related slices as one group gives nearly the same interval for the blend, `[+0.0162, +0.0514]`. No correction for several comparisons was made, unlike in Section 1.
4. **Speed and memory.** Every timing in Section 5 is for the earlier encoder; Section 9B reports timings for the shipped encoder.

### Match strength: how the bars were calibrated

The three bars beside a result say weak, moderate, or strong. Their thresholds have to hold on a library that nobody has tested, so they were fitted on `31` corpora by leaving one out at a time: each corpus was judged with thresholds fitted on the other `30`.

| Check, on the corpus that was left out | Target | Measured | Cases |
| --- | ---: | ---: | ---: |
| Questions from an unrelated field: every result on the page is weak | at least 90% | 90.81% | 1,240 pages |
| Relevant papers in the top ten that are shown as weak | at most 5% | 4.94% | 20,786 results |
| Pages with a relevant paper in the top ten, shown as weak | at most 5% | 2.88% | 15,405 pages |
| Pages for questions the corpus can answer, shown as weak | at most 5% | 3.19% | 17,408 pages |

- **Two of the four pass narrowly**, at `90.81%` against `90%` and `4.94%` against `5%`. About one unrelated question in eleven still shows a bar above weak.
- **The thresholds** are a similarity of `0.4250` and a keyword coverage of `0.4750`, the medians over the `31` fits.
- **The first method failed and is not used.** It estimated the background from the lower part of each result list. It called only `66.53%` of unrelated pages weak, and `12.78%` of relevant top-ten papers.
- **What a bar means.** How far a result stands out by wording and similarity. It does not say that a paper is right, or that it answers the question. A result the engine gives no strength shows no bars.

---

## 9. Final Release 0.0.1 Compiled Engine and Runtime Verification

*Measured on the compiled `0.0.1` `plato-sidecar` release binary (unchanged in retrieval scoring, fusion, and routing through final `0.0.1`) with shipped `pplx-embed-v2-context-0.6b` (`INT8`), optional `granite-embedding-reranker-english-r2` (`fp16`, `N = 15`, `alpha = 0.70`, `batch = 4`, prose-only), ONNX Runtime `1.32.0`, and WebGPU `0.6.0`.*

### 9A. Compiled `plato-sidecar` `0.0.1` Retrieval Scores (Same 35 Scored Slices, `18,102` Queries)

Unlike the Section 8 test harness, the figures below come from the compiled Linux `x86_64` `plato-sidecar` `0.0.1` engine running its shipped `Exact-Union` fusion (`0.30 : 0.70` lexical:dense for prose queries, `16 : 1` lexical-prior for keyword, identifier, author-year, and entity queries, queries capped at `1,000` bytes). Across the `35` scored non-`qasper` slices (`18,102` queries), `19` slices ran on `NVIDIA Tesla T4` Vulkan WebGPU and `16` slices ran on CPU.

| Slice subset | Shipped default hybrid | Hybrid + optional reranker (`0.70` blend) | Notes |
| --- | ---: | ---: | --- |
| All `35` scored slices (`18,102` queries) | **0.6877** | **0.6918** | `+0.0378` (hybrid) and `+0.0419` (+reranker) over Section 1 earlier default (`0.6499`) |
| `34` scored slices excluding `pub-q2` (`17,808` queries) | **0.6788** | **0.6830** | Natural-language and metadata queries with no DOI lookups (`pplx-embed-v2-context-0.6b` `FP32` dense-only reference: `0.6544`) |
| `31` local scored slices excluding `pub-q2` (`17,540` queries) | **0.7220** | **0.7264** | Local suites excluding external ConTEB/BRIGHT slices and DOI lookups; all `31` matched bit-identically in `int8` vs `f32` parity (references: `pplx-v2` `0.6957`, `Qwen3-0.6B` `0.6776`, `Reason-ModernColBERT` `0.6462`, `GTE-ModernColBERT` `0.6357`, Okapi BM25 `0.5963`) |
| `32` clusters (four MIRA slices collapsed to one) | **0.6912** | **0.6954** | Versus `0.6549` earlier default (`BCa 95% CI [+0.0253, +0.0623]`, Fisher `100k` `p = 2.00e-05`) |

- **Excluded slice (`qasper-q1`) dual-mode check:** Raw `3,999` duplicate-title records scored `0.1419` (hybrid); deduplicated `87` unique papers scored `1.0000` (hybrid), confirming the duplicate-title folding behavior documented in Section 2.
- **Warm-cache `int8` vs `f32` parity (`32` local slices):** On shipped default hybrid search, `int8` and `f32` warm caches matched bit-identically across all `32` local scored slices (`31` non-`pub-q2` local suites plus `pub-q2`; `Δ = 0.000000`, `Top-10 Jaccard = 1.0000`; the `3` external ConTEB/BRIGHT slices were not part of the `f32` parity sweep).
- **Scope caveats:** `pub-q1` and `pub-q2` remain part of the `35`-slice average (see the `34`-slice row above excluding `pub-q2`), and `16` of the `35` slices ran on CPU rather than WebGPU. The shipped `Exact-Union` blend is the Section 8 harness blend that scored above the score-scaled blend on these same slices, so these means are not from an untouched test (Section 8, item 2).

### 9B. Final Release `0.0.1` Speed, Scale, Footprint, and Offline Reliability

| Measurement | Hardware and environment | Measured result | Scope and notes |
| --- | --- | --- | --- |
| Warm repeat hybrid query latency (`5 min` / `Always on` cache) | Laptop `RTX 2060` 6 GiB (Windows 11, live Zotero `10.0.10`, `plato-sidecar.exe` `0.0.1`, WebGPU `0.6.0`) | **`47.4 ms`** p50 / **`52.7 ms`** p95 (`5 min`, `50` warm repeat queries); `47.6 ms` p50 / `52.5 ms` p95 (`Always on`, warm repeat queries) | Cycles `10` warmed queries hitting the query-vector cache (omits fresh query encoding; see Section 5A for fresh query timings); `1,027 MiB` D3D12/WebGPU VRAM delta (`1,352 MiB` device VRAM vs `325 MiB` idle); `3,540` preloaded vectors (`3.83 MiB`) |
| `Never on` vector-cache warm repeat query latency (`0 B` resident cache) | Same `RTX 2060` / live Zotero `10.0.10` setup | **`79.3 ms`** p50 / **`98.2 ms`** p95 (`120`-query warm repeat soak) | Trades `+31.9 ms` p50 latency (against `47.4 ms` at `5 min`) for `0 B` resident vector cache at boot and idle |
| Optional reranker latency (`granite-r2`, `batch = 4`, `N = 15`) | Laptop `RTX 2060` (WebGPU `0.6.0`) vs CPU | **`488.6 ms`** vs `3,306 ms` CPU (`6.77x`) on 120-token pool; **`1,208 ms`** vs `12,879 ms` CPU (`10.7x`) on 512-token pages | Shipped `0.0.1` default (`search.rerank.batch = 4`, `N = 15` passages, off by default) |
| Library-scale encrypted `plato.db` (`168,000 × 1,024-d` native `int8`, latest `pplx-embed-v2-context-0.6b`) | Laptop `Core i7-9750H` + `RTX 2060` 6 GiB (Windows 11, compiled `v0.0.1` engine, `mimalloc 0.1.52`, WebGPU `0.6.0`, AES-NI `AEGIS-256`) | Fresh prose hybrid **`47.0 ms`** p50 (`41.0–138.5 ms`, `10` unseen queries); engine sweep + FTS5 **`18.1 ms`** p50 (`5` runs); encrypted preload **`1.56 s`** p50 (`0.81 s` cold store load); `5 min` idle park **`182.8 MiB → 0 MiB`** | Native `V2_INT8_FAMILY` (`225.9 MiB` encrypted `plato.db`, `179.2 MiB` encrypted saved copy); cold keyword query while loading `11.2 ms` p50 (post-park wake `4.32 ms` p50) |
| Encrypted page cryptography (256-bit symmetric `AEGIS-256`, x86-64 hardware AES-NI) | Laptop `Core i7-9750H` (`50,000` × 4 KiB pages, release build) | **`0.17 s`** hardware AES-NI vs **`1.52 s`** software fallback (**`9x`** faster) | Runtime CPUID detection inside vendored `turso_core`; zero disk-format change and automatic fallback on non-AES-NI CPUs (see [INSTITUTIONAL.md](INSTITUTIONAL.md) for post-quantum scope) |
| Hardlink model weight staging (Windows NTFS) | Windows 11 NTFS (`fsutil hardlink list` link count `2`) | **`899.2 MB`** (`857.6 MiB`) disk allocation saved | Hardlinks `text_backbone.onnx_data` and `vision_tower.onnx_data` from `<dataDir>/plato/encoders/` into the active payload (`1.95 GB` reduced to `1.05 GB`) |
| Multi-policy soak stability and clean exit | Live Zotero `10.0.10` (`220` queries across `5 min`, `Always on`, `Never on`) | **`Δ = 0`** handles (`472–476`) and **`Δ = 0`** threads (`44`); clean `StdinEof` exit code `0` in **`0.88–1.12 s`** | Zero lingering sidecar processes, zero non-loopback sockets, zero monotonic RSS growth |
| Offline isolation and cross-version live E2E | Linux loopback jail (`unshare -rn`); Windows live Zotero `10.0.11` (`BuildID=20261216210303`) & `11.0` GA (`BuildID=20261221185920`) | **`0`** outbound packets under `unshare -rn`; **`6 / 6`** live packed-install E2E passes and **`19 / 19`** lifecycle passes on both Zotero `10.0.11` and Zotero `11.0` GA | Covers policy-frozen preflight, `consent=denied`/`granted` cold & warm runs, Reader-close dead-object checks, busy shutdown drain (`2.02 s` bounded drain, `75 ms` `plato.db` `FileShare.None` unlock, `0` orphans), and `ADDON_UNINSTALL` zero-residue cleanup (`1.15–1.20 s`) across both Zotero `10.0.11` and `11.0` GA |

### 9C. 304 Public-Paper Baselines (`641` `pub-q1` / `pub-q2` Queries)

To compare the compiled `plato-sidecar` `0.0.1` engine against common local open-source retrieval stacks on a scholarly library, all seven systems below were indexed and scored on the same `304` public papers (`206` paper clusters) inside an isolated Linux loopback jail (`unshare -rn`, `0` outbound packets, zero personal Zotero data). The `641` deterministic non-LLM queries are a **`2/3` split of the `917` `pub-q1` / `pub-q2` queries** (the prose-weight tuning corpus noted in Section 3, item 3; the other `1/3` split was used to select the reference peer): **`436` prose queries (`68.02%`)**, **`112` DOI lookups (`17.47%`)**, **`61` title fragments (`9.52%`)**, and **`32` author-year lookups (`4.99%`)**. Both BGE v1.5 baselines below use official CLS-token pooling (`last_hidden_state[:, 0]`).

| System and search mode | All `641` `nDCG@10` | `Recall@10` | Prose (`n = 436`) | DOI (`n = 112`) | Title (`n = 61`) | Author-Year (`n = 32`) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Platonic Search `0.0.1` + reranker (optional Granite R2, `0.70` blend) | **0.9850** | **99.2%** | **0.978** | 1.000 | 1.000 | 1.000 |
| Platonic Search `0.0.1` hybrid (default `INT8` encoder + field BM25) | **0.9829** | **99.2%** | **0.975** | 1.000 | 1.000 | 1.000 |
| Platonic Search `0.0.1` dense-only (vector ranking + exact DOI/title matching, pre-final build) | **0.9713** | **99.1%** | **0.973** | 1.000 | 0.974 | 0.842 |
| `e5-small-v2` + FTS5 RRF (semantic + keyword) | 0.8687 | 95.8% | 0.852 | 0.845 | 1.000 | 0.930 |
| `bge-base-en-v1.5` + FTS5 RRF (semantic + keyword, CLS-pooled) | 0.8667 | 97.2% | 0.855 | 0.825 | 1.000 | 0.919 |
| `bge-small-en-v1.5` (dense text-only, CLS-pooled) | 0.7281 | 76.4% | 0.911 | 0.068 | 0.955 | 0.123 |
| `all-MiniLM-L6-v2` (dense text-only, no DOI matcher) | 0.7028 | 75.5% | 0.901 | 0.038 | 0.823 | 0.094 |

- **Query-mix and build provenance notes:** Pure-text dense baselines (`bge-small-en-v1.5`, `all-MiniLM-L6-v2`) score low on exact DOI (`0.068` / `0.038`) and author-year (`0.123` / `0.094`) queries because they lack lexical or structured-metadata indexing. On the **`436` prose queries alone**, Platonic Search hybrid (`0.975`) leads all four open-source baselines by `+0.064` to `+0.123` `nDCG@10`. The `0.9829` hybrid and `0.9850` +reranker rows ran on the compiled `plato-sidecar` binary matching Section 9A; the `dense-only` row (`0.9713`) ran on a pre-final build sharing the same indexed database (where hybrid scored `0.9830`, a `-0.000069` difference; exact DOI and title matchers remain active in dense mode).

### 9D. Seven Public Benchmark Suites (Python/GPU Evaluation Harness)

Unlike Sections 9A–9C (compiled `plato-sidecar`), the seven public suites below ran in **Python/PyTorch GPU evaluation harnesses** (`NVIDIA Tesla T4` / `A10`) under `nDCG@10` (`0–100%`). Rows 1, 2, 4, and 5 evaluate Platonic Search hybrid fusion (`+reranker` where noted); Rows 3, 6, and 7 evaluate the shipped `pplx-embed-v2-context-0.6b` base encoder (`dense-only` or `1.31 MP 8-band` visual slicing). Because Python harness runs differ from compiled-sidecar chunking (Section 8), these figures are reported separately from Section 9A.

| Public suite and scope | Mode | Platonic Search (`nDCG@10`) | Reference anchors and caveats |
| --- | --- | ---: | --- |
| `BEIR-6 Academic/Core` (`6` full-corpus splits, `272K` docs: `SciFact`, `NFCorpus`, `SCIDOCS`, `TREC-COVID`, `ArguAna`, `FiQA`) | default hybrid / +reranker | **52.27%** (`+reranker 52.68%`) | `pplx-embed-v2-context-0.6b` dense `51.90%`; `BM25` `38.04%` |
| `BRIGHT-12 Standard` (post-Nov corpus `8c3fa985`, exact full corpus) | default hybrid / +reranker | **16.73%** (`+reranker 16.56%`) | `BM25` `14.5%` (pre-Nov paper ref); `11` hold-out domains `17.62%` (`12`-domain mean includes compiled `bright_pony-q1`); `10 / 10` permissive hold-out wins vs dense (`Holm p = 0.0041`) |
| `ConTEB` (`8` tasks, `19,974` queries) | dense-only (`FP32` PyTorch base-encoder reproduction) | **80.10%** | `voyage-context-4` `80.4%`; `voyage-4-large` `67.0%`; `Nemotron-3-Embed-8B` `63.8%` (published `pplx-embed-v2-context-0.6b` `80.7%`; leader `pplx-embed-v2-context-9b` `83.4%`) |
| `NanoBEIR-en` (`13` English splits, `649` queries, `56,723` docs) | default hybrid | **67.37%** | `pplx-embed-v2-context-0.6b` dense `65.10%`; `BM25` `54.89%` |
| `SPECTER-Bench` (`10` of `54` scholarly tasks, candidate-restricted) | default hybrid / +reranker | **89.20%** (`+reranker 89.67%`) | `pplx-embed-v2-context-0.6b` dense `90.52%`; `BM25` `74.40%` (`10`-task subset only) |
| `ViDoRe-V3 Image` (`8` public splits × `6` languages, `1.31 MP 8-band`) | visual dense-only (`1.31 MP 8-band` slicing) | **60.28%** | `pplx-embed-v2-late-0.6b` `62.3%`; `qwen3-vl-embedding-8b` `58.3%`; `granite-embedding-748m-vision-r2` `56.1%` (`1.31 MP 1-band` `57.67%`, `1.80 MP 1-band` `57.82%`; leader `evie-8b` `66.4%`) |
| `ViDoRe-V3 Markdown` (`8` public splits × `6` languages, `14,514` queries, `Multi-128 MaxP`) | dense-only (`FP32` PyTorch base-encoder reproduction) | **58.33%** | `voyage-context-4` `62.76%`; `voyage-4-nano` `53.34%`; `Qwen3-Embedding-0.6B` `45.82%` (published `pplx-embed-v2-context-0.6b` `58.51%`; leader `pplx-embed-v2-late-9b` `64.7%`) |

---

## See Also

- [README.md](README.md): overview, installation, privacy boundaries, and known limits.
- [TESTING.md](TESTING.md): how Platonic Search is tested on every change.
