# Z34 Pre-PSSR Action – Step-by-Step Build Guide

System DVJ, client 130 (S/4HANA 2023, release 758). Package ZMOC. All changes are **additive**: existing Z09/Z11 behaviour is kept.

## 0. What this build does

| # | Requirement (your answers) | How it is met |
|---|---|---|
| 1 | New action type **Z34 – Pre-PSSR action**, template **ZPSSRAI**, partner role **ZMOC_PRE** (already created by you) | Used as-is. No group activity. |
| 2 | Z34 shows in the action-type dropdown (raise against question **and** custom component), always, also after PSSR | One TVARVC line. Both popups (ZMOC_SWITCH_COMP, ZMOC_SUBACT_COMP) read TVARVC. |
| 3 | PSSR can be edited only when **all** Z34 actions are Completed | 5 lines in ZMOC_ACT_CONFIG + fix in the Edit gate and the Notify gate. |
| 4 | Notify trigger same as Z09 | Z34 actions (lcycle 01) are notified together with ZPSAI on approval of Z06 (ZPREACT = NO) / Z19. |
| 5 | Email same as Z09, own wording; MOC owner gets one mail when **all** Z34 are complete | 2 rows in ZMOC_NOTF_TBL, 2 new SO10 texts, small additions in ZMOC_CL_ACT_NOTIFICATION. |
| 6 | Gate for all PSSR templates | ZPSSR, ZALT_PSSR, ZPCS_PSSR, ZTLR_PSSR, ZBLD_PSSR. |
| 7 | Z34 switchable with Z09 / Z11 | Optional target type added to ZMOC_ACTIVITY_SWITCH; the switch popup lets the user pick the target. |
| 8 | Admin bypass | Kept (ZMOC_CHK_ADMIN_ROLE). |
| – | Workflow | **No change.** WS99500122 starts on event NOTIFY/UNREJECT for any activity type, so Z34 gets the same workflow mails as Z09. |

**Where a Z34 action sits in the activity tree.** There is no group activity, so:

- If it is raised from an activity (custom component), it sits under that activity.
- If it is raised against a question on the MOC initial screen (pending action), it sits under the Pre-Startup group (ZPRESTUP), the same place as Z09.

The gates and emails work on the **type Z34**, not on the parent, so the parent only affects where the action shows in the tree.

### Object list

| Step | Object | Type | Change |
|---|---|---|---|
| 1 | TVARVC ZMOC_ACTION_ACT_TYPE | Config | +1 line |
| 2 | ZMOC_ACT_CONFIG | Config (SM30) | +5 rows |
| 3 | ZMOC_NOTF_TBL | Config (SM30) | +2 rows |
| 4 | SO10 texts | Config | +2 texts |
| 5 | ZMOC_SUBACTIVITY_CREATE_ALL | FM | Z34 branch |
| 6 | ZCL_MOC_PEND_ACTION=>GET_PARENT_KEY | Method | Z34 line |
| 7 | ZENH_MOC_FLDS_VISIB_VALD (Edit gate) | Enhancement | Check all required activities |
| 8 | ZENH_MOC_ACT_NOTIFY (Notify gate) | Enhancement | Check all required activities |
| 9 | ZMOC_CL_ACT_NOTIFICATION | Class | Z34 next to Z09 |
| 10 | ZENH_MOC_PRE_GATE_ACT and ZMOC_CL_ACTIVITY_WF_CONNECT=>SEND_EMAIL_INBOX | Enhancement / Method | Also notify ZPSSRAI |
| 11 | ZMOC_ACTIVITY_SWITCH, ZMOC_CL_AC_SWICH, ZMOC_SWITCH_COMP, ZENH_MOC_ACT_TBL_COL_HIDE | FM / Class / WD / Enhancement | Switch with Z34 |

Use one workbench TR for code and one customizing TR for table entries (TVARVC goes on a workbench TR if your TVARVC is transported that way today).

---

## Step 1 – TVARVC: add Z34 to the dropdown

1. Run transaction **STVARV**.
2. Tab **Selection Options**, find **ZMOC_ACTION_ACT_TYPE**, double-click it.
3. You see two lines: Z09 → ZPSAI and Z11 → ZPAI. Add one line with the **same Sign/Option as the Z09 line**:

| Sign | Option | Low | High |
|---|---|---|---|
| I | EQ (copy from the Z09 line) | Z34 | ZPSSRAI |

4. Save and assign the TR.

**Check:** SE16N → **/IAM/C_ACTIVTYPT** → APPLICATION = MOC, ACTIVITY_TYPE = ZPSSRAI, LANGU = EN must return "Pre-PSSR action". The dropdown text comes from here; if it is missing, the dropdown shows "Z34" only.

