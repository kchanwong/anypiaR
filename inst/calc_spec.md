# Social Security Old-Age Benefit Calculation Specification
## Wage-Indexed (Post-1977 Law)

### Source Code Reference
- **Primary Source**: /sessions/wonderful-festive-johnson/mnt/soc_sec/oactobjs32
- **Code Version**: Based on 2025 Trustees Report codebase (files dated through 12/29/2025)

---

## 1. ELIGIBILITY AND INDEXING YEARS

### Eligibility Year Determination
**Concept**: The calendar year in which the worker attains age 62.

- **Function**: `PiaCal::eligYearCal()` (piacal.cpp:2119-2128)
- **Function**: `PiaCal::eligYearCal1()` and `PiaCal::eligYearCal2()` 
- **Implementation**: Worker's birth year + 62 = eligibility year

```
Eligibility Year = Year in which worker turns age 62
```

**Date Rule (Born January 1)**: 
- If worker born January 1, they attain age at the end of the previous calendar year
- Implementation in `piaData.getBirthDateMinus1()` adjusts birth date to December 31 of previous year
- Eligibility year is calculated from this adjusted date plus 62

**Citation**: piacal.cpp:793-838, piacal.cpp:2119-2128

### Indexing Year
**Definition**: The indexing year is always **eligibility year minus 2**.

```
Indexing Year = Eligibility Year - 2
```

**Usage**: Used as the base year (denominator) for wage indexing earnings back to age 21 (or 1951).

**Citation**: piacal.cpp:793 (`awiYear = piaData.getEligYear() - 2`)

---

## 2. WAGE INDEXING OF EARNINGS

### Indexing Period
- **Years Indexed**: From **first year of earnings (1951 or age 21, whichever is later) through indexing year** (EY-2)
- **Years Nominal (Unindexed)**: From **indexing year (EY-2) through last year of earnings** (year before eligibility)

### Indexing Formula

For year Y in the indexing period (Y ≤ EY-2):

```
Indexed Earnings(Y) = floor( (Average Wage(EY-2) / Average Wage(Y)) × Nominal Earnings(Y) × 100 + 0.5) / 100
```

**Rounding**: Nearest penny (rounds to nearest $0.01) using `floor(temp × 100.0 + 0.5) / 100.0`

**Freeze Year Exception**: Years designated as "freeze years" (disability freeze, deemed wage earner freeze) have earnings set to $0.00 and are excluded from indexing.

**Citation**: WageIndGeneral.cpp:107-184
- Lines 130-136: Indexed earnings computation with rounding
- Lines 141-155: Freeze year handling
- Line 123: `indexYearAvgWage = avgWage[year2]`

### Earnings Cap
Recorded earnings are limited to the OASDI wage base for each year before being used in the benefit calculation.

**Implementation**: `piaParams.getBaseOasdiArray().earnLimit()` 
- Applied at piacal.cpp:1185-1186

---

## 3. COMPUTATION YEARS AND DROPOUT YEARS

### Elapsed Years Calculation
Elapsed years are the number of years from age 21 to year prior to eligibility year.

```
Elapsed Year 1 (elap1) = max(birth_year + 21, 1950)
Elapsed Year 2 (elap2) = eligibility_year - 1

Elapsed Years = elap2 - elap1
```

**Citation**: piacal.cpp:886-930 (`nelapsedCal` function)
- Line 890: `elapsed2 = nelapsed2Cal(entDate)`
- Line 908: `const int elapsed1 = max(birth_year + 21, compPeriod.getBaseYear())`

### Dropout Years (5-Dropout Rule)

**Standard Dropout**: 5 years (floor of 1/5 of elapsed years, capped at 5)

```
Dropout Years = min(elapsed_years / 5, 5)
```

**Conditions for 5-Dropout**:
- Entitlement in June 1992 or later (survivor), OR
- Death in September 1954 or later (survivor), OR  
- Disability entitlement in July 1980 or later, with disability lasting to age 61

**Citation**: piacal.cpp:1008-1090 (`nDropCal` function)
- Line 1017-1039: Conditions triggering 5-dropout

### Computation Years (N)
```
N = Elapsed Years - Dropout Years
Minimum N = 2
```

