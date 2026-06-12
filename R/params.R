# Parameter series: historical data extracted from SSA's oactobjs source
# (awbidtnf.cpp, 2025 Trustees Report vintage) plus projections under a
# chosen TR-2025 assumption alternative.

.anypiaR_env <- new.env(parent = emptyenv())

#' Read a CSV shipped in inst/extdata
#' @noRd
.read_extdata <- function(name) {
  path <- system.file("extdata", name, package = "anypiaR")
  if (path == "") {
    # allow running from a source checkout via source()
    path <- file.path(.anypiaR_env$srcdir %||% "inst/extdata", name)
  }
  utils::read.csv(path, stringsAsFactors = FALSE)
}

`%||%` <- function(a, b) if (is.null(a)) b else a

#' Build the full parameter set for benefit calculations
#'
#' Assembles historical series (1937-2026) and projects AWI, COLAs, taxable
#' maxima, and QC amounts forward under a 2025 Trustees Report alternative,
#' replicating SSA's projection formulas exactly (wbgenrl.cpp, qcamt.cpp).
#'
#' @param alt Trustees Report 2025 alternative: 1 (low-cost / Alt I),
#'   2 (intermediate / Alt II, default), 3 (high-cost / Alt III),
#'   4 (no future increases). Used only for years not covered by overrides.
#' @param last_year Last year to project parameters to (default 2100).
#' @param awi_override Optional named numeric vector (names = years) of
#'   average-wage-index dollar levels from another Trustees Report vintage
#'   (e.g. TR 2026). Replaces/extends the built-in TR-2025 series for those
#'   years; years beyond the override are projected from the \code{alt}
#'   assumption growth rates chained off the last overridden value. Flows
#'   through to wage indexing, bend points, and taxable-max/QC projections.
#' @param cola_override Optional named numeric vector (names = years) of
#'   benefit-increase percentages (e.g. 2.4 for 2.4\%), same semantics.
#' @return A list with named numeric vectors indexed by year (as names):
#'   \code{awi}, \code{cola}, \code{base} (OASDI taxable maximum),
#'   \code{base77} (old-law base), \code{qcamt}, plus scalars
#'   \code{last_hist_awi}, \code{last_hist_cola}, \code{last_hist_base}.
#' @export
ssa_params <- function(alt = 2, last_year = 2100,
                       awi_override = NULL, cola_override = NULL) {
  stopifnot(alt %in% 1:4)
  use_cache <- is.null(awi_override) && is.null(cola_override)
  key <- paste0("params_", alt, "_", last_year)
  if (use_cache && !is.null(.anypiaR_env[[key]])) return(.anypiaR_env[[key]])

  awi_df  <- .read_extdata("awi.csv")           # 1937-2024
  cola_df <- .read_extdata("cola.csv")          # 1951-2025
  base_df <- .read_extdata("wage_base.csv")     # 1937-2026
  b77_df  <- .read_extdata("old_law_base.csv")  # 1937-2026
  qc_df   <- .read_extdata("qc_amount.csv")     # 1937-2026
  tr      <- .read_extdata("tr2025_assumptions.csv")

  yvec <- function(df, valcol, ycol = "year") {
    v <- df[[valcol]]; names(v) <- df[[ycol]]; v
  }
  awi    <- yvec(awi_df, names(awi_df)[2])
  cola   <- yvec(cola_df, names(cola_df)[2])
  base   <- yvec(base_df, "base_oasdi")
  base77 <- yvec(b77_df, names(b77_df)[2])
  qcamt  <- yvec(qc_df, names(qc_df)[2])

  last_hist_awi  <- max(as.integer(names(awi)))    # 2024
  last_hist_cola <- max(as.integer(names(cola)))   # 2025
  last_hist_base <- max(as.integer(names(base)))   # 2026

  tr <- tr[tr$alternative == alt, ]
  tr_aw  <- tr[tr$series == "aw", ]
  tr_cpi <- tr[tr$series == "cpi", ]
  aw_ult  <- tr_aw$value[tr_aw$year == "ULTIMATE"]
  cpi_ult <- tr_cpi$value[tr_cpi$year == "ULTIMATE"]
  aw_proj  <- yvec(tr_aw[tr_aw$year != "ULTIMATE", ], "value")   # 2025-2040
  cpi_proj <- yvec(tr_cpi[tr_cpi$year != "ULTIMATE", ], "value") # 2026-2040

  aw_inc <- function(y) {
    y <- as.character(y)
    if (y %in% names(aw_proj)) aw_proj[[y]] else aw_ult
  }
  cpi_inc <- function(y) {
    y <- as.character(y)
    if (y %in% names(cpi_proj)) cpi_proj[[y]] else cpi_ult
  }

  # ---- apply overrides (replace existing years and/or extend) ----
  merge_override <- function(series, ov, label) {
    if (is.null(ov)) return(series)
    if (is.null(names(ov)) || any(is.na(as.integer(names(ov)))))
      stop(label, "_override must be a named vector with year names")
    ov <- ov[order(as.integer(names(ov)))]
    yrs <- as.integer(names(ov))
    # no gaps allowed between the existing series and the override
    if (min(yrs) > max(as.integer(names(series))) + 1)
      stop(label, "_override leaves a gap: starts at ", min(yrs),
           " but built-in series ends at ", max(as.integer(names(series))))
    if (any(diff(yrs) != 1))
      stop(label, "_override years must be consecutive")
    series[names(ov)] <- ov
    series
  }
  awi  <- merge_override(awi,  awi_override,  "awi")
  cola <- merge_override(cola, cola_override, "cola")

  # ---- project AWI: AWI(y) = AWI(y-1) * (1 + aw%/100) ----
  last_awi <- max(as.integer(names(awi)))
  if (last_awi < last_year) for (y in (last_awi + 1):last_year) {
    awi[as.character(y)] <- awi[[as.character(y - 1)]] * (1 + aw_inc(y) / 100)
  }

  # ---- project COLAs ----
  last_cola <- max(as.integer(names(cola)))
  if (last_cola < last_year) for (y in (last_cola + 1):last_year) {
    cola[as.character(y)] <- cpi_inc(y)
  }

  # ---- project taxable maxima (wbgenrl.cpp::project, post-1995 branch) ----
  # base(y) = 300 * floor(K * AWI(y-2)/AWI(1992) / 300 + 0.5), never decreasing,
  # frozen if there was no COLA in y-1.  K = 60600 (OASDI), 45000 (old-law).
  project_base <- function(b, K) {
    for (y in (last_hist_base + 1):last_year) {
      yc <- as.character(y); yp <- as.character(y - 1)
      if (cola[[as.character(y - 1)]] < 0.1) {
        b[yc] <- b[[yp]]
      } else {
        un <- K * awi[[as.character(y - 2)]] / awi[["1992"]]
        b[yc] <- max(300 * floor(un / 300 + 0.5), b[[yp]])
      }
    }
    b
  }
  base   <- project_base(base, 60600)
  base77 <- project_base(base77, 45000)

  # ---- project QC amounts (qcamt.cpp::project) ----
  # qc(y) = max(qc(y-1), 10 * trunc((AWI(y-2)/AWI(1976) * 250 + 4.99) / 10))
  last_qc <- max(as.integer(names(qcamt)))
  for (y in (last_qc + 1):last_year) {
    un <- awi[[as.character(y - 2)]] / awi[["1976"]] * 250
    qcamt[as.character(y)] <- max(qcamt[[as.character(y - 1)]],
                                  10 * floor((un + 4.99) / 10))
  }

  out <- list(awi = awi, cola = cola, base = base, base77 = base77,
              qcamt = qcamt, alt = alt,
              last_hist_awi = last_hist_awi, last_hist_cola = last_hist_cola,
              last_hist_base = last_hist_base)
  if (use_cache) .anypiaR_env[[key]] <- out
  out
}

#' Month in which the benefit increase (COLA) is effective
#' (piaparms.cpp:254-267): June for 1974-1982, December for 1983+.
#' @noRd
.month_beninc <- function(year) {
  if (year >= 1983) return(12L)
  if (year >= 1974) return(6L)
  # pre-1974 ad hoc months (only relevant for very old benefit dates)
  m <- c(`1952` = 9L, `1954` = 9L, `1956` = 11L, `1959` = 1L, `1961` = 8L,
         `1965` = 1L, `1968` = 2L, `1970` = 1L, `1971` = 1L, `1972` = 9L)
  if (as.character(year) %in% names(m)) return(m[[as.character(year)]])
  13L  # no increase that year
}
