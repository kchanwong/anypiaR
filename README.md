# anypiaR

Pure-R port of the core **old-age (retirement) benefit calculation** from the
Social Security Administration's ANYPIA Detailed Calculator (`oactobjs`
library, 2025 Trustees Report vintage).

## Validation

Every formula, rounding rule, and date threshold was ported directly from
SSA's C++ source (file/line citations in the R comments and
`inst/calc_spec.md`). The package was then cross-validated against a compiled
build of SSA's own `anypiab` batch engine:

**284 of 284 test cases match exactly** on PIA, maximum family benefit, and
monthly benefit amount — including early/delayed claims, Jan-1 and Feb-29
birthdays, the WEP repeal boundary (Dec 2023 vs Jan 2024 benefit dates), the
DRC cap at age 70, COLA-month boundaries, sparse careers, taxable-maximum
earners, special-minimum cases, and future claims under Trustees Report
alternatives I-IV. See `../validation/`. A 92-case oracle subset ships inside
the package and runs automatically under `R CMD check` (`tests/`).

## Install

```r
# from the folder containing anypiaR/
# (no compiler needed -- pure R)
install.packages("anypiaR", repos = NULL, type = "source")
```

## Use

```r
library(anypiaR)

# Worker born 6/15/1952, steady earnings 1974-2017, claims at FRA (66):
earnings <- setNames(rep(10000, 44), 1974:2017)
b <- ss_benefit("1952-06-15", earnings, claim = "2018-06")
print(b)
b$pia       # PIA at benefit date
b$benefit   # monthly check
b$aime      # average indexed monthly earnings
b$mfb       # maximum family benefit

# Early claim at 62, future claim with TR-2025 intermediate assumptions:
ss_benefit("1965-04-12", earnings2, claim = "2027-05", alt = 2)

# Delayed claim: credits earned in the entitlement year take effect the
# following January -- pass benefit_date to see the full amount:
ss_benefit("1950-02-14", earnings3, claim = "2018-03", benefit_date = "2019-01")

# WEP (repealed for benefit dates after Dec 2023 by the Social Security
# Fairness Act, P.L. 118-273; applied automatically only to pre-2024
# benefit dates, or force with wep = TRUE for counterfactuals):
ss_benefit("1953-03-03", earnings4, claim = "2015-04", pension = 2000)
```

Key components are exported individually for policy work:
`ssa_params()` (AWI / COLA / taxable-max / QC series with TR-2025
projections), `index_earnings()`, `aime_calc()`, `bend_points_pia()`,
`pia_at_eligibility()`, `apply_colas()`, `specmin_pia()`, `full_ret_age()`.
Every function has a help page (`?ss_benefit`, `?ss_reform`, ...).

## Trustees Report vintage

The built-in projections are TR 2025. To use another vintage, override the
AWI levels and/or COLA percentages; everything downstream (indexing, bend
points, COLA chains, taxable-max and QC projections) follows:

```r
p26 <- ssa_params(alt = 2,
                  awi_override  = c(`2025` = 71800, `2026` = 74400),  # $ levels
                  cola_override = c(`2026` = 2.5,  `2027` = 2.3))     # percents
ss_benefit(dob, earnings, claim = claim, params = p26)
```

## Reform scenarios

`ss_reform()` builds a scenario; pass it to `ss_benefit(reform = ...)`:

```r
# chained CPI from 2026
ss_reform(cola_offset = -0.3)
# FRA 68 for eligibility 2033+
ss_reform(fra_add_months = 12, elig_from = 2033)
# cut top PIA factor to 5%, 38-year AIME
ss_reform(percentages = c(0.90, 0.32, 0.05), comp_years_add = 3,
          elig_from = 2030)
# eliminate the taxable maximum (benefit side) from 2027
ss_reform(taxmax_scale = Inf, taxmax_from = 2027)
# arbitrary bend-point rules via bend_fn -- see ?ss_reform for a
# progressive-price-indexing example
```

Levers combine in one call. The MFB formula stays current-law, and reform
results are arithmetic on top of the validated current-law core (they cannot
be checked against SSA's engine, which models current law only).

## Scope and limitations

Implements the post-1977-law **wage-indexed** method plus the **special
minimum**, for **old-age** benefits with eligibility (age 62) in **1979 or
later**. Not implemented: disability and survivor calculations, old-start and
PIA-table methods (pre-1979 eligibility), totalization, railroad/military
credits, the earnings test, and earnings *projections* (supply actual or
assumed nominal earnings yourself). The rare "support PIA" path for delayed
claims uses the wage-indexed PIA as support (exact in all tested cases).

## Data provenance

All parameter series in `inst/extdata/` were machine-extracted from
`AwbiDataNonFile` and related classes in SSA's source (array lengths verified
against code comments): AWI 1937-2024, COLAs 1951-2025, OASDI and old-law
taxable maxima 1937-2026, QC amounts, and the four TR-2025 assumption sets
(ultimate CPI 3.0/2.4/1.8/0.0; ultimate AWI growth 4.8/3.6/2.3/0.0).
Projections replicate SSA's own formulas (`wbgenrl.cpp`, `qcamt.cpp`).