**Age-Based Modification** (old-age cases before 1958):
- If old-age and entry date before 1958 and using old computation period (1950):
  - `N = Eligibility Year - 1953` (minimum of 2)

**Citation**: piacal.cpp:1102-1135 (`nCal` function)
- Line 1117-1119: 1-for-5 dropout application for DI
- Line 1121-1123: Minimum N of 2
- Line 1126-1132: Old-age modification for pre-1958

---

## 4. AIME (Average Indexed Monthly Earnings)

### Earnings Selection
**Process**:
1. Index earnings as described in section 2
2. Sort all indexed/nominal earnings from first year through last year of earnings
3. **Select the N highest-earning years** from this sorted list
4. Sum the N highest years

**Implementation**: `PiaMethod::orderEarnings()` and `PiaMethod::totalEarnCal()`
- piacal.cpp (via PiaMethod.cpp):
  - Line 312-327: Sort earnings in descending order, select top N
  - Line 340-360: Sum selected years and divide by (N × 12) to get AIME

### AIME Calculation
```
Total of N highest years = sum of indexed/nominal earnings for top N years

AIME = floor(Total_of_N_highest_years / (N × 12))
```

**Rounding**: Floor to whole dollar (no cents)

**Citation**: PiaMethod.cpp:340-360 (`totalEarnCal`)
- Line 354-359: `setAme(floor(tearn / (number * 12.0)))`

### Wage Base Cap
All earnings used in AIME calculation are capped at the annual OASDI wage base for their respective year before inclusion in the benefit calculation.

---

## 5. BEND POINTS (PIA)

### 1979 Base Bend Points
```
BP(1979, 1) = $180.00
BP(1979, 2) = $1,085.00
```

**Citation**: bendpia.cpp:15 (`const double BendPia::BP1979[] = { 0.0, 180.0, 1085.0 }`)

### Projection Formula
For eligibility year EY:

```
BP(EY, i) = floor(BP(1979, i) × (AWI(EY-2) / AWI(1977)) + 0.5)
```

Where:
- AWI(Y) = Average Wage Index for year Y
- Rounding: Nearest dollar (round half-up using `floor(... + 0.5)`)

**Citation**: bendpia.cpp:31-46 (`BendPia::project`)
- Line 41: `const double temp = fq[eligYear - 2] / fq[1977]`
- Line 42-43: Bend point projection with nearest-dollar rounding

**Note**: Bend points are precomputed and stored in `PiaParams::bpPiaOut` during initialization, then retrieved by `WageIndGeneral::bendPointCal()` (WageIndGeneral.cpp:210-218)

---

## 6. PIA FORMULA (Wage-Indexed)

### Formula Percentages
```
First segment (0 to BP1):     90% (0.90)
Second segment (BP1 to BP2):  32% (0.32)
Third segment (above BP2):    15% (0.15)
```

**Citation**: percpia.cpp:12 (`const double PercPia::PERC[] = { 0.90, 0.32, 0.15 }`)

### Calculation Steps

**Step 1: Portion AIME in Each Interval**
```
Portion(0) = min(AIME, BP(1))
Portion(1) = max(0, min(AIME - BP(1), BP(2) - BP(1)))
Portion(2) = max(0, AIME - BP(2))
```

**Citation**: WageIndGeneral.cpp:320-348 (`setPortionAime`)

**Step 2: Apply Percentages**
```
PIA_raw = 0.90 × Portion(0) + 0.32 × Portion(1) + 0.15 × Portion(2)
```

**Citation**: WageIndGeneral.cpp:196-201 (`aimepiaCal`)
- Line 199-200: `inner_product(percentages, portions, 0.0)`

### Rounding Rules (PIA at Eligibility)

**For Eligibility Year 1979-1982** (round UP to dime):
- Use half-cent rule if year < 1973 (threshold: $0.005)
- For 1973-1982: round UP to nearest dime if not already exact multiple of $0.10
- Formula: If cents mod 10 < 0.009, truncate; else round up to next $0.10

**For Eligibility Year 1983 and later** (round DOWN to dime):
- Round DOWN to nearest dime: `floor(10.0 × amount + 0.0005) / 10.0`
- This mathematically rounds to nearest dime, with ties going down

