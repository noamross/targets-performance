# Vectorization: replacing loops, map and apply


**When this matters.** A profile shows time in `lapply`, `purrr::map*`, `sapply`, `apply`, `mapply`, `Reduce` or `do.call(rbind, ...)`, or in many string operations over a long character vector. The fix is to call one function on the whole vector, or to do less work (filter first, compute on unique values). Loops over a few dozen heavy items (model fits, files, API calls) are fine; leave them.

## Loop and apply patterns

| Replace | With | n | Speedup | CI: lowest to highest (platforms) |
|:---|:---|:---|:---|:---|
| `do.call(rbind, dfs)`, 1000 pieces | `collapse::rowbind(dfs)` | 1e4 | 55x | 30x to 72x (9) |
| `Reduce(rbind, dfs)`, 1000 pieces | `collapse::rowbind(dfs)` | 1e4 | 441x | 215x to 741x (9) |
| `do.call(rbind, dfs)`, 1000 pieces | `data.table::rbindlist(dfs)` | 1e4 | 31x | 21x to 37x (9) |
| `do.call(rbind, dfs)`, 1000 pieces | `purrr::list_rbind(dfs)` | 1e4 | 8.1x | 7.2x to 10x (9) |
| `vctrs::vec_rbind(!!!dfs)`, 10000 pieces | `purrr::list_rbind(dfs)` | 1e5 | 36x | 16x to 42x (9) |
| `split()` + `lapply(mean)`, 1e5 groups | `collapse::fmean(x, g)` | 1e6 | 50x | 37x to 74x (9) |
| dplyr `.by` mean, 1e5 groups | `collapse::fmean(x, g)` | 1e6 | 50x | 38x to 95x (9) |
| `split()` + `lapply(mean)`, 1e5 groups | `rowsum(x, g) / tabulate(g)` | 1e6 | 3.8x | 2.7x to 5.4x (9) |
| `sapply(x, \(v) if (v > .5) v*2 else v+1)` | `ifelse(x > .5, x*2, x+1)` | 1e6 | 14x | 8.3x to 34x (9) |
| same | `data.table::fifelse(...)` | 1e6 | 82x | 65x to 200x (9) |
| `map_dbl(x, sqrt)` | `sqrt(x)` | 1e6 | 67x | 8.6x to 31x (9) |
| `apply(m, 1, mean)` | `rowMeans(m)` | 1e6 | 687x | 37x to 570x (9) |
| `apply(m, 1, var)` | `Rfast::rowVars(m)` | 1e6 | 286x | 292x to 698x (9) |
| `mapply(min, a, b)` | `pmin(a, b)` | 1e5 | 155x | 76x to 162x (9) |
| `map2_dbl(a, b, min)` | `pmin(a, b)` | 1e6 | 46x | 29x to 81x (9) |
| `do.call(c, list_of_scalars)` | `unlist(l, use.names = FALSE)` | 1e6 | 5.6x | 3.8x to 9.3x (9) |
| `sapply(x, switch, ...)` recode | `new[match(x, old)]` | 1e6 | 18x | 13x to 39x (9) |
| `case_when()` recode | `new[match(x, old)]` | 1e6 | 1.9x | 1.3x to 3.1x (9) |
| `Reduce(merge, 20 tables)` | `Reduce(collapse::join, tables)` | 2e5 | 61x | 22x to 60x (9) |
| `Reduce(merge, 20 tables)` | stack + `data.table::dcast` | 2e5 | 4.2x | 3.7x to 5.1x (9) |

Source: benchmark results `vectorize/b1_rbind.csv` (Darwin arm64, 12 cores, R 4.6.2; run 2026-11-02, 2026-11-03); `vectorize/b2_groups.csv`, `vectorize/b3_elementwise.csv`, `vectorize/b4_pairs.csv`, `vectorize/b7_join_cbind.csv` (Darwin arm64, 12 cores, R 4.6.2; run 2026-11-03). First number: one Apple Silicon machine. Range: the same ratio on the CI platforms.

What the table says:

- **Row-binding is never worth looping.** No shape tested (5 to 10,000 pieces, 1e3 to 5e6 rows) made `do.call(rbind)` competitive. `Reduce(rbind)` is quadratic: each step copies everything so far. Spreading thousands of pieces as arguments (`vec_rbind(!!!l)`) is also slow; pass the list.
- **Grouped statistics:** use a grouped function, not split-apply-combine. At tiny sizes (1e3 rows) dplyr `.by` (814 µs) and data.table `by` (292 µs) lose even to `split()` + `lapply` (49 µs), because of their fixed setup; collapse and `rowsum` win at every size.
- **`apply(m, 1, f)` is a loop.** It only gains when a dedicated row function exists (`rowSums`, `rowMeans`, `Rfast::rowVars`, `matrixStats`). `collapse::fmean(t(m))` pays for the transpose (6.9x slower than `rowMeans` here). On CI the ratio ran from 0.30x to 5.1x, because `rowMeans` itself is slow on some processors (`fast-functions.md`, "Row sums and means").
- **`Vectorize()` and `mapply()` are not vectorization**; they loop in R. purrr 1.3.0 lowered the overhead of `map()` for very quick functions[^1], but each element is still one R call.
- **Keys already aligned?** `cbind` the columns (795 µs for 100 tables), but only after `stopifnot(identical(a$id, b$id))`; otherwise a join is required.

## Loops where each step needs the one before

Running totals with a floor, state machines, recursive filters: these cannot be split or vectorized. In this order:

1.  **Look for a compiled function**: `cumsum()`, `cummax()`, `stats::filter(method = "recursive")`, `data.table::shift()` and `nafill()`, `collapse::fcumsum()`.
2.  **Compile the loop** (Rcpp, cpp11 or quickr). 1,000,000 steps:

| task | code | time | against the loop | CI: lowest to highest (platforms) |
|:---|:---|:---|:---|:---|
| running total that never drops below zero | `for loop` | 185 ms | 1.0x |  |
| running total that never drops below zero | `Reduce(accumulate = TRUE)` | 1.2 s | 0.15x | 0.09x to 0.22x (9) |
| running total that never drops below zero | `vapply() with <<-` | 394 ms | 0.47x | 0.23x to 0.52x (9) |
| running total that never drops below zero | `Rcpp function` | 2 ms | 87x | 57x to 224x (9) |
| exponential smoothing | `for loop` | 65 ms | 1.0x |  |
| exponential smoothing | `stats::filter(method = "recursive")` | 12 ms | 5.6x | 1.5x to 5.3x (9) |
| exponential smoothing | `Rcpp function` | 2 ms | 28x | 11x to 45x (9) |