---

## Step 2 – ZMOC_ACT_CONFIG: rules for all PSSR templates

How a row reads: **Acty Temp.** can be **edited / notified** only when **Activity R** of the same MOC has status **Lifecycle**. If Activity R does not exist in that MOC, the row is skipped.

All 5 PSSR templates need the same 4 rules. A MOC has only one PSSR variant (ZPSSR, or ZALT_PSSR, or a sub-type ZPCS/ZTLR/ZBLD_PSSR from TVARVC), so rows for the other variants are simply skipped.

| # | Acty Temp. | Activity R | Lifecycle | Today |
|---|---|---|---|---|
| 1 | ZPSSR | ZG1_APP | Approved (07) | exists |
| 2 | ZPSSR | ZPG_APP | Approved (07) | exists |
| 3 | ZPSSR | **ZPSSRAI** | Completed (09) | **NEW** |
| 4 | ZALT_PSSR | ZG1_APP | Approved (07) | exists |
| 5 | ZALT_PSSR | ZPG_APP | Approved (07) | exists |
| 6 | ZALT_PSSR | **ZPSSRAI** | Completed (09) | **NEW** |
| 7 | ZPCS_PSSR | ZG1_APP | Approved (07) | **NEW** |
| 8 | ZPCS_PSSR | ZPG_APP | Approved (07) | **NEW** |
| 9 | ZPCS_PSSR | **ZPSSRAI** | Completed (09) | **NEW** |
| 10 | ZTLR_PSSR | ZG1_APP | Approved (07) | **NEW** |
| 11 | ZTLR_PSSR | ZPG_APP | Approved (07) | **NEW** |
| 12 | ZTLR_PSSR | **ZPSSRAI** | Completed (09) | **NEW** |
| 13 | ZBLD_PSSR | ZG1_APP | Approved (07) | **NEW** |
| 14 | ZBLD_PSSR | ZPG_APP | Approved (07) | **NEW** |
| 15 | ZBLD_PSSR | **ZPSSRAI** | Completed (09) | **NEW** |
| 16 | ZPRESTUP | ZPSSR | Completed (09) | exists |
| 17 | ZPRESTUP | ZALT_PSSR | Completed (09) | **NEW** |
| 18 | ZPRESTUP | ZPCS_PSSR | Completed (09) | **NEW** |
| 19 | ZPRESTUP | ZTLR_PSSR | Completed (09) | **NEW** |
| 20 | ZPRESTUP | ZBLD_PSSR | Completed (09) | **NEW** |

- Rows 3, 6, 9, 12 and 15 are the Z34 rule: PSSR waits for **all** Pre-PSSR actions.
- Rows 7, 8, 10, 11, 13 and 14 give the sub-type PSSRs the same approval gate that ZPSSR and ZALT_PSSR already have. This mirrors ZIRA_PCS/TLR/BLD, which already copy the ZIRA rule. ZG1_APP exists only when ZPREACT = YES; otherwise that row is skipped automatically.
- Rows 17–20 give the Pre-Startup group the same rule (it waits for PSSR Completed) for every PSSR variant, not only ZPSSR.

Steps: **SM30** → ZMOC_ACT_CONFIG → Maintain → New Entries → enter the NEW rows → Save → customizing TR.

> This table is read by **both** gates: Edit (Step 7) and Notify (Step 8). So while any Z34 is open, PSSR can be neither edited nor notified, except by admins. A MOC with no Z34 is not affected. No code change is needed per template: the gates are fully table-driven. The code changes in Steps 7 and 8 make them check **every** activity of the required template (needed because a MOC can have many Z34) and accept Cancelled where Completed is required.

---

## Step 3 – ZMOC_NOTF_TBL: email rows for Z34

SM30 → **ZMOC_NOTF_TBL** → New Entries (copy the Z09 rows with the copy icon, then change):

| ZEVENT | ZACT_TYPE | ZPART_ROLE | ZTEXT_ID | ZSUBJECT | ACTIVE |
|---|---|---|---|---|---|
| NOTIFY | Z34 | ZMOC_PRE | ZMOC_ACT_NOTIFY_Z34_PRE_HTM | &TYPE& \| Pre-PSSR Action - &ACT_NAME& Required \| &MOC_NO& | X |
| COMPLETE | Z34 | ZMOC_OWN | ZMOC_ACT_COMPLETE_Z34_HTM | &TYPE& \| Pre-PSSR Action Items Completed \| &MOC_NO& | X |

- **NOTIFY** goes to the Z34 assignee (partner role ZMOC_PRE), the same as Z09.
- **COMPLETE** goes to the MOC Owner **once**, when the last Z34 of the MOC is completed (Step 9 adds the "all done" check).