**Citation**: BenefitAmount.cpp:25-56 (`BenefitAmount::round`)
- Line 33: `if (year >= amend82year)` → round DOWN (amend82year = 1982)
- Line 38: For 1982 and later: `floor(10.0 * theAmount + 0.0005) / 10.0`
- Line 42-44: For pre-1982: threshold at 0.009 cents or 0.499 depending on year

---

## 7. COLA APPLICATION (From Eligibility to Benefit Date)

### COLA Application Process
1. Start with PIA at eligibility (rounded to dime)
2. Apply annual COLA for each year from eligibility year to benefit year
3. Round result to dime after **each** COLA application

### Annual COLA Formula
```
PIA(year+1) = round(PIA(year) × (1 + COLA% / 100), year+1)
```

### COLA Rounding
- **Before June 1982** (year < 1982): Round UP to dime (same rule as pre-1983 PIA formula rounding)
- **June 1982 and later**: Round DOWN to dime

### Special 1999 Ad-Hoc Correction
- An additional 0.1% increase was applied as a one-time adjustment in 1999
- Implementation: `piaParams.applyCola99()` (piaparms.cpp:1383-1386)
- Citation: piaparms.cpp:1383-1386, PiaMethod.cpp:270-273

### Timing Rule
- If benefit date month is **before** the benefit increase month of that year, no COLA is applied in that year
- Benefit increase month varies by year (getMonthBeninc(year))

**Citation**: PiaMethod.cpp:243-307 (`applyColasElig`)
- Line 258-264: Year 3 determination (excludes benefit year if before increase month)
- Line 265-306: COLA application loop with 1999 special case handling

**Citation**: BenefitAmount.cpp:141-142 (`applyCola`)
- Applies COLA percent and rounds in one operation

---

## 8. NORMAL RETIREMENT AGE (Full Retirement Age)

### By Eligibility Year

**EY < 2000**: Age 65 (65 years, 0 months)

**EY 2000-2004**: Increases 2 months per year:
```
EY 2000: Age 65 months, 2 months
EY 2001: Age 65 months, 4 months
EY 2002: Age 65 months, 6 months
EY 2003: Age 65 months, 8 months
EY 2004: Age 65 months, 10 months
```

**EY 2005-2016**: Age 66 (66 years, 0 months)

**EY 2017-2021**: Increases 2 months per year:
```
EY 2017: Age 66 months, 2 months
EY 2018: Age 66 months, 4 months
EY 2019: Age 66 months, 6 months
EY 2020: Age 66 months, 8 months
EY 2021: Age 66 months, 10 months
```

**EY 2022+**: Age 67 (67 years, 0 months)

**Citation**: piaparms.cpp:388-447 (`fullRetAgeCalPL`)

### "Born January 1" Age Rule
Workers born January 1 attain an age on December 31 of the prior year.
- Age class: "age 62" when born January 1 = attained age 61, 11 months + 1 day
- This is handled via `getBirthDateMinus1()` which treats Jan 1 as Dec 31 of prior year

**Citation**: WorkerDataGeneral class (implicit in age calculations)

---

## 9. EARLY RETIREMENT REDUCTION (Actuarial Reduction)

### Reduction Periods and Factors

**Months 1-36 before Full Retirement Age (Age 62 to ~65):**
```
Monthly Reduction Factor = 5/900 = 0.005556 (approximately 5/9 %)
Reduction per month = (5/900) = 1/180
Total reduction for 36 months = 36 × 5/900 = 20/100 = 20%
```

**Months 37+ before Full Retirement Age (Age ~65+ to FRA):**
```
Monthly Reduction Factor = 5/1200 = 0.004167 (approximately 5/12 %)
Reduction per month = (5/1200) = 1/240
```

### Calculation Formula
```
ARF (Actuarial Reduction Factor) = 1.0 - (monthsArdri × monthlyFactor)
```

Where:
- If months ≤ 36: monthlyFactor = 5/900
- If months > 36: 
  - Reduction = 36 × (5/900) + (excess months) × (5/1200)
  - ARF = 1.0 - [36 × (5/900) + (months - 36) × (5/1200)]

### Example
- 36 months early: Reduction = 36 × (5/900) = 20%  → ARF = 0.80
- 60 months early: Reduction = 36 × (5/900) + 24 × (5/1200) = 20% + 10% = 30%  → ARF = 0.70

