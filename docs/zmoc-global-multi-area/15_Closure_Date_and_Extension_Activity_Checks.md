# Closure Date (PST only) and Extension Activity (Temporary only) – Check and Changes

## Step 0 – What was asked and what the system does today

| # | Rule asked | What the system does today | Change needed? |
|---|---|---|---|
| 1 | Closure Date can be changed **only by the Process Safety Team (PST)** | Locked only in status **05 (In Process)** and only for category **ZD1 (Temporary)**. In the other open statuses (02 Submitted, 11 Awaiting Approval, 03, 04, D2), and for Permanent MOCs, the code does nothing, so anyone who can edit the MOC can change the date. | **Yes** – small change (Step 2) |
| 2 | While the MOC is **In Process**, still **only PST** can change it | Yes for Temporary MOCs (status 05 + ZD1): PST user → editable, others → read-only | Covered by the same change |
| 3 | Closure Date also changes when an **extension activity is approved** (proposed date) | Yes. When the extension activity (Z21, template `ZMOC_CL_EX`) is **approved**, the workflow copies the activity's **Proposed Date** into the MOC Closure Date. This runs in the background, so the PST lock does not block it. | Works. One small fix recommended (Step 4) |
| 4 | Extension activity can be added **only when the category is Temporary**, otherwise show *"cannot be added as the category is Permanent"* | **No check exists.** Z21 can be added to a Permanent MOC, and when it is approved it also changes the Closure Date. | **Yes** – new check (Step 3) |

**Who is "PST" in the code:** the code calls FM `ZMOC_CHK_ADMIN_ROLE`. It returns *true* when the user has the role stored in TVARVC **`ZEHS_MOC_ADMIN_ROLE`** (today: `YMOC_IRM_ADMIN_CHANGE`). So every PST member must have that role, and nobody else should have it. Check this in SU01 / PFCG first.

**MOC category codes:** `ZD1` = **Temporary**, `ZD2` = **Permanent**. ZD2 is the one that triggers the PSI update activity (TVARVC `ZMOC_PSI_ACTIVITY`), which belongs to permanent changes. Confirm this in the MOC screen dropdown before building.

**MOC status codes used below:** 01 Draft (not submitted), 02 Submitted, 11 Awaiting Approval, 03 / 04 / 05 / D2 In Process, 08 Closed, 06 Not Applicable, D3 Rejected.

Objects:

| # | Object | Change |
|---|---|---|
| 1 | Message `ZMOC_MSG` 050 | new text |
| 2 | Enhancement `ZENH_MOC_ROOT_ADD_FLS_VAL` → `GET_DATA` | 1 line changed (Closure Date lock) |
| 3 | New FM `ZMOC_CHK_EXT_ACT_ALLOWED` (group `ZMOC_FUG`) | new |
| 4 | New **pre-exit** (class enhancement) on `/IAM/CL_I_ADD_ACTIVITY` → `CHECK_PARAMETERS` (add activity from the MOC) | new |
| 5 | New **pre-exit** (class enhancement) on `/IAM/CL_ACT_ADD_ACTIVITY` → `CHECK_PARAMETERS` (add activity from another activity) | new |
| 6 | Method `ZMOC_CL_ACT_NOTIFICATION=>UPDATE_CLOSURE_DATE` | 1 line changed (recommended) |

---

## Step 1 – New message

1. **SE91** → Message class `ZMOC_MSG` → **Change** → go to the first free number (**050** if it is still free; otherwise use the next free number and use that number in Step 3).
2. Text:
   ```
   Extension activity cannot be added as the MOC category is Permanent
   ```
3. Untick *Self-explanatory*. **Save** on your workbench TR.

---

## Step 2 – Closure Date: only PST after submit (all open statuses)

**Where:** SE19 → enhancement implementation `ZENH_MOC_ROOT_ADD_FLS_VAL` → **Change** → include `ZENH_MOC_ROOT_ADD_FLS_VAL=====EIMP` → method `GET_DATA`.
Press **Ctrl+F** and search for `'ZD1'`. You will land in the block that starts with this comment:

```abap
*---------------------------------------------------------------------*
* Set Closure Date editability for authorized Process Safety users
* Applicable only for MOC Life Cycle '03' and Duration 'ZD1'
*---------------------------------------------------------------------*
```

Change **only this one line**:

```abap
              IF <lfs_cycle> EQ '05' AND <lfs_duration> EQ 'ZD1'.
```

to:

```abap
*             <BOI> Closure Date: after submit only PST may change it
*             (all open statuses, all categories). Draft = initiator,
*             Closed / Not Applicable / Rejected = standard (read-only)
*             IF <lfs_cycle> EQ '05' AND <lfs_duration> EQ 'ZD1'.
              IF <lfs_cycle> <> '01' AND <lfs_cycle> <> '06'
             AND <lfs_cycle> <> '08' AND <lfs_cycle> <> 'D3'.
*             <EOI>
```

Also update the comment above the block to match:

```abap
* Set Closure Date editability for authorized Process Safety users
* Applicable after submit for all open MOC statuses (not 01/06/08/D3)
```

Leave everything else in the block unchanged (the `ZMOC_CHK_ADMIN_ROLE` call and the `/BOFU/R2_RV` read-only flag).

**What this gives:**

| MOC status | PST user | Other users |
|---|---|---|
| 01 Draft | editable (initiator enters the date) | editable |
| 02, 11, 03, 04, 05, D2 (submitted / in approval / in process) | **editable** | **read-only** |
| 08, 06, D3 (finished) | standard (read-only) | standard (read-only) |
| Approved extension activity | the date is updated automatically (Step 4) | – |

> **Only Temporary MOCs?** If the Process Safety team wants Permanent MOCs to stay outside this rule, add `AND <lfs_duration> EQ 'ZD1'` to the new IF line. But then, for a Permanent MOC, **anyone** who can edit it after submit could change the date again, which is the gap this change closes. Recommendation: keep it for all categories.

**Activate** (Ctrl+F3).

---

## Step 3 – Extension activity only for Temporary MOCs

How an activity is added by hand: the **Add Activity** button calls a standard BOPF action. On the MOC it runs `/IAM/CL_I_ADD_ACTIVITY`, and from inside an activity ("add as child / sibling") it runs `/IAM/CL_ACT_ADD_ACTIVITY`. Both first run their method `CHECK_PARAMETERS`. When that method raises an error, the activity is **not created** and the message is shown on the screen. We add our check as a **pre-exit** (pre-method) of `CHECK_PARAMETERS` in both classes, so it runs just before the standard method.

**Why pre-exit (and not post or overwrite):**

| Exit type | Fits? | Reason |
|---|---|---|
| **Pre-exit** | **Yes** | Runs before the standard check. It gets the same parameters (`is_parameters`, the key, `co_message`) and can raise the same exception `/IAM/CX_BOBF_MAIN`, which stops the activity from being created. |
| Post-exit | Works, but later | Runs after the standard check, still before the activity is created. It would also work, but the pre-exit stops earlier and skips the standard checks for an activity we reject anyway. |
| Overwrite-exit | No | Replaces the whole standard method: you would have to copy all of SAP's checks (template, type, due date, partner) into Z code and maintain them after every SAP upgrade. |

The method `EXECUTE` itself can't be used for this: a pre-exit there can't set the failed key, and an overwrite would again mean copying standard code.

### 3a – New FM `ZMOC_CHK_EXT_ACT_ALLOWED`

1. **SE37** → `ZMOC_CHK_EXT_ACT_ALLOWED` → **Create** → Function group `ZMOC_FUG`, short text `Check extension activity allowed (Temporary MOC)`.
2. Tab **Import** (all *Pass value* ticked):

| Parameter | Typing | Associated type | Optional |
|---|---|---|---|
| IM_ISSUE_KEY | TYPE | /BOBF/CONF_KEY | |
| IM_ACT_TEMPLATE | TYPE | /IAM/S_ACT_ADD_ACTIVITY-ACT_TEMPLATE | X |
| IM_ACT_TYPE | TYPE | /IAM/S_ACT_ADD_ACTIVITY-ACT_TYPE | X |

