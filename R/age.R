# Age, full retirement age, and reduction/credit month calculations.

#' Month index (Jan 1937 = arbitrary origin; only differences matter)
#' @noRd
.moidx <- function(month, year) 12L * year + (month - 1L)

#' Adjusted date of birth: SSA's "attain age the day before the birthday"
#' rule (getBirthDateMinus1). Returns a Date.
#' @noRd
.dob_adj <- function(dob) as.Date(dob) - 1L

#' Eligibility year: calendar year the worker attains age 62
#' @param dob Date of birth (Date or "YYYY-MM-DD").
#' @export
elig_year <- function(dob) {
  d <- .dob_adj(dob)
  as.integer(format(d, "%Y")) + 62L
}

#' Full retirement age by year of birth (piaparms.cpp::fullRetAgeCalPL)
#'
#' @param dob Date of birth.
#' @return list(years, months) of the FRA, plus month/year FRA is attained.
#' @export
full_ret_age <- function(dob) {
  d <- .dob_adj(dob)
  by <- as.integer(format(d, "%Y"))   # cohort year (Jan 1 counts as prior year)
  ey <- by + 62L
  if (ey < 2000)            { yrs <- 65L; mos <- 0L }
  else if (ey <= 2004)      { yrs <- 65L; mos <- 2L * (ey - 1999L) }
  else if (ey <= 2016)      { yrs <- 66L; mos <- 0L }
  else if (ey <= 2021)      { yrs <- 66L; mos <- 2L * (ey - 2016L) }
  else                      { yrs <- 67L; mos <- 0L }
  bm <- as.integer(format(d, "%m")); byr <- by
  fra_idx <- .moidx(bm, byr) + 12L * yrs + mos
  list(years = yrs, months = mos,
       attain_month = (fra_idx %% 12L) + 1L, attain_year = fra_idx %/% 12L)
}

#' Months of early-retirement reduction and the reduction factor
#' (piaparms.cpp::factorArCalPL: 5/900 per month for first 36, 5/1200 beyond)
#' @noRd
.ar_factor <- function(months) {
  if (months <= 36) 1 - months * 5 / 900
  else 1 - 36 * 5 / 900 - (months - 36) * 5 / 1200
}

#' Monthly delayed retirement credit rate by eligibility year
#' (piaparms.cpp::retCredit; note integer division in the phase-in)
#' @noRd
.drc_rate <- function(ey) {
  if (ey < 1979) 1 / 1200
  else if (ey <= 1986) 1 / 400
  else if (ey <= 2004) ((ey - 1985) %/% 2) / 2400 + 1 / 400
  else 2 / 300
}

#' Months of delayed retirement credit (piaparms.cpp::monthsDriCal)
#'
#' Credits run from FRA attainment to the earliest of: entitlement (if the
#' benefit is computed in a year after entitlement or after age 70),
#' January of the entitlement year, or attainment of age 70.
#' @noRd
.drc_months <- function(dob, ent_month, ent_year, ben_month, ben_year, fra) {
  d <- .dob_adj(dob)
  i3 <- .moidx(fra$attain_month, fra$attain_year)        # FRA attainment
  age70 <- .moidx(as.integer(format(d, "%m")), as.integer(format(d, "%Y"))) + 840L
  i4 <- age70
  i5 <- .moidx(ent_month, ent_year)
  i6 <- max(i3, .moidx(1L, ent_year))                    # Jan of ent. year
  i7 <- .moidx(ben_month, ben_year)
  if (i4 <= i5) i2 <- i4
  else if (i4 <= i7 || ben_year > ent_year) i2 <- i5
  else i2 <- i6
  max(0L, i2 - i3)
}
