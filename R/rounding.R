# Statutory rounding rules, ported exactly from BenefitAmount.cpp.

#' Round a PIA/MFB to a dime per statutory rules (BenefitAmount::round)
#'
#' @param x Amount in dollars.
#' @param year Year of benefit increase, or year PRIOR to year of a
#'   wage-indexed formula (i.e. pass eligibility year - 1 when rounding the
#'   initial PIA).
#' @return Rounded amount.
#' @export
round_dime <- function(x, year) {
  if (year >= 1982) {
    # round DOWN to lower dime (the +0.0005 absorbs float error)
    return(floor(10 * x + 0.0005) / 10)
  }
  # rounding-up era: half-cent rule through 1972; for 1973-1981 round up
  # to dime unless already an (almost) exact multiple of $0.10
  q <- if (year >= 1973) 0.009 else 0.499
  x100 <- (x * 100) %% 10  # cents above a multiple of a dime
  if (x100 < q) x - x100 / 100 else x + 0.10 - x100 / 100
}

#' Apply one year's COLA and round (BenefitAmount::applyCola)
#' @noRd
.apply_cola_once <- function(x, pct, year) {
  round_dime(x * (1 + pct / 100), year)
}

#' Apply COLAs from eligibility year through the benefit date
#'
#' Year-by-year application with rounding after each step
#' (PiaMethod::applyColasElig). Includes the special 1999 COLA correction
#' (+0.1%) for benefit dates July 2001 or later (piaparms.cpp amend01).
#'
#' @param x Dime-rounded PIA or MFB at eligibility.
#' @param elig_year First year whose COLA may apply.
#' @param ben_month,ben_year Benefit date.
#' @param params Result of \code{ssa_params()}.
#' @return Amount at benefit date (dime-rounded, not yet dollar-truncated).
#' @export
apply_colas <- function(x, elig_year, ben_month, ben_year, params) {
  if (elig_year < 1979) stop("pre-1979 eligibility not supported (old-law methods)")
  # last year whose COLA applies: benefit year, unless benefit month is
  # before that year's increase month
  year3 <- if (ben_month < .month_beninc(ben_year)) ben_year - 1 else ben_year
  if (year3 < elig_year) return(x)
  for (yr in elig_year:year3) {
    cola99 <- yr == 1999 &&
      (ben_year > 2001 || (ben_year == 2001 && ben_month >= 7))
    pct <- params$cola[[as.character(yr)]]
    if (is.null(pct)) stop("no COLA available for year ", yr)
    if (cola99) pct <- pct + 0.1
    x <- .apply_cola_once(x, pct, yr)
  }
  x
}

#' Final benefit rounding (BenefitAmount::round1): truncate to whole dollar
#' for benefit dates June 1982 or later.
#' @noRd
.round_dollar <- function(x, ben_month, ben_year) {
  if (ben_year > 1982 || (ben_year == 1982 && ben_month >= 6)) floor(x) else x
}