3. Tab **Export** (Pass value ticked):

| Parameter | Typing | Associated type |
|---|---|---|
| EX_BLOCKED | TYPE | ABAP_BOOL |

4. Tab **Source code** – paste:

```abap
FUNCTION zmoc_chk_ext_act_allowed.
*"----------------------------------------------------------------------
*"*"Local Interface:
*"  IMPORTING
*"     VALUE(IM_ISSUE_KEY) TYPE  /BOBF/CONF_KEY
*"     VALUE(IM_ACT_TEMPLATE) TYPE  /IAM/S_ACT_ADD_ACTIVITY-ACT_TEMPLATE
*"       OPTIONAL
*"     VALUE(IM_ACT_TYPE) TYPE  /IAM/S_ACT_ADD_ACTIVITY-ACT_TYPE OPTIONAL
*"  EXPORTING
*"     VALUE(EX_BLOCKED) TYPE  ABAP_BOOL
*"----------------------------------------------------------------------
*& Description : Extension activity (type Z21, e.g. template ZMOC_CL_EX)
*&               may only be added when the MOC category is Temporary.
*&               EX_BLOCKED = X -> do not create the activity.
*&----------------------------------------------------------------------

  CONSTANTS:
    lc_ext_type  TYPE /iam/acttype VALUE 'Z21',   " Temporary MOC closure date extension
    lc_dur_temp  TYPE c LENGTH 3   VALUE 'ZD1'.   " MOC category Temporary

  DATA: lwv_act_type TYPE /iam/acttype,
        lwt_root     TYPE /iam/t_i_root,
        lrc_srv_mgr  TYPE REF TO /bobf/if_tra_service_manager.

  CLEAR ex_blocked.

  CHECK im_issue_key IS NOT INITIAL.

* 1. Activity type: given directly, or derived from the template
  lwv_act_type = im_act_type.
  IF lwv_act_type IS INITIAL AND im_act_template IS NOT INITIAL.
    SELECT SINGLE acttype
      FROM /iam/c_activtyp
      INTO @lwv_act_type
      WHERE application   = @/iam/if_appl_c=>sc_application-moc
        AND activity_type = @im_act_template.
  ENDIF.

* Only the extension activity type is checked
  CHECK lwv_act_type = lc_ext_type.

* 2. MOC category from the BOPF buffer (also sees an unsaved change)
  lrc_srv_mgr = /bobf/cl_tra_serv_mgr_factory=>get_service_manager(
                  /iam/if_i_issue_c=>sc_bo_key ).
  lrc_srv_mgr->retrieve(
    EXPORTING
      iv_node_key = /iam/if_i_issue_c=>sc_node-root
      it_key      = VALUE #( ( key = im_issue_key ) )
    IMPORTING
      et_data     = lwt_root ).

  READ TABLE lwt_root INTO DATA(lws_root) INDEX 1.
  CHECK sy-subrc = 0.

* 3. Not Temporary -> block
  IF lws_root-duration_cd <> lc_dur_temp.
    ex_blocked = abap_true.
  ENDIF.

ENDFUNCTION.
```

5. **Save**, **Activate**.

### 3b – Enhancement in `/IAM/CL_I_ADD_ACTIVITY` (add from the MOC)

1. **SE24** → class `/IAM/CL_I_ADD_ACTIVITY` → **Display**.
2. Menu **Class → Enhance** (or the spiral *Enhance* button).
3. Popup *Create Enhancement Implementation*: name `ZENH_MOC_EXT_ACT_TEMP_ISS`, text `Extension activity only for Temporary MOC (issue)` → Enter → package `ZMOC`, your TR.
4. Tab **Methods** → put the cursor on the line **`CHECK_PARAMETERS`**.
5. Menu **Edit → Enhancement Operations → Insert Pre-Method**. A button appears in the *Pre-Exit* column of that line.
6. Click that button → the editor opens method `IPR_ZENH_MOC_EXT_ACT_TEMP_ISS~CHECK_PARAMETERS`.
   Check its signature (button *Signature*): it shows `IS_PARAMETERS`, `IV_ISSUE_KEY`, `CO_MESSAGE` and **RAISING `/IAM/CX_BOBF_MAIN`**.
