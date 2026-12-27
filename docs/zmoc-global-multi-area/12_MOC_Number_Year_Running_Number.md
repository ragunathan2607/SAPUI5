# MOC Number `MOC-<YY>-<NNNN>` – Step by Step

## Step 0 – What we are doing

| Scenario | Today | New |
|---|---|---|
| Single area | `MOC-26-A1-U2-0881` (3 digits) | `MOC-26-0881` |
| Multiple areas | `MOC-26-MULTIPLE-881` | `MOC-26-0882` |
| Global | `MOC-26-GLOBAL-881` | `MOC-26-0883` |

Decisions (from Ragu):
- **4-digit** running number: 0001–9999 per year.
- **One counter** for all scenarios and all MOC types (MOC, Alternate, Emergency).
- Year = **current year** at the first save (2 digits).
- The interval for a new year is **created automatically** when it is missing. No yearly SNRO work.
- Test MOCs in DVJ/QAS are left as they are. This question was not answered, so it is an assumption; Step 6 shows how to reset the test counter if wanted.

Objects changed (3 places, 2 objects):

| # | Object | What |
|---|---|---|
| 1 | Class `ZCL_MOC_SCOPE_SERVICE` | `GET_NUMBER_SEGMENT` returns empty, plus new method `ENSURE_NR_INTERVAL` and 2 constants |
| 2 | Enhancement `ZENH_MOC_CHANGE_REQUEST` → method `IPO_ZENH_MOC_CHANGE_REQUEST~SAVE` | 4 digits, and a call to `ENSURE_NR_INTERVAL` |
| 3 | SNRO `ZMOC_NR` | nothing by hand: the code widens existing intervals to 9999 and creates missing ones |

No change is needed in emails, workflow, the area logic or Area Manager routing. They read the area from the MOC fields, not from the number.

---

## Step 1 – Class `ZCL_MOC_SCOPE_SERVICE`: constants and the new method definition

1. SE24 → `ZCL_MOC_SCOPE_SERVICE` → **Change**.
2. Click **Public Section** (top button bar). Find the line `CLASS-METHODS get_number_segment`.
3. **Directly above** that line (inside the PUBLIC SECTION), paste:

```abap
    "! Number range object of the MOC number
    CONSTANTS gc_nr_object TYPE nrobj VALUE 'ZMOC_NR'.
    "! Highest running number per year (4 digits)
    CONSTANTS gc_nr_max    TYPE i     VALUE 9999.

    "! Creates the ZMOC_NR interval of a year when missing, or widens it to gc_nr_max
    CLASS-METHODS ensure_nr_interval
      IMPORTING iv_year      TYPE inri-toyear
                iv_interval  TYPE nrnr
      RETURNING VALUE(rv_ok) TYPE abap_bool.
```

4. Change the comment above `get_number_segment` (optional):
   `"! Middle segment of the MOC number - empty since MOC-<YY>-<NNNN>`
5. Save. Don't activate yet.

## Step 2 – Method `GET_NUMBER_SEGMENT`: always empty

1. Still in SE24, tab **Methods** → double-click `GET_NUMBER_SEGMENT`.
2. Replace the whole method with:

```abap
  METHOD get_number_segment.
    " MOC number is MOC-<YY>-<NNNN> for Single, Multiple and Global:
    " no area / unit / GLOBAL / MULTIPLE segment any more.
    " BUILD_MOC_ID skips empty parts, so the result is MOC-26-0001.
    CLEAR rv_segment.

*   Old logic (kept for rollback):
*    CASE normalize_scope( iv_scope ).
*      WHEN gc_scope-global.
*        rv_segment = gc_nr_segment-global.
*      WHEN gc_scope-multiple.
*        rv_segment = gc_nr_segment-multiple.
*      WHEN OTHERS.
*        DATA(lt_code) = VALUE string_table( ( get_location_code( iv_area_key ) )
*                                            ( get_location_code( iv_unit_key ) ) ).
*        DELETE lt_code WHERE table_line IS INITIAL.
*        rv_segment = concat_lines_of( table = lt_code sep = gc_separator ).
*    ENDCASE.
  ENDMETHOD.
```

## Step 3 – New method `ENSURE_NR_INTERVAL`

1. Tab **Methods**: the new line `ENSURE_NR_INTERVAL` appears after Step 1 (if not, press *Source Code-Based* and back). Double-click it.
2. Paste:

```abap
  METHOD ensure_nr_interval.
    " Creates the interval of iv_year (0001 - 9999) when missing,
    " or raises the upper limit of an existing interval to 9999.
    DATA: lt_interval TYPE STANDARD TABLE OF inriv,
          lt_error_iv TYPE STANDARD TABLE OF inriv,
          lv_error    TYPE c LENGTH 1,
          lv_procind  TYPE c LENGTH 1,
          lv_to       TYPE nriv-tonumber.

    lv_to = |{ gc_nr_max WIDTH = 20 ALIGN = RIGHT PAD = '0' }|.

    " 1. Quick check without lock - normal case, interval already OK
    SELECT SINGLE tonumber
      FROM nriv
      WHERE object    = @gc_nr_object
        AND nrrangenr = @iv_interval
        AND toyear    = @iv_year
      INTO @DATA(lv_cur_to).
    IF sy-subrc = 0 AND lv_cur_to >= lv_to.
      rv_ok = abap_true.
      RETURN.
    ENDIF.

    " 2. Lock the number range object
    CALL FUNCTION 'NUMBER_RANGE_ENQUEUE'
      EXPORTING
        object           = gc_nr_object
      EXCEPTIONS
        foreign_lock     = 1
        object_not_found = 2
        system_failure   = 3
        OTHERS           = 4.
    IF sy-subrc <> 0.
      RETURN.        " another user is creating it right now
    ENDIF.

    " 3. Read again under the lock (another user may have just created it)
    SELECT SINGLE tonumber, nrlevel
      FROM nriv
      WHERE object    = @gc_nr_object
        AND nrrangenr = @iv_interval
        AND toyear    = @iv_year
      INTO @DATA(lws_nriv).
    IF sy-subrc = 0.
      IF lws_nriv-tonumber >= lv_to.
        rv_ok = abap_true.
      ELSE.
        lv_procind = 'U'.        " widen the existing interval, keep its level
      ENDIF.
    ELSE.
      lv_procind = 'I'.          " insert a new interval for this year
      CLEAR lws_nriv-nrlevel.
    ENDIF.

    IF lv_procind IS NOT INITIAL.
      lt_interval = VALUE #( ( nrrangenr  = iv_interval
                               toyear     = iv_year
                               fromnumber = |{ 1 WIDTH = 20 ALIGN = RIGHT PAD = '0' }|
                               tonumber   = lv_to
                               nrlevel    = lws_nriv-nrlevel
                               procind    = lv_procind ) ).

      CALL FUNCTION 'NUMBER_RANGE_INTERVAL_UPDATE'
        EXPORTING
          object           = gc_nr_object
        IMPORTING
          error_occured    = lv_error
        TABLES
          error_iv         = lt_error_iv
          interval         = lt_interval
        EXCEPTIONS
          object_not_found = 1
          OTHERS           = 2.

      IF sy-subrc = 0 AND lv_error IS INITIAL.
        CALL FUNCTION 'NUMBER_RANGE_UPDATE_CLOSE'
          EXPORTING
            object                 = gc_nr_object
          EXCEPTIONS
            no_changes_made        = 1
            object_not_initialized = 2
            OTHERS                 = 3.
        rv_ok = xsdbool( sy-subrc = 0 ).
      ENDIF.
    ENDIF.

    " 4. Release the lock
    CALL FUNCTION 'NUMBER_RANGE_DEQUEUE'
      EXPORTING
        object           = gc_nr_object
      EXCEPTIONS
        object_not_found = 1
        OTHERS           = 2.
  ENDMETHOD.
```

3. **Activate** the class (Ctrl+F3). Fix any syntax error before going on.

> If the check shows *"INRIV-NRLEVEL type incompatible"*, write `nrlevel = CONV #( lws_nriv-nrlevel )`.

## Step 4 – Enhancement `ZENH_MOC_CHANGE_REQUEST` → method `SAVE`

1. SE19 → **Enhancement Implementation** `ZENH_MOC_CHANGE_REQUEST` → **Change**. Or, in SE80, open package ZMOC → Enhancements → `ZENH_MOC_CHANGE_REQUEST` → double-click `IPO_ZENH_MOC_CHANGE_REQUEST~SAVE`.
2. Make **4 small edits**:

**4a – Modification history** (header comment block, after the last history line):

```abap
*&            | <date>     | <developer>  | MOC number MOC-<YY>-<NNNN>:      *
*&            |            |              | no area segment, 4 digits, year  *
*&            |            |              | interval created automatically   *
*&---------------------------------------------------------------------------*
```