---

## Step 4 – SO10: two new mail texts

Easiest way: copy the Z09 texts, then change the wording.

1. Run **SO10**.
2. Text name **ZMOC_ACT_NOTIFY_Z11_PRE_HTM**, Text ID **ST**, Language **EN** → menu **Text → Copy** (or Display, select all, copy).
   - Target name **ZMOC_ACT_NOTIFY_Z34_PRE_HTM**.
3. Do the same from **ZMOC_ACT_COMPLETE_Z09_HTM1** → **ZMOC_ACT_COMPLETE_Z34_HTM**.
4. In both new texts change only the words:
   - "Pre Startup Action" → "Pre-PSSR Action"
   - "Pre-Startup Action Items" → "Pre-PSSR Action Items"
   - Keep every `&...&` placeholder and the HTML tags exactly as they are.
5. Save. SO10 texts are not transported automatically: use **Text → Transport** (program RSTXTRAN) to put them on your TR.

If you prefer to type the texts, use this content (the placeholders are the ones BUILD_HTML already replaces).

**ZMOC_ACT_NOTIFY_Z34_PRE_HTM**
```html
<p>Dear User,</p>
<p>A <b>Pre-PSSR Action</b> has been assigned to you for MOC <b>&MOC_NUMBER&</b> - &MOC_TITLE&.</p>
<table border="1" cellpadding="4" cellspacing="0">
<tr><td><b>Action ID</b></td><td>&ACT_ID&</td></tr>
<tr><td><b>Action</b></td><td>&ACT_NAME&</td></tr>
<tr><td><b>Description</b></td><td>&LONG_DESC&</td></tr>
<tr><td><b>Due Date</b></td><td>&DUE_DATE&</td></tr>
<tr><td><b>Area / Unit</b></td><td>&AREA& / &UNIT&</td></tr>
<tr><td><b>MOC Owner</b></td><td>&MOC_OWNER&</td></tr>
</table>
<p>This action must be completed before the PSSR can be performed.</p>
<p>Please open the MOC here: &LINK&</p>
<p>&COMMENTS&</p>
<p>Regards,<br>MOC System</p>
```

**ZMOC_ACT_COMPLETE_Z34_HTM**
```html
<p>Dear &MOC_OWNER&,</p>
<p>All <b>Pre-PSSR Action Items</b> of MOC <b>&MOC_NUMBER&</b> - &MOC_TITLE& are completed.</p>
<p>The PSSR activity can now be edited.</p>
<p>Last completed action: &ACT_ID& - &ACT_NAME& (completed by &COM_BY& on &COM_DATE&).</p>
<p>Please open the MOC here: &LINK&</p>
<p>Regards,<br>MOC System</p>
```

---

## Step 5 – ZMOC_SUBACTIVITY_CREATE_ALL: create Z34

**SE37** → ZMOC_SUBACTIVITY_CREATE_ALL → Change. Find this block:

```abap
      ELSEIF im_act_type = 'Z11'.
        SELECT SINGLE db_key
          FROM /iam/d_act_root
          INTO lv_isskey
          WHERE par_issue_uuid =  im_iss_key
            AND act_template    = 'ZPOSSTUP'.
      ENDIF.
```

Replace **only the final `ENDIF.`** of that block with:

```abap
*{ BOI Z34 Pre-PSSR action - no group activity
      ELSEIF im_act_type = 'Z34'.
        " Hang it under the activity it is raised from.
        " If no activity is given (question flow), use the Pre-Startup group.
        lv_isskey = im_par_key.
        IF lv_isskey IS INITIAL.
          SELECT SINGLE db_key
            FROM /iam/d_act_root
            INTO lv_isskey
            WHERE par_issue_uuid = im_iss_key
              AND act_template   = 'ZPRESTUP'.
        ENDIF.
*} EOI Z34
      ENDIF.
```

Activate. Nothing else changes: the template ZPSSRAI comes from TVARVC (Step 1), and the log ZMOC_SUBACT_LOG is written as before. The switch in Step 11 uses its PAR_ACT_KEY.

---

## Step 6 – ZCL_MOC_PEND_ACTION=>GET_PARENT_KEY (question on MOC initial screen)

**SE24** → ZCL_MOC_PEND_ACTION → method GET_PARENT_KEY. Replace the SWITCH with:

```abap
    DATA(lv_tmpl) = SWITCH /iam/act_template( iv_act_type
                      WHEN 'Z09' THEN 'ZPRESTUP'
                      WHEN 'Z11' THEN 'ZPOSSTUP'
                      WHEN 'Z34' THEN 'ZPRESTUP' ).   "Z34: no own group
```

