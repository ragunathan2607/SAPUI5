*&---------------------------------------------------------------------*
*& Report ZMOC_BG_EXE_REMINDER_NOTIF
*&---------------------------------------------------------------------*

*&------------------------------------------------------------------------*
*& Module              : EHSM -MOC                                        *
*& Object ID           : CRQ87378                                         *
*& Package             : ZMOC                                             *
*& Technical           : Murali Ramamoorthy(ramamomx)                     *
*& Functional Analyst  : Ragunathan(thirucrx)                             *
*& Created date        : 28.September.2026                                *
*& Description         : MOC Reminder Notification (background job)       *
*& Transport Request No: DVJK944044                                       *
*&------------------------------------------------------------------------*
*& Modification History (Include changes after production transport)      *
*&------------------------------------------------------------------------*
*& Request    |   Date     | Developer    |    Description
*&------------------------------------------------------------------------*
*&            | 19.11.2026 |              | Levels without time windows,
*&            |            |              | skip On Hold, test run checks
*&            |            |              | the log, full mail subject
*&------------------------------------------------------------------------*
*&            | <date>     | <developer>  | Mail layout aligned with the
*&            |            |              | other MOC mails (subject,
*&            |            |              | aligned detail table, footer)
*&            |            |              | Subject with MOC type, no
*&            |            |              | Activity ID / Regards in body
*&------------------------------------------------------------------------*
*&
*& Logic
*& 1. Read activities from /IAM/D_ACT_ROOT with ACT_TEMPLATE = EM_EXE
*&    (Execution), LCYCLE_CD = 02 (Notified) and not On Hold.
*& 2. Read the latest status 02 entry of the activity from
*&    ZMOC_ACT_CMT_LOG (ZKEY = DB_KEY). This is the Notified time.
*& 3. Hours pending = current time - Notified time.
*&      hours >= 48 -> reminder level 48
*&      hours >= 36 -> reminder level 36
*&      hours >= 24 -> reminder level 24
*&    (highest level reached)
*& 4. Send one mail to the MOC owner (issue party ZMOC_OWN).
*&    ZMOC_REMIND_LOG keeps one row per activity, Notified time and
*&    level, so each reminder is sent only once - independent of the
*&    job interval (a late run sends the reminder at the next run).
*&
*& Note: time stamps are handled as UTC, same as ZMOC_ACT_CMT_LOG.
*&---------------------------------------------------------------------*
REPORT zmoc_bg_exe_reminder_notif LINE-SIZE 132 NO STANDARD PAGE HEADING.

*----------------------------------------------------------------------*
* Types
*----------------------------------------------------------------------*
TYPES: BEGIN OF gty_act,
         db_key         TYPE /iam/d_act_root-db_key,
         activity_id    TYPE /iam/d_act_root-activity_id,
         par_issue_uuid TYPE /iam/d_act_root-par_issue_uuid,
         notif_tstmp    TYPE timestamp,
       END OF gty_act,
       gty_t_act TYPE STANDARD TABLE OF gty_act WITH DEFAULT KEY.

TYPES: BEGIN OF gty_moc,
         issue_key   TYPE /bobf/conf_key,
         issue_id    TYPE /iam/d_i_root-issue_id,
         type_text   TYPE /iam/c_issuetypt-description,
         area_name   TYPE /iam/d_i_root-z_area_name,
         unit_name   TYPE /iam/d_i_root-z_unit_name,
         owner_name  TYPE but000-name1_text,
         owner_email TYPE ad_smtpadr,
       END OF gty_moc.