7. Paste between `METHOD ...` and `ENDMETHOD.`:

```abap
*   <BOI> Extension activity (Z21) only for Temporary MOCs
    DATA lwv_ext_blocked TYPE abap_bool.

    CALL FUNCTION 'ZMOC_CHK_EXT_ACT_ALLOWED'
      EXPORTING
        im_issue_key    = iv_issue_key-key
        im_act_template = is_parameters-act_template
        im_act_type     = is_parameters-act_type
      IMPORTING
        ex_blocked      = lwv_ext_blocked.

    IF lwv_ext_blocked = abap_true.
      MESSAGE e050(zmoc_msg) INTO /iam/cl_bobf_util=>gv_dummy_msg_target.
      co_message = /iam/cl_bobf_util=>add_bopf_msg(
        io_message = co_message
        io_add_msg = /iam/cl_bobf_util=>create_bopf_msg_from_sy(
                       iv_application = /iam/if_appl_c=>sc_application-moc ) ).
      RAISE EXCEPTION TYPE /iam/cx_bobf_main.
    ENDIF.
*   <EOI>
```

8. **Activate** (Ctrl+F3) – activate the class enhancement itself, not only the method.

> **Not needed in this project:** the activity screen is a custom component and doesn't use the standard *add from activity* action. Step 3c is kept only for reference; skip it, and leave `ZENH_MOC_EXT_ACT_TEMP_ACT` out of the transport.

### 3c – Enhancement in `/IAM/CL_ACT_ADD_ACTIVITY` (add from an activity)

Same steps as 3b (Class → Enhance → Insert **Pre-Method**), but in class **`/IAM/CL_ACT_ADD_ACTIVITY`**, method **`CHECK_PARAMETERS`**. Name the enhancement implementation `ZENH_MOC_EXT_ACT_TEMP_ACT`. Its pre-method signature has `IS_PARAMETERS`, `IV_ACTIVITY_KEY`, `CO_MESSAGE`. Here the method gets the **activity** key, so we read its MOC first:

```abap
*   <BOI> Extension activity (Z21) only for Temporary MOCs
    DATA: lwv_ext_blocked TYPE abap_bool,
          lwt_ext_act     TYPE /iam/t_act_root.

    /bobf/cl_tra_serv_mgr_factory=>get_service_manager(
        /iam/if_act_activity_c=>sc_bo_key )->retrieve(
      EXPORTING
        iv_node_key = /iam/if_act_activity_c=>sc_node-root
        it_key      = VALUE #( ( key = iv_activity_key-key ) )
      IMPORTING
        et_data     = lwt_ext_act ).

    READ TABLE lwt_ext_act INTO DATA(lws_ext_act) INDEX 1.
    IF sy-subrc = 0.
      CALL FUNCTION 'ZMOC_CHK_EXT_ACT_ALLOWED'
        EXPORTING
          im_issue_key    = lws_ext_act-par_issue_uuid
          im_act_template = is_parameters-act_template
          im_act_type     = is_parameters-act_type
        IMPORTING
          ex_blocked      = lwv_ext_blocked.
    ENDIF.

    IF lwv_ext_blocked = abap_true.
      MESSAGE e050(zmoc_msg) INTO /iam/cl_bobf_util=>gv_dummy_msg_target.
      co_message = /iam/cl_bobf_util=>add_bopf_msg(
        io_message = co_message
        io_add_msg = /iam/cl_bobf_util=>create_bopf_msg_from_sy(
                       iv_application = /iam/if_appl_c=>sc_application-moc ) ).
      RAISE EXCEPTION TYPE /iam/cx_bobf_main.
    ENDIF.
*   <EOI>
```

**Activate**.