Activate.

---

## Step 7 – Edit gate: check ALL required activities

Today the gate reads only the **first** activity of the required template. With several Z34 actions, one completed Z34 would wrongly unlock PSSR, so the gate must check them all.

**SE19** → enhancement implementation **ZENH_MOC_FLDS_VISIB_VALD** → Change → method `IPO_ZENH_MOC_FLDS_VISIB_VALD~PROCESS_EVENT`, block "Activity Notify Validation" (FPM_EDIT, config `/MOC/F_ACT_ROOT_REF_PLUG`).

Find:

```abap
                READ TABLE lwt_req_act INTO DATA(lws_req_act)
                  WITH KEY act_template = lws_config-zact_r_temp.

                IF sy-subrc <> 0.
                  " Doesn't exist for this issue - skip, not required to check
                  CONTINUE.
                ENDIF.

                IF lws_req_act-lcycle_cd <> lws_config-zact_status.
```

Replace with:

```abap
*{ BOI Z34 - check ALL activities of the required template (not only the first)
                DATA(lwv_z_open_found) = abap_false.
                LOOP AT lwt_req_act INTO DATA(lws_req_act)
                     WHERE act_template = lws_config-zact_r_temp.
                  IF lws_req_act-lcycle_cd = lws_config-zact_status.
                    CONTINUE.
                  ENDIF.
                  " Required 'Completed' (09) also accepts 'Cancelled' (10)
                  IF lws_config-zact_status = '09' AND lws_req_act-lcycle_cd = '10'.
                    CONTINUE.
                  ENDIF.
                  lwv_z_open_found = abap_true.
                  EXIT.
                ENDLOOP.
                " Required template not present for this MOC -> nothing to check
                IF lwv_z_open_found = abap_true.
*} EOI Z34
```

The rest (message 016, `ev_result = failed`, `EXIT.`, `ENDIF.`) stays exactly as it is. Activate.

---

## Step 8 – Notify gate: check ALL required activities

**SE19** → **ZENH_MOC_ACT_NOTIFY** (overwrite of /IAM/CL_A_ACT_NOTIFY) → method `IOW_ZENH_MOC_ACT_NOTIFY~EXECUTE`.

1. In the DATA section at the top add:

```abap
    DATA lwv_z_open_found TYPE abap_bool.   "Z34 - all required activities check
```

2. Find:

```abap
              READ TABLE lwt_req_act INTO lws_req_act
                WITH KEY par_issue_uuid = lws_cur_act-par_issue_uuid
                         act_template   = lws_config-zact_r_temp.
              IF sy-subrc <> 0.
                CONTINUE.
              ENDIF.

              IF lws_req_act-lcycle_cd <> lws_config-zact_status.
```

Replace with:

```abap
*{ BOI Z34 - check ALL activities of the required template (not only the first)
              CLEAR lwv_z_open_found.
              LOOP AT lwt_req_act INTO lws_req_act
                   WHERE par_issue_uuid = lws_cur_act-par_issue_uuid
                     AND act_template   = lws_config-zact_r_temp.
                IF lws_req_act-lcycle_cd = lws_config-zact_status.
                  CONTINUE.
                ENDIF.
                " Required 'Completed' (09) also accepts 'Cancelled' (10)
                IF lws_config-zact_status = '09' AND lws_req_act-lcycle_cd = '10'.
                  CONTINUE.
                ENDIF.
                lwv_z_open_found = abap_true.
                EXIT.
              ENDLOOP.

              IF lwv_z_open_found = abap_true.
*} EOI Z34
```

The rest (failed key, message, `EXIT. " One message per activity`, `ENDIF.`) stays as is. Activate.

> Effect on existing rows: Steps 7 and 8 apply to every ZMOC_ACT_CONFIG row. Before, only the first matching activity was checked; now all are. A cancelled activity also counts as done where 09 is required. For the existing rows that is the correct behaviour (e.g. ZPRESTUP → ZPSSR 09).

---

## Step 9 – ZMOC_CL_ACT_NOTIFICATION: emails like Z09

**SE24** → ZMOC_CL_ACT_NOTIFICATION → Change.

### 9a. Method SEND_NOTIFICATION

**(1) Constants** – after the line `lc_acttype_z11 TYPE /iam/acttype VALUE 'Z11', "Post-startup action items` add:

```abap
      lc_acttype_z34 TYPE /iam/acttype VALUE 'Z34', "Pre-PSSR action items
```

**(2) "All complete" check** – change

```abap
    IF ( lws_activity-act_type = lc_acttype_z09 OR lws_activity-act_type = lc_acttype_z11 )
       AND im_event = lc_event_complete.
```

