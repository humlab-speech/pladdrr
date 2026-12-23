# Parallel batch processing functions
# pladdrr v2.3.0 - Phase 3 Performance Enhancement

# CPUs this process may actually use: the CPU affinity mask intersected with the
# cgroup CPU quota on Linux, the machine's core count elsewhere. Same number
# pladdrr_threads() reports and the same one the C++ thread pool sizes itself
# from, so the R-level worker count and the per-worker thread cap cannot
# disagree with what the scheduler will actually run.
#
# The getter is a .Call that also runs inside worker processes; if it fails
# (namespace/build mismatch there) fall back to the machine's count rather than
# turn a core count into a hard error.
#' CPUs available to this process, as reported by the C++ thread controller
#' (affinity mask and cgroup quota aware); falls back to `parallel::detectCores()`.
#' @noRd
.pladdrr_available_cpus <- function() {
  tryCatch(.pladdrr_get_threads_cpp()$processors,
           error = function(e) parallel::detectCores())
}

# Per-worker C++ thread budget for nested parallelism.
#
# When N R workers each run Praat kernels that themselves spawn threads across
# all cores, the machine sees ~N*cores threads and thrashes (context-switch
# storms, higher power draw, often slower than either level alone). Divide the
# usable CPUs among the workers so total concurrency ~= the CPUs we may run on.
# NULL means auto; an explicit value is passed through unchanged.
#' Threads each parallel worker may use.
#' An explicit `threads_per_worker` wins; otherwise the available CPUs divided
#' by the number of workers, never below one.
#' @noRd
.pladdrr_worker_thread_budget <- function(n_cores, threads_per_worker = NULL) {
  if (!is.null(threads_per_worker)) {
    return(max(1L, as.integer(threads_per_worker)))
  }
  # An explicit pladdrr_threads() cap bounds the total across all workers.
  total <- tryCatch(.pladdrr_get_threads_cpp()$max_threads,
                    error = function(e) .pladdrr_available_cpus())
  if (is.na(total) || total < 1L) total <- n_cores
  max(1L, total %/% max(1L, as.integer(n_cores)))
}

# Default core count: one worker per usable CPU, minus one when there are more
# than two, capped at 2 under R CMD check.
#
# The spare CPU keeps the calling session responsive, but with a 2-CPU
# allowance it left ONE worker, so batch_process(parallel = TRUE) silently ran
# serially and its "set n_cores > 1" hint could not be followed.
#
# R CMD check sets _R_CHECK_LIMIT_CORES_ to stop parallel::makeCluster() /
# mclapply() calls that spawn more than 2 processes
# (see parallel:::.check_ncores).
# Honor that limit in the default so package checks pass while dev/CI still
# uses the full machine.
#' Default worker count: one fewer than the available CPUs (at least one), capped
#' at two while `_R_CHECK_LIMIT_CORES_` is set.
#' @noRd
.default_n_cores <- function(available = .pladdrr_available_cpus()) {
  n <- if (available > 2) available - 1 else max(1, available)
  chk <- tolower(Sys.getenv("_R_CHECK_LIMIT_CORES_", ""))
  if (nzchar(chk) && chk != "false") min(n, 2L) else n
}

# Analyze one file on a worker: cap threads, load Sound, run analysis_func.
#' Parallel-worker body: cap the worker's threads, load the Sound, run `analysis_func`.
#' @noRd
.analyze_one_file <- function(f, tpw, analysis_func, ...) {
  pladdrr_threads(tpw)
  sound <- Sound(f)
  analysis_func(sound, ...)
}