**Citation**: piaparms.cpp:962-975 (`factorArCalPL`)
- Line 189: `const double PiaParams::arMonthlyFactorOab62_65 = 5.0 / 900.0`
- Line 195: `const double PiaParams::arMonthlyFactor65_67 = 5.0 / 1200.0`
- Line 964-967: Application of first factor (≤36 months)
- Line 970-972: Application of second factor (>36 months)

### Computation of Months
```
Months = Full Retirement Age (months) - Entitlement Age (months)
```

**Citation**: piacal.cpp:600-604 (`monthsArCal`)
- Line 602: `piaData.setMonthsArdri(piaParams.monthsArCal(piaData.ageEnt, piaData.fullRetAge))`

### Application to Benefit
```
Monthly Benefit = ARF × PIA at Eligibility
```

**Citation**: piacal.cpp:140-147 (`piaCal2`)
- Line 143-145: `unroundedBenefit.set(BenefitAmount::round(piaData.getArf() × piaData.supportPia.get(), year))`

---

## 10. DELAYED RETIREMENT CREDITS (Delayed Benefit Increase)

### Credit Rates by Eligibility Year

**EY < 1979**: 1/1200 per month = 1% per year ≈ 0.083% per month

**EY 1979-1986**: 1/400 per month = 3% per year = 0.25% per month

**EY 1987-2004**: Increases by 1/2 of 1% per 2 years beyond 1985:
```
Credit Rate = ((EY - 1985) / 2) / 2400 + 1/400
EY 1987: (2/2)/2400 + 1/400 = 1/2400 + 1/400 = 7/2400 per month ≈ 3.5%/year
EY 1989: (4/2)/2400 + 1/400 = 2/2400 + 1/400 = 8/2400 = 1/300 per month = 4%/year
EY 2004: (19/2)/2400 + 1/400 = 9.5/2400 + 1/400 = 13.5/2400 per month ≈ 6.75%/year
```

**EY 2005+**: 2/300 per month = 8% per year ≈ 0.667% per month

### Calculation
```
DRC Factor = 1.0 + (months_after_FRA × monthly_credit_rate)
Monthly Benefit = DRC Factor × PIA at Eligibility
```

### Months Counted
- Credited months begin **January 1971** but only if worker has attained full retirement age
- Credited months end at **age 70** (540 months after age 60)
- Only credited if worker is fully insured

**Citation**: piaparms.cpp:465-477 (`retCredit`)
- Line 468: EY < 1979: 1/1200
- Line 469: EY 1979-1986: 1/400
- Line 470-472: EY 1987-2004: formula with year-based phase-in
- Line 473: EY 2005+: 2/300

**Citation**: piacal.cpp:587-594 (`monthsDriCal`)
- Line 591: Calls `PiaParams::factorDriCal()`

**Citation**: piaparms.cpp:1077-1081 (`factorDriCal`)
- Line 1079: `return(1.0 + monthsArdri * retCredit(eligYear))`

---

## 11. MONTHLY BENEFIT ROUNDING

### Two-Step Rounding Process

**Step 1: Dime Rounding**
- Applied when PIA is calculated at eligibility and whenever COLA is applied
- Rule depends on year and formula (see sections 6 and 7)
- Pre-1982: Round UP to dime (with conditions); 1982+: Round DOWN to dime

**Step 2: Dollar Rounding** (June 1982 and later)
- Applied only for benefits payable in **June 1982 and later**
- Formula: `FLOOR(dime-rounded_amount)`
- This truncates to whole dollar

### Final Formula
```
For benefit date >= June 1982:
  Rounded Benefit = floor(dime-rounded_amount)

For benefit date < June 1982:
  Rounded Benefit = dime-rounded amount (as is)
```

**Citation**: BenefitAmount.h:93-97 (`round1`)
- Line 95: `if (benDate >= PiaParams::amend82) { theAmt = FLOOR(theAmt); }`
- amend82 = June 1982

**Citation**: piacal.cpp:157-158 (`piaCal2`)
- Line 157-158: `piaData.roundedBenefit.round1(workerData.getBenefitDate())`

### Application Order
1. Apply ARF or DRC factor (if applicable) to PIA at eligibility
2. Round result to dime (using rules for entitlement year)
3. Round result to dollar if benefit date is June 1982 or later

---