*----------------------------------------------------------------------*
* Constants
*----------------------------------------------------------------------*
CONSTANTS: gc_template_exec TYPE /iam/d_act_root-act_template   VALUE 'EM_EXE',
           gc_stat_notified TYPE /iam/d_act_root-lcycle_cd      VALUE '02',
           gc_not_deferred  TYPE /iam/d_act_root-deferral_cd    VALUE '01',
           gc_role_owner    TYPE /iam/s_i_party-party_role_code VALUE 'ZMOC_OWN',
           gc_lvl_24        TYPE zmoc_remind_log-rem_level VALUE '24',
           gc_lvl_36        TYPE zmoc_remind_log-rem_level VALUE '36',
           gc_lvl_48        TYPE zmoc_remind_log-rem_level VALUE '48',
           gc_hours_24      TYPE decfloat16 VALUE '24',
           gc_hours_36      TYPE decfloat16 VALUE '36',
           gc_hours_48      TYPE decfloat16 VALUE '48'.

*----------------------------------------------------------------------*
* Global data
*----------------------------------------------------------------------*
DATA: gwv_actid   TYPE /iam/d_act_root-activity_id,
      gwv_now     TYPE timestamp,
      gwv_since   TYPE timestamp,
      gwv_sent    TYPE i,
      gwv_skipped TYPE i,
      gwv_old     TYPE i,
      gwv_failed  TYPE i,
      gwt_acts    TYPE gty_t_act,
      gwt_moc     TYPE HASHED TABLE OF gty_moc WITH UNIQUE KEY issue_key.

*----------------------------------------------------------------------*
* Selection screen
*----------------------------------------------------------------------*
SELECTION-SCREEN BEGIN OF BLOCK b01 WITH FRAME TITLE TEXT-b01.
SELECT-OPTIONS gs_actid FOR gwv_actid NO INTERVALS.
PARAMETERS: gp_since TYPE sy-datum,
            gp_test  AS CHECKBOX DEFAULT 'X'.
SELECTION-SCREEN END OF BLOCK b01.

*----------------------------------------------------------------------*
* Main
*----------------------------------------------------------------------*
START-OF-SELECTION.

  PERFORM f_init.
  PERFORM f_get_activities.
  PERFORM f_process_activities.
  PERFORM f_show_summary.

*&---------------------------------------------------------------------*
*&      Form  F_INIT
*&---------------------------------------------------------------------*
*       Current time and optional start date
*----------------------------------------------------------------------*
FORM f_init.

  GET TIME STAMP FIELD gwv_now.

* Go-live safety: ignore activities notified before this date
  IF gp_since IS NOT INITIAL.
    CONVERT DATE gp_since TIME '000000'
      INTO TIME STAMP gwv_since TIME ZONE sy-zonlo.
  ENDIF.

ENDFORM.

*&---------------------------------------------------------------------*
*&      Form  F_GET_ACTIVITIES
*&---------------------------------------------------------------------*
*       Notified activities + latest Notified time from the status log
*----------------------------------------------------------------------*
FORM f_get_activities.

  SELECT r~db_key,
         r~activity_id,
         r~par_issue_uuid,
         MAX( l~zcreated_time ) AS notif_tstmp
    FROM /iam/d_act_root AS r
    LEFT OUTER JOIN zmoc_act_cmt_log AS l
      ON  l~zkey    = r~db_key
      AND l~zstatus = @gc_stat_notified
    WHERE r~act_template = @gc_template_exec
      AND r~lcycle_cd    = @gc_stat_notified
      AND r~deferral_cd  = @gc_not_deferred      " not On Hold / CR rejected
      AND r~activity_id IN @gs_actid
    GROUP BY r~db_key, r~activity_id, r~par_issue_uuid
    INTO CORRESPONDING FIELDS OF TABLE @gwt_acts.

ENDFORM.

*&---------------------------------------------------------------------*
*&      Form  F_PROCESS_ACTIVITIES
*&---------------------------------------------------------------------*
*       Check each activity and send the reminder when needed
*----------------------------------------------------------------------*
FORM f_process_activities.

  DATA: lwv_level TYPE zmoc_remind_log-rem_level,
        lwv_ok    TYPE abap_bool,
        lwv_name  TYPE /iam/d_act_dtxt-content,
        lws_moc   TYPE gty_moc.

  IF gwt_acts IS INITIAL.
    WRITE: / 'No Notified Execution (EM_EXE) activities found.'.
    RETURN.
  ENDIF.

  LOOP AT gwt_acts ASSIGNING FIELD-SYMBOL(<lfs_act>).

