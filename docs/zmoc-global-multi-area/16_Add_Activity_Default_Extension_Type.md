# Add Activity popup – default Type "Temporary MOC Closure Date Extension" 

## Step 0 – What we are doing

On the MOC screen → Activities → **Add**, the popup *Search for an Activity from Template* opens with empty filters. The user has to pick **Type = Temporary MOC Closure Date Extension** (Z21) every time.

New: when the popup opens from the **MOC (issue) screen**, the Type filter is already set to **Temporary MOC Closure Date Extension**. The list already shows `ZMOC_CL_EX`, so the user selects it and clicks **OK**, with no **Go** needed. The user can still clear the filter to add any other activity.

The add from inside an activity is not changed, because the activity screen is a custom component and doesn't use this popup.

| What | Object |
|---|---|
| Popup (search GUIBB) | configuration `/MOC/S_ACT_ADD_TEMPL` |
| Feeder class | `/MOC/CL_UIFDR_ACT_ADD_TEMPL` |
| Our change | new **pre-exit + post-exit** on method `IF_FPM_GUIBB_SEARCH~GET_DATA` (class enhancement `ZENH_MOC_ADD_ACT_DEF_TYPE`) |

How it works: when the popup opens, FPM calls `GET_DATA` with event `FPM_OPEN_DIALOG`. After the standard code has run, our post-exit puts *Z21* into the Type filter, unless the user has entered a different type. A **pre-exit** on the same method fills the result list before the standard code hands it to the popup (see the end of Step 1).

> No-code alternative (per user only): in the popup, set Type, then use **Standard \* → Save As**, give it a name and tick **Set as Default**. This works only for the user who saves it. The code below works for everybody.

---

## Step 1 – Create the post-exit

1. **SE24** → class `/MOC/CL_UIFDR_ACT_ADD_TEMPL` → **Display**.
2. Menu **Class → Enhance**.
3. Enhancement implementation: name `ZENH_MOC_ADD_ACT_DEF_TYPE`, text `Add activity popup: default type Z21`, package `ZMOC`, your workbench TR.
4. Tab **Methods** → put the cursor on the line **`IF_FPM_GUIBB_SEARCH~GET_DATA`**.
5. Menu **Edit → Enhancement Operations → Insert Post-Method**.
6. Click the button in the *Post-Exit* column → the editor opens `IPO_ZENH_MOC_ADD_ACT_DEF_TYPE~GET_DATA`.
   In a post-method the standard exporting parameters are **changing**, so `EV_SEARCH_CRITERIA_CHANGED` and `CT_FPM_SEARCH_CRITERIA` can both be set.
7. Paste between `METHOD ...` and `ENDMETHOD.`:

```abap
*"----------------------------------------------------------------------*
*& Description : Add Activity popup on the MOC: default the filter
*&               Type = Z21 (Temporary MOC Closure Date Extension)
*"----------------------------------------------------------------------*
    CONSTANTS:
      lc_attr_type TYPE string       VALUE 'ACTTYPE',
      lc_ext_type  TYPE /moc/acttype VALUE 'Z21'.

    DATA: ls_crit   LIKE LINE OF ct_fpm_search_criteria,
          lwv_found TYPE abap_bool.

    FIELD-SYMBOLS <ls_crit> LIKE LINE OF ct_fpm_search_criteria.

*   Only when the popup opens. (MV_AS_CHILD is not checked: in this
*   system the MOC "Add" popup is configured with AS_CHILD = X too)
    CHECK io_event->mv_event_id = 'FPM_OPEN_DIALOG'.

*   1. Type filter: the filter bar always sends a row for every visible
*      field, with an EMPTY value when nothing is entered.
*      - row with another type entered by the user -> keep, do nothing
*      - row empty (or Z21)                       -> set Z21
*      - no row                                    -> add one
    LOOP AT ct_fpm_search_criteria ASSIGNING <ls_crit>
         WHERE search_attribute = lc_attr_type.
      lwv_found = abap_true.
      IF <ls_crit>-low IS NOT INITIAL AND <ls_crit>-low <> lc_ext_type.
        RETURN.                              " user chose another type
      ENDIF.
      <ls_crit>-operator = if_fpm_guibb_search=>gc_operators-is.
      <ls_crit>-low      = lc_ext_type.
    ENDLOOP.

    IF lwv_found = abap_false.
      ls_crit-search_attribute = lc_attr_type.
      ls_crit-operator         = if_fpm_guibb_search=>gc_operators-is.
      ls_crit-low              = lc_ext_type.
      APPEND ls_crit TO ct_fpm_search_criteria.
    ENDIF.
    ev_search_criteria_changed = abap_true.
```

**Automatic search (no Go) – pre-exit on the same method.** A test in DVJ showed that after one manual **Go**, every later **Add** shows the list at once. The feeder keeps the last result in its attribute `MT_RESULT`, and the standard `GET_DATA` hands `MT_RESULT` to the popup when it opens. So we fill `MT_RESULT` **before** the standard code runs, in a **pre-exit** of the same method.