## 12. FAMILY MAXIMUM (MFB - Maximum Family Benefit)

### MFB Bend Points (1979 Base)
```
BP(1979, 1) = $230.00
BP(1979, 2) = $332.00
BP(1979, 3) = $433.00
```

**Citation**: bendmfb.cpp:12 (`const double BendMfb::BP1979[] = { 0.0, 230.0, 332.0, 433.0 }`)

### Projection Formula
For eligibility year EY (same as PIA bend points):
```
BP(EY, i) = floor(BP(1979, i) × (AWI(EY-2) / AWI(1977)) + 0.5)
```

**Citation**: bendmfb.cpp:26-40 (`BendMfb::project`)

### MFB Formula Percentages
```
First segment (0 to BP1):          150% (1.50)
Second segment (BP1 to BP2):        272% (2.72)
Third segment (BP2 to BP3):         134% (1.34)
Fourth segment (above BP3):         175% (1.75)
```

**Citation**: percmfb.cpp:10 (`const double PercMfb::PERC[] = { 1.5, 2.72, 1.34, 1.75 }`)

### MFB Calculation
Similar to PIA formula:
```
Portion(0) = min(AIME, BP(1))
Portion(1) = max(0, min(AIME - BP(1), BP(2) - BP(1)))
Portion(2) = max(0, min(AIME - BP(2), BP(3) - BP(2)))
Portion(3) = max(0, AIME - BP(3))

MFB = 1.50 × Portion(0) + 2.72 × Portion(1) + 1.34 × Portion(2) + 1.75 × Portion(3)
```

### Rounding
- MFB is rounded to dime at eligibility using same rules as PIA (section 6)
- MFB is rounded to dime when COLAs are applied

**Citation**: PiaMethod.cpp:362-406 (`mfbCal`)

### Family Maximum Usage
- Old-age family maximum: 150% to 180% of primary benefit (depending on period; generally 175% by modern law)
- **Note**: The actual family maximum constraint applied to secondary beneficiaries depends on the number of family members entitled and complex allocation rules. The code implements these in `Secondary` class structures, but this specification focuses on the PIA/MFB calculation.

---

## 13. WINDFALL ELIMINATION PROVISION (WEP)

### Applicability
- Applied if:
  1. Eligibility year ≥ 1985
  2. Worker has **fewer than 30 years of coverage** (YOC < 30)
  3. Worker is subject to WEP (did not have substantial SS-covered earnings in applicable period)

**Citation**: WageIndGeneral.cpp:57-85 (`windfallCal`)
- Line 62-65: Windfall percentages set and years of coverage calculated

### Years of Coverage (YOC) Determination
- Years are counted if **$20,000 or more** in combined earnings (SS + non-SS if applicable)
- Uses `specMinYearsTotalCal()` to count years
- If YOC ≥ 30: No WEP applied (`setWindfall(HAS30YEARS)`)

**Citation**: percpia.cpp:43-61 (`PercPia::setWindfallPerc`)

### First PIA Percentage Adjustment

**For EY 1985-1989**:
```
Adjusted First % = 0.90 - 0.10 × (EY - 1985)
EY 1985: 0.80
EY 1986: 0.70
EY 1987: 0.60
EY 1988: 0.50
EY 1989: 0.40
```

**For EY 1990+**:
```
Adjusted First % = 0.40 (fixed)
```

### Years-of-Coverage Guarantee
- For benefits paid in 1989+: 5% per year of shortfall from 30 years
- For benefits paid before 1989: 10% per year of shortfall from 30 years

```
Min % = First % - (annual_pct × (30 - YOC))
```

Where annual_pct = 0.05 (1989+) or 0.10 (before 1989)

**Citation**: percpia.cpp:47-60
- Line 52-53: Annual percentage (0.05 vs 0.10)
- Line 54-56: Minimum percentage calculation

### 50% of Pension Guarantee
- If the adjusted PIA using reduced first percentage falls below 50% of the government pension, use 50% of pension instead
- Formula: 
```
Minimum WEP Benefit = max(Adjusted_PIA, 0.5 × Government_Pension)
```

**Citation**: WageIndGeneral.cpp:74-83
- Line 75: `const double halfpension = 0.5 * piaData.getPubpenApp(workerData, eligYear)`
- Line 81: `if (test > piaelt)` check to apply reduced percentage or half-pension guarantee

