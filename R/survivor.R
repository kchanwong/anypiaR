# Survivor benefit calculation: deceased worker's PIA, re-indexed widow(er)
# guarantee, secondary benefits, family-maximum proration, age reduction.
# Ported from piacal.cpp (eligYearCal1, nelapsed2Cal, piaCal3, applyMfb,
# ardriAuxCal), ReindWid.cpp, piaparms.cpp (monthsArWidCal, factorArWidCal,
# factorArDisWidCal, factorYngSurvCal).

#' Calculate Social Security survivor benefits
#'
#' Computes the deceased worker's PIA and MFB under survivor rules, then each
#' family member's benefit: full benefit by beneficiary type, family-maximum
#' proration, and age reduction, in SSA's statutory order.
#'
#' Supported beneficiary (BIC) types: \code{"D"} aged widow(er) (claim at
#' 60+), \code{"W"} disabled widow(er) (50-59, needs \code{onset}),
#' \code{"C"} child, \code{"E"} mother/father caring for a child.
#'
#' @param dob Deceased worker's date of birth.
#' @param earnings Named numeric vector of the worker's covered earnings;
#'   years through the year of death are used.
#' @param death Worker's date of death ("YYYY-MM-DD").
#' @param survivors Data frame with one row per family member, columns:
#'   \code{bic} ("D", "W", "C", or "E"), \code{dob} (beneficiary birth date),
#'   \code{claim} (entitlement "YYYY-MM"), optional \code{onset}
#'   (disability onset date, required for "W").
#' @param benefit_date "YYYY-MM" for which amounts are wanted (default: the
#'   latest survivor claim date).
#' @param alt Trustees Report assumption alternative.
#' @param params Optional custom \code{ssa_params()} object.
#' @return Object of class \code{ss_survivor}: worker's \code{pia} and
#'   \code{mfb} at the benefit date, eligibility year, AIME, and a
#'   \code{survivors} data frame with full, maximum-reduced, age-reduced,
#'   and rounded monthly benefits (plus the re-indexed widow PIA when it
#'   governs).
#'
#' @examples
#' surv <- data.frame(bic = c("D", "C"),
#'                    dob = c("1962-05-10", "2010-09-01"),
#'                    claim = c("2024-06", "2022-04"))
#' earn <- setNames(rep(50000, 30), 1992:2021)
#' ss_survivor("1960-08-15", earn, death = "2022-03-20", survivors = surv,
#'             benefit_date = "2024-06")
#' @export
ss_survivor <- function(dob, earnings, death, survivors, benefit_date = NULL,
                        alt = 2, params = NULL) {
  dob <- as.Date(dob); death <- as.Date(death)
  if (is.null(params)) params <- ssa_params(alt = alt)
  stopifnot(is.data.frame(survivors), all(c("bic","dob","claim") %in%
                                          names(survivors)))
  parse_my <- function(s) { p <- as.integer(strsplit(s, "-")[[1]])
                            list(month = p[2], year = p[1]) }
  death_y <- as.integer(format(death, "%Y"))
  death_m <- as.integer(format(death, "%m"))

  ben <- if (is.null(benefit_date)) {
    cl <- vapply(survivors$claim, function(s) {
      p <- parse_my(s); .moidx(p$month, p$year) }, integer(1))
    i <- max(cl); list(month = (i %% 12L) + 1L, year = i %/% 12L)
  } else parse_my(benefit_date)

  # ---- worker's eligibility: earlier of age-62 month and death month
  #      (PiaCal::eligYearCal1, piacal.cpp:2158-2174) ----
  d <- .dob_adj(dob)
  by <- as.integer(format(d, "%Y"))
  elig62_idx <- .moidx(as.integer(format(d, "%m")), by) + 62L * 12L
  death_idx  <- .moidx(death_m, death_y)
  ey <- min(elig62_idx, death_idx) %/% 12L
  if (ey < 1979) stop("worker eligibility before 1979 not supported")

  # ---- earnings through the year of death (PiaData::earnYearCal) ----
  yrs <- as.integer(names(earnings))
  earnings <- earnings[yrs <= death_y]
  capped <- pmin(earnings, params$base[as.character(as.integer(names(earnings)))])

  # ---- computation years: elapsed2 = min(ey, death year) - 1, 5 dropout
  #      (nelapsed2Cal piacal.cpp:868-877; nDropCal death >= 9/1954) ----
  elap1 <- max(by + 21L, 1950L)
  elap2 <- min(ey - 1L, death_y - 1L)
  n <- max((elap2 - elap1) - 5L, 2L)

  # ---- worker's wage-indexed PIA and MFB ----
  idx <- index_earnings(earnings, ey, params)
  am  <- aime_calc(idx, n)
  pe  <- pia_at_eligibility(am$aime, ey, params)
  pia_elig <- pe$pia_elig
  mfb_elig <- mfb_at_eligibility(pia_elig, ey, params)
  pia_ben <- apply_colas(pia_elig, ey, ben$month, ben$year, params)
  mfb_ben <- apply_colas(mfb_elig, ey, ben$month, ben$year, params)

  # ---- special minimum comparison (years of coverage through death) ----
  method <- "wage-indexed"
  sm <- specmin_pia(specmin_yoc(capped, params), ben$month, ben$year, params)
  if (sm$pia > pia_ben) {
    pia_ben <- sm$pia; mfb_ben <- sm$mfb; method <- "special minimum"
  }

  # ---- per-survivor calculations ----
  i1 <- if (ben$month < .month_beninc(ben$year)) ben$year - 1L else ben$year
  ns <- nrow(survivors)
  out <- data.frame(bic = survivors$bic, pia_used = pia_ben,
                    full_benefit = NA_real_, after_max = NA_real_,
                    arf = 1, benefit = NA_real_, months_reduction = 0L,
                    stringsAsFactors = FALSE)

  for (i in seq_len(ns)) {
    bic <- survivors$bic[i]
    wdob <- as.Date(survivors$dob[i])
    wd <- .dob_adj(wdob)
    wby <- as.integer(format(wd, "%Y"))
    ent <- parse_my(survivors$claim[i])
    pia_i <- pia_ben

    if (bic %in% c("D", "W")) {
      # re-indexed widow(er) guarantee (ReindWid.cpp)
      widow_ey <- if (bic == "W")
        max(as.integer(format(as.Date(survivors$onset[i]), "%Y")), wby + 50L)
        else wby + 60L
      rw_year_test <- if (bic == "W") ent$year else widow_ey
      applicable <- ey > 1978 && death_idx < elig62_idx &&
        (rw_year_test > 1984 || death_y >= 1985)
      if (applicable) {
        ey_rw <- min(max(ey, widow_ey), by + 62L)
        idx_rw <- index_earnings(earnings, ey_rw, params)
        am_rw  <- aime_calc(idx_rw, n)
        pe_rw  <- pia_at_eligibility(am_rw$aime, ey_rw, params)
        pia_rw <- apply_colas(pe_rw$pia_elig, ey_rw, ben$month, ben$year,
                              params)
        if (pia_rw > pia_i) pia_i <- pia_rw
      }
    }

    factor <- if (bic %in% c("C", "E")) 0.75 else 1.0
    out$pia_used[i] <- pia_i
    out$full_benefit[i] <- round_dime(pia_i * factor, i1)
  }

  # ---- family maximum proration (PiaCal::applySurvivorMfb / applyMfb) ----
  total <- sum(out$full_benefit)
  ratio <- max(min(mfb_ben / total, 1), 0)
  out$after_max <- vapply(out$full_benefit,
                          function(fb) round_dime(ratio * fb, i1), numeric(1))

  # ---- age reduction, then rounding (piaCal3 tail) ----
  for (i in seq_len(ns)) {
    bic <- survivors$bic[i]
    if (bic == "D") {
      wd <- .dob_adj(as.Date(survivors$dob[i]))
      wby <- as.integer(format(wd, "%Y"))
      fra <- .fra_by_ey(wby + 60L)        # widow FRA keyed to age-60 year
      fra_idx <- .moidx(as.integer(format(wd, "%m")), wby) +
        12L * fra$years + fra$months
      ent <- parse_my(survivors$claim[i])
      months <- max(fra_idx - .moidx(ent$month, ent$year), 0L)
      max_months <- 12L * fra$years + fra$months - 720L   # FRA minus age 60
      out$months_reduction[i] <- months
      out$arf[i] <- if (months > 0) 1 - (months / max_months) * 0.285 else 1
    } else if (bic == "W") {
      out$arf[i] <- 0.715                 # ent Jan 1984+ (factorArDisWidCal)
    }
    red <- round_dime(out$arf[i] * out$after_max[i], i1)
    out$benefit[i] <- .round_dollar(red, ben$month, ben$year)
  }

  structure(list(
    dob = dob, death = death, elig_year = ey, benefit_date = ben,
    n_comp_years = n, aime = am$aime, method = method,
    pia = pia_ben, mfb = mfb_ben, survivors = out, alt = alt
  ), class = "ss_survivor")
}

