# Package initialization
# Module loading utilities for Rcpp Modules

# Cache for loaded modules
.module_cache <- new.env(parent = emptyenv())

#' Boot an Rcpp Module through its registered symbol object
#'
#' The DLL sets R_forceSymbols(TRUE), so Rcpp::Module("name") cannot look up
#' the boot function by name.
#' @noRd
boot_module <- function(name) {
  boot <- get(paste0("_rcpp_module_boot_", name), envir = topenv())
  # do.call: R CMD check cannot resolve a symbol held in a local variable
  Rcpp::Module(do.call(.Call, list(boot)), PACKAGE = "pladdrr")
}

#' Get a loaded Rcpp Module by name
#' @param name Module name (e.g., "pitch_module")
#' @return The loaded Rcpp Module
#' @keywords internal
#' @noRd
get_module <- function(name) {
  if (!exists(name, envir = .module_cache)) {
    .module_cache[[name]] <- tryCatch(
      boot_module(name),
      error = function(e) {
        # nocov start
        stop("pladdrr: failed to load Rcpp module '", name, "' - ",
             conditionMessage(e), call. = FALSE)
        # nocov end
      }
    )
  }
  .module_cache[[name]]
}

# Preload all modules on package load
#' Package load hook: initialise the Praat library (fatal on failure), then sync the SIMD
#' switch from `options(pladdrr.use_simd)`. Modules are loaded lazily on first use.
#' @noRd
.onLoad <- function(libname, pkgname) {
  # Initialize Praat library (CRITICAL: must come first)
  # This initializes memory allocator, encoding, and class registry
  # nocov start
  tryCatch(
    praat_initialize(),
    error = function(e) stop("Failed to initialize Praat library: ", e$message)
  )
  # nocov end
  
  # Sync global SIMD toggle from R option (default: TRUE)
  simd_opt <- getOption("pladdrr.use_simd", TRUE)
  tryCatch(
    set_global_simd_enabled(isTRUE(simd_opt)),
    error = function(e) {
      # nocov start
      warning("pladdrr: SIMD initialization failed: ", conditionMessage(e),
              "; falling back to scalar code", call. = FALSE)
      # nocov end
    }
  )
  
  # Modules load lazily on first use via get_module() (which caches them).
  # No eager preload: it slowed every library(pladdrr) — including each PSOCK
  # batch worker that runs library(pladdrr) — by loading all ~38 modules
  # whether or not they were needed.
}