### WEP REPEAL STATUS (Social Security Fairness Act 2025)
**IMPORTANT FINDING**: No code modifications reflecting WEP repeal were found in this codebase, despite file timestamps extending to December 29, 2025. The code still computes WEP for all applicable cases. **The repeal status should be verified with SSA's current policy documents.**

---

## 14. EARNINGS LIMITS (Wage Base)

### Annual Wage Base
- Each year has a maximum annual earnings amount subject to OASDI taxes
- This is determined by wage base legislation and indexed annually
- Example: $168,600 (2024), $176,100 (2025)

### Application in Benefit Calculation
- Recorded annual earnings in the OASDI-limited earnings record are capped at the wage base for that year
- This cap is applied **before** earnings are indexed for the AIME calculation
- Implementation: `WageBase` class with `earnLimit()` method

**Citation**: piacal.cpp:1185-1186
```
piaParams.getBaseOasdiArray().earnLimit(piaData.earnOasdiLimited, 
  piaData.earnOasdi);
```

---

## 15. PROJECTED/FUTURE BENEFIT DATES

### User Assumptions
When calculating for eligibility years beyond the last historical data year, the system uses User Assumptions for:
1. **COLA projections** (ialtbi = assumption for benefit increase)
2. **Wage projections** (ialtaw = assumption for average wage)
3. **Assumption start year** (istart = first year of assumption-based projection)

### Input Specification
- **ialtbi**: Assumption set for benefit increases (CPI projections)
  - Values 1-4 select different Trustees assumption alternatives (I, II, III, or custom)
  
- **ialtaw**: Assumption set for average wage increases
  - Values 1-4 select different Trustees assumption alternatives

- **istart**: First year for which assumptions apply
  - Line 40 of input file specifies this year
  - All years ≥ istart use projected values instead of historical data

**Citation**: UserAssumptions class (include/UserAssumptions.h, piadata/UserAssumptions.cpp)
- Line 59: `static int istart`
- Line 42-46: `ialtbi`, `ialtaw` members

### Bend Point Projection for Future Years
- Bend points for EY > last historical year use projected AWI(EY-2)
- Formula: Same as section 5 (BP(EY, i) = floor(BP(1979, i) × (AWI(EY-2) / AWI(1977)) + 0.5))
- But AWI(EY-2) is assumed/projected using ialtaw values

### COLA Application for Future Years
- Applies projected COLA percentages from ialtbi assumption set
- Same formula as section 7 but with projected COLA %

---

## 16. SPECIAL MINIMUM PIA

### Applicability
- Applicable if benefit date ≥ January 1973 (amend722)
- Computed for all beneficiary types as a comparison method
- Selected if it produces a higher PIA than the primary method

### Eligibility
- Required: Worker must have **≥ 11 years of coverage** to get special minimum PIA
- Years of coverage: Years with ≥ $20,000 in earnings (for most recent years) or adjusted thresholds for earlier years

### Formula
```
Special Minimum PIA (monthly) = Per-Year Amount × (Years of Coverage - 10)

Where per-year amounts are from special minimum tables:
- Ranges from ~$11-12 per year of excess coverage (1973-1979)
- Indexed to benefit increases (COLAs) thereafter
- Updated annually

Maximum usable years = 10 + min(20, (years_of_coverage - 10))
```

### Calculation
1. Count years of coverage using `PiaMethod::specMinYearsTotalCal()`
2. Calculate amount per year: `piaParams.specMinAmountCal(benefitDate)`
3. Apply yearly amounts: `piaParams.getSpecMinPia(benefitDate, yearsExcess)`
4. Apply COLAs from eligibility year to benefit year
5. Compare with other methods (wage-indexed, etc.)
6. Use highest result

**Citation**: SpecMin.cpp:60-115 (`SpecMin::calculate`)
- Line 82-84: Years of coverage and special min amount determination
- Line 90-110: COLA application and comparison with other methods

---

## 17. OUTPUT FIELDS (anypiab savecase)

The `savecase()` function in anypiabdoc.cpp outputs the following fields for old-age beneficiaries:

