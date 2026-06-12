# Reform scenario interface: common Social Security policy levers.

#' Define a reform scenario
#'
#' Builds a reform specification for \code{ss_benefit(reform = ...)}.
#' Formula levers apply to workers with eligibility year >= \code{elig_from};
#' parameter levers (COLA, taxable max) apply from their own start years.
#'
#' @param percentages Replacement PIA formula factors, e.g.
#'   \code{c(0.90, 0.32, 0.10)} to cut the top factor, or with extra brackets
#'   if \code{bend_fn} returns more bend points. Length must equal number of
#'   bend points + 1.
#' @param bend_fn Function \code{(ey, params) -> numeric vector} returning
#'   PIA bend points for eligibility year \code{ey}. Use to add brackets,
#'   freeze bend points, or price-index them (see examples). Default NULL
#'   keeps current law (wage-indexed 1979 bend points).
#' @param fra_add_months Months added to the statutory full retirement age
#'   (e.g. 12 for FRA 68). Affects reduction/credit months and the default
#'   claim date.
#' @param comp_years_add Extra computation years (e.g. 3 for a 38-year AIME).
#' @param taxmax_scale Multiplier on the OASDI taxable maximum from
#'   \code{taxmax_from} on; use \code{Inf} to eliminate the cap.
#' @param taxmax_from First year the taxable-max change applies (default 2026).
#' @param cola_offset Percentage points added to every COLA from
#'   \code{cola_from} on (e.g. -0.3 for chained-CPI indexing). COLAs floor at 0.
#' @param cola_from First year the COLA change applies (default 2026).
#' @param elig_from First eligibility year the formula levers (percentages,
#'   bend_fn, fra_add_months, comp_years_add) apply to (default 0 = all).
#' @return An object of class \code{ss_reform}.
#'
#' @examples
#' # Chained CPI + FRA 68 for those eligible 2033+:
#' r1 <- ss_reform(cola_offset = -0.3, fra_add_months = 12, elig_from = 2033)
#'
#' # Cut top PIA factor to 10%, 38-year AIME:
#' r2 <- ss_reform(percentages = c(0.90, 0.32, 0.10), comp_years_add = 3,
#'                 elig_from = 2030)
#'
#' # Eliminate the taxable maximum from 2027:
#' r3 <- ss_reform(taxmax_scale = Inf, taxmax_from = 2027)
#'
#' # Progressive price indexing (Pozen-style): bottom bend point wage-indexed,
#' # upper bend point price-indexed after 2030:
#' r4 <- ss_reform(bend_fn = function(ey, params) {
#'   bp <- bend_points_pia(ey, params)            # current law
#'   if (ey > 2030) {
#'     bp30 <- bend_points_pia(2030, params)
#'     cpi  <- prod(1 + params$cola[as.character(2030:(ey - 1))] / 100)
#'     bp[2] <- floor(bp30[2] * cpi + 0.5)        # price-index upper BP
#'   }
#'   bp
#' }, elig_from = 2031)
#' @export
ss_reform <- function(percentages = NULL, bend_fn = NULL,
                      fra_add_months = 0, comp_years_add = 0,
                      taxmax_scale = NULL, taxmax_from = 2026,
                      cola_offset = 0, cola_from = 2026,
                      elig_from = 0) {
  if (!is.null(bend_fn)) stopifnot(is.function(bend_fn))
  stopifnot(fra_add_months >= 0, comp_years_add >= -30)
  structure(list(percentages = percentages, bend_fn = bend_fn,
                 fra_add_months = as.integer(fra_add_months),
                 comp_years_add = as.integer(comp_years_add),
                 taxmax_scale = taxmax_scale, taxmax_from = taxmax_from,
                 cola_offset = cola_offset, cola_from = cola_from,
                 elig_from = elig_from),
            class = "ss_reform")
}

#' Apply parameter-level reform levers (COLA, taxable max) to a params object
#' @noRd
.apply_reform_params <- function(params, reform) {
  if (reform$cola_offset != 0) {
    yrs <- as.integer(names(params$cola))
    sel <- yrs >= reform$cola_from
    params$cola[sel] <- pmax(params$cola[sel] + reform$cola_offset, 0)
  }
  if (!is.null(reform$taxmax_scale)) {
    yrs <- as.integer(names(params$base))
    sel <- yrs >= reform$taxmax_from
    params$base[sel] <- params$base[sel] * reform$taxmax_scale
  }
  params
}
