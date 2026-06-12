# Wage indexing, computation years, and AIME (WageIndGeneral.cpp, piacal.cpp).

#' Index an earnings record for a given eligibility year
#'
#' Earnings are first capped at the OASDI taxable maximum, then years up to
#' eligibility-minus-2 are indexed by AWI(EY-2)/AWI(y), rounded to the
#' nearest cent (WageIndGeneral.cpp:130-136). Later years stay nominal.
#'
#' @param earnings Named numeric vector of covered earnings; names are years.
#' @param ey Eligibility year.
#' @param params Result of \code{ssa_params()}.
#' @return Named vector of indexed (or nominal) capped earnings.
#' @export
index_earnings <- function(earnings, ey, params) {
  yrs <- as.integer(names(earnings))
  stopifnot(!any(is.na(yrs)))
  capped <- pmin(earnings, params$base[as.character(yrs)])
  idx_year <- ey - 2L
  awi_idx <- params$awi[[as.character(idx_year)]]
  out <- capped
  for (i in seq_along(yrs)) {
    y <- yrs[i]
    if (y <= idx_year) {
      f <- awi_idx / params$awi[[as.character(y)]]
      out[i] <- floor(capped[i] * f * 100 + 0.5) / 100
    }
  }
  out
}

#' Number of computation years N (piacal.cpp::nelapsedCal, nDropCal, nCal)
#'
#' elapsed = (EY - 1) - max(birth year + 21, 1950); dropout = min(elapsed/5, 5);
#' N = max(elapsed - dropout, 2).
#'
#' @param dob Date of birth.
#' @param ey Eligibility year.
#' @return Integer number of computation years.
#' @export
comp_years <- function(dob, ey) {
  d <- .dob_adj(dob)
  by <- as.integer(format(d, "%Y"))
  elap1 <- max(by + 21L, 1950L)
  elap2 <- ey - 1L
  elapsed <- elap2 - elap1
  dropout <- min(elapsed %/% 5L, 5L)
  max(elapsed - dropout, 2L)
}

#' AIME: floor of (sum of N highest indexed years) / (12 N)
#' (PiaMethod::orderEarnings, totalEarnCal)
#'
#' @param indexed Named vector from \code{index_earnings()}.
#' @param n Number of computation years.
#' @return list(aime, total, years_used)
#' @export
aime_calc <- function(indexed, n) {
  ord <- order(indexed, decreasing = TRUE)
  use <- ord[seq_len(min(n, length(indexed)))]
  total <- sum(indexed[use])
  list(aime = floor(total / (n * 12)), total = total,
       years_used = sort(as.integer(names(indexed)[use])))
}