#' Process Audio Files in Parallel
#'
#' @description
#' Process multiple audio files in parallel across multiple CPU cores,
#' instead of processing them sequentially.
#'
#' @param files Character vector. Paths to audio files
#' @param analysis_func Function. Analysis function to apply to each file.
#'   Should accept a Sound object and return results.
#' @param n_cores Integer. Number of CPU cores to use (default:
#'  one worker per usable CPU, minus one; see \code{pladdrr_threads()})
#' @param threads_per_worker Integer or \code{NULL}. C++ threads each worker may use
#'   for Praat kernels. \code{NULL} (default) auto-divides the usable CPUs among
#'   workers so total concurrency stays near what the scheduler will run,
#'   preventing oversubscription. Set \code{1} to force strictly single-threaded
#'   workers.
#' @param ... Additional arguments passed to analysis_func
#'
#' @return A list of results from analysis_func, one per file
#'
#' @details
#' This function distributes batch analysis across worker processes.
#' Each file is:
#' 1. Loaded as a Sound object
#' 2. Processed by analysis_func
#' 3. Results collected and returned
#'
#' @examples
#' audio_dir <- tempfile("audio_")
#' dir.create(audio_dir)
#' tone <- Sound$create_tone(frequency = 150, duration = 0.3, sampling_rate =
#'  16000)
#' tone$save(file.path(audio_dir, "tone1.wav"))
#' files <- list.files(audio_dir, pattern = "\\.wav$", full.names = TRUE)
#'
#' analyze_pitch <- function(sound) {
#'   pitch <- sound$to_pitch()
#'   list(
#'     mean_f0 = pitch$get_mean(0, 0, "hertz"),
#'     sd_f0 = pitch$get_standard_deviation(0, 0, "hertz")
#'   )
#' }
#'
#' # n_cores = 1 keeps this a single-process example (CRAN-safe)
#' results <- analyze_files_parallel(files, analyze_pitch, n_cores = 1)
#'
#' @export
analyze_files_parallel <- function(files, analysis_func, n_cores = NULL,
                                   threads_per_worker = NULL, ...) {
  # analysis_func is a lazily-evaluated argument (R promise). The worker
  # closures below capture it by lexical reference and get serialized to
  # PSOCK workers on Windows/macOS; an unforced promise doesn't survive
  # that serialization correctly ("attempt to apply non-function" on the
  # worker). Force it here, in the caller's environment, before any
  # closure captures it.
  force(analysis_func)

  if (!requireNamespace("parallel", quietly = TRUE)) {
    stop(
      "parallel package required. Install with: install.packages('parallel')")
  }

  # Default to n-1 cores, capped at 2 under R CMD check
  if (is.null(n_cores)) {
    n_cores <- .default_n_cores()
  }

  # Single core fallback
  if (n_cores == 1) {
    message("Using single core (set n_cores > 1 for parallel processing)")
    return(lapply(files, function(f) {
      sound <- Sound(f)
      analysis_func(sound, ...)
    }))
  }

  # Parallel dispatch
  .run_files_parallel(files, analysis_func, n_cores, threads_per_worker, ...)
}

# Distribute batch analysis across worker processes. Called with n_cores >= 2;
# caps each worker's C++ threads so N workers x cores threads don't
# oversubscribe the machine (see .pladdrr_worker_thread_budget).
#' Run `analysis_func` over `files` on `n_cores` workers with a per-worker thread budget,
#' announcing the core and thread counts with a message.
#' @noRd
.run_files_parallel <- function(files, analysis_func, n_cores,
                                threads_per_worker, ...) {
  tpw <- .pladdrr_worker_thread_budget(n_cores, threads_per_worker)
  message(sprintf("Processing %d files using %d cores (%d thread(s)/worker)",
                  length(files), n_cores, tpw))

  # Use mclapply on Linux, parLapply on macOS/Windows
  # macOS fork has known issues with R's event loop; PSOCK is safer
  is_macos <- Sys.info()[["sysname"]] == "Darwin"
  if (.Platform$OS.type == "unix" && !is_macos) {
    parallel::mclapply(files, .analyze_one_file,
      tpw, analysis_func, ..., mc.cores = n_cores)
  } else {
    # Windows: use PSOCK cluster
    cl <- .make_worker_cluster(n_cores,
      c("analysis_func", "tpw", ".analyze_one_file"))
    # Orphaned Windows PSOCK workers leave `RscriptXXXXXXXXXX` temp files in
    # the check's temp dir (detritus NOTE), so always tear the cluster down
    # -- on success, error, or interrupt.
    on.exit(parallel::stopCluster(cl), add = TRUE)

    parallel::parLapply(cl, files, .analyze_one_file,
      tpw, analysis_func, ...)
  }
}