*   Notified time must exist in the status log
    IF <lfs_act>-notif_tstmp IS INITIAL.
      gwv_failed = gwv_failed + 1.
      WRITE: / 'No Notified entry in status log for activity', <lfs_act>-activity_id.
      CONTINUE.
    ENDIF.

    IF gwv_since IS NOT INITIAL AND <lfs_act>-notif_tstmp < gwv_since.
      gwv_old = gwv_old + 1.
      CONTINUE.
    ENDIF.

*   Hours pending since Notified
    TRY.
        DATA(lwv_secs) = cl_abap_tstmp=>subtract( tstmp1 = gwv_now
                                                  tstmp2 = <lfs_act>-notif_tstmp ).
      CATCH cx_parameter_invalid_range cx_parameter_invalid_type.
        gwv_failed = gwv_failed + 1.
        WRITE: / 'Time calculation failed for activity', <lfs_act>-activity_id.
        CONTINUE.
    ENDTRY.

    DATA(lwv_hours) = CONV decfloat16( lwv_secs / 3600 ).

*   Highest reminder level reached (blank = less than 24 hours)
    CLEAR lwv_level.
    PERFORM f_get_level USING lwv_hours CHANGING lwv_level.
    IF lwv_level IS INITIAL.
      CONTINUE.
    ENDIF.

*   MOC details and MOC owner
    CLEAR lws_moc.
    PERFORM f_get_moc USING <lfs_act>-par_issue_uuid CHANGING lws_moc.
    IF lws_moc-owner_email IS INITIAL.
      gwv_failed = gwv_failed + 1.
      WRITE: / 'No MOC owner e-mail found for activity', <lfs_act>-activity_id.
      CONTINUE.
    ENDIF.

*   Test run: only show what would be sent (skip reminders already sent)
    IF gp_test = abap_true.
      SELECT SINGLE @abap_true FROM zmoc_remind_log
        WHERE act_key     = @<lfs_act>-db_key
          AND notif_tstmp = @<lfs_act>-notif_tstmp
          AND rem_level   = @lwv_level
        INTO @DATA(lwv_done).
      IF sy-subrc = 0.
        gwv_skipped = gwv_skipped + 1.
        CONTINUE.
      ENDIF.
      WRITE: / 'TEST - level', lwv_level, 'activity', <lfs_act>-activity_id,
               'hours', lwv_hours DECIMALS 2, 'to', lws_moc-owner_email.
      CONTINUE.
    ENDIF.

*   Reserve the reminder first. If it already exists, mail was sent.
    CLEAR lwv_ok.
    PERFORM f_claim_reminder USING <lfs_act>-db_key
                                   <lfs_act>-notif_tstmp
                                   lwv_level
                                   lws_moc-owner_email
                          CHANGING lwv_ok.
    IF lwv_ok = abap_false.
      gwv_skipped = gwv_skipped + 1.
      CONTINUE.
    ENDIF.

    CLEAR: lwv_name, lwv_ok.
    PERFORM f_get_act_name USING <lfs_act>-db_key CHANGING lwv_name.

    PERFORM f_send_mail USING lws_moc
                              <lfs_act>-activity_id
                              lwv_name
                              <lfs_act>-notif_tstmp
                              lwv_level
                     CHANGING lwv_ok.

    IF lwv_ok = abap_true.
      gwv_sent = gwv_sent + 1.
      WRITE: / 'Sent - level', lwv_level, 'activity', <lfs_act>-activity_id,
               'to', lws_moc-owner_email.
    ELSE.
*     F_SEND_MAIL rolled back the reservation, so the next run retries
      gwv_failed = gwv_failed + 1.
      WRITE: / 'Mail failed for activity', <lfs_act>-activity_id.
    ENDIF.

  ENDLOOP.

