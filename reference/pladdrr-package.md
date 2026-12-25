# pladdrr: Direct Access to Praat's Core Algorithms from R

Praat's C/C++ engine, called directly from R via Rcpp. No external Praat
installation, no scripting layer, no shelling out. pladdrr links against
Praat's own analysis code, so results match Praat to within a tight
numerical tolerance, and covers most of what Praat can do: acoustic
analysis, voice quality, articulatory synthesis, annotation and
multivariate statistics.

## Acoustic Analysis

- **Sound**: read/write WAV, AIFF, NIST and FLAC (MP3 is read through
  the `av` fallback, see
  [`Sound`](https://humlab-speech.github.io/pladdrr/reference/Sound.md));
  generate tones and noise; `LongSound` for streaming files too large to
  hold in memory

- **Pitch**: F0 contours, autocorrelation and cross-correlation methods,
  quality-aware tracking

- **Formant**: F1-F5 via LPC and Burg estimation, `FormantPath` for
  robust tracking, `FormantModeler`

- **Intensity, Harmonicity, Spectrum/Spectrogram, Ltas, Cepstrum**: the
  standard Praat contour and spectral objects

## Voice Quality

- CPPS (smoothed cepstral peak prominence) and AVQI (Acoustic Voice
  Quality Index), both parameter-matched to Praat

- Jitter, shimmer and HNR in a single batched call

- Voice activity detection

## Synthesis, Annotation and Multivariate Tools

- `Manipulation` (PSOLA resynthesis) and `KlattGrid` (formant synthesis)

- `TextGrid` for reading, writing and querying annotations

- `PCA`, `DTW` and `Discriminant` for multivariate and comparative
  analysis

- `PraatInterpreter` to run raw Praat scripts when you need something
  pladdrr doesn't wrap directly

## Performance

Batch queries (e.g. formants or pitch at many time points) run in a
single C++ call rather than one R-level call per point. The
CPPS/PowerCepstrogram path is multi-threaded via Praat's own
`MelderThread`, and
[`pladdrr_threads`](https://humlab-speech.github.io/pladdrr/reference/pladdrr_threads.md)
controls how many cores it uses.
[`simd_info`](https://humlab-speech.github.io/pladdrr/reference/simd_info.md)
reports whether the installed build is using SIMD kernels.

## Object Model

Objects are lightweight S3 lists (e.g. class
`c("Sound", "PraatObject")`) with a custom `$` method that dispatches to
a shared method table: this gives R6-style `sound$get_pitch()` call
syntax at a fraction of R6's per-object memory cost. `PraatInterpreter`
is a plain R6 class, since its state (a live Praat interpreter session)
doesn't fit the shared-table pattern.

## Undefined Values

Following R conventions, undefined analysis values (e.g. pitch in
unvoiced segments, formants in silence) are returned as `NA`. Quality
warnings are issued when a result may be unreliable, and can be
suppressed with the usual R warning-control mechanisms. Failures pladdrr
can classify are signalled as `pladdrr_error` / `pladdrr_warning`
subclasses, so a batch script can tell an invalid argument from a
truncated file from a Praat-internal failure; see
[`with_pladdrr_errors`](https://humlab-speech.github.io/pladdrr/reference/with_pladdrr_errors.md).

## Coercion

`as.matrix(x)` returns the sampled data of any object that has a matrix
of its own and names the accessor for the classes that do not
([`as.matrix.PraatObject`](https://humlab-speech.github.io/pladdrr/reference/as.matrix.PraatObject.md));
`Formant`, `Pitch` and the other contours have no matrix, use
`as.data.frame` on those.

## Getting Started

[`vignette("getting-started", package = "pladdrr")`](https://humlab-speech.github.io/pladdrr/articles/getting-started.md)
is the place to start. Other vignettes worth knowing about:

- [`vignette("formant-analysis")`](https://humlab-speech.github.io/pladdrr/articles/formant-analysis.md) -
  formant tracking, including `FormantPath`

- `vignette("speech-synthesis-klattgrid")` - articulatory synthesis

- `vignette("textgrid-workflows")` - reading and querying annotations

- [`vignette("performance-optimization")`](https://humlab-speech.github.io/pladdrr/articles/performance-optimization.md) -
  batching, threading, SIMD

- [`vignette("migration-from-praat")`](https://humlab-speech.github.io/pladdrr/articles/migration-from-praat.md)
  and
  [`vignette("migration-from-parselmouth")`](https://humlab-speech.github.io/pladdrr/articles/migration-from-parselmouth.md) -
  for those coming from Praat scripting or Python

## References

The published sources of the algorithms are listed in
[`pladdrr-references`](https://humlab-speech.github.io/pladdrr/reference/pladdrr-references.md).

## License and Attribution

pladdrr is licensed under GPL-3, compatible with Praat's own GPL-2+
license. Praat was created by Paul Boersma and David Weenink at the
Institute of Phonetic Sciences, University of Amsterdam, and its source
is bundled here under `src/praat.github.io/`.

Run `citation("pladdrr")` for up-to-date citation details for both
pladdrr and the bundled Praat version.

## See also

Useful links:

- <https://github.com/humlab-speech/pladdrr>

- <https://humlab-speech.github.io/pladdrr/>

- Report bugs at <https://github.com/humlab-speech/pladdrr/issues>

## Author

**Maintainer**: Fredrik Nylén <fredrik.nylen@umu.se>
([ORCID](https://orcid.org/0000-0003-3373-0934))

Authors:

- Fredrik Nylén <fredrik.nylen@umu.se>
  ([ORCID](https://orcid.org/0000-0003-3373-0934))

Other contributors:

- Paul Boersma (Praat) \[contributor, copyright holder\]

- David Weenink (Praat) \[contributor, copyright holder\]

- Erez Volk (Praat sources) \[contributor, copyright holder\]

- Tom Naughton (Praat sources) \[contributor, copyright holder\]

- Hansjoerg Mixdorff (Praat sources) \[contributor, copyright holder\]

- The R Core Team (Code from R used in Praat) \[contributor, copyright
  holder\]

- Ross Ihaka (Code from R used in Praat) \[contributor, copyright
  holder\]

- Royal Statistical Society (Algorithm AS 70 in Praat) \[copyright
  holder\]

- Makoto Matsumoto (Mersenne Twister in Praat) \[contributor, copyright
  holder\]

- Takuji Nishimura (Mersenne Twister in Praat) \[contributor, copyright
  holder\]

- Henry Spencer (Regular expression code in Praat) \[contributor,
  copyright holder\]

- The NEdit Developers (Regular expression code in Praat) \[contributor,
  copyright holder\]

- University of Toronto (Regular expression code in Praat)
  \[contributor, copyright holder\]

- Apple Computer, Inc. (Code in the Praat sources) \[copyright holder\]

- Unicode, Inc. (Code in the Praat sources) \[copyright holder\]

- Andrei Alexandrescu (Median selection code in Praat) \[contributor,
  copyright holder\]

- Gerard Jungman (GNU Scientific Library headers) \[contributor,
  copyright holder\]

- Brian Gough (GNU Scientific Library headers) \[contributor, copyright
  holder\]

- James Theiler (GNU Scientific Library headers) \[contributor,
  copyright holder\]

- Thomas Walter (GNU Scientific Library headers) \[contributor,
  copyright holder\]

- Jim Davies (GNU Scientific Library headers) \[contributor, copyright
  holder\]

- Michael Booth (GNU Scientific Library headers) \[contributor,
  copyright holder\]

- Reid Priedhorsky (GNU Scientific Library headers) \[contributor,
  copyright holder\]

- Patrick Alken (GNU Scientific Library headers) \[contributor,
  copyright holder\]

- Ivo Alxneit (GNU Scientific Library headers) \[contributor, copyright
  holder\]

- David Morrison (GNU Scientific Library headers) \[contributor,
  copyright holder\]

- Fabrice Rossi (GNU Scientific Library headers) \[contributor,
  copyright holder\]

- Jason H. Stover (GNU Scientific Library headers) \[contributor,
  copyright holder\]

- Lowell Johnson (GNU Scientific Library headers) \[contributor,
  copyright holder\]

- Mark Galassi (GNU Scientific Library headers) \[contributor, copyright
  holder\]

- Simone Piccardi (GNU Scientific Library headers) \[contributor,
  copyright holder\]

- Szymon Jaroszewicz (GNU Scientific Library headers) \[contributor,
  copyright holder\]

- Jorma Olavi Tähtinen (GNU Scientific Library headers) \[contributor,
  copyright holder\]

- Andrew Makhorin (GLPK headers) \[contributor, copyright holder\]

- Heinrich Schuchardt (GLPK headers) \[contributor, copyright holder\]

- Timothy A. Davis (GLPK headers) \[contributor, copyright holder\]

- Jonathan Duddington (eSpeak NG headers) \[contributor, copyright
  holder\]

- Reece H. Dunn (eSpeak NG headers) \[contributor, copyright holder\]

- Juho Hiltunen (eSpeak NG headers) \[contributor, copyright holder\]

- Gilles Casse (eSpeak NG headers) \[contributor, copyright holder\]

- Jon Iles (eSpeak NG headers) \[contributor, copyright holder\]

- Nick Ing-Simmons (eSpeak NG headers) \[contributor, copyright holder\]

- Ross Bencina (PortAudio headers) \[contributor, copyright holder\]

- Phil Burk (PortAudio headers) \[contributor, copyright holder\]

- David Viens (PortAudio headers) \[contributor, copyright holder\]

- Andrew Baldwin (PortAudio headers) \[contributor, copyright holder\]

- Robert Marsanyi (PortAudio headers) \[contributor, copyright holder\]

- Dmitry Kostjuchenko (PortAudio headers) \[contributor, copyright
  holder\]

- Bjorn Roche (PortAudio headers) \[contributor, copyright holder\]

- Josh Coalson (libFLAC) \[contributor, copyright holder\]

- Xiph.Org Foundation (libFLAC) \[copyright holder\]

- Timothy B. Terriberry (CC0 code in libFLAC) \[contributor\]

- Martin Reinecke (pocketfft) \[contributor, copyright holder\]

- Peter Bell (pocketfft) \[contributor, copyright holder\]

- Tan Ping Liang (pocketfft) \[contributor, copyright holder\]

- Matteo Frigo (pocketfft) \[contributor, copyright holder\]

- Cris Luengo (pocketfft) \[contributor, copyright holder\]

- Max-Planck-Society (pocketfft) \[copyright holder\]

- Massachusetts Institute of Technology (pocketfft) \[copyright holder\]

- Free Software Foundation, Inc. (GNU Scientific Library) \[copyright
  holder\]
