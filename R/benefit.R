# Main entry point: full old-age benefit calculation.

#' Calculate a Social Security old-age (retirement) benefit
#'
#' Pure-R port of the wage-indexed (post-1977 law) old-age calculation in
#' SSA's ANYPIA Detailed Calculator (2025 Trustees Report vintage).
#'
#' @param dob Date of birth (Date or "YYYY-MM-DD").
#' @param earnings Named numeric vector of annual OASDI-covered earnings;
#'   names are calendar years, e.g. \code{c(`1980` = 12000, ...)}. Amounts
#'   above the taxable maximum are capped automatically.
#' @param claim Entitlement date as "YYYY-MM" (default: the month FRA is
#'   attained). Earliest valid claim is the month age 62 is attained
#'   throughout (not enforced strictly; month-of-62 rules for the first
#'   month are the user's responsibility).
#' @param benefit_date "YYYY-MM" date for which the benefit amount is wanted
#'   (default: entitlement date). For delayed claims, credits earned in the
#'   entitlement year only take effect the following January, so pass e.g.
#'   the next January to see the full DRC amount.
#' @param alt Trustees Report 2025 assumption alternative for projections
#'   (1, 2 = intermediate, 3, 4 = no future increases).
#' @param wep "auto" (default) applies the Windfall Elimination Provision
#'   exactly as SSA's engine does: only when a noncovered pension is present
#'   AND the benefit date is before January 2024, when the Social Security
#'   Fairness Act (P.L. 118-273) repealed WEP. TRUE forces WEP regardless of
#'   date (counterfactual analysis); FALSE disables it.
#' @param pension Monthly noncovered pension.
#' @param params Optional custom parameter set from \code{ssa_params()}
#'   (e.g. with \code{awi_override}/\code{cola_override} from a different
#'   Trustees Report vintage). When supplied, \code{alt} is ignored.
#' @param reform Optional reform scenario from \code{ss_reform()}.
#'
#' @return An object of class \code{ss_benefit}: list with aime, pia at
#'   eligibility, pia and mfb at benefit date, monthly benefit, reduction or
#'   credit months and factor, FRA, bend points, computation years, QCs.
#'
#' @examples
#' # steady earner born 1952, claims at FRA (66) in June 2018
#' earnings <- setNames(rep(10000, 44), 1974:2017)
#' b <- ss_benefit("1952-06-15", earnings, claim = "2018-06")
#' b$pia      # 1163.60, matches SSA's Detailed Calculator exactly
#' b$benefit
#'
#' # early claim at 62 with a reform scenario
#' ss_benefit("1960-04-20", setNames(rep(50000, 40), 1982:2021),
#'            claim = "2022-05",
#'            reform = ss_reform(cola_offset = -0.3))$benefit
#' @export
ss_benefit <- function(dob, earnings, claim = NULL, benefit_date = NULL,
                       alt = 2, wep = "auto", pension = 0, params = NULL,
                       reform = NULL) {
  dob <- as.Date(dob)
  yrs <- as.integer(names(earnings))
  if (any(is.na(yrs))) stop("earnings must be a named vector with year names")
  earnings <- earnings[order(yrs)]

  if (is.null(params)) params <- ssa_params(alt = alt)
  ey  <- elig_year(dob)
  if (ey < 1979) stop("eligibility before 1979 (old-start/PIA-table methods) not supported")

  # ---- reform scenario ----
  if (!is.null(reform) && !inherits(reform, "ss_reform"))
    stop("reform must be created with ss_reform()")
  rf_on <- !is.null(reform) && ey >= reform$elig_from
  if (!is.null(reform)) params <- .apply_reform_params(params, reform)

  fra <- full_ret_age(dob)
  if (rf_on && reform$fra_add_months > 0) {
    tot <- 12L * fra$years + fra$months + reform$fra_add_months
    idx <- .moidx(fra$attain_month, fra$attain_year) + reform$fra_add_months
    fra <- list(years = tot %/% 12L, months = tot %% 12L,
                attain_month = (idx %% 12L) + 1L,
                attain_year = idx %/% 12L)
  }

  parse_my <- function(s) {
    p <- as.integer(strsplit(s, "-")[[1]])
    list(month = p[2], year = p[1])
  }
  ent <- if (is.null(claim)) list(month = fra$attain_month, year = fra$attain_year)
         else parse_my(claim)
  ben <- if (is.null(benefit_date)) ent else parse_my(benefit_date)
  if (.moidx(ben$month, ben$year) < .moidx(ent$month, ent$year))
    stop("benefit_date cannot precede claim date")

  # earnings are used only through the year before the benefit date
  # (PiaData::earnYearCal, piadata.cpp:998-1004)
  keep <- as.integer(names(earnings)) <= ben$year - 1L
  earnings <- earnings[keep]
  yrs <- as.integer(names(earnings))
  if (!length(earnings)) stop("no earnings before the benefit year")

  # ---- AIME ----
  n <- comp_years(dob, ey)
  if (rf_on) n <- max(n + reform$comp_years_add, 2L)
  idx <- index_earnings(earnings, ey, params)
  am  <- aime_calc(idx, n)

  # ---- WEP applicability (PiaMethod::wep_app, PiaMethod.cpp:493-504):
  # eligibility after 1985, pension > 0, and benefit date before the
  # Social Security Fairness Act repeal (January 2024, amend118_273) ----
  capped <- pmin(earnings, params$base[as.character(yrs)])
  wep_on <- if (identical(wep, "auto")) {
    pension > 0 && ey > 1985 &&
      (ben$year < 2024)
  } else isTRUE(wep)

  # ---- PIA at eligibility (with optional WEP and reform formula) ----
  yoc <- if (wep_on) wep_yoc(capped, params) else 30
  pe  <- pia_at_eligibility(am$aime, ey, params, wep = wep_on,
                            pension = pension, yoc = yoc, ben_year = ben$year,
                            bend_points = if (rf_on && !is.null(reform$bend_fn))
                              reform$bend_fn(ey, params) else NULL,
                            percentages = if (rf_on) reform$percentages else NULL)
  pia_elig <- pe$pia_elig

  # ---- MFB at eligibility (uses non-WEP support PIA per SSA practice for
  #      the wage-indexed method: MFB is based on the WEP-adjusted PIA) ----
  mfb_elig <- mfb_at_eligibility(pia_elig, ey, params)

  # ---- COLAs to benefit date ----
  pia_ben <- apply_colas(pia_elig, ey, ben$month, ben$year, params)
  mfb_ben <- apply_colas(mfb_elig, ey, ben$month, ben$year, params)

  # ---- special minimum comparison (SpecMin.cpp); highest PIA governs ----
  method <- "wage-indexed"
  pia_wageind <- pia_ben
  sm_yoc <- specmin_yoc(capped, params)
  sm <- specmin_pia(sm_yoc, ben$month, ben$year, params)
  if (sm$pia > pia_ben) {
    pia_ben <- sm$pia
    mfb_ben <- sm$mfb
    method <- "special minimum"
  }

  # ---- reduction or credit ----
  fra_idx <- .moidx(fra$attain_month, fra$attain_year)
  ent_idx <- .moidx(ent$month, ent$year)
  months <- 0L; factor <- 1; kind <- "none"
  if (ent_idx < fra_idx) {
    months <- fra_idx - ent_idx
    factor <- .ar_factor(months)
    kind <- "reduction"
  } else if (ent_idx > fra_idx) {
    months <- .drc_months(dob, ent$month, ent$year, ben$month, ben$year, fra)
    factor <- 1 + months * .drc_rate(ey)
    kind <- "credit"
  }

  # ---- monthly benefit: factor, dime-round, dollar-truncate ----
  # rounding year is the benefit year, less 1 if before that year's COLA
  # month (PiaCal::piaCal2)
  i1 <- if (ben$month < .month_beninc(ben$year)) ben$year - 1L else ben$year
  # DRCs cannot be applied to a special minimum PIA; the benefit is the
  # higher of the un-credited special minimum and DRC x the "support"
  # (next-highest, wage-indexed) PIA (PiaCal::setSupportPia / piaCal2)
  if (kind == "credit" && method == "special minimum") {
    unrounded <- max(pia_ben, round_dime(factor * pia_wageind, i1))
  } else {
    unrounded <- round_dime(factor * pia_ben, i1)
  }
  benefit <- .round_dollar(unrounded, ben$month, ben$year)

  # ---- insured status (post-1977 QC rule; approximation pre-1978) ----
  qcs <- .quarters_of_coverage(earnings, params)

  structure(list(
    dob = dob, elig_year = ey, fra = fra,
    claim = ent, benefit_date = ben,
    n_comp_years = n, indexed_earnings = idx, aime = am$aime,
    bend_points_pia = pe$bend_points, percentages = pe$percentages,
    pia_elig = pia_elig, pia = pia_ben,
    mfb_elig = mfb_elig, mfb = mfb_ben,
    adjustment = list(kind = kind, months = months, factor = factor),
    benefit = benefit, method = method,
    qcs = qcs, fully_insured = qcs >= 40,
    wep = wep_on, alt = alt
  ), class = "ss_benefit")
}