ENDFORM.

*&---------------------------------------------------------------------*
*&      Form  F_GET_LEVEL
*&---------------------------------------------------------------------*
*       Highest reminder level reached (blank = no reminder yet).
*       ZMOC_REMIND_LOG makes sure each level is sent only once per
*       Notified time - works with any job interval.
*----------------------------------------------------------------------*
FORM f_get_level USING    i_hours TYPE decfloat16
                 CHANGING c_level TYPE zmoc_remind_log-rem_level.

  IF i_hours >= gc_hours_48.
    c_level = gc_lvl_48.
  ELSEIF i_hours >= gc_hours_36.
    c_level = gc_lvl_36.
  ELSEIF i_hours >= gc_hours_24.
    c_level = gc_lvl_24.
  ENDIF.

ENDFORM.

*&---------------------------------------------------------------------*
*&      Form  F_GET_MOC
*&---------------------------------------------------------------------*
*       MOC details and MOC owner (read once per MOC, then kept)
*----------------------------------------------------------------------*
FORM f_get_moc USING    i_issue_key TYPE /bobf/conf_key
               CHANGING cs_moc      TYPE gty_moc.

  DATA: lwt_party TYPE /iam/t_i_party,
        lwv_dummy TYPE string.

  READ TABLE gwt_moc INTO cs_moc WITH TABLE KEY issue_key = i_issue_key.
  IF sy-subrc = 0.
    RETURN.
  ENDIF.

  cs_moc-issue_key = i_issue_key.

  SELECT SINGLE issue_id, issue_type, z_area_name, z_unit_name
    FROM /iam/d_i_root
    WHERE db_key = @i_issue_key
    INTO ( @cs_moc-issue_id, @DATA(lwv_issue_type),
           @cs_moc-area_name, @cs_moc-unit_name ).

* MOC type text (MOC / Alternate MOC / Emergency MOC ...) for the subject
  SELECT SINGLE description
    FROM /iam/c_issuetypt
    WHERE application = 'MOC'
      AND issue_type  = @lwv_issue_type
      AND langu       = @sy-langu
    INTO @cs_moc-type_text.
  IF sy-subrc <> 0.
    cs_moc-type_text = lwv_issue_type.
  ENDIF.

* MOC owner = issue party with role ZMOC_OWN (same FM as SEND_NOTIFICATION)
  CALL FUNCTION 'ZMOC_GET_PARTY'
    EXPORTING
      im_issue_key = i_issue_key
    TABLES
      t_party      = lwt_party.

  READ TABLE lwt_party INTO DATA(lws_party)
     WITH TABLE KEY party_role_cd
     COMPONENTS party_role_code = gc_role_owner.

  IF sy-subrc = 0.

    SELECT SINGLE name1_text
      FROM but000
      WHERE partner = @lws_party-partner_id
      INTO @cs_moc-owner_name.

*   Same e-mail clean up as SEND_NOTIFICATION (remove mailto: and ?...)
    DATA(lwv_mail) = lws_party-email_uri.
    REPLACE FIRST OCCURRENCE OF 'mailto:' IN lwv_mail WITH ''.
    SPLIT lwv_mail AT '?' INTO DATA(lwv_clean) lwv_dummy.

    IF lwv_clean IS INITIAL.
      lwv_clean = lws_party-email_address.
    ENDIF.
    cs_moc-owner_email = lwv_clean.

  ENDIF.

  INSERT cs_moc INTO TABLE gwt_moc.

ENDFORM.

