# MOC Owner auto-filled on activities – Step by Step

## Step 0 – What we are doing

Today, every activity whose type has the role **Area Manager** (`ZMOC_AM`) in `/IAM/C_ACTPTY` gets the Area Manager of the MOC automatically. FM `ZMOC_PARTY_ACT_CREATE` does this, called when the activities are created at submit, and FM `ZMOC_PARTY_ACT_RESYNC` repeats it when the area changes.

New: in the same way, every activity whose type has the role **MOC Owner** (`ZMOC_OWN`) gets the MOC Owner of the MOC.

| When | What happens |
|---|---|
| MOC created / saved (not submitted) | No activities exist yet, so there is nothing to fill |
| **Submit** (activities are created) | Owner copied to the new activities of type Z30 / Z31 / Z32 |
| **Save after the owner was changed** (admin / Area Manager) | New owner added to the open owner-type activities, old owner removed |
| Save without an owner change | Nothing changes (the FM checks first) |

Customizing is already in place: `/IAM/C_ACTPTY` has `ZMOC_OWN` for **Z30, Z31, Z32**. To add the owner to another activity type later, just add a row there (SM30 view `/IAM/V_ACTPTY`); no code change is needed.

Objects:

| # | Object | Change |
|---|---|---|
| 1 | New FM `ZMOC_PARTY_ACT_OWNER_SYNC` (group `ZMOC_FUG`) | new |
| 2 | Enhancement `ZENH_MOC_AREA_ACTV_ADD` (in `/IAM/CL_I_A_CR_AUTO_ACTIVITY`) | +1 call after the Area Manager call |
| 3 | Enhancement `ZENH_MOC_ROOT_ADD_FLS_VAL` → method `GET_DATA` | +1 call in the existing save block |

`ZMOC_PARTY_ACT_CREATE` and `ZMOC_PARTY_ACT_RESYNC` (the Area Manager logic) are **not changed**.

---

## Step 1 – New function module `ZMOC_PARTY_ACT_OWNER_SYNC`

1. **SE37** → Function module `ZMOC_PARTY_ACT_OWNER_SYNC` → **Create** → Function group `ZMOC_FUG`, short text `Sync MOC Owner to MOC activities`.
2. Tab **Import**:

| Parameter | Typing | Associated type | Default | Optional | Pass value |
|---|---|---|---|---|---|
| IM_ISSUE_KEY | TYPE | /BOBF/CONF_KEY | | | X |
| IM_ACT_T | TYPE | ZMOC_AREA_ACT_T | | X | X |
| IM_SAVE | TYPE | ABAP_BOOL | ABAP_FALSE | X | X |

3. Tab **Tables**:

| Parameter | Typing | Associated type | Optional |
|---|---|---|---|
| T_RETURN | LIKE | BAPIRET2 | X |

4. Tab **Source code** → paste the code below (between `FUNCTION` and `ENDFUNCTION`; keep the generated interface comment) → Save → Activate.