#' Full retirement age by eligibility year (piaparms fullRetAgeCal schedule)
#' @noRd
.fra_by_ey <- function(ey) {
  if (ey < 2000)       list(years = 65L, months = 0L)
  else if (ey <= 2004) list(years = 65L, months = 2L * (ey - 1999L))
  else if (ey <= 2016) list(years = 66L, months = 0L)
  else if (ey <= 2021) list(years = 66L, months = 2L * (ey - 2016L))
  else                 list(years = 67L, months = 0L)
}

#' Print method for ss_survivor results
#' @param x An \code{ss_survivor} object.
#' @param ... Unused.
#' @return \code{x}, invisibly.
#' @export
print.ss_survivor <- function(x, ...) {
  cat("Social Security survivor benefits (anypiaR)\n")
  cat(sprintf("  Worker born %s, died %s | eligibility year %d (%s)\n",
              format(x$dob), format(x$death), x$elig_year, x$method))
  cat(sprintf("  Worker PIA: $%.2f | MFB: $%.2f (at %02d/%d)\n",
              x$pia, x$mfb, x$benefit_date$month, x$benefit_date$year))
  s <- x$survivors
  for (i in seq_len(nrow(s)))
    cat(sprintf("  %s: full $%.2f -> after max $%.2f -> benefit $%.0f%s\n",
                s$bic[i], s$full_benefit[i], s$after_max[i], s$benefit[i],
                if (s$arf[i] < 1) sprintf(" (factor %.4f)", s$arf[i]) else ""))
  invisible(x)
}