#' Batch Process Sounds in Parallel
#'
#' @description
#' Apply analysis to pre-loaded Sound objects in parallel.
#' Use when sounds are already in memory.
#'
#' @param sounds List of Sound objects or external pointers
#' @param analysis_func Function. Analysis function to apply.
#'   Should accept a Sound object/pointer and return results.
#' @param n_cores Integer. Number of CPU cores (default: auto)
#' @param threads_per_worker Integer or \code{NULL}. C++ threads each worker may use
#'   for Praat kernels. \code{NULL} (default) auto-divides cores among workers to
#'   avoid oversubscription; set \code{1} to force single-threaded workers.
#' @param ... Additional arguments passed to analysis_func
#'
#' @return A list of results, one per sound
#'
#' @examples
#' \donttest{
#' sounds <- list(
#'   Sound$create_tone(frequency = 220, duration = 0.2),
#'   Sound$create_tone(frequency = 440, duration = 0.2)
#' )
#'
#' # Process using at most 2 cores (CRAN example policy)
#' results <- process_sounds_parallel(sounds, function(s) {
#'   pitch <- s$to_pitch()
#'   pitch$get_mean(0, 0, "hertz")
#' }, n_cores = 2)
#' }
#'
#' @export
process_sounds_parallel <- function(sounds, analysis_func, n_cores = NULL,
                                    threads_per_worker = NULL, ...) {
  # See the matching comment in analyze_files_parallel(): force the promise
  # before any closure captures it for shipping to a PSOCK worker.
  force(analysis_func)

  if (!requireNamespace("parallel", quietly = TRUE)) {
    stop("process_sounds_parallel(): parallel package required")
  }

  if (is.null(n_cores)) {
    n_cores <- .default_n_cores()
  }

  if (n_cores == 1) {
    return(lapply(sounds, analysis_func, ...))
  }

  # Cap each worker's C++ threads to avoid oversubscription (see
  # .pladdrr_worker_thread_budget). Wrap analysis_func so the cap is applied
  # inside each worker before any Praat kernel runs.
  tpw <- .pladdrr_worker_thread_budget(n_cores, threads_per_worker)
  capped_func <- function(s, ...) {
    pladdrr_threads(tpw)
    analysis_func(s, ...)
  }
  message(sprintf("Processing %d sounds using %d cores (%d thread(s)/worker)",
                  length(sounds), n_cores, tpw))

  if (.Platform$OS.type == "unix") {
    parallel::mclapply(sounds, capped_func, mc.cores = n_cores, ...)
  } else {
    # PSOCK workers are separate processes; a Sound's external pointer to
    # its C++ object can't survive that boundary (it deserializes as an
    # invalid pointer on the worker side). Ship raw sample data instead and
    # rebuild the Sound inside each worker.
    sound_data <- lapply(sounds, .sound_to_worker_data)

    cl <- .make_worker_cluster(n_cores,
      c("analysis_func", "tpw", ".analyze_one_file"))
    # Orphaned Windows PSOCK workers leave `RscriptXXXXXXXXXX` temp files in
    # the check's temp dir (detritus NOTE), so always tear the cluster down
    # -- on success, error, or interrupt.
    on.exit(parallel::stopCluster(cl), add = TRUE)
    # Namespace-level worker, not an inline closure: a closure's enclosing
    # frame (holding all of `sound_data` and `sounds`) would be serialised
    # with every chunk sent to every worker.
    parallel::parLapply(cl, sound_data, .analyze_one_sound_data,
      tpw = tpw, analysis_func = analysis_func, ...)
  }
}