Source: benchmark results `vectorize/b8_sequential.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22). Results equal to within 4e-16. `Reduce()` and `vapply()` with `<<-` are slower than a plain `for` loop that fills a vector of known length. Here, compiling two functions once took 2.6 s; that is paid in every new R session.

``` r
Rcpp::cppFunction("
NumericVector running_total(NumericVector x) {
  int n = x.size(); NumericVector y(n); double s = 0;
  for (int i = 0; i < n; i++) { s = std::max(s + x[i], 0.0); y[i] = s; }
  return y;
}")
```

3.  **Many independent series?** Loop over the series in a pool inside the target (`parallelism.md`).

**In a pipeline with crew, put compiled code in a package** (a small local one will do) or compile it inside the target. A function that `cppFunction()` or `sourceCpp()` made in `_targets.R` cannot be sent to a worker: the target fails with `NULL value passed as symbol address`. Without workers it runs, so the error shows only when someone turns crew on.

## Text: what does and does not help

Many "vectorized" string idioms just move the same loop into C. With fixed (literal) patterns, a plain loop over terms is already near the floor:

| approach                                | time vs reference |
|:----------------------------------------|:------------------|
| loop of `stri_detect_fixed` (reference) | 1.0x              |
| `stringr::str_detect(fixed())` loop     | 1.0x              |
| base `grepl(fixed = TRUE)` loop         | 1.0x              |
| outer product (`rep()` docs x terms)    | 1.1x              |
| one alternation regex `a\|b\|c`         | 4.0x              |
| per-document `vapply`                   | 1.6x              |

Source: benchmark results `vectorize/b5_text.csv` (Darwin arm64, 12 cores, R 4.6.2; run 2026-11-03). 1e5 documents of about 300 characters; values above 1 are slower.

- `stri_replace_all_fixed(x, pats, reps, vectorize_all = FALSE)` was 1.1x faster than a loop for a 200-term dictionary (1.0x to 1.9x on 9 CI platforms). It applies replacements in sequence, so an earlier replacement can create a match for a later pattern, as in a loop.
- Literal matching (`stri_*_fixed`) beats regex for literals; character classes (`stri_replace_all_charclass`) beat regex for one-character classes: removing punctuation and digits 2.4x, collapsing whitespace runs 3.1x, a single literal character via `fixed` 3.6x. All identical.

The real wins skip work. Each trick below was measured on synthetic text (Zipf vocabulary, mixed case, some non-ASCII words) and checked with `identical()`:

| trick | n | speedup | identical | exact |
|:---|:---|:---|:---|:---|
| fixed-string prefilter before regex, literal in ~1% of docs | 1e5 | 6.3x | TRUE | by construction |
| same, literal in 50-90% of docs | 1e5 | 1.0x | TRUE | by construction (no gain) |
| regex only in a window around each literal hit | 1e4 | 6.0x | TRUE | no: see trap |
| same, larger corpus | 1e5 | 5.8x | FALSE | no: see trap |
| lowercase once, then case-sensitive fixed search | 1e5 | 6.9x | FALSE | ASCII terms only |
| expensive per-string function on unique values, 90% duplicates | 1e5 | 9.0x | TRUE | yes, if pure |
| same, 50% duplicates | 1e5 | 2.0x | TRUE | yes, if pure |
| same, 10% duplicates | 1e5 | 1.1x | TRUE | yes, if pure |
| fixed replacement table, transliterate only still-non-ASCII docs | 5e4 | 37x | TRUE | only if table agrees with transliterator |

Source: benchmark results `vectorize/b6_text_tricks.csv` (Darwin arm64, 12 cores, R 4.6.2; run 2026-11-03).

Patterns, in code:

``` r
# prefilter: the literal must occur in any match of the regex
hit <- stringi::stri_detect_fixed(text, literal)
i <- which(hit)  # which() leaves out missing texts
hit[i] <- stringi::stri_detect_regex(text[i], pattern)

# compute once per distinct value
u <- unique(x)
y <- f(u)[match(x, u)]

# lowercase once (exact only for ASCII terms)
low <- stringi::stri_trans_tolower(text)
counts <- vapply(terms_lower, \(t) sum(stringi::stri_count_fixed(low, t)), numeric(1))
```

When each pays:

- **Prefilter** pays only when few documents contain the literal. When most do, you pay for the fixed search and still run the regex everywhere.
- **Unique-then-match** breaks even near 10% duplicates; the speedup tracks 1 / (1 - duplicate share). It needs a pure, element-wise function.
- **Compute once, share**: if several targets derive the same thing from a big input, make one target that computes it for the union of keys and let consumers look it up with `match()` (guard with `stopifnot(!anyNA(i))`). Consumers then no longer depend on, or load, the big input. See `case-study.md`.

## Traps

- **Windowed regex is not exact.** Identical at 1e4 documents, not at 1e5: a window that starts at the literal invents a word boundary when the literal sits inside a longer word, and matches longer than the window are lost. Start the window a few characters earlier, re-check the boundary character, and fall back to the full text when a match touches the window edge.
- **Lowercasing once is not Unicode case folding.** `stri_trans_tolower()` maps a word-final Greek Σ to ς, so lowercase-then-fixed differs from `case_insensitive = TRUE` for such terms; base `tolower()` differs elsewhere. Ligatures such as "ﬁ" match case-insensitive regex but not case-insensitive fixed search. Exact for ASCII terms; for other text, normalize to ASCII upstream (an intended output change) or keep the old path for non-ASCII documents.
- Transliteration tables: map soft hyphens and zero-width spaces to the empty string `""`, not a space `" "`. Full `"Any-Latin; Latin-ASCII"` can change meaning (`"µm"` becomes `"mm"`); run NFKC first and transliterate only what the fixed table leaves.
- Merging many regexes into one alternation was slower and not identical (overlapping matches) in the case study.
- `fifelse`, `iif` and `case_when` evaluate every value, also one that no row needs; `ifelse` does not. `fcase` and `nif` stop as soon as every row has a value.
- `merge()` keeps only the ids that all tables have, with every match; `collapse::join()` keeps all rows of the first table, with the first match. The swap above gives the same table only if each table has the same unique ids.
- `tabulate()` drops values ≤ 0; `rowsum()` sorts groups; `rbindlist()` binds by position after a name-mismatch warning (`use.names = "check"`); comparisons need row names reset and the same class.
- `purrr::in_parallel()` / `mirai_map()` inside a target that already runs on a crew worker nests parallelism; see `parallelism.md`.

[^1]: Source: <https://raw.githubusercontent.com/cran/purrr/HEAD/NEWS.md> (retrieved 2026-12-20; All `map()` functions now have less overhead, particularly on unclassed vectors, so they run faster when `.f` itself is very fast ... `in_parallel()` and parallel maps are no longer experimental. They no longer require any additional packages, as mirai and carrier are now imported by purrr.).