```abap
FUNCTION zmoc_party_act_owner_sync.
*"----------------------------------------------------------------------
*"*"Local Interface:
*"  IMPORTING
*"     VALUE(IM_ISSUE_KEY) TYPE  /BOBF/CONF_KEY
*"     VALUE(IM_ACT_T) TYPE  ZMOC_AREA_ACT_T OPTIONAL
*"     VALUE(IM_SAVE) TYPE  ABAP_BOOL DEFAULT ABAP_FALSE
*"  TABLES
*"      T_RETURN STRUCTURE  BAPIRET2 OPTIONAL
*"----------------------------------------------------------------------
*& Module              : EHSM -MOC                                        *
*& Object ID           : CRQ87378                                         *
*& Package             : ZMOC                                             *
*& Technical           : <developer>                                      *
*& Functional Analyst  : Ragunathan(thirucrx)                             *
*& Created date        : <date>                                           *
*& Description         : MOC Owner (ZMOC_OWN) on MOC activities, same     *
*&                       idea as ZMOC_PARTY_ACT_CREATE for Area Manager.  *
*&                       Activity types with role ZMOC_OWN in             *
*&                       /IAM/C_ACTPTY get the MOC Owner(s) of the MOC;   *
*&                       an owner no longer on the MOC is removed.        *
*& IM_ACT_T : new activities (still in the BOPF buffer, at submit).       *
*&            Empty = all open activities of the MOC (owner change).      *
*& IM_SAVE  : X = save the change (call after the MOC was saved)          *
*&------------------------------------------------------------------------*
*& Modification History (Include changes after production transport)      *
*&------------------------------------------------------------------------*
*& Request    |   Date     | Developer    |    Description
*&------------------------------------------------------------------------*
*&            |            |              |
*&------------------------------------------------------------------------*

  CONSTANTS lc_role_owner TYPE /iam/party_role_cd VALUE 'ZMOC_OWN'.

  DATA: lwt_iss_party TYPE /iam/t_i_party,
        lwt_act       TYPE zmoc_area_act_t,
        lwt_act_key   TYPE /bobf/t_frw_key,
        lwt_act_pty   TYPE /iam/t_act_party,
        lwt_mod       TYPE /bobf/t_frw_modification,
        lwt_message   TYPE /bobf/t_frw_message_k,
        lrs_act_party TYPE REF TO /iam/s_act_party,
        lrc_change    TYPE REF TO /bobf/if_tra_change,
        lrc_message   TYPE REF TO /bobf/if_frw_message,
        lrc_error     TYPE REF TO /bobf/cx_frw,
        lwv_rejected  TYPE abap_bool.

  CHECK im_issue_key IS NOT INITIAL.

*---------------------------------------------------------------------*
* 1. MOC Owner(s) of the MOC (party node, BOPF buffer)
*---------------------------------------------------------------------*
  CALL FUNCTION 'ZMOC_GET_PARTY'
    EXPORTING
      im_issue_key = im_issue_key
    TABLES
      t_party      = lwt_iss_party.

  DELETE lwt_iss_party WHERE party_role_code <> lc_role_owner
                          OR bupa_uuid IS INITIAL.

*---------------------------------------------------------------------*
* 2. Activity types that carry the MOC Owner role (/IAM/C_ACTPTY)
*---------------------------------------------------------------------*
  SELECT acttype
    FROM /iam/c_actpty
    WHERE application     = 'MOC'
      AND party_role_code = @lc_role_owner
    INTO TABLE @DATA(lwt_owner_type).

  CHECK lwt_owner_type IS NOT INITIAL.

*---------------------------------------------------------------------*
* 3. Activities: the new ones (submit) or all open ones of the MOC
*---------------------------------------------------------------------*
  IF im_act_t IS NOT INITIAL.
    lwt_act = im_act_t.
  ELSE.
    SELECT db_key         AS zact_key,
           act_type       AS zacttype,
           par_issue_uuid AS zpar_issue_id
      FROM /iam/d_act_root
      WHERE par_issue_uuid = @im_issue_key
        AND lcycle_cd IN ( @/iam/if_act_activity_status_c=>sc_root-lifecycle-v_created,
                           @/iam/if_act_activity_status_c=>sc_root-lifecycle-v_notified,
                           @/iam/if_act_activity_status_c=>sc_root-lifecycle-v_in_process,
                           @/iam/if_act_activity_status_c=>sc_root-lifecycle-v_new,
                           @/iam/if_act_activity_status_c=>sc_root-lifecycle-v_postponed,
                           @/iam/if_act_activity_status_c=>sc_root-lifecycle-v_returned )
      INTO CORRESPONDING FIELDS OF TABLE @lwt_act.
  ENDIF.

* only activity types configured for the MOC Owner
  LOOP AT lwt_act INTO DATA(lws_act).
    IF NOT line_exists( lwt_owner_type[ acttype = lws_act-zacttype ] ).
      DELETE lwt_act.
    ENDIF.
  ENDLOOP.

  CHECK lwt_act IS NOT INITIAL.

  lwt_act_key = VALUE #( FOR ls_a IN lwt_act ( key = ls_a-zact_key ) ).

  DATA(lrc_srv_act) = /bobf/cl_tra_serv_mgr_factory=>get_service_manager(
                        /iam/if_act_activity_c=>sc_bo_key ).

  TRY.
*---------------------------------------------------------------------*
* 4. Owner rows already on these activities
*---------------------------------------------------------------------*
      lrc_srv_act->retrieve_by_association(
        EXPORTING
          iv_node_key    = /iam/if_act_activity_c=>sc_node-root
          it_key         = lwt_act_key
          iv_association = /iam/if_act_activity_c=>sc_association-root-party
          iv_fill_data   = abap_true
        IMPORTING
          et_data        = lwt_act_pty ).

      DELETE lwt_act_pty WHERE party_role_code <> lc_role_owner.

*---------------------------------------------------------------------*
* 5. Compare per activity: remove old owner, add missing owner
*---------------------------------------------------------------------*
      LOOP AT lwt_act INTO lws_act.

*       a) owner on the activity who is no longer MOC Owner -> delete
        LOOP AT lwt_act_pty INTO DATA(lws_pty)
             WHERE root_key = lws_act-zact_key.
          IF NOT line_exists( lwt_iss_party[ bupa_uuid = lws_pty-bupa_uuid ] ).
            APPEND VALUE #( node        = /iam/if_act_activity_c=>sc_node-party
                            key         = lws_pty-key
                            root_key    = lws_pty-root_key
                            change_mode = /bobf/if_frw_c=>sc_modify_delete ) TO lwt_mod.
          ENDIF.
        ENDLOOP.

*       b) MOC Owner not yet on the activity -> create
        LOOP AT lwt_iss_party INTO DATA(lws_own).
          IF line_exists( lwt_act_pty[ root_key  = lws_act-zact_key
                                       bupa_uuid = lws_own-bupa_uuid ] ).
            CONTINUE.
          ENDIF.

          CREATE DATA lrs_act_party.
          lrs_act_party->key             = /bobf/cl_frw_factory=>get_new_key( ).
          lrs_act_party->bupa_uuid       = lws_own-bupa_uuid.
          lrs_act_party->partner_id      = lws_own-partner_id.
          lrs_act_party->party_role_code = lws_own-party_role_code.
          lrs_act_party->origin_cd       = lws_own-origin_cd.
          lrs_act_party->parent_key      = lws_act-zact_key.
          lrs_act_party->root_key        = lws_act-zact_key.

          APPEND VALUE #( node        = /iam/if_act_activity_c=>sc_node-party
                          key         = lrs_act_party->key
                          data        = lrs_act_party
                          change_mode = /bobf/if_frw_c=>sc_modify_create
                          source_node = /iam/if_act_activity_c=>sc_node-root
                          source_key  = lws_act-zact_key
                          association = /iam/if_act_activity_c=>sc_association-root-party
                          root_key    = lws_act-zact_key ) TO lwt_mod.
        ENDLOOP.

      ENDLOOP.

*     Already in sync -> nothing to do
      IF lwt_mod IS INITIAL.
        RETURN.
      ENDIF.

*---------------------------------------------------------------------*
* 6. Apply (and save when called after the MOC save)
*---------------------------------------------------------------------*
      lrc_srv_act->modify(
        EXPORTING
          it_modification = lwt_mod
        IMPORTING
          eo_change       = lrc_change
          eo_message      = lrc_message ).

      IF lrc_message IS BOUND AND lrc_message->check( ) = abap_true.
        lrc_message->get_messages( IMPORTING et_message = lwt_message ).
        LOOP AT lwt_message INTO DATA(lws_message) WHERE message IS BOUND.
          APPEND VALUE #( type    = 'E'
                          message = lws_message-message->get_text( ) ) TO t_return.
          EXIT.
        ENDLOOP.
        RETURN.
      ENDIF.

      IF im_save = abap_true.
        /bobf/cl_tra_trans_mgr_factory=>get_transaction_manager( )->save(
          IMPORTING
            ev_rejected = lwv_rejected ).
        IF lwv_rejected = abap_true.
          APPEND VALUE #( type    = 'E'
                          message = 'MOC Owner could not be updated on the activities' )
            TO t_return.
        ENDIF.
      ENDIF.

    CATCH /bobf/cx_frw INTO lrc_error.
      APPEND VALUE #( type = 'E' message = lrc_error->get_text( ) ) TO t_return.
  ENDTRY.

ENDFUNCTION.
```