#' Parallel Pitch Extraction
#'
#' @description
#' Extract pitch from multiple files in parallel.
#' Convenience wrapper around analyze_files_parallel.
#'
#' @inheritParams pladdrr_shared_params files
#' @inheritParams pladdrr_shared_params n_cores
#' @inheritParams pladdrr_shared_analysis pitch_floor
#' @inheritParams pladdrr_shared_analysis pitch_ceiling
#' @param time_step Numeric. Time step (default: 0, auto)
#'
#' @return List of Pitch objects
#'
#' @examples
#' audio_dir <- tempfile("audio_")
#' dir.create(audio_dir)
#' tone <- Sound$create_tone(frequency = 150, duration = 0.3, sampling_rate =
#'  16000)
#' tone$save(file.path(audio_dir, "tone1.wav"))
#' files <- list.files(audio_dir, pattern = "\\.wav$", full.names = TRUE)
#'
#' # n_cores = 1 keeps this a single-process example (CRAN-safe)
#' pitches <- extract_pitch_parallel(files, n_cores = 1)
#'
#' @export
extract_pitch_parallel <- function(files, n_cores = NULL,
                                    pitch_floor = 75, pitch_ceiling = 600,
                                    time_step = 0) {
  analyze_files_parallel(files, function(sound) {
    sound$to_pitch(time_step = time_step, 
                   pitch_floor = pitch_floor,
                   pitch_ceiling = pitch_ceiling)
  }, n_cores = n_cores)
}


#' Parallel Formant Extraction
#'
#' @description
#' Extract formants from multiple files in parallel.
#'
#' @inheritParams pladdrr_shared_params files
#' @inheritParams pladdrr_shared_params n_cores
#' @inheritParams pladdrr_shared_analysis time_step
#' @param max_formants Numeric. Max number of formants (default: 5)
#' @param max_frequency Numeric. Max frequency in Hz (default: 5500)
#'
#' @return List of Formant objects
#'
#' @examples
#' audio_dir <- tempfile("audio_")
#' dir.create(audio_dir)
#' tone <- Sound$create_tone(frequency = 220, duration = 0.3, sampling_rate =
#'  16000)
#' tone$save(file.path(audio_dir, "tone1.wav"))
#' files <- list.files(audio_dir, pattern = "\\.wav$", full.names = TRUE)
#'
#' # n_cores = 1 keeps this a single-process example (CRAN-safe)
#' formants <- extract_formant_parallel(files, n_cores = 1)
#'
#' @export
extract_formant_parallel <- function(files, n_cores = NULL,
                                      time_step = 0.005,
                                      max_formants = 5,
                                      max_frequency = 5500) {
  analyze_files_parallel(files, function(sound) {
    sound$to_formant(time_step = time_step,
                     max_formants = max_formants,
                     max_frequency = max_frequency)
  }, n_cores = n_cores)
}


#' Parallel Intensity Extraction
#'
#' @description
#' Extract intensity from multiple files in parallel.
#'
#' @inheritParams pladdrr_shared_params files
#' @inheritParams pladdrr_shared_params n_cores
#' @inheritParams pladdrr_shared_analysis minimum_pitch
#' @param time_step Numeric. Time step (default: 0, auto)
#'
#' @return List of Intensity objects
#'
#' @examples
#' audio_dir <- tempfile("audio_")
#' dir.create(audio_dir)
#' tone <- Sound$create_tone(frequency = 220, duration = 0.3, sampling_rate =
#'  16000)
#' tone$save(file.path(audio_dir, "tone1.wav"))
#' files <- list.files(audio_dir, pattern = "\\.wav$", full.names = TRUE)
#'
#' # n_cores = 1 keeps this a single-process example (CRAN-safe)
#' intensities <- extract_intensity_parallel(files, n_cores = 1)
#'
#' @export
extract_intensity_parallel <- function(files, n_cores = NULL,
                                        minimum_pitch = 100,
                                        time_step = 0) {
  analyze_files_parallel(files, function(sound) {
    sound$to_intensity(minimum_pitch = minimum_pitch,
                       time_step = time_step)
  }, n_cores = n_cores)
}


