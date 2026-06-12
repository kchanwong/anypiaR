# Bend points, PIA formula, MFB formula, WEP (bendpia.cpp, bendmfb.cpp,
# percpia.cpp, percmfb.cpp, WageIndGeneral.cpp).

#' PIA formula bend points for an eligibility year
#'
#' BP(EY,i) = floor(BP(1979,i) * AWI(EY-2)/AWI(1977) + 0.5); 1979 base
#' bend points are $180 / $1,085 (bendpia.cpp).
#' @param ey Eligibility year (year worker attains 62).
#' @param params Parameter set from \code{ssa_params()}.
#' @return Numeric vector of the two PIA bend points (dollars).
#' @export
bend_points_pia <- function(ey, params) {
  f <- params$awi[[as.character(ey - 2)]] / params$awi[["1977"]]
  floor(c(180, 1085) * f + 0.5)
}

#' MFB formula bend points: 1979 base $230 / $332 / $433 (bendmfb.cpp)
#' @param ey Eligibility year.
#' @param params Parameter set from \code{ssa_params()}.
#' @return Numeric vector of the three MFB bend points (dollars).
#' @export
bend_points_mfb <- function(ey, params) {
  f <- params$awi[[as.character(ey - 2)]] / params$awi[["1977"]]
  floor(c(230, 332, 433) * f + 0.5)
}

#' Split an amount into bend-point segments
#' @noRd
.portions <- function(x, bp) {
  edges <- c(0, bp, Inf)
  vapply(seq_len(length(bp) + 1), function(i) {
    max(0, min(x, edges[i + 1]) - edges[i])
  }, numeric(1))
}

#' WEP-adjusted first PIA percentage (percpia.cpp::setWindfallPerc)
#'
#' @param ey Eligibility year (>= 1985 for WEP to apply).
#' @param ben_year Year of benefit (5\%/yr guarantee for 1989+, else 10\%).
#' @param yoc Years of coverage (>= 30 means no WEP).
#' @return First-segment percentage (0.90 if WEP not applicable).
#' @export
wep_first_pct <- function(ey, ben_year, yoc) {
  if (ey < 1985 || yoc >= 30) return(0.90)
  first <- if (ey >= 1990) 0.40 else 0.90 - 0.10 * (ey - 1985)
  ann <- if (ben_year >= 1989) 0.05 else 0.10
  max(first, 0.90 - ann * (30 - yoc))
}

#' Years of coverage for WEP: years with earnings >= 25% of the old-law base
#' (piaparms.cpp:620-624)
#' @param earnings Named numeric vector of covered earnings (names = years).
#' @param params Parameter set from \code{ssa_params()}.
#' @return Integer count of years of coverage.
#' @export
wep_yoc <- function(earnings, params) {
  yrs <- as.character(as.integer(names(earnings)))
  thresh <- 0.25 * params$base77[yrs]
  sum(earnings >= thresh, na.rm = TRUE)
}

#' PIA at eligibility from AIME (WageIndGeneral::aimepiaCal)
#'
#' Applies 90/32/15 percentages to AIME portions and rounds to a dime using
#' the year-(EY-1) rule. With WEP, the first percentage is replaced and the
#' half-of-pension guarantee applied (WageIndGeneral::windfallCal).
#'
#' @param aime AIME in whole dollars.
#' @param ey Eligibility year.
#' @param params From \code{ssa_params()}.
#' @param wep Apply the Windfall Elimination Provision? (Repealed for
#'   benefits payable after December 2023 by the Social Security Fairness
#'   Act of 2023, signed January 2025 -- SSA's engine still computes it, so
#'   it is kept here for historical/counterfactual analysis.)
#' @param pension Monthly noncovered pension (for the WEP guarantee).
#' @param yoc Years of coverage for WEP.
#' @param ben_year Benefit year (WEP guarantee percentage era).
#' @param bend_points Optional custom bend points (reform scenarios);
#'   default NULL uses current-law \code{bend_points_pia()}.
#' @param percentages Optional custom formula factors, length
#'   \code{length(bend_points) + 1}; default NULL uses 90/32/15.
#' @return list(pia_elig, bend_points, percentages)
#' @export
pia_at_eligibility <- function(aime, ey, params, wep = FALSE, pension = 0,
                               yoc = 30, ben_year = ey,
                               bend_points = NULL, percentages = NULL) {
  bp <- bend_points %||% bend_points_pia(ey, params)
  pct <- percentages %||% c(0.90, 0.32, 0.15)
  if (length(pct) != length(bp) + 1)
    stop("percentages must have length(bend_points) + 1 elements")
  parts <- .portions(aime, bp)
  pia <- round_dime(sum(pct * parts), ey - 1)
  if (wep && ey >= 1985 && yoc < 30) {
    p1 <- wep_first_pct(ey, ben_year, yoc)
    pct_w <- pct; pct_w[1] <- min(p1, pct[1])
    pia_w <- round_dime(sum(pct_w * parts), ey - 1)
    # half-pension guarantee: reduction cannot exceed half the pension
    half <- round_dime(0.5 * pension, ey - 1)
    pia_alt <- round_dime(pia - half, ey - 1)
    pia_new <- max(pia_w, pia_alt)
    if (pia_new < pia) {
      pia <- pia_new
      pct <- if (pia_w >= pia_alt) pct_w else pct
    }
  }
  list(pia_elig = pia, bend_points = bp, percentages = pct)
}

#' MFB at eligibility from the PIA at eligibility (PiaMethod::mfbCal)
#'
#' Percentages 150/272/134/175 applied to portions of the *PIA* (not AIME)
#' across the MFB bend points, rounded to a dime with the year-(EY-1) rule.
#' @param pia_elig Dime-rounded PIA at eligibility.
#' @param ey Eligibility year.
#' @param params Parameter set from \code{ssa_params()}.
#' @return Maximum family benefit at eligibility (dollars).
#' @export
mfb_at_eligibility <- function(pia_elig, ey, params) {
  bp <- bend_points_mfb(ey, params)
  parts <- .portions(pia_elig, bp)
  round_dime(sum(c(1.50, 2.72, 1.34, 1.75) * parts), ey - 1)
}