1. Same class enhancement `ZENH_MOC_ADD_ACT_DEF_TYPE` → tab **Methods** → cursor on `IF_FPM_GUIBB_SEARCH~GET_DATA` → **Edit → Enhancement Operations → Insert Pre-Method**.
2. Click the button in the *Pre-Exit* column → editor `IPR_ZENH_MOC_ADD_ACT_DEF_TYPE~GET_DATA`.
3. Paste:

```abap
*"----------------------------------------------------------------------*
*& Description : Add Activity popup on the MOC: run the Z21 search
*&               before the standard GET_DATA, which then hands
*&               MT_RESULT to the popup (= list shown without "Go")
*"----------------------------------------------------------------------*
    CONSTANTS:
      lc_attr_type TYPE string       VALUE 'ACTTYPE',
      lc_ext_type  TYPE /moc/acttype VALUE 'Z21',
      lc_max_hits  TYPE i            VALUE 100.

    DATA: lt_act_r  TYPE rsdsselopt_t,
          lt_empty  TYPE rsdsselopt_t,
          lt_found  TYPE /iam/if_config_access_act=>tt_result_fields,
          ls_found  TYPE /iam/if_config_access_act=>ts_result_fields,
          ls_result TYPE /moc/s_ui_activity_template,
          lt_result TYPE /moc/t_ui_activity_template.

    CHECK io_event->mv_event_id = 'FPM_OPEN_DIALOG'.

*   User entered another type -> leave the list as it is
    READ TABLE ct_fpm_search_criteria INTO DATA(ls_crit)
         WITH KEY search_attribute = lc_attr_type.
    IF sy-subrc = 0 AND ls_crit-low IS NOT INITIAL
                    AND ls_crit-low <> lc_ext_type.
      RETURN.
    ENDIF.

*   Same standard search as "Go" (same create-authorization check)
    APPEND VALUE #( sign = 'I' option = 'EQ' low = lc_ext_type ) TO lt_act_r.
    TRY.
        /iam/cl_act_template_search=>search_activity_templates(
          EXPORTING
            iv_application         = /iam/if_appl_c=>sc_application-moc
            iv_max_num_results     = lc_max_hits
            it_act_templ_selection = lt_empty
            it_templdesc_selection = lt_empty
            it_act_type_selection  = lt_act_r
            it_code_selection      = lt_empty
            it_codegroup_selection = lt_empty
            iv_auth_actvt          = /iam/if_activity_authority=>sc_activity_actvt-create
            iv_issue_type          = core_object->get_cr_type( )
          IMPORTING
            et_act_template_result = lt_found ).
      CATCH /iam/cx_iam_config.
        RETURN.                         " user can still press Go
    ENDTRY.

    LOOP AT lt_found INTO ls_found.
      CLEAR ls_result.
      ls_result-activity_template = ls_found-act_template.
      ls_result-description       = ls_found-act_template_desc.
      ls_result-acttype           = ls_found-acttype.
      ls_result-acttype_desc      = ls_found-acttype_desc.
      APPEND ls_result TO lt_result.
    ENDLOOP.

*   Standard GET_DATA continues with: et_result_list = mt_result
    core_object->mt_result = lt_result.
```

4. **Activate** the enhancement implementation.

Now the method has both exits: the **pre-exit** fills the list (`MT_RESULT`), and the **post-exit** sets the Type filter. Because the search runs on every open, the list is fresh each time, even for another MOC type in the same session.

> **Known limit (DVJ test):** the pre-exit fills the list correctly (`MT_RESULT` holds `ZMOC_CL_EX`). On the **first** Add of a browser session, though, the FPM search component sees the same result as "previous" and doesn't refresh its table (`LV_UPDATE_RESULT` stays blank). So the very first Add of a session still needs one **Go**; every later Add shows the fresh list without Go.

8. **Save** and **Activate** (activate the enhancement implementation itself as well).

---

## Step 2 – Test

| # | Test | Expected |
|---|---|---|
| 1 | Temporary MOC → Activities → **Add** | Popup opens with Type = *Temporary MOC Closure Date Extension* |
| 2 | First Add in a new browser session | Click **Go** once → `ZMOC_CL_EX` → **OK** |
| 2a | Next Add (same or another MOC) | List already shows `ZMOC_CL_EX`, no Go → **OK** |
| 3 | Popup again → remove the Type filter → **Go** | All templates shown, any can be added |
| 4 | Permanent MOC → **Add** → `ZMOC_CL_EX` → OK | Error *"Extension activity cannot be added as the MOC category is Permanent"* (guide 15) |
| 5 | User with an own default variant that has a Type filter | Own variant is kept, no change |

> If the popup opens without the filter: open it with **Ctrl+Shift+right-click → Technical Help**. Check that the configuration is `/MOC/S_ACT_ADD_TEMPL` and the feeder is `/MOC/CL_UIFDR_ACT_ADD_TEMPL`. If the feeder class is different, put the post-exit on that class.

Transport: enhancement implementation `ZENH_MOC_ADD_ACT_DEF_TYPE` on a workbench TR (can go with the TR of guide 15).