```
Format: (for non-survivor, non-PEBS calculation)
SSN | Birth Date | High PIA | High MFB | Rounded Benefit | Age | PIFC | Insurance Status

Field Descriptions:
- SSN: 9-digit Social Security Number
- Birth Date: Formatted date (MM/DD/YYYY or similar per "s" format)
- High PIA: Primary Insurance Amount (highest applicable method)
  - Maximum PIA across wage-indexed, special minimum, etc.
  - Rounded to dime, not yet COLA'd for benefit date
  
- High MFB: Maximum Family Benefit
  - Corresponds to the method used for High PIA
  - Rounded to dime
  
- Rounded Benefit: Monthly benefit paid to primary beneficiary
  - After application of ARF/DRC, all COLAs, and final dime/dollar rounding
  - This is the actual monthly payment amount
  
- Age: Age at entitlement (formatted as "YY,MM" or similar)
- PIFC: Primary Insurance Amount (for comparison to rounded benefit)
- Insurance Status: "T" = Fully Insured; "F" = Not Insured; other codes for specific insure statuses
```

**Citation**: anypiabdoc.cpp:258-304 (`AnypiabDoc::savecase`)
- Line 285-290: High PIA and MFB output
- Line 291: Rounded benefit output
- Line 296: Age output
- Line 297: PIFC output
- Line 298: Insurance status

---

## KEY FINDINGS & SURPRISES

### 1. **WEP Repeal Not Reflected in Code**
- **Finding**: Despite this being the 2025 codebase (files dated through 12/29/2025), **no modifications for Social Security Fairness Act WEP/GPO repeal were found**.
- **Code Status**: WEP is still computed for all eligible cases using the 1985+ formula (section 13).
- **Implication**: Either (a) repeal has not been implemented in OACT's internal model, or (b) the repeal may be pending implementation. **Verify with SSA policy office.**

### 2. **Dime Rounding Subtlety (1973-1981)**
- **Rule**: For years 1973-1982 (pre-1983 eligibility, pre-1982 COLAs), rounding UP uses a **0.009-cent threshold**, not the 0.5-cent rule.
- **Implication**: A PIA of $100.001 rounds UP to $100.10, but $100.000 stays at $100.00. This is stricter than standard rounding.
- **Citation**: BenefitAmount.cpp:42-45 (q = 0.009 for 1973-1982)

### 3. **COLA Rounding Each Year**
- **Finding**: COLA is not applied once at benefit date. Instead, it is applied **year by year from eligibility to benefit date**, with **rounding after each year**.
- **Implication**: This means PIA grows (and is rounded) annually, which can lead to slightly different results than applying all COLAs together.
- **Citation**: PiaMethod.cpp:265-306 (applyColas loop with per-year rounding)

### 4. **Two-Step Dime/Dollar Rounding**
- **Finding**: Benefits are rounded in two independent steps:
  1. **Dime rounding**: Applied to PIA at eligibility and COLAs (per formulas in sections 6, 7)
  2. **Dollar rounding**: Applied only for benefit dates ≥ June 1982, and only after all COLAs
- **Implication**: The dollar rounding is a **truncation** (`FLOOR`), not a round-to-nearest. This always rounds down by up to $0.99.

### 5. **Special 1999 Ad-Hoc Increase**
- **Finding**: A special 0.1% increase was applied in 1999, separate from that year's normal COLA.
- **Code**: `isApplicableCola99()` and `applyCola99()` handle this in PiaMethod.cpp:270-273
- **Implication**: Beneficiaries with eligibility year reaching 1999 or later may have received this extra 0.1% boost.

### 6. **"Born January 1" Age Attainment**
- **Finding**: Workers born January 1 attain an age on **December 31 of the prior year**, not January 1.
- **Code**: `getBirthDateMinus1()` treats January 1 as December 31 of prior year.
- **Implication**: A worker born 1/1/1960 attains age 62 on 12/31/2021, making their eligibility year **2021** (not 2022).

### 7. **Earnings Cap Applied Before Indexing**
- **Finding**: Annual earnings are capped at the wage base **before indexing**, not after.
- **Implication**: This means the indexed earnings cannot exceed the indexed wage base for that year.
- **Citation**: piacal.cpp:1185-1186 (earnLimit is called on earnOasdiLimited before indexing)