to

```abap
    IF ( lws_activity-act_type = lc_acttype_z09 OR lws_activity-act_type = lc_acttype_z11
      OR lws_activity-act_type = lc_acttype_z34 )                     "Z34
       AND im_event = lc_event_complete.
```

Nothing else here: CHK_ALL_ACT_COMP_Z09_Z11 already works by type, and UPD_PARENT_ACT_STATUS returns at once for Z34 (WHEN OTHERS → RETURN), so no group is touched.

**(3) Due date** – change

```abap
    IF lws_activity-act_type = lc_acttype_z09 OR lws_activity-act_type = lc_acttype_z11.
      READ TABLE lwt_act_date INTO DATA(lws_act_date) WITH KEY role_cd = lc_date_role_due.
```

to

```abap
    IF lws_activity-act_type = lc_acttype_z09 OR lws_activity-act_type = lc_acttype_z11
    OR lws_activity-act_type = lc_acttype_z34.                        "Z34
      READ TABLE lwt_act_date INTO DATA(lws_act_date) WITH KEY role_cd = lc_date_role_due.
```

**(4) Long description** – change

```abap
    CLEAR lwf_long_desc.
    IF lws_activity-act_type = lc_acttype_z09 OR lws_activity-act_type = lc_acttype_z11.
```

to

```abap
    CLEAR lwf_long_desc.
    IF lws_activity-act_type = lc_acttype_z09 OR lws_activity-act_type = lc_acttype_z11
    OR lws_activity-act_type = lc_acttype_z34.                        "Z34
```

(The Process Safety Team copy for Z09 COMPLETE is **not** added for Z34. You asked for the MOC owner only. To add it later, add `OR lws_activity-act_type = lc_acttype_z34` to that IF.)

### 9b. Method SEND_NOTIF_INBOX

**(1) Constants** – after `lc_acttype_pststrt TYPE /iam/d_act_root-act_type VALUE 'Z11',` add:

```abap
      lc_acttype_prepssr TYPE /iam/d_act_root-act_type VALUE 'Z34', "Pre-PSSR action
```

**(2) Due date and (3) long description** – both IFs read:

```abap
    IF lws_activity-act_type = lc_acttype_prestrt OR lws_activity-act_type = lc_acttype_pststrt.
```

Change both to:

```abap
    IF lws_activity-act_type = lc_acttype_prestrt OR lws_activity-act_type = lc_acttype_pststrt
    OR lws_activity-act_type = lc_acttype_prepssr.                    "Z34
```

Activate the class.

---

## Step 10 – Notify Z34 together with ZPSAI (same trigger as Z09)

Z09 actions are created in status 01 and notified in one go when Z06 (TRC, ZPREACT = NO) or Z19 (VP) is approved. That happens in two places, and both need the same addition.

### 10a. SE19 → ZENH_MOC_PRE_GATE_ACT (FPM approve)

Right after this call:

```abap
                CALL METHOD zmoc_cl_act_notification=>notify_activity
                  EXPORTING
                    im_par_issue_key = <lfs_par_issue1>
                    im_act_template  = 'ZPSAI'
                    im_lcycle_id     = '01'
                  IMPORTING
                    ex_success       = lv_sucess
                    ex_message       = lv_msg.
```

add:

```abap
*{ BOI Z34 - Pre-PSSR actions are notified like Pre-Startup actions
                CALL METHOD zmoc_cl_act_notification=>notify_activity
                  EXPORTING
                    im_par_issue_key = <lfs_par_issue1>
                    im_act_template  = 'ZPSSRAI'
                    im_lcycle_id     = '01'
                  IMPORTING
                    ex_success       = lv_sucess
                    ex_message       = lv_msg.
*} EOI Z34
```

### 10b. SE24 → ZMOC_CL_ACTIVITY_WF_CONNECT → method SEND_EMAIL_INBOX (inbox approve)

Right after:

```abap
          CALL METHOD zmoc_cl_act_notification=>notify_activity
            EXPORTING
              im_par_issue_key = iv_issue_key
              im_act_template  = 'ZPSAI'
              im_lcycle_id     = '01'
            IMPORTING
              ex_success       = lwv_sucess
              ex_message       = lwv_msg.
```

add:

```abap
*{ BOI Z34 - Pre-PSSR actions are notified like Pre-Startup actions
          CALL METHOD zmoc_cl_act_notification=>notify_activity
            EXPORTING
              im_par_issue_key = iv_issue_key
              im_act_template  = 'ZPSSRAI'
              im_lcycle_id     = '01'
            IMPORTING
              ex_success       = lwv_sucess
              ex_message       = lwv_msg.
*} EOI Z34
```