*&---------------------------------------------------------------------*
*&      Form  F_GET_ACT_NAME
*&---------------------------------------------------------------------*
*       Activity name (description text)
*----------------------------------------------------------------------*
FORM f_get_act_name USING    i_act_key TYPE /bobf/conf_key
                    CHANGING c_name    TYPE /iam/d_act_dtxt-content.

  SELECT SINGLE db_key
    FROM /iam/d_act_desc
    WHERE parent_key = @i_act_key
      AND desc_type  = 'DESCR'
    INTO @DATA(lwv_desc_key).

  IF sy-subrc = 0.
    SELECT SINGLE content
      FROM /iam/d_act_dtxt
      WHERE parent_key = @lwv_desc_key
      INTO @c_name.
  ENDIF.

ENDFORM.

*&---------------------------------------------------------------------*
*&      Form  F_CLAIM_REMINDER
*&---------------------------------------------------------------------*
*       Insert log row. If it already exists, the reminder was sent.
*----------------------------------------------------------------------*
FORM f_claim_reminder USING    i_act_key     TYPE /bobf/conf_key
                               i_notif_tstmp TYPE timestamp
                               i_level       TYPE zmoc_remind_log-rem_level
                               i_email       TYPE ad_smtpadr
                      CHANGING c_ok          TYPE abap_bool.

  DATA(lws_log) = VALUE zmoc_remind_log( act_key     = i_act_key
                                         notif_tstmp = i_notif_tstmp
                                         rem_level   = i_level
                                         sent_tstmp  = gwv_now
                                         email       = i_email ).

  INSERT zmoc_remind_log FROM lws_log.
  c_ok = xsdbool( sy-subrc = 0 ).

ENDFORM.

*&---------------------------------------------------------------------*
*&      Form  F_ADD_ROW
*&---------------------------------------------------------------------*
*       One aligned "Label : Value" row of the mail detail table
*----------------------------------------------------------------------*
FORM f_add_row USING    i_label TYPE string
                        i_value TYPE any
               CHANGING c_rows  TYPE string.

  DATA(lwv_value) = escape( val    = condense( CONV string( i_value ) )
                            format = cl_abap_format=>e_html_text ).

  c_rows = c_rows &&
    |<tr>| &&
    |<td style="width:140px;padding:4px 10px 4px 0;vertical-align:top;white-space:nowrap;">| &&
    |<strong>{ i_label }</strong></td>| &&
    |<td style="padding:4px 4px 4px 0;vertical-align:top;">:</td>| &&
    |<td style="padding:4px 0;vertical-align:top;">{ lwv_value }</td>| &&
    |</tr>|.

ENDFORM.

*&---------------------------------------------------------------------*
*&      Form  F_SEND_MAIL
*&---------------------------------------------------------------------*
*       Send the reminder mail. On failure the log row is rolled back.
*       Layout same as the other MOC mails:
*       Dear <name> / intro / aligned MOC details / link /
*       do-not-reply note
*----------------------------------------------------------------------*
FORM f_send_mail USING    i_moc         TYPE gty_moc
                          i_act_id      TYPE /iam/d_act_root-activity_id
                          i_act_name    TYPE /iam/d_act_dtxt-content
                          i_notif_tstmp TYPE timestamp
                          i_level       TYPE zmoc_remind_log-rem_level
                 CHANGING c_ok          TYPE abap_bool.

  DATA: lwv_subject TYPE string,
        lwv_rows    TYPE string.

  c_ok = abap_false.

* Activity link - same utility as SEND_NOTIFICATION
  DATA(lwv_link) = zehs_cl_utility=>zget_act_link( im_act_no = i_act_id ).

* Notified date and time in user time zone
  CONVERT TIME STAMP i_notif_tstmp TIME ZONE sy-zonlo
    INTO DATE DATA(lwv_date) TIME DATA(lwv_time).
  DATA(lwv_since) = |{ lwv_date+6(2) }/{ lwv_date+4(2) }/{ lwv_date(4) } { lwv_time(2) }:{ lwv_time+2(2) }|.

  DATA(lwv_pending) = SWITCH string( i_level
                        WHEN gc_lvl_24 THEN `24 hours`
                        WHEN gc_lvl_36 THEN `36 hours`
                        ELSE                `48 hours` ).

