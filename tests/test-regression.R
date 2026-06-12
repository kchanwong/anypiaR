# Regression tests: 92 cases validated exactly against a compiled build of
# SSA's anypiab Detailed Calculator engine (2025 TR vintage). Run
# automatically by R CMD check. Any nonzero mismatch is a failure.
library(anypiaR)

run_batch <- function(cases_f, earn_f, oracle_f) {
  td     <- function(f) system.file("testdata", f, package = "anypiaR")
  cases  <- utils::read.csv(td(cases_f), colClasses = "character")
  earn   <- utils::read.csv(td(earn_f))
  oracle <- utils::read.csv(td(oracle_f))
  bad <- character(0)
  for (i in seq_len(nrow(cases))) {
    cs <- cases[i, ]
    e  <- earn[earn$name == cs$name, ]
    ev <- stats::setNames(e$earnings, e$year)
    alt <- if (nzchar(cs$ialtbi)) as.integer(cs$ialtbi) else 2
    b <- ss_benefit(cs$dob, ev, claim = cs$ent,
                    benefit_date = if (nzchar(cs$ben)) cs$ben else NULL,
                    alt = alt,
                    pension = if (nzchar(cs$pubpen)) as.numeric(cs$pubpen) else 0)
    o <- oracle[oracle$name == cs$name, ]
    if (abs(b$pia - o$pia) >= 0.005 || abs(b$mfb - o$mfb) >= 0.005 ||
        abs(b$benefit - o$benefit) >= 0.005) {
      bad <- c(bad, sprintf("%s: R pia/mfb/ben %.2f/%.2f/%.0f vs SSA %.2f/%.2f/%.0f",
                            cs$name, b$pia, b$mfb, b$benefit, o$pia, o$mfb, o$benefit))
    }
  }
  if (length(bad)) stop("oracle mismatches:\n", paste(bad, collapse = "\n"))
  nrow(cases)
}

n1 <- run_batch("cases.csv",  "earnings.csv",  "oracle.csv")
n2 <- run_batch("cases3.csv", "earnings3.csv", "oracle3.csv")
cat("oracle regression (old-age):", n1 + n2, "cases match exactly\n")

# ---- disability and survivor oracle batches ----
run_disurv <- function(cases_f, fam_f, earn_f, oracle_f) {
  td     <- function(f) system.file("testdata", f, package = "anypiaR")
  cases  <- utils::read.csv(td(cases_f), colClasses = "character")
  fam    <- utils::read.csv(td(fam_f), colClasses = "character")
  earn   <- utils::read.csv(td(earn_f))
  oracle <- utils::read.csv(td(oracle_f), colClasses = c(bic = "character"))
  bad <- character(0)
  chk <- function(nm, what, r, s) {
    if (abs(r - s) >= 0.005)
      bad <<- c(bad, sprintf("%s %s: R %.2f vs SSA %.2f", nm, what, r, s))
  }
  for (i in seq_len(nrow(cases))) {
    cs <- cases[i, ]
    e  <- earn[earn$name == cs$name, ]
    ev <- stats::setNames(e$earnings, e$year)
    o  <- oracle[oracle$name == cs$name, ]
    if (cs$type == "DI") {
      b <- ss_disability(cs$dob, ev, onset = cs$death_or_onset,
                         claim = cs$ent,
                         benefit_date = if (nzchar(cs$ben)) cs$ben else NULL)
      chk(cs$name, "pia", b$pia, o$pia)
      chk(cs$name, "mfb", b$mfb, o$mfb)
      chk(cs$name, "ben", b$benefit, o$benefit)
    } else {
      fm <- fam[fam$name == cs$name, ]
      surv <- data.frame(bic = substr(fm$bic, 1, 1), dob = fm$dob,
                         claim = fm$claim,
                         onset = ifelse(nzchar(fm$onset), fm$onset, NA))
      b <- ss_survivor(cs$dob, ev, death = cs$death_or_onset,
                       survivors = surv, benefit_date = cs$ben)
      chk(cs$name, "pia", b$pia, o$pia[1])
      chk(cs$name, "mfb", b$mfb, o$mfb[1])
      for (j in seq_len(nrow(fm))) {
        chk(cs$name, fm$bic[j], b$survivors$benefit[j], o$benefit[j])
      }
    }
  }
  if (length(bad)) stop("DI/survivor mismatches:\n", paste(bad, collapse = "\n"))
  nrow(cases)
}
n3 <- run_disurv("cases4.csv", "fam4.csv", "earnings4.csv", "oracle4.csv")
n4 <- run_disurv("cases5.csv", "fam5.csv", "earnings5.csv", "oracle5.csv")
cat("oracle regression (DI/survivor):", n3 + n4, "cases match exactly\n")

# ---- unit checks for components ----
stopifnot(
  # statutory rounding
  round_dime(100.05, 1983) == 100.0,        # down to dime, 1983+
  round_dime(100.001, 1979) == 100.10,      # up to dime, 1973-81 era rule
  # FRA schedule
  full_ret_age("1954-06-15")$years == 66, full_ret_age("1954-06-15")$months == 0,
  full_ret_age("1955-06-15")$months == 2,
  full_ret_age("1960-06-15")$years == 67,
  # Jan 1 attainment rule
  elig_year("1960-01-01") == 2021, elig_year("1960-01-02") == 2022,
  # computation years
  comp_years("1952-06-15", 2014) == 35,
  # bend points (published 2025 values: $1,226 / $7,391)
  all(bend_points_pia(2025, ssa_params(2)) == c(1226, 7391)),
  # 2025 taxable max
  ssa_params(2)$base[["2025"]] == 176100
)

# ---- reform machinery sanity ----
p   <- ssa_params(alt = 2)
ev  <- stats::setNames(p$awi[as.character(2047:2091)], 2047:2091)
b0  <- ss_benefit("2025-06-15", ev, claim = "2092-06")$benefit
bcpi <- ss_benefit("2025-06-15", ev, claim = "2092-06",
                   reform = ss_reform(cola_offset = -0.3))$benefit
bfra <- ss_benefit("2025-06-15", ev, claim = "2092-06",
                   reform = ss_reform(fra_add_months = 12, elig_from = 2033))$benefit
bnull <- ss_benefit("2025-06-15", ev, claim = "2092-06",
                    reform = ss_reform(fra_add_months = 12, elig_from = 2090))$benefit
stopifnot(bcpi < b0, bfra < b0, bnull == b0)

# ---- TR-vintage override machinery ----
awi_ov <- stats::setNames(p$awi[["2024"]] * cumprod(rep(1.04, 76)), 2025:2100)
p_ov <- ssa_params(alt = 2, awi_override = awi_ov)
stopifnot(abs(p_ov$awi[["2030"]] - p$awi[["2024"]] * 1.04^6) < 1e-6)

cat("all anypiaR regression tests passed\n")