> If you used another message number in Step 1, replace `e050` in both pre-methods.
>
> Inside a pre-method the original parameters are used directly by name, as shown. Standard attributes of the class are reached with `core_object->...`; we don't need any here.
>
> If the pre-method signature in your system does **not** show `RAISING /IAM/CX_BOBF_MAIN`, the `RAISE EXCEPTION` gives a syntax error. In that case delete the pre-method and use an implicit enhancement at the start of `CHECK_PARAMETERS` instead, with exactly the same code. That always works, because the code then sits inside the standard method.

---

## Step 4 – Approved extension → Closure Date (recommended one-line fix)

**Where:** SE24 → `ZMOC_CL_ACT_NOTIFICATION` → method `UPDATE_CLOSURE_DATE`.

The method turns the Proposed Date into a timestamp with the **current time** (`sy-uzeit`). The workflow runs as the background user, whose time zone can differ from the plant's. With a time close to midnight, the date can then move by one day (example: proposed 31.03 becomes 30.03 or 01.04). Using noon removes this risk.

Change:

```abap
    CONVERT DATE lwv_prop_date TIME sy-uzeit INTO
                               TIME STAMP lwv_timestamp
                               TIME ZONE sy-zonlo.
```

to:

```abap
*   <BOI> noon -> date never moves to the day before/after
*   CONVERT DATE lwv_prop_date TIME sy-uzeit INTO
    CONVERT DATE lwv_prop_date TIME '120000' INTO
*   <EOI>
                               TIME STAMP lwv_timestamp
                               TIME ZONE sy-zonlo.
```

**Activate**.

How the extension flow works (no change needed):
1. The MOC owner adds the extension activity (Z21) and fills in the **Proposed Date**. It is checked: not in the past, and at most 1 year after the current Closure Date.
2. The approver approves it → the workflow (`ZMOC_CL_ACTIVITY_WF_CONNECT` → `SEND_MAIL`, event **APPROVE** only) calls `UPDATE_CLOSURE_DATE`.
3. The MOC Closure Date becomes the Proposed Date. On reject, nothing changes.

> Note: if somebody has the MOC open in edit mode at the moment of approval, the update cannot save (MOC locked) and no error is shown. If a user reports "approved but the date did not change", check this first, then change the date by hand as PST.

---

## Step 5 – Transport

One workbench TR with: message `ZMOC_MSG` 050, `ZENH_MOC_ROOT_ADD_FLS_VAL`, FM `ZMOC_CHK_EXT_ACT_ALLOWED` (function group `ZMOC_FUG`), `ZENH_MOC_EXT_ACT_TEMP_ISS`, `ZENH_MOC_EXT_ACT_TEMP_ACT`, `ZMOC_CL_ACT_NOTIFICATION`.

---

## Step 6 – Tests

| # | Test | Expected |
|---|---|---|
| 1 | Draft MOC (not submitted), any user | Closure Date editable |
| 2 | Submitted MOC (02 / 11), normal user (owner) → Edit | Closure Date **read-only** |
| 3 | Same MOC, PST user (role `YMOC_IRM_ADMIN_CHANGE`) → Edit | Closure Date **editable**; save works |
| 4 | In Process MOC (05), Temporary, normal user / PST | read-only / editable |
| 5 | In Process MOC, **Permanent**, normal user / PST | read-only / editable |
| 6 | Closed MOC (08) | read-only for everyone |
| 7 | Temporary MOC → Add Activity → *Temporary MOC Closure Date Extension* | Activity is created |
| 8 | **Permanent** MOC → Add Activity → *Temporary MOC Closure Date Extension* | Error *"Extension activity cannot be added as the MOC category is Permanent"*; no activity created |
| 9 | Permanent MOC → add the extension from inside another activity (add as child / sibling) | Same error |
| 10 | Permanent MOC → add any other activity (e.g. Z30) | Works as before |
| 11 | Temporary MOC → extension with Proposed Date → **Approve** | MOC Closure Date = Proposed Date (same day, not ±1) |
| 12 | Same, but **Reject** | Closure Date unchanged |