Activate both. A Z34 created **after** that approval behaves exactly like a Z09 created after it.

---

## Step 11 – Switch Z34 ⇄ Z09 / Z11

Today the switch only toggles Z09 ⇄ Z11. With three types, the user must choose the target. The switch popup already shows the action-type dropdown, so we use it: the user picks the new type and presses OK. If the user picks nothing, the old toggle still works.

### 11a. Class ZMOC_CL_AC_SWICH – one new attribute

SE24 → ZMOC_CL_AC_SWICH → tab **Attributes** → new line:

| Attribute | Level | Visibility | Typing | Associated type | Description |
|---|---|---|---|---|---|
| GWV_NEW_ACT_TYPE | Static Attribute | Public | Type | /IAM/ACTTYPE | Switch target type |

Activate.

### 11b. Reset when the switch popup opens

SE19 → **ZENH_MOC_ACT_TBL_COL_HIDE** (ZSWITCH handling). After:

```abap
        zmoc_cl_ac_swich=>gws_switch          = abap_false.
        zmoc_cl_ac_swich=>gws_refresh_pending = abap_false.
```

add:

```abap
        CLEAR zmoc_cl_ac_swich=>gwv_new_act_type.            "Z34 switch target
```

### 11c. FM ZMOC_ACTIVITY_SWITCH – optional target type

SE37 → ZMOC_ACTIVITY_SWITCH → Change.

**Import tab**, add a line:

| Parameter | Typing | Associated type | Optional | Pass value |
|---|---|---|---|---|
| IV_NEW_ACT_TYPE | TYPE | /IAM/ACTTYPE | ✔ | ✔ |

Existing callers are unaffected, because the parameter is optional.

**Source changes**

(1) Constants – change the first CONSTANTS block to:

```abap
  CONSTANTS: lc_act_type_pre  TYPE /iam/acttype      VALUE 'Z09',
             lc_act_type_post TYPE /iam/acttype      VALUE 'Z11',
             lc_act_type_ppsr TYPE /iam/acttype      VALUE 'Z34',      "Z34 Pre-PSSR
             lc_par_tmpl_pre  TYPE /iam/act_template VALUE 'ZPRESTUP',
             lc_par_tmpl_post TYPE /iam/act_template VALUE 'ZPOSSTUP'.
```

and in the message texts change/add:

```abap
    lc_txt_not_applic    TYPE string VALUE 'Switch is only possible between Z09, Z11 and Z34',
    lc_txt_sel_target    TYPE string VALUE 'Select the new action type in the popup, then press OK',
```

(2) Replace the whole **section 4** (`CASE <lfs_root>-act_type. ... ENDCASE.`) with:

```abap
*----------------------------------------------------------------------
* 4. Decide target type
*    - IV_NEW_ACT_TYPE given  -> use it (Z09 / Z11 / Z34)
*    - not given              -> old toggle Z09 <-> Z11
*----------------------------------------------------------------------
  IF iv_new_act_type IS NOT INITIAL.
    lwf_new_type = iv_new_act_type.
  ELSE.
    CASE <lfs_root>-act_type.
      WHEN lc_act_type_pre.
        lwf_new_type = lc_act_type_post.
      WHEN lc_act_type_post.
        lwf_new_type = lc_act_type_pre.
      WHEN lc_act_type_ppsr.
        " Z34 has no 'opposite' - the user must pick the target
        CALL METHOD lo_txn_mgr->cleanup.
        lwf_msg = lc_txt_sel_target.
        PERFORM msg USING lc_msgty_error lwf_msg <lfs_root>-activity_id CHANGING et_return.
        RETURN.
    ENDCASE.
  ENDIF.

  " Current and target must both be Z09 / Z11 / Z34, and different
  IF ( <lfs_root>-act_type <> lc_act_type_pre
   AND <lfs_root>-act_type <> lc_act_type_post
   AND <lfs_root>-act_type <> lc_act_type_ppsr )
  OR ( lwf_new_type <> lc_act_type_pre
   AND lwf_new_type <> lc_act_type_post
   AND lwf_new_type <> lc_act_type_ppsr )
  OR lwf_new_type = <lfs_root>-act_type.
    CALL METHOD lo_txn_mgr->cleanup.
    lwf_msg = lc_txt_not_applic.
    PERFORM msg USING lc_msgty_error lwf_msg <lfs_root>-activity_id CHANGING et_return.
    RETURN.
  ENDIF.

  CASE lwf_new_type.
    WHEN lc_act_type_pre.
      lwf_new_par_tmpl = lc_par_tmpl_pre.
    WHEN lc_act_type_post.
      lwf_new_par_tmpl = lc_par_tmpl_post.
    WHEN lc_act_type_ppsr.
      CLEAR lwf_new_par_tmpl.          "parent resolved in section 6
  ENDCASE.
```

