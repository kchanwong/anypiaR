# Special minimum PIA (SpecMin.cpp, piaparms.cpp::projectSpecMin).
# Binds only for long-career, low-earning workers.

#' Years of coverage for the special minimum
#'
#' Years with earnings above the special-minimum threshold: 25\% of the
#' old-law base through 1990, 15\% from 1991 (piaparms.cpp::initdata,
#' specMinPerc = \{0.25, 0.15\}); comparison uses a -0.009 tolerance
#' (PiaMethod::specMinYearsCal).
#' @param earnings Named numeric vector of covered earnings (names = years).
#' @param params Parameter set from \code{ssa_params()}.
#' @return Integer count of years of coverage.
#' @export
specmin_yoc <- function(earnings, params) {
  yrs <- as.integer(names(earnings))
  pct <- ifelse(yrs <= 1990, 0.25, 0.15)
  thresh <- pct * params$base77[as.character(yrs)]
  sum(earnings > thresh - 0.009, na.rm = TRUE)
}

#' Special minimum PIA and MFB at a benefit date
#'
#' Starts from $11.50 per year of coverage in excess of 10 (max 20 usable
#' years) as of January 1979, then chains all COLAs with statutory rounding,
#' including the 1999 +0.1\% correction for benefit dates July 2001 or later.
#' The MFB starts at the dime-rounded 150\% of the PIA and is COLA-chained
#' with a 150\%-of-PIA floor each year (PiaParams::applyColaMfb).
#'
#' @param yoc Years of coverage (from \code{specmin_yoc}).
#' @param ben_month,ben_year Benefit date.
#' @param params From \code{ssa_params()}.
#' @return list(pia, mfb) at the benefit date (0 if 10 or fewer YOC).
#' @export
specmin_pia <- function(yoc, ben_month, ben_year, params) {
  excess <- min(max(yoc - 10L, 0L), 20L)
  if (excess == 0L) return(list(pia = 0, mfb = 0))
  pia <- 11.50 * excess
  mfb <- round_dime(1.5 * pia, 1979)
  year3 <- if (ben_month < .month_beninc(ben_year)) ben_year - 1 else ben_year
  if (year3 >= 1979) {
    for (yr in 1979:year3) {
      cola99 <- yr == 1999 &&
        (ben_year > 2001 || (ben_year == 2001 && ben_month >= 7))
      pct <- params$cola[[as.character(yr)]]
      if (cola99) pct <- pct + 0.1
      pia <- .apply_cola_once(pia, pct, yr)
      mfb <- max(.apply_cola_once(mfb, pct, yr), round_dime(1.5 * pia, yr))
    }
  }
  list(pia = pia, mfb = mfb)
}