### 8. **N >= 2 Minimum Always Enforced**
- **Finding**: Even if dropout rules would reduce computation years to 0 or 1, the minimum of 2 is always applied.
- **Code**: `compPeriod.setN(2)` is enforced if N < 2 after dropout (piacal.cpp:1121-1123)
- **Implication**: AIME is never calculated using fewer than 2 years, regardless of career length.

### 9. **Delayed Retirement Credit Months End at Age 70**
- **Finding**: Delayed retirement credits are not accrued beyond age 70 (540 months after age 60).
- **Implication**: A worker who delays benefits beyond age 70 gets no additional DRC for those extra months.
- **Citation**: piaparms.cpp:1030 (credits stop at age 72 or 70, depending on context)

### 10. **MFB Bend Point Formula (4 Segments)**
- **Finding**: Unlike the PIA formula (3 segments), the MFB formula has **4 segments** with 4 different percentages (1.50, 2.72, 1.34, 1.75).
- **Implication**: This makes MFB calculation slightly more complex but follows same bend-point projection logic.
- **Citation**: bendmfb.cpp (4 base bend points), percmfb.cpp (4 percentages)

---

## ROUNDING SUMMARY TABLE

| **Context** | **Year Range** | **Direction** | **Unit** | **Rounding Detail** |
|---|---|---|---|---|
| **Indexed Earnings** | All | Nearest | $0.01 | floor(... × 100 + 0.5) / 100 |
| **Bend Points** | All | Nearest | $1 | floor(... + 0.5) |
| **PIA at Eligibility (EY)** | EY < 1983 | Up | $0.10 | If cents mod 10 ≥ 0.009, round up |
| **PIA at Eligibility (EY)** | EY ≥ 1983 | Down | $0.10 | floor(... × 10 + 0.0005) / 10 |
| **COLA Application** | Year < 1982 | Up | $0.10 | Same as EY < 1983 PIA rule |
| **COLA Application** | Year ≥ 1982 | Down | $0.10 | Same as EY ≥ 1983 PIA rule |
| **Special 1999 COLA** | 1999 only | Down | $0.10 | 1999 COLA + 0.1%, then round down to dime |
| **Monthly Benefit** | BenDate ≥ 6/82 | Down | $1 | FLOOR(dime-rounded amount) |
| **Monthly Benefit** | BenDate < 6/82 | — | — | Dime-rounded, no dollar rounding |
| **AIME** | All | Down | $1 | floor(total ÷ (N × 12)) |
| **Special Min PIA** | All | Per method | — | COLAs applied same as wage-indexed |
| **MFB** | All | Per method | — | Same dime-rounding rules as PIA |

---

## IMPLEMENTATION CHECKLIST FOR R

### Core Calculation Order
1. ✓ Determine eligibility year (age 62 attainment year)
2. ✓ Set indexing year = EY - 2
3. ✓ Index earnings (years 1951/age 21 through EY-2)
4. ✓ Keep nominal earnings (years EY-2 through last working year)
5. ✓ Cap all earnings at annual wage base
6. ✓ Calculate elapsed years = EY-1 minus (birth year + 21)
7. ✓ Apply 5-dropout rule if applicable
8. ✓ Calculate N (computation years) = elapsed - dropout, minimum 2
9. ✓ Select top N earning years (indexed + nominal combined)
10. ✓ Calculate AIME = floor(sum(top N) / (N × 12))
11. ✓ Project bend points: BP(EY, i) = floor(BP(1979) × (AWI(EY-2)/AWI(1977)) + 0.5)
12. ✓ Portion AIME into bend point segments
13. ✓ Apply formula percentages (90%, 32%, 15%)
14. ✓ Round to dime (per EY-based rule: up if EY<1983, down if EY≥1983)
15. ✓ Apply COLAs year-by-year from EY to benefit year
16. ✓ Round to dime after each COLA (per year-based rule)
17. ✓ Calculate ARF or DRC if applicable
18. ✓ Apply ARF/DRC factor to final PIA
19. ✓ Round final benefit to dollar if benefit date ≥ 6/1982
20. ✓ Compare with special minimum PIA, select highest
21. ✓ Calculate MFB (same process, 4 bend points, 4 percentages)

---

**Document Generated**: June 12, 2026
**Source Codebase**: OACT Objects 32-bit (2025 Trustees Report)
**Coverage**: Wage-Indexed Old-Age Benefit Calculation (Post-1977 Law)