Section 5 (template from TVARVC) stays unchanged. It returns ZPSSRAI for Z34 because of Step 1.

(3) Replace the whole **section 6** (the `SELECT SINGLE db_key ... lwf_new_par_tmpl` and its IF) with:

```abap
*----------------------------------------------------------------------
* 6. Find the new PARENT
*    Z09 / Z11 -> group activity ZPRESTUP / ZPOSSTUP (as before)
*    Z34       -> activity it was originally raised from (ZMOC_SUBACT_LOG);
*                 if unknown or it was the Post-Startup group -> ZPRESTUP
*----------------------------------------------------------------------
  CLEAR lwf_new_par.

  IF lwf_new_type = lc_act_type_ppsr.
    SELECT SINGLE par_act_key
      FROM zmoc_subact_log
      INTO @lwf_new_par
      WHERE new_act_key = @<lfs_root>-key.

    IF lwf_new_par IS NOT INITIAL.
      SELECT SINGLE act_template
        FROM /iam/d_act_root
        INTO @DATA(lwv_log_par_tmpl)
        WHERE db_key = @lwf_new_par.
      IF sy-subrc <> 0 OR lwv_log_par_tmpl = lc_par_tmpl_post.
        CLEAR lwf_new_par.
      ENDIF.
    ENDIF.

    IF lwf_new_par IS INITIAL.
      lwf_new_par_tmpl = lc_par_tmpl_pre.
    ENDIF.
  ENDIF.

  IF lwf_new_par IS INITIAL.
    SELECT SINGLE db_key
      FROM /iam/d_act_root
      INTO @lwf_new_par
      WHERE par_issue_uuid = @<lfs_root>-par_issue_uuid
        AND act_template   = @lwf_new_par_tmpl.
  ENDIF.

  IF lwf_new_par IS INITIAL.
    CALL METHOD lo_txn_mgr->cleanup.
    lwf_msg = lc_txt_no_parent.
    PERFORM msg USING lc_msgty_error lwf_msg <lfs_root>-activity_id CHANGING et_return.
    RETURN.
  ENDIF.
```

Sections 7 and 8 stay unchanged. Activate.

### 11d. Web Dynpro ZMOC_SWITCH_COMP – let the user pick the target

SE80 → Web Dynpro component **ZMOC_SWITCH_COMP** → Change.

**(1) View POPUP_ACTION → Layout.**

- Select the dropdown bound to `NODE_ACTION.ZACT_TYPE`.
- Make sure it is editable: property **readOnly** must not be ticked or bound to a read-only attribute.
- In property **onSelect**, press the Create button and create action **ZSEL_SW_TYPE** (description "Switch target type").

**(2) View POPUP_ACTION → Methods → ONACTIONZSEL_SW_TYPE** (created in the step above). Code:

```abap
METHOD onactionzsel_sw_type.
  " Remember the target type chosen in the switch popup
  DATA lo_nd_node_action TYPE REF TO if_wd_context_node.
  DATA lv_act_type       TYPE /iam/acttype.

  lo_nd_node_action = wd_context->get_child_node( name = wd_this->wdctx_node_action ).
  CHECK lo_nd_node_action IS BOUND.
  lo_nd_node_action->get_element( )->get_attribute(
    EXPORTING name  = 'ZACT_TYPE'
    IMPORTING value = lv_act_type ).

  zmoc_cl_ac_swich=>gwv_new_act_type = lv_act_type.
ENDMETHOD.
```

**(3) View POPUP_ACTION → WDDOMODIFYVIEW.**

a) After the line `ls_node_action-zact_ddate = wd_assist->gws_data-zact_ddate.` add:

```abap
        " Z34 switch: keep the target type the user picked
        IF zmoc_cl_ac_swich=>gwv_new_act_type IS NOT INITIAL.
          ls_node_action-zact_type = zmoc_cl_ac_swich=>gwv_new_act_type.
        ENDIF.
```

b) Replace the whole "fill Txt message" IF block

```abap
    if ls_node_action-zact_type = 'Z09'.
         lv_txt_msg = 'Do you want to Change from Pre-action to Post-action?'.
    elseif ls_node_action-zact_type = 'Z11'.
         lv_txt_msg = 'Do you want to Change from Post-action to Pre-action?'.
     endif.
```

with