---

## Step 2 – At submit: enhancement `ZENH_MOC_AREA_ACTV_ADD`

This is where the activities are created and the Area Manager is added.

1. **SE19** → Enhancement Implementation `ZENH_MOC_AREA_ACTV_ADD` → **Change**. It is in class `/IAM/CL_I_A_CR_AUTO_ACTIVITY`.
2. Go to the end of the method and find:

```abap
*--------------------------------------------------------------------*
* 4. Update Area Manager agains Activities
  CALL FUNCTION 'ZMOC_PARTY_ACT_CREATE'
   EXPORTING
     IM_ROOT_KEY       = <ls_root>-key
     IM_ACT_T          = lwt_activity
   IMPORTING
     EX_RETURN         = lws_return.
```

3. **Directly after** it (before `ENDMETHOD.`) insert:

```abap
*<BOI> MOC Owner on activities with role ZMOC_OWN (Z30 / Z31 / Z32)
  CALL FUNCTION 'ZMOC_PARTY_ACT_OWNER_SYNC'
    EXPORTING
      im_issue_key = <ls_root>-key
      im_act_t     = lwt_activity.
*<EOI>
```

4. Activate.

`IM_SAVE` is not set here: the new activities are saved together with the MOC submit, exactly like the Area Manager rows.

---