* Subject: Reminder: | <MOC Type> | Execution Activity Pending | <MOC Number>
  lwv_subject = |Reminder: \| { condense( CONV string( i_moc-type_text ) ) } \| | &&
                |Execution Activity Pending \| { condense( CONV string( i_moc-issue_id ) ) }|.

* MOC details - one aligned row per field
  PERFORM f_add_row USING `MOC Number`  i_moc-issue_id   CHANGING lwv_rows.
  PERFORM f_add_row USING `Area Name`   i_moc-area_name  CHANGING lwv_rows.
  PERFORM f_add_row USING `Unit Name`   i_moc-unit_name  CHANGING lwv_rows.
  PERFORM f_add_row USING `MOC Owner`   i_moc-owner_name CHANGING lwv_rows.
  PERFORM f_add_row USING `Activity`    i_act_name       CHANGING lwv_rows.
  PERFORM f_add_row USING `Notified On` lwv_since        CHANGING lwv_rows.
  DATA(lwv_pend_txt) = |More than { lwv_pending }|.
  PERFORM f_add_row USING `Pending For` lwv_pend_txt     CHANGING lwv_rows.

  DATA(lwv_owner) = escape( val    = condense( CONV string( i_moc-owner_name ) )
                            format = cl_abap_format=>e_html_text ).
  IF lwv_owner IS INITIAL.
    lwv_owner = `User`.
  ENDIF.

  DATA(lwv_html) =
    |<html><body>| &&
    |<div style="font-family:Arial,sans-serif;font-size:14px;color:#222222;">| &&
    |<p>Dear { lwv_owner },</p>| &&
    |<p>This is a reminder that the following <strong>Execution</strong> activity of your MOC | &&
    |has been in <strong>Notified</strong> status for more than <strong>{ lwv_pending }</strong>.</p>| &&
    |<p>Please review the details below and complete the required action:</p>| &&
    |<table cellpadding="0" cellspacing="0" border="0" | &&
    |style="border-collapse:collapse;font-family:Arial,sans-serif;font-size:14px;">| &&
    lwv_rows &&
    |</table>| &&
    |<p style="margin-top:16px;">Please click <a href="{ lwv_link }"><strong>here</strong></a> | &&
    |to open the activity.</p>| &&
    |<p style="font-size:12px;color:#666666;">| &&
    |<strong>This is a system generated email. Please do not reply.</strong></p>| &&
    |</div>| &&
    |</body></html>|.

  TRY.
      DATA(lo_request) = cl_bcs=>create_persistent( ).

      DATA(lo_document) = cl_document_bcs=>create_document(
                            i_type    = 'HTM'
                            i_subject = CONV so_obj_des( lwv_subject )
                            i_text    = cl_bcs_convert=>string_to_soli( lwv_html ) ).
      lo_request->set_document( lo_document ).

*     Full subject (the document subject above is cut at 50 characters)
      lo_request->set_message_subject( ip_subject = lwv_subject ).

      lo_request->add_recipient(
        i_recipient = cl_cam_address_bcs=>create_internet_address( i_moc-owner_email ) ).

      lo_request->set_send_immediately( abap_true ).

      c_ok = lo_request->send( ).

      IF c_ok = abap_true.
        COMMIT WORK.
      ELSE.
        ROLLBACK WORK.
      ENDIF.

    CATCH cx_bcs.
      ROLLBACK WORK.
      c_ok = abap_false.
  ENDTRY.

ENDFORM.

*&---------------------------------------------------------------------*
*&      Form  F_SHOW_SUMMARY
*&---------------------------------------------------------------------*
FORM f_show_summary.

  SKIP.
  WRITE: / 'Activities checked      :', lines( gwt_acts ),
         / 'Mails sent              :', gwv_sent,
         / 'Already sent            :', gwv_skipped,
         / 'Older than start date   :', gwv_old,
         / 'Failed / no data        :', gwv_failed.

ENDFORM.