```abap
    " fill Txt message (Z34 added)
    DATA(lv_cur_type) = wd_assist->gws_data-zact_type.
    DATA(lv_new_type) = zmoc_cl_ac_swich=>gwv_new_act_type.

    IF lv_new_type IS NOT INITIAL AND lv_new_type <> lv_cur_type.
      lv_txt_msg = |Do you want to change the action type from { lv_cur_type } to { lv_new_type }?|.
    ELSEIF lv_cur_type = 'Z09'.
      lv_txt_msg = 'Do you want to Change from Pre-action to Post-action? (or select another type above)'.
    ELSEIF lv_cur_type = 'Z11'.
      lv_txt_msg = 'Do you want to Change from Post-action to Pre-action? (or select another type above)'.
    ELSEIF lv_cur_type = 'Z34'.
      lv_txt_msg = 'Select the new action type above, then press OK.'.
    ENDIF.
```

**(4) COMPONENTCONTROLLER → PROCESS_EVENT.** In the call of ZMOC_ACTIVITY_SWITCH, add the target type:

```abap
          CALL FUNCTION 'ZMOC_ACTIVITY_SWITCH'
            EXPORTING
              iv_act_key      = ls_switch_data-zpar_akey
              iv_new_act_type = COND /iam/acttype(                       "Z34
                                  WHEN zmoc_cl_ac_swich=>gwv_new_act_type <> ls_switch_data-zact_type
                                  THEN zmoc_cl_ac_swich=>gwv_new_act_type )
            IMPORTING
              ev_success      = lv_switch_success
              ev_new_act_type = lv_new_act_type
              et_return       = lt_switch_return.
```

If the user leaves the dropdown on the current type, nothing new is passed, and Z09/Z11 toggle exactly as today.

Activate the whole component (right-click → Activate, tick all).

---

## Step 12 – Test script (DVJ)

Use a test MOC that has Z06/Z19 still to approve and a PSSR activity (e.g. ZPSSR). Use a **non-admin** user for the gate tests.

| # | Test | Expected |
|---|---|---|
| 1 | Open an activity → custom component → Add action → dropdown | "Pre-PSSR action" is listed next to Pre/Post-Startup |
| 2 | Create a Z34 with person + due date | SE16N /IAM/D_ACT_ROOT: new row ACT_TYPE Z34, ACT_TEMPLATE ZPSSRAI, PAR_ACT_UUID = the activity you were on, LCYCLE_CD 01. ZMOC_SUBACT_LOG has a row. |
| 3 | On the MOC initial screen, raise a Z34 against a question, then save | Z34 is created under ZPRESTUP; ZQUS_KEY is filled |
| 4 | Approve Z06 (ZPREACT = NO) or Z19 | All Z34 in status 01 go to Notified (02); the assignee (ZMOC_PRE) gets the "Pre-PSSR Action … Required" mail (SOST) |
| 5 | With one Z34 open, press **Edit** on the PSSR activity | Error ZMOC_MSG 016 naming Pre-PSSR action / ZPSSRAI; edit blocked |
| 6 | Same with an admin user | Edit allowed (bypass) |
| 7 | Complete the first of two Z34 | No owner mail yet; PSSR edit still blocked (the old code would wrongly have allowed it) |
| 8 | Complete (or cancel) the last Z34 | MOC Owner gets "Pre-PSSR Action Items Completed" (SOST); PSSR Edit now works |
| 9 | MOC without any Z34 | PSSR edit not affected |
| 10 | Select a Z09 → Switch → pick Pre-PSSR action → OK | Row becomes Z34 / ZPSSRAI; parent = activity from ZMOC_SUBACT_LOG (or ZPRESTUP) |
| 11 | Select a Z34 → Switch → pick Post-Startup → OK | Row becomes Z11 / ZPAI under ZPOSSTUP |
| 12 | Select a Z34 → Switch → OK without choosing | Error "Select the new action type in the popup, then press OK" |
| 13 | Select a Z09 → Switch → OK without choosing | Becomes Z11, as before (regression) |
| 14 | Regression: complete all Z09 | Owner + PST mail as before; ZPRESTUP set to 09 |

Tools: SOST for mails, SWIA/SWI1 for WS99500122, SE16N for /IAM/D_ACT_ROOT, ZMOC_SUBACT_LOG and ZMOC_ACT_CMT_LOG.

---

## Step 13 – Notes

- The existing completion gate in **ZENH_MOC_IRA_COMPLET_ACTN** (Z10 approve needs all Z09 done; Z18 complete needs all Z11 done) is **not** changed. Z34 does not block Z10/Z18. Tell me if it should.
- The Process Safety Team copy is sent for Z09 completion only, not for Z34 (Step 9a note).
- The switch does not send a new mail, the same as today for Z09/Z11.
- Transport order: TVARVC + config tables + SO10 together with the code TR. If the code TR is imported without the config, Z34 just will not appear in the dropdown.
