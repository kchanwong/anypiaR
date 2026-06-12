# Disabled-worker (DIB) benefit calculation.
# Ported from piacal.cpp (eligYearCal2, nCal 1-for-5 rule), PiaMethod.cpp
# (dimaxElig, diMax), piadata.cpp (freeze years).

#' Calculate a Social Security disabled-worker (DIB) benefit
#'
#' Standard disability benefit under the post-1977 wage-indexed method:
#' onset-year eligibility, 1-for-5 dropout, disability-freeze exclusion of
#' post-onset earnings, and the 1980-amendments DI family maximum
#' (85\%-of-AIME / 150\%-of-PIA rule).
#'
#' @param dob Worker's date of birth (Date or "YYYY-MM-DD").
#' @param earnings Named numeric vector of annual covered earnings
#'   (names = years). Earnings in years wholly within the disability freeze
#'   (after the onset year) are excluded automatically.
#' @param onset Disability onset date ("YYYY-MM-DD").
#' @param claim Entitlement date "YYYY-MM". Default: six months after onset
#'   (five-month waiting period).
#' @param benefit_date "YYYY-MM" date for the benefit amount (default claim).
#' @param alt Trustees Report assumption alternative for projections.
#' @param params Optional custom \code{ssa_params()} object.
#' @return Object of class \code{ss_disability}: aime, pia at eligibility and
#'   at benefit date, DI-capped mfb, monthly benefit, computation years,
#'   eligibility year, MFB cap type.
#'
#' @examples
#' earn <- setNames(rep(40000, 20), 2000:2019)
#' ss_disability("1970-03-15", earn, onset = "2020-02-10")
#' @export
ss_disability <- function(dob, earnings, onset, claim = NULL,
                          benefit_date = NULL, alt = 2, params = NULL) {
  dob <- as.Date(dob); onset <- as.Date(onset)
  if (is.null(params)) params <- ssa_params(alt = alt)
  yrs <- as.integer(names(earnings))
  if (any(is.na(yrs))) stop("earnings must be a named vector with year names")

  parse_my <- function(s) { p <- as.integer(strsplit(s, "-")[[1]])
                            list(month = p[2], year = p[1]) }
  onset_y <- as.integer(format(onset, "%Y"))
  onset_m <- as.integer(format(onset, "%m"))
  if (is.null(claim)) {
    ci <- .moidx(onset_m, onset_y) + 6L
    ent <- list(month = (ci %% 12L) + 1L - 1L + 1L, year = ci %/% 12L)
    ent$month <- (ci %% 12L) + 1L
  } else ent <- parse_my(claim)
  ben <- if (is.null(benefit_date)) ent else parse_my(benefit_date)

  # ---- eligibility year: onset year, capped at age-62 year
  #      (PiaCal::eligYearCal2, piacal.cpp:2198-2226) ----
  ey62 <- elig_year(dob)
  ey <- min(ey62, onset_y)
  if (ey < 1979) stop("eligibility before 1979 not supported")

  # ---- earnings: through benefit year - 1; freeze years (years after the
  #      onset year, or from onset year if onset is Jan 1) excluded
  #      (piadata.cpp:941-1003, WageIndGeneral freeze handling) ----
  freeze1 <- if (onset_m == 1L && as.integer(format(onset, "%d")) == 1L)
    onset_y else onset_y + 1L
  keep <- yrs <= ben$year - 1L
  earnings <- earnings[keep]; yrs <- yrs[keep]

  # ---- computation years: elapsed minus 1-for-5 dropout (nCal,
  #      piacal.cpp:1102-1123; ent >= July 1980) ----
  d <- .dob_adj(dob)
  elap1 <- max(as.integer(format(d, "%Y")) + 21L, 1950L)
  elap2 <- ey - 1L
  elapsed <- elap2 - elap1
  ndrop <- if (ent$year > 1980 || (ent$year == 1980 && ent$month >= 7))
    min(elapsed %/% 5L, 5L) else min(elapsed %/% 5L, 5L)  # all modern cases
  n <- max(elapsed - ndrop, 2L)

  # ---- DI family maximum (PiaMethod::dimaxElig, PiaMethod.cpp:441-464):
  #      min(85% AIME, 150% PIA), floored at 100% PIA, dime-rounded ----
  di_mfb <- function(aime, pia, yr) {
    p85  <- round_dime(0.85 * aime, yr)
    p150 <- round_dime(1.50 * pia, yr)
    if (p85 > p150) list(mfb = p150, cap = "150% PIA")
    else if (p85 < pia) list(mfb = pia, cap = "100% PIA floor")
    else list(mfb = p85, cap = "85% AIME")
  }

  # ---- FREEZE variant (standard DIB: post-onset earnings excluded) ----
  earn_f <- earnings; earn_f[yrs >= freeze1] <- 0
  am_f  <- aime_calc(index_earnings(earn_f, ey, params), n)
  pia_f_elig <- pia_at_eligibility(am_f$aime, ey, params)$pia_elig
  mf <- di_mfb(am_f$aime, pia_f_elig, ey - 1)
  pia_f <- apply_colas(pia_f_elig, ey, ben$month, ben$year, params)
  mfb_f <- apply_colas(mf$mfb, ey, ben$month, ben$year, params)

  # ---- NON-FREEZE variant (WageIndNonFreeze.cpp; eligYearCal3): elig year
  #      = waiting-period year (capped at age-62 year), no freeze exclusion,
  #      its own elapsed/dropout ----
  wait_i <- .moidx(ent$month, ent$year) - 5L
  ey_nf <- min(ey62, wait_i %/% 12L)
  elaps_nf <- max((ey_nf - 1L) - elap1, 2L)
  n_nf <- max(elaps_nf - min(elaps_nf %/% 5L, 5L), 2L)
  am_nf  <- aime_calc(index_earnings(earnings, ey_nf, params), n_nf)
  pia_nf_elig <- pia_at_eligibility(am_nf$aime, ey_nf, params)$pia_elig
  mnf <- di_mfb(am_nf$aime, pia_nf_elig, ey_nf - 1)
  pia_nf <- apply_colas(pia_nf_elig, ey_nf, ben$month, ben$year, params)
  mfb_nf <- apply_colas(mnf$mfb, ey_nf, ben$month, ben$year, params)

  # ---- high PIA across methods; the MFB is the DI-capped MFB of the
  #      method with the higher PIA (PiaCal::setHighMfb, piacal.cpp:322-332),
  #      floored at PIA (PiaMethod::diMax) ----
  if (pia_nf > pia_f) {
    pia_ben <- pia_nf; pia_elig <- pia_nf_elig
    mfb_ben <- mfb_nf; cap <- mnf$cap
    am <- am_nf; method <- "wage-indexed non-freeze"; ey_used <- ey_nf
  } else {
    pia_ben <- pia_f; pia_elig <- pia_f_elig
    mfb_ben <- mfb_f; cap <- mf$cap
    am <- am_f; method <- "wage-indexed (freeze)"; ey_used <- ey
  }
  mfb_ben <- max(mfb_ben, pia_ben)
  pe <- pia_at_eligibility(am$aime, ey_used, params)

  # ---- benefit: PIA, no reduction (no prior reduced OAB modeled);
  #      dollar truncation ----
  i1 <- if (ben$month < .month_beninc(ben$year)) ben$year - 1L else ben$year
  benefit <- .round_dollar(round_dime(1.0 * pia_ben, i1), ben$month, ben$year)

  structure(list(
    dob = dob, onset = onset, elig_year = ey, claim = ent, benefit_date = ben,
    n_comp_years = n, aime = am$aime, bend_points_pia = pe$bend_points,
    pia_elig = pia_elig, pia = pia_ben, method = method,
    mfb = mfb_ben, mfb_cap_type = cap,
    benefit = benefit, alt = alt
  ), class = "ss_disability")
}

#' Print method for ss_disability results
#' @param x An \code{ss_disability} object.
#' @param ... Unused.
#' @return \code{x}, invisibly.
#' @export
print.ss_disability <- function(x, ...) {
  cat("Social Security disabled-worker benefit (anypiaR)\n")
  cat(sprintf("  Born %s | onset %s | eligibility year %d\n",
              format(x$dob), format(x$onset), x$elig_year))
  cat(sprintf("  Entitled %02d/%d | benefit date %02d/%d\n",
              x$claim$month, x$claim$year, x$benefit_date$month,
              x$benefit_date$year))
  cat(sprintf("  Computation years: %d | AIME: $%s\n",
              x$n_comp_years, format(x$aime, big.mark = ",")))
  cat(sprintf("  PIA at benefit date: $%.2f | DI MFB: $%.2f (%s)\n",
              x$pia, x$mfb, x$mfb_cap_type))
  cat(sprintf("  Monthly benefit: $%.0f\n", x$benefit))
  invisible(x)
}