## Step 3 – Owner changed on a submitted MOC: enhancement `ZENH_MOC_ROOT_ADD_FLS_VAL`

1. **SE19** → `ZENH_MOC_ROOT_ADD_FLS_VAL` → **Change** → method **`IPO_ZENH_MOC_ROOT_ADD_FLS_VAL~GET_DATA`**.
2. Search for `ZMOC_ACTIVITY_ISS_SYNC` (block *"sync Issue Activity with MOC sub types"*, events `SAVE_AND_SUBMIT` / `FPM_SAVE`).
3. Inside that block, find the end of the message loop after the sync call:

```abap
                APPEND lws_msg TO et_messages.
              ENDLOOP.

            ENDIF.
          ENDIF.
        ENDIF.
      ENDIF.
```

4. Insert the new lines **between `ENDLOOP.` and the first `ENDIF.`**, so they are still inside `IF <lfs_iss_key> IS ASSIGNED AND <lfs_iss_key> IS NOT INITIAL.`:

```abap
                APPEND lws_msg TO et_messages.
              ENDLOOP.

*<BOI> MOC Owner changed on a submitted MOC -> update open activities
              IF io_event->mv_event_id = 'FPM_SAVE'.
                CLEAR lwt_returna.
                CALL FUNCTION 'ZMOC_PARTY_ACT_OWNER_SYNC'
                  EXPORTING
                    im_issue_key = <lfs_iss_key>
                    im_save      = abap_true
                  TABLES
                    t_return     = lwt_returna.

                LOOP AT lwt_returna INTO lws_return WHERE type = 'E' OR type = 'A'.
                  CLEAR lws_msg.
                  lws_msg-msgid       = '00'.
                  lws_msg-msgno       = '208'.
                  lws_msg-severity    = 'W'.
                  lws_msg-parameter_1 = lws_return-message.
                  APPEND lws_msg TO et_messages.
                  EXIT.
                ENDLOOP.
              ENDIF.
*<EOI>

            ENDIF.
          ENDIF.
        ENDIF.
      ENDIF.
```

5. Activate.

Why only on `FPM_SAVE`: at `SAVE_AND_SUBMIT` the activities are created in Step 2, which already adds the owner. On later saves, the FM only changes something when the owner was really changed. Otherwise it returns without any update.

---

## Step 4 – Transport

One workbench TR containing:
- FM `ZMOC_PARTY_ACT_OWNER_SYNC`, which brings function group `ZMOC_FUG` (changed include)
- enhancement implementations `ZENH_MOC_AREA_ACTV_ADD` and `ZENH_MOC_ROOT_ADD_FLS_VAL`

No customizing is needed, because `/IAM/C_ACTPTY` already has `ZMOC_OWN` for Z30/Z31/Z32.

## Step 5 – Tests (DVJ)

| # | Test | Expected |
|---|---|---|
| 1 | Create MOC, save (not submitted) | No activities yet, nothing to check |
| 2 | Submit the MOC | Activities of type Z30, Z31, Z32 show the MOC Owner in their Persons Involved, role MOC Owner. Area Manager activities (Z04, Z10, Z33) unchanged |
| 3 | SE16N `/IAM/D_ACT_PARTY` → `ROOT_KEY` = DB_KEY of a Z30 activity | One row `ZMOC_OWN` with the owner's BP |
| 4 | Save the MOC again without changes | No new owner row (no duplicates) |
| 5 | As admin / Area Manager change the MOC Owner → Save | Open Z30/Z31/Z32 activities: old owner removed, new owner added. Completed activities unchanged |
| 6 | Change the area of the submitted MOC → Save | Area Manager replaced as today; owner unchanged |
| 7 | Multiple-area / Global MOC | Same as single-area |
| 8 | MOC with 2 owners (if allowed) | Both owners on each owner-type activity |

## Notes
- Only **open** activities are updated on an owner change (Created, Notified, In Process, New, Postponed, Returned). Completed and approved activities keep the owner they had, which preserves the history.
- If Z30 / Z31 / Z32 are created later than the submit (e.g. by another custom FM), add the same call after that creation, with `IM_ACT_T` = the new activity keys.
