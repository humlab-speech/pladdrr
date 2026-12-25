## Resubmission

This is a new submission, revised after review by Leonore Hochhauser.

- Removed the redundant "from R" at the start of the Description.
- Acronyms: PCA, MFCC and LFCC are now written out in words.
- Single quotes are used only for the software name 'Praat'.
- `man/with_pladdrr_errors.Rd` no longer uses `:::`; the example calls an
  exported function.
- `inst/examples/` scripts now save and restore `par()`.
- At most 2 cores: every vignette, `inst/examples/` script and the test runner
  call `pladdrr_threads(2)`, and the parallel helpers now divide that cap among
  their workers.
- Authors and copyright holders: all holders and authors named in the notices of
  the bundled third-party code are now in `Authors@R` (roles `ctb`/`cph`).
  `inst/COPYRIGHTS` lists them by component, and the `Copyright` field points to
  it.
- The Vorbis and Opusfile headers, which are not compiled or included, are no
  longer shipped, and their authors are no longer listed.

pladdrr is an object-oriented R interface to Praat's phonetic-analysis DSP
routines. It vendors a curated subset of Praat's C++ source (`src/praat.github.io`)
and compiles it via Rcpp, so results match the Praat application without an
external Praat installation. Bundled third-party code (Praat, pocketfft,
libFLAC) and its copyright holders are listed in
`inst/COPYRIGHTS` and as `cph` in `Authors@R`. Praat is GPL (>= 3), as is the
package.

### Package size

The source tarball is 4.7 MB. Installed size is ~27 MB, mostly `libs` (22 MB,
object code of the vendored Praat sources, which includes Praat's Unicode tables
compiled into `longchar.cpp`). Only the Praat sources that are compiled or
included were kept; unused upstream subtrees, GUI/manual sources and duplicate
trees were removed.

`R CMD check` reports:

```
* checking installed package size ... INFO
  installed size is 26.6Mb
  sub-directories of 1Mb or more:
    extdata   1.2Mb
    libs     22.1Mb
```

We have removed non-code material from the package wherever possible.

### Build and compiled code

- `src/Makevars` contains no non-portable flags. Floating-point contraction is
  disabled in the vendored `melder.h` with `#pragma STDC FP_CONTRACT OFF`, which
  keeps results bit-identical to Praat.
- The package is built with `-DPRAAT_LIB -DNO_GUI`. In this configuration
  Praat's console output goes through `Rprintf`/`REprintf` (main thread only),
  `exit()` call sites throw an error instead, and Praat's `system`/`runSystem`
  script commands are disabled (`melder_sysenv.cpp`), so no shell is started.
  `R CMD check` reports no problem under "checking compiled code".
- Computation is multi-threaded (C++ threads). The default thread count follows
  the process CPU affinity/cgroup quota; see `?pladdrr_threads` for how to limit
  it.
- The vendored libFLAC statement-expression macros (`flac_min()`, `flac_max()`)
  carry `__extension__`, so R's default Windows CFLAGS (`-pedantic`) no longer
  report "ISO C forbids braced-groups within expressions" from
  `flac_private_macros.h`.

### Test environments

- local macOS 27.3.1 (aarch64), R 4.6.1: `R CMD check --as-cran` on
  `pladdrr_5.2.0.tar.gz`, including `--run-donttest`
- win-builder, R-devel (r91153), 2026-12-25: 0 errors, 0 warnings, 1 note
- win-builder, R-release, 2026-11-26 (earlier revision)
- CRAN incoming pretest, Debian (R-devel r90991) and Windows (r90926),
  2026-11-26 (earlier revision)

### R CMD check results

On the tarball of this submission, `R CMD check --as-cran` (local R 4.6.1)
with `--run-donttest` reports 0 errors, 0 warnings and 2 notes:

- CRAN incoming feasibility: "New submission". On win-builder this note also
  lists "mel" as possibly misspelled in DESCRIPTION. It is spelled correctly: the
  mel scale is a perceptual frequency scale.
- HTML manual validation skipped because the local HTML Tidy is too old (local
  environment only).
