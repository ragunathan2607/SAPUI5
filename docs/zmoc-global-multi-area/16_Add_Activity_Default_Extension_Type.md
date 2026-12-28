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

How it works: when the popup opens, FPM calls `GET_DATA` with event `FPM_OPEN_DIALOG`. After the standard code has run, our post-exit puts *Z21* into the Type filter, unless the user has entered a different type. It then raises the standard **Go** event, so SAP's own search runs with that filter (same *create* authorization check) and fills the list. **OK** works exactly as after a manual Go.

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
*&               and run the search at once (no "Go" needed)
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

*   2. "Press Go" for the user: FPM runs this event right after the
*      popup is open, so the standard search runs with Type = Z21 and
*      the standard code fills the list (no loop: this post-exit only
*      acts on FPM_OPEN_DIALOG, the search event is FPM_EXECUTE_SEARCH)
    cl_fpm_factory=>get_instance( )->raise_event_by_id(
      iv_event_id = if_fpm_guibb_search=>fpm_execute_search ).
```

Why not fill the list directly in the post-exit: when the popup opens, FPM shows the filter values from `GET_DATA` but builds the result list only after a search event. So the list stayed empty even though `ET_RESULT_LIST` was filled. Raising the **Go** event (`FPM_EXECUTE_SEARCH`) runs SAP's own search: the feeder's `PROCESS_EVENT` runs `SEARCH_ACTIVITY_TEMPLATES` with the Z21 filter, then `GET_DATA` returns the list.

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

> **If the list is still empty:** set a breakpoint in `/MOC/CL_UIFDR_ACT_ADD_TEMPL` → `IF_FPM_GUIBB_SEARCH~PROCESS_EVENT` and open the popup.
> - **Not reached with `FPM_EXECUTE_SEARCH`:** the event was raised before the popup was ready. Move the raise into a **post-exit of `PROCESS_EVENT`** with `CHECK io_event->mv_event_id = 'FPM_OPEN_DIALOG'.`, the same call, and keep part 1 in `GET_DATA`.
> - **Reached, but `IT_FPM_SEARCH_CRITERIA` has an empty ACTTYPE:** the filter wasn't taken over yet. Tell me what you see and I'll adjust the code.

Transport: enhancement implementation `ZENH_MOC_ADD_ACT_DEF_TYPE` on a workbench TR (can go with the TR of guide 15).