**4b – 4 digits** (in the `DATA:` block). Change:

```abap
      lwg_number    TYPE n LENGTH 3,
```
to
```abap
      lwg_number    TYPE n LENGTH 4,
```

**4c – Length check** (block `First Save`). Change `iv_sequence = '000'` to `iv_sequence = '0000'`:

```abap
           zcl_moc_scope_service=>build_moc_id( iv_year     = lwg_year+2(2)
                                                iv_segment  = lwv_segment
                                                iv_sequence = '0000' ) ) = abap_false.
```

**4d – Create the year interval when missing.** Find these lines:

```abap
      DATA(lwv_nr_interval) = zcl_moc_scope_service=>get_number_range_interval( lws_root-z_moc_scope ).

      CALL FUNCTION 'NUMBER_GET_NEXT'
```

Insert the 2 new lines **between** them:

```abap
      DATA(lwv_nr_interval) = zcl_moc_scope_service=>get_number_range_interval( lws_root-z_moc_scope ).

*     Year interval of ZMOC_NR: created / widened to 9999 automatically
      zcl_moc_scope_service=>ensure_nr_interval( iv_year     = lwg_year
                                                 iv_interval = lwv_nr_interval ).

      CALL FUNCTION 'NUMBER_GET_NEXT'
```

3. Nothing else in SAVE changes:
   - `lwg_year = sy-datum+0(4)` already gives the current year.
   - `lwg_year+2(2)` already gives `26`.
   - The **Edit Save** part (`ELSE` branch, `rebuild_moc_id`) can stay: with an empty segment it rebuilds `MOC-26-0881` → `MOC-26-0881` (no change). An old test number such as `MOC-26-A1-U2-742` becomes `MOC-26-742` at its next edit save.
4. **Activate** the enhancement implementation.

## Step 5 – SNRO `ZMOC_NR`

Nothing to maintain by hand, in any system:
- The current intervals (2026 and 2027, 001–999) are widened to 9999 automatically at the first MOC save of that year.
- The interval of a new year (2028, 2029, …) is created at the first MOC of that year.

Check after the first test (Step 7): SNRO → `ZMOC_NR` → **Intervals** (glasses icon) → year 2026 shows `To number 9999`.

## Step 6 – (Optional) restart the test counter in DVJ/QAS

Only if Ragu wants test MOCs to start again at 0001: SNRO → `ZMOC_NR` → **Intervals** → change (pencil) → year 2026 → set **Current number** to `0` → Save. Never do this in PRD after go-live.

## Step 7 – Transport

One workbench TR with:
- class `ZCL_MOC_SCOPE_SERVICE`
- enhancement implementation `ZENH_MOC_CHANGE_REQUEST`

No customizing TR is needed, because the intervals are not transported.

## Step 8 – Tests (DVJ, client 130)

| # | Test | Expected |
|---|---|---|
| 1 | Create a Single-area MOC → Save | Number `MOC-26-NNNN` (4 digits, no area) |
| 2 | Create a Multiple-area MOC → Save | `MOC-26-NNNN`, next number of the same counter |
| 3 | Create a Global MOC → Save | `MOC-26-NNNN`, next number |
| 4 | Create Alternate and Emergency MOCs | Same series, next numbers |
| 5 | Edit MOC from test 1, change area → Save | Number unchanged |
| 6 | SNRO → ZMOC_NR → Intervals | 2026: To number `9999` |
| 7 | SE24 → `ZCL_MOC_SCOPE_SERVICE` → F8 → `ENSURE_NR_INTERVAL` with `IV_YEAR = 2030`, `IV_INTERVAL = 01` | `RV_OK = X`; SNRO shows a new interval 2030, 0001–9999 |
| 8 | SNRO: delete the 2030 test interval again | Clean-up |
| 9 | MOC Owner email, workflow, Area Manager approval of the new MOC | Work as before, showing the new number |

## Step 9 – Notes

- After go-live, the first PRD MOC of 2026 is `MOC-26-0001`; the first MOC of 2027 is `MOC-27-0001`.
- At most 9,999 MOCs per year; after that, save shows the error *"MOC number range error"*.
- The constants `gc_nr_segment-global/multiple` and the method `GET_LOCATION_CODE` are no longer used for the number. They stay in the class (harmless) so the change can be rolled back.
- Example numbers in guides 01–03, 06 and 11 refer to the old format.