#' @noRd
.quarters_of_coverage <- function(earnings, params) {
  yrs <- as.integer(names(earnings))
  total <- 0L
  for (i in seq_along(yrs)) {
    y <- yrs[i]
    qc_amt <- if (y >= 1978) params$qcamt[[as.character(y)]] else 50
    total <- total + min(4L, as.integer(earnings[i] %/% qc_amt))
  }
  total
}

#' Print method for ss_benefit results
#' @param x An \code{ss_benefit} object.
#' @param ... Unused.
#' @return \code{x}, invisibly.
#' @export
print.ss_benefit <- function(x, ...) {
  f <- x$fra
  cat("Social Security old-age benefit (anypiaR)\n")
  cat(sprintf("  Born %s | eligibility year %d | FRA %d yr %d mo (%02d/%d)\n",
              format(x$dob), x$elig_year, f$years, f$months,
              f$attain_month, f$attain_year))
  cat(sprintf("  Claim %02d/%d | benefit date %02d/%d\n",
              x$claim$month, x$claim$year,
              x$benefit_date$month, x$benefit_date$year))
  cat(sprintf("  Computation years: %d | AIME: $%s\n",
              x$n_comp_years, format(x$aime, big.mark = ",")))
  cat(sprintf("  PIA bend points: $%s / $%s\n",
              format(x$bend_points_pia[1], big.mark = ","),
              format(x$bend_points_pia[2], big.mark = ",")))
  cat(sprintf("  PIA at eligibility: $%.2f | PIA at benefit date: $%.2f\n",
              x$pia_elig, x$pia))
  cat(sprintf("  MFB at benefit date: $%.2f\n", x$mfb))
  if (x$adjustment$kind != "none")
    cat(sprintf("  %s: %d months (factor %.4f)\n",
                if (x$adjustment$kind == "reduction") "Early-claim reduction"
                else "Delayed retirement credit",
                x$adjustment$months, x$adjustment$factor))
  if (!x$fully_insured)
    cat(sprintf("  WARNING: only %d QCs -- not fully insured (40 needed)\n", x$qcs))
  cat(sprintf("  Monthly benefit: $%.0f\n", x$benefit))
  invisible(x)
}