#' Benchmark Parallel vs Sequential Processing
#'
#' @description
#' Compare performance of parallel vs sequential processing.
#' Useful for determining optimal core count for your workload.
#'
#' @param files Character vector of files (use subset for quick test)
#' @param analysis_func Function to benchmark
#' @param core_counts Integer vector. Core counts to test (default: c(1, 2, 4))
#'
#' @return A data.frame with timing results
#'
#' @examples
#' \donttest{
#' audio_dir <- tempfile("audio_")
#' dir.create(audio_dir)
#' tone <- Sound$create_tone(frequency = 150, duration = 0.3, sampling_rate =
#'  16000)
#' tone$save(file.path(audio_dir, "tone1.wav"))
#' files <- list.files(audio_dir, pattern = "\\.wav$", full.names = TRUE)
#'
#' # CRAN examples should use at most 2 cores
#' results <- benchmark_parallel(
#'   files,
#'   function(s) s$to_pitch()$get_mean(0, 0, "hertz"),
#'   core_counts = c(1, 2)
#' )
#' print(results)
#' }
#'
#' @export
benchmark_parallel <- function(files, analysis_func,
                                core_counts = c(1, 2, 4)) {
  if (!requireNamespace("parallel", quietly = TRUE)) {
    stop("benchmark_parallel(): parallel package required")
  }
  
  results <- data.frame(
    cores = integer(),
    time_sec = numeric(),
    speedup = numeric(),
    stringsAsFactors = FALSE
  )
  
  baseline_time <- NULL
  
  for (n_cores in core_counts) {
    message(sprintf("Testing with %d core(s)...", n_cores))
    
    start_time <- Sys.time()
    analyze_files_parallel(files, analysis_func, n_cores = n_cores)
    elapsed <- as.numeric(difftime(Sys.time(), start_time, units = "secs"))
    
    if (is.null(baseline_time)) baseline_time <- elapsed
    speedup <- baseline_time / elapsed
    
    results <- rbind(results, data.frame(
      cores = n_cores,
      time_sec = elapsed,
      speedup = speedup
    ))
  }
  
  results
}


# Serialize a Sound to worker-safe data (raw samples + metadata).
#' Reduce a Sound to what a worker needs to rebuild it: sample matrix, sampling rate, start time.
#' @noRd
.sound_to_worker_data <- function(s) {
  # as_matrix() is one allocation, already channels x samples.
  list(values = s$as_matrix(), sr = s$get_sampling_frequency(),
    start = s$get_start_time())
}

# Rebuild a Sound from worker data on a PSOCK worker and analyse it.
#' Parallel-worker body: cap the worker's threads, rebuild the Sound from `d`, run `analysis_func`.
#' @noRd
.analyze_one_sound_data <- function(d, tpw, analysis_func, ...) {
  pladdrr_threads(tpw)
  analysis_func(sound_from_values(d$values, d$sr, d$start), ...)
}

# Build a PSOCK worker cluster with pladdrr attached and vars exported.
#' Start a PSOCK cluster whose workers share this session's library paths and
#' have pladdrr attached, then export `export_vars` from the caller's frame.
#' The cluster is stopped again if setup fails.
#' @noRd
.make_worker_cluster <- function(n_cores, export_vars) {
  cl <- parallel::makeCluster(n_cores)
  ok <- FALSE
  on.exit(if (!ok) try(parallel::stopCluster(cl), silent = TRUE), add = TRUE)
  parallel::clusterCall(cl, function(lp) .libPaths(lp), .libPaths())
  parallel::clusterEvalQ(cl, {
    loadNamespace("pladdrr")
    attachNamespace("pladdrr")
  })
  parallel::clusterExport(cl, export_vars, envir = parent.frame())
  ok <- TRUE
  cl
}
