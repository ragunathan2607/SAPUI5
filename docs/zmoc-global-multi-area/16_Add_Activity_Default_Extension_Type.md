# Add Activity popup – default Type "Temporary MOC Closure Date Extension" and auto search

## Step 0 – What we are doing

On the MOC screen → Activities → **Add**, the popup *Search for an Activity from Template* opens with empty filters. The user has to pick **Type = Temporary MOC Closure Date Extension** (Z21) every time.

New: when the popup opens from the **MOC (issue) screen**, the Type filter is already set to **Temporary MOC Closure Date Extension**. The result list is already filled, so the user just selects `ZMOC_CL_EX` and clicks **OK**, with no **Go** needed. The user can still clear the filter to add any other activity.

The add from inside an activity is not changed, because the activity screen is a custom component and doesn't use this popup.

| What | Object |
|---|---|
| Popup (search GUIBB) | configuration `/MOC/S_ACT_ADD_TEMPL` |
| Feeder class | `/MOC/CL_UIFDR_ACT_ADD_TEMPL` |
| Our change | new **post-exit** on method `IF_FPM_GUIBB_SEARCH~GET_DATA` (class enhancement `ZENH_MOC_ADD_ACT_DEF_TYPE`) |

How it works: when the popup opens, FPM calls `GET_DATA` with event `FPM_OPEN_DIALOG`. After the standard code has run, our post-exit puts *Z21* into the Type filter, unless the user has entered a different type. It then runs the same standard search that **Go** runs (`/IAM/CL_ACT_TEMPLATE_SEARCH`, with the same *create* authorization check) and puts the result into the list. The feeder keeps the result, so **OK** adds the selected template exactly as after Go.

> No-code alternative (per user only): in the popup, set Type, then use **Standard \* → Save As**, give it a name and tick **Set as Default**. This works only for the user who saves it. The code below works for everybody.

---

## Step 1 – Create the post-exit

1. **SE24** → class `/MOC/CL_UIFDR_ACT_ADD_TEMPL` → **Display**.
2. Menu **Class → Enhance**.
3. Enhancement implementation: name `ZENH_MOC_ADD_ACT_DEF_TYPE`, text `Add activity popup: default type Z21`, package `ZMOC`, your workbench TR.
4. Tab **Methods** → put the cursor on the line **`IF_FPM_GUIBB_SEARCH~GET_DATA`**.
5. Menu **Edit → Enhancement Operations → Insert Post-Method**.
6. Click the button in the *Post-Exit* column → the editor opens `IPO_ZENH_MOC_ADD_ACT_DEF_TYPE~GET_DATA`.
   In a post-method the standard exporting parameters are **changing**, so `EV_SEARCH_CRITERIA_CHANGED`, `ET_RESULT_LIST` and `CT_FPM_SEARCH_CRITERIA` can all be set. The private attributes and methods of the class (`MT_RESULT`, `GET_CR_TYPE`) are reached with `core_object->`.
7. Paste between `METHOD ...` and `ENDMETHOD.`:

```abap
*"----------------------------------------------------------------------*
*& Description : Add Activity popup on the MOC: default the filter
*&               Type = Z21 (Temporary MOC Closure Date Extension)
*&               and show the result at once (no "Go" needed)
*"----------------------------------------------------------------------*
    CONSTANTS:
      lc_attr_type TYPE string       VALUE 'ACTTYPE',
      lc_ext_type  TYPE /moc/acttype VALUE 'Z21',
      lc_max_hits  TYPE i            VALUE 100.

    DATA: ls_crit     LIKE LINE OF ct_fpm_search_criteria,
          lt_act_r    TYPE rsdsselopt_t,
          lt_empty    TYPE rsdsselopt_t,
          lt_found    TYPE /iam/if_config_access_act=>tt_result_fields,
          ls_found    TYPE /iam/if_config_access_act=>ts_result_fields,
          ls_result   TYPE /moc/s_ui_activity_template,
          lt_result   TYPE /moc/t_ui_activity_template,
          lwv_found   TYPE abap_bool.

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

*   2. Run the same search as "Go" (same standard API, same
*      authorization check), for type Z21 only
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
        RETURN.     " filter is still set, user can press Go
    ENDTRY.

    LOOP AT lt_found INTO ls_found.
      CLEAR ls_result.
      ls_result-activity_template = ls_found-act_template.
      ls_result-description       = ls_found-act_template_desc.
      ls_result-acttype           = ls_found-acttype.
      ls_result-acttype_desc      = ls_found-acttype_desc.
      APPEND ls_result TO lt_result.
    ENDLOOP.

*   3. Hand the result to the popup (feeder keeps it for OK)
    core_object->mt_result = lt_result.
    et_result_list         = lt_result.
```

**If the list is still empty** although the debugger shows rows in `ET_RESULT_LIST` at the end of the post-method, the popup doesn't take results at open time in your release. Then replace part 2 and part 3 (from `APPEND VALUE #( sign = 'I'` to the end) with this single statement. It asks FPM to press **Go** for the user, and the standard search then runs with the Z21 filter:

```abap
*   2. Let FPM run the standard search ("Go") right after the popup opens
    cl_fpm_factory=>get_instance( )->raise_event_by_id(
      if_fpm_guibb_search=>fpm_execute_search ).
```

8. **Save** and **Activate** (activate the enhancement implementation itself as well).

---

## Step 2 – Test

| # | Test | Expected |
|---|---|---|
| 1 | Temporary MOC → Activities → **Add** | Popup opens with Type = *Temporary MOC Closure Date Extension* |
| 2 | Without clicking Go | List already shows `ZMOC_CL_EX` → select → **OK** → activity added |
| 3 | Popup again → remove the Type filter → **Go** | All templates shown, any can be added |
| 4 | Permanent MOC → **Add** → `ZMOC_CL_EX` → OK | Error *"Extension activity cannot be added as the MOC category is Permanent"* (guide 15) |
| 5 | User with an own default variant that has a Type filter | Own variant is kept, no change |

> If the popup opens without the filter: open it with **Ctrl+Shift+right-click → Technical Help**. Check that the configuration is `/MOC/S_ACT_ADD_TEMPL` and the feeder is `/MOC/CL_UIFDR_ACT_ADD_TEMPL`. If the feeder class is different, put the post-exit on that class.

Transport: enhancement implementation `ZENH_MOC_ADD_ACT_DEF_TYPE` on a workbench TR (can go with the TR of guide 15).
