*&---------------------------------------------------------------------*
*& Report ZMOC_REMINDER_NOTIFICATION
*&---------------------------------------------------------------------*
*&------------------------------------------------------------------------*
*& Module              : EHSM -MOC                                        *
*& Object ID           : CRQ87378                                         *
*& Package             : ZMOC                                             *
*& Technical           : Akash Pathak(pathak)                             *
*& Functional Analyst  : Ragunathan(thirucrx)                             *
*& Created date        : 28.September.2026                                *
*& Description         : MOC Reminder Notification                        *
*& Transport Request No: DVJK943141                                       *
*&------------------------------------------------------------------------*
*& Modification History (Include changes after production transport)      *
*&------------------------------------------------------------------------*
*& Request    |   Date     | Developer    |    Description
*&------------------------------------------------------------------------*
*&            | 19.11.2026 |              | MOC only, skip On Hold, local
*&            |            |              | date from timestamp, title =
*&            |            |              | EXPLN text, line-based mail
*&            |            |              | body, unique recipients
*&------------------------------------------------------------------------*
*&            | <date>     | <developer>  | HTML mail built in code (no
*&            |            |              | SO10 texts), same layout as
*&            |            |              | the other MOC mails: subject
*&            |            |              | Reminder n: | Text | MOC No,
*&            |            |              | aligned detail table, link,
*&            |            |              | do-not-reply line. One mail:
*&            |            |              | To = Process Safety team,
*&            |            |              | CC = MOC Owner(s)
*&------------------------------------------------------------------------*
*&
*& Logic
*& 1. Open MOCs: application MOC, status 05 In Process, not On Hold.
*& 2. Reminder base = approval of the Area Manager Startup Approval
*&    activity (ZAM_SU_APP, status 07) from ZMOC_ACT_CMT_LOG (latest).
*& 3. Days since approval = 90 -> Reminder 1, 173 -> Reminder 2,
*&    181 -> Reminder 3 (overdue alert).
*& 4. One mail: To = Process Safety team (TVARVC
*&    ZEHS_PROC_SAF_TEAM_EMAIL), CC = MOC Owner(s). If the TVARVC
*&    entry is empty, the MOC Owner(s) get the mail in To.
*&---------------------------------------------------------------------*
REPORT zmoc_reminder_notification.

TYPES:
  BEGIN OF gty_moc_data,
    db_key      TYPE /iam/d_i_root-db_key,
    issue_id    TYPE /iam/d_i_root-issue_id,
    issue_type  TYPE /iam/d_i_root-issue_type,
    type_text   TYPE string,
    date_time   TYPE /iam/d_i_date-date_time,
    appr_date   TYPE sy-datum,
    moc_title   TYPE string,
    diff_days   TYPE i,
    area_name   TYPE /iam/d_i_root-z_area_name,
    unit_name   TYPE /iam/d_i_root-z_unit_name,
  END OF gty_moc_data.

TYPES:
  BEGIN OF gty_partner,
    partner_id TYPE /iam/d_i_party-partner_id,
  END OF gty_partner.

CONSTANTS:
  gc_appl_moc     TYPE /iam/d_i_root-application VALUE 'MOC',
  gc_lcycle_cd    TYPE /iam/d_i_root-lcycle_cd   VALUE '05',   " In Process
  gc_not_deferred TYPE /iam/d_i_root-deferral_cd VALUE '01',   " not On Hold
  gc_tmpl_su_app  TYPE /iam/d_act_root-act_template VALUE 'ZAM_SU_APP', " Area Manager Startup Approval
  gc_act_approved TYPE /iam/d_act_root-lcycle_cd    VALUE '07',         " Approved
  gc_desc_title   TYPE /iam/d_i_desc-desc_type   VALUE 'EXPLN', " MOC title
  gc_days_rem1    TYPE i                         VALUE 90,
  gc_days_rem2    TYPE i                         VALUE 173,
  gc_days_rem3    TYPE i                         VALUE 181,
  gc_party_own    TYPE /iam/d_i_party-party_role_code VALUE 'ZMOC_OWN',
  gc_tvarvc_saf   TYPE tvarvc-name               VALUE 'ZEHS_PROC_SAF_TEAM_EMAIL'.

DATA: gwf_today    TYPE sy-datum,
      gwl_moc_data TYPE STANDARD TABLE OF gty_moc_data WITH EMPTY KEY,
      gwl_recip    TYPE STANDARD TABLE OF adr6-smtp_addr WITH EMPTY KEY,   " CC: MOC Owner(s)
      gwl_to       TYPE STANDARD TABLE OF adr6-smtp_addr WITH EMPTY KEY,   " To: Process Safety team
      gwl_partner  TYPE STANDARD TABLE OF gty_partner WITH EMPTY KEY,
      gwf_owners   TYPE string,
      gwf_subject  TYPE string,
      gwf_html     TYPE string.

START-OF-SELECTION.
  gwf_today = sy-datum.
  PERFORM f_fetch_root_data.
  PERFORM f_fetch_description.
  PERFORM f_process_notification.

*&---------------------------------------------------------------------*
*& Form f_fetch_root_data
*&   Reminder base = actual approval of the 'Area Manager Startup
*&   Approval' activity (ZAM_SU_APP), taken from ZMOC_ACT_CMT_LOG
*&   (status 07, latest entry if approved again after a rejection)
*&---------------------------------------------------------------------*
FORM f_fetch_root_data.

  DATA: lwf_approval_date TYPE sy-datum,
        lwf_time          TYPE sy-uzeit,
        lwf_diff          TYPE i.

  " Open MOCs: application MOC, In Process, not On Hold
  SELECT db_key, issue_id, issue_type, z_area_name, z_unit_name
    FROM /iam/d_i_root
    WHERE application = @gc_appl_moc
      AND lcycle_cd   = @gc_lcycle_cd
      AND deferral_cd = @gc_not_deferred
    INTO TABLE @DATA(gwl_root). "#EC CI_NOFIELD

  IF gwl_root IS INITIAL.
    WRITE: / TEXT-001.
    STOP.
  ENDIF.

  SORT gwl_root BY db_key.
  DELETE ADJACENT DUPLICATES FROM gwl_root COMPARING db_key.

  " Startup approval time per MOC: activity ZAM_SU_APP is currently
  " Approved (07); all comment-log entries with status 07
  SELECT a~par_issue_uuid  AS parent_key,
         l~zcreated_time   AS date_time
    FROM /iam/d_act_root AS a
    INNER JOIN zmoc_act_cmt_log AS l
      ON l~zact_id = a~activity_id
    FOR ALL ENTRIES IN @gwl_root
    WHERE a~par_issue_uuid = @gwl_root-db_key
      AND a~act_template   = @gc_tmpl_su_app
      AND a~lcycle_cd      = @gc_act_approved
      AND l~zstatus        = @gc_act_approved
    INTO TABLE @DATA(gwl_date).

  DELETE gwl_date WHERE date_time IS INITIAL.

  " Keep only the latest approval per MOC (approved again after a rejection)
  SORT gwl_date BY parent_key ASCENDING date_time DESCENDING.
  DELETE ADJACENT DUPLICATES FROM gwl_date COMPARING parent_key.

  LOOP AT gwl_root ASSIGNING FIELD-SYMBOL(<gfs_root>).
    " no approved startup yet -> no reminder
    READ TABLE gwl_date ASSIGNING FIELD-SYMBOL(<gfs_date>)
      WITH KEY parent_key = <gfs_root>-db_key BINARY SEARCH.
    IF sy-subrc <> 0.
      CONTINUE.
    ENDIF.

    CLEAR: lwf_approval_date, lwf_time, lwf_diff.

    " Log time is a UTC timestamp - convert to the local date
    CONVERT TIME STAMP <gfs_date>-date_time TIME ZONE sy-zonlo
      INTO DATE lwf_approval_date TIME lwf_time.

    lwf_diff = gwf_today - lwf_approval_date.

    IF lwf_diff = gc_days_rem1 OR lwf_diff = gc_days_rem2 OR lwf_diff = gc_days_rem3.
      INSERT VALUE #(
        db_key      = <gfs_root>-db_key
        issue_id    = <gfs_root>-issue_id
        issue_type  = <gfs_root>-issue_type
        area_name   = <gfs_root>-z_area_name
        unit_name   = <gfs_root>-z_unit_name
        date_time   = <gfs_date>-date_time
        appr_date   = lwf_approval_date
        diff_days   = lwf_diff
      ) INTO TABLE gwl_moc_data.
    ENDIF.
  ENDLOOP.

ENDFORM.

*&---------------------------------------------------------------------*
*& Form f_fetch_description
*&   MOC title (EXPLN) and MOC type text
*&---------------------------------------------------------------------*
FORM f_fetch_description.

  CHECK gwl_moc_data IS NOT INITIAL.

  " MOC title = short text of description type EXPLN
  SELECT d~parent_key AS root_key, t~langu, t~text
    FROM /iam/d_i_desc AS d
    INNER JOIN /iam/d_i_desc_tx AS t ON t~parent_key = d~db_key
    FOR ALL ENTRIES IN @gwl_moc_data
    WHERE d~parent_key = @gwl_moc_data-db_key
      AND d~desc_type  = @gc_desc_title
    INTO TABLE @DATA(gwl_desc).

  " MOC type texts (MOC / Alternate / Emergency ...)
  SELECT issue_type, description
    FROM /iam/c_issuetypt
    WHERE application = @gc_appl_moc
      AND langu       = @sy-langu
    INTO TABLE @DATA(gwl_type).

  LOOP AT gwl_moc_data ASSIGNING FIELD-SYMBOL(<gfs_moc>).
    " logon language first, otherwise any language
    READ TABLE gwl_desc ASSIGNING FIELD-SYMBOL(<gfs_desc_row>)
      WITH KEY root_key = <gfs_moc>-db_key langu = sy-langu.
    IF sy-subrc <> 0.
      READ TABLE gwl_desc ASSIGNING <gfs_desc_row>
        WITH KEY root_key = <gfs_moc>-db_key.
    ENDIF.
    IF sy-subrc = 0 AND <gfs_desc_row>-text IS NOT INITIAL.
      <gfs_moc>-moc_title = <gfs_desc_row>-text.
    ENDIF.

    READ TABLE gwl_type INTO DATA(gwa_type)
      WITH KEY issue_type = <gfs_moc>-issue_type.
    <gfs_moc>-type_text = COND #( WHEN sy-subrc = 0
                                  THEN condense( CONV string( gwa_type-description ) )
                                  ELSE condense( CONV string( <gfs_moc>-issue_type ) ) ).
  ENDLOOP.

ENDFORM.

*&---------------------------------------------------------------------*
*& Form f_process_notification
*&---------------------------------------------------------------------*
FORM f_process_notification.

  IF gwl_moc_data IS INITIAL.
    WRITE: / TEXT-002.
    RETURN.
  ENDIF.

  LOOP AT gwl_moc_data ASSIGNING FIELD-SYMBOL(<gfs_moc1>).
    CLEAR: gwl_recip, gwl_to, gwf_owners.
    PERFORM f_fetch_recipients USING <gfs_moc1>-db_key.

    IF gwl_to IS INITIAL.
      WRITE: / TEXT-003, <gfs_moc1>-issue_id.
      CONTINUE.
    ENDIF.

    PERFORM f_build_and_send_email USING <gfs_moc1>.
  ENDLOOP.

ENDFORM.

*&---------------------------------------------------------------------*
*& Form f_fetch_recipients
*&   To = Process Safety team, CC = MOC Owner(s); also the owner names
*&---------------------------------------------------------------------*
FORM f_fetch_recipients USING f_db_key TYPE /iam/d_i_root-db_key.

  DATA: lt_issue_party TYPE /iam/t_i_party.

  CLEAR gwl_partner.

  " MOC Owner(s) of the MOC
  CALL FUNCTION 'ZMOC_GET_PARTY'
    EXPORTING
      im_issue_key = f_db_key
    TABLES
      t_party      = lt_issue_party.

  LOOP AT lt_issue_party INTO DATA(ls_iss_party)
    WHERE party_role_code = gc_party_own.
    APPEND VALUE #( partner_id = ls_iss_party-partner_id ) TO gwl_partner.
  ENDLOOP.

  IF gwl_partner IS NOT INITIAL.
    SORT gwl_partner BY partner_id.
    DELETE ADJACENT DUPLICATES FROM gwl_partner COMPARING partner_id.

    SELECT adr6~smtp_addr
      FROM but000
      INNER JOIN adr6 ON adr6~addrnumber = but000~addrcomm
      FOR ALL ENTRIES IN @gwl_partner
      WHERE but000~partner  = @gwl_partner-partner_id
        AND adr6~smtp_addr <> ''
      INTO TABLE @gwl_recip.

    " Owner names for the mail body
    SELECT name1_text
      FROM but000
      FOR ALL ENTRIES IN @gwl_partner
      WHERE partner = @gwl_partner-partner_id
      INTO TABLE @DATA(lwl_names).
    LOOP AT lwl_names INTO DATA(lwa_name) WHERE name1_text IS NOT INITIAL.
      gwf_owners = COND #( WHEN gwf_owners IS INITIAL
                           THEN condense( CONV string( lwa_name-name1_text ) )
                           ELSE |{ gwf_owners }, { condense( CONV string( lwa_name-name1_text ) ) }| ).
    ENDLOOP.
  ENDIF.

  " Process Safety team (TVARVC) -> To
  PERFORM f_fetch_saf_team_email CHANGING gwl_to.

  " each address only once (case-insensitive)
  LOOP AT gwl_recip ASSIGNING FIELD-SYMBOL(<gfs_recip>).
    TRANSLATE <gfs_recip> TO LOWER CASE.
  ENDLOOP.
  SORT gwl_recip.
  DELETE ADJACENT DUPLICATES FROM gwl_recip.

  LOOP AT gwl_to ASSIGNING FIELD-SYMBOL(<gfs_to>).
    TRANSLATE <gfs_to> TO LOWER CASE.
  ENDLOOP.
  SORT gwl_to.
  DELETE ADJACENT DUPLICATES FROM gwl_to.

  " an address already in To is not repeated in CC
  LOOP AT gwl_to INTO DATA(lwf_to).
    DELETE gwl_recip WHERE table_line = lwf_to.
  ENDLOOP.

  " no Process Safety address maintained -> MOC Owner(s) in To
  IF gwl_to IS INITIAL.
    gwl_to = gwl_recip.
    CLEAR gwl_recip.
  ENDIF.

ENDFORM.

*&---------------------------------------------------------------------*
*& Form f_fetch_saf_team_email
*&---------------------------------------------------------------------*
FORM f_fetch_saf_team_email CHANGING f_recip TYPE STANDARD TABLE.

  DATA: lwf_saf_email TYPE tvarvc-low,
        lwt_email_tab TYPE STANDARD TABLE OF string,
        lwf_email     TYPE string.

  SELECT SINGLE low FROM tvarvc INTO @lwf_saf_email
    WHERE name = @gc_tvarvc_saf.

  IF sy-subrc <> 0 OR lwf_saf_email IS INITIAL.
    WRITE: / TEXT-009, gc_tvarvc_saf.
    RETURN.
  ENDIF.

  SPLIT lwf_saf_email AT ',' INTO TABLE lwt_email_tab.

  LOOP AT lwt_email_tab INTO lwf_email.
    CONDENSE lwf_email.
    IF lwf_email IS NOT INITIAL.
      APPEND lwf_email TO f_recip.
    ENDIF.
  ENDLOOP.

ENDFORM.

*&---------------------------------------------------------------------*
*& Form f_add_row
*&   One aligned "Label : Value" row of the mail detail table
*&---------------------------------------------------------------------*
FORM f_add_row USING    f_label TYPE string
                        f_value TYPE any
               CHANGING f_rows  TYPE string.

  DATA(lwf_value) = escape( val    = condense( CONV string( f_value ) )
                            format = cl_abap_format=>e_html_text ).

  f_rows = f_rows &&
    |<tr>| &&
    |<td style="width:190px;padding:4px 10px 4px 0;vertical-align:top;white-space:nowrap;">| &&
    |<strong>{ f_label }</strong></td>| &&
    |<td style="padding:4px 4px 4px 0;vertical-align:top;">:</td>| &&
    |<td style="padding:4px 0;vertical-align:top;">{ lwf_value }</td>| &&
    |</tr>|.

ENDFORM.

*&---------------------------------------------------------------------*
*& Form f_build_and_send_email
*&   Subject : Reminder n: | <Text> | <MOC Number>
*&   Body    : Dear User / reminder text / aligned MOC details /
*&             link / do-not-reply line
*&---------------------------------------------------------------------*
FORM f_build_and_send_email USING f_moc TYPE gty_moc_data.

  DATA: lwf_no       TYPE string,
        lwf_subj_txt TYPE string,
        lwf_intro    TYPE string,
        lwf_action   TYPE string,
        lwf_rows     TYPE string,
        lwf_appr_txt TYPE string,
        lwf_days_txt TYPE string,
        lwf_due_txt  TYPE string.

  DATA(lwf_moc_no) = condense( CONV string( f_moc-issue_id ) ).
  DATA(lwf_due)    = CONV sy-datum( f_moc-appr_date + gc_days_rem3 ).

  lwf_appr_txt = |{ f_moc-appr_date+6(2) }/{ f_moc-appr_date+4(2) }/{ f_moc-appr_date(4) }|.
  lwf_due_txt  = |{ lwf_due+6(2) }/{ lwf_due+4(2) }/{ lwf_due(4) }|.
  lwf_days_txt = |{ f_moc-diff_days } days|.

  CASE f_moc-diff_days.
    WHEN gc_days_rem1.
      lwf_no       = `1`.
      lwf_subj_txt = `MOC Closure Pending`.
      lwf_intro    = |This is a reminder that the startup of the MOC below was approved | &&
                     |<strong>{ f_moc-diff_days } days</strong> ago and the MOC is not closed yet.|.
      lwf_action   = |Please complete the pending activities and close the MOC | &&
                     |before <strong>{ lwf_due_txt }</strong>.|.
    WHEN gc_days_rem2.
      lwf_no       = `2`.
      lwf_subj_txt = `MOC Closure Pending`.
      lwf_intro    = |This is the second reminder. The startup of the MOC below was approved | &&
                     |<strong>{ f_moc-diff_days } days</strong> ago and the MOC is still not closed.|.
      lwf_action   = |The MOC becomes overdue on <strong>{ lwf_due_txt }</strong> | &&
                     |({ gc_days_rem3 - gc_days_rem2 } days from today). Please close the MOC before this date.|.
    WHEN gc_days_rem3.
      lwf_no       = `3`.
      lwf_subj_txt = `Overdue Alert - MOC Closure Pending`.
      lwf_intro    = |<span style="color:#C00000;"><strong>Overdue alert:</strong></span> | &&
                     |the startup of the MOC below was approved <strong>{ f_moc-diff_days } days</strong> ago | &&
                     |and the MOC is still open.|.
      lwf_action   = |Please close the MOC immediately.|.
    WHEN OTHERS.
      RETURN.
  ENDCASE.

* Subject: Reminder n: | <Text> | <MOC Number>
  gwf_subject = |Reminder { lwf_no }: \| { lwf_subj_txt } \| { lwf_moc_no }|.

* MOC details - one aligned row per field
  DATA(lwf_type)  = f_moc-type_text.
  DATA(lwf_owner) = gwf_owners.
  PERFORM f_add_row USING `MOC Number`              lwf_moc_no        CHANGING lwf_rows.
  PERFORM f_add_row USING `MOC Title`               f_moc-moc_title   CHANGING lwf_rows.
  PERFORM f_add_row USING `MOC Type`                lwf_type          CHANGING lwf_rows.
  PERFORM f_add_row USING `Area Name`               f_moc-area_name   CHANGING lwf_rows.
  PERFORM f_add_row USING `Unit Name`               f_moc-unit_name   CHANGING lwf_rows.
  PERFORM f_add_row USING `MOC Owner`               lwf_owner         CHANGING lwf_rows.
  PERFORM f_add_row USING `Startup Approved On`     lwf_appr_txt      CHANGING lwf_rows.
  PERFORM f_add_row USING `Days Since Approval`     lwf_days_txt      CHANGING lwf_rows.
  PERFORM f_add_row USING `Closure Due By`          lwf_due_txt       CHANGING lwf_rows.

  DATA(lwf_link) = zehs_cl_utility=>zget_link( im_key    = f_moc-db_key
                                               im_moc_no = f_moc-issue_id ).

  gwf_html =
    |<html><body>| &&
    |<div style="font-family:Arial,sans-serif;font-size:14px;color:#222222;">| &&
    |<p>Dear User,</p>| &&
    |<p>{ lwf_intro }</p>| &&
    |<p>{ lwf_action }</p>| &&
    |<table cellpadding="0" cellspacing="0" border="0" | &&
    |style="border-collapse:collapse;font-family:Arial,sans-serif;font-size:14px;">| &&
    lwf_rows &&
    |</table>| &&
    COND string( WHEN lwf_link IS NOT INITIAL
                 THEN |<p style="margin-top:16px;">Please click <a href="{ lwf_link }"><strong>here</strong></a> | &&
                      |to open the MOC.</p>| ) &&
    |<p style="font-size:12px;color:#666666;">| &&
    |<strong>This is a system generated email. Please do not reply.</strong></p>| &&
    |</div>| &&
    |</body></html>|.

  PERFORM f_send_email USING gwf_subject gwf_html.

ENDFORM.

*&---------------------------------------------------------------------*
*& Form f_send_email
*&---------------------------------------------------------------------*
FORM f_send_email USING f_subject TYPE string
                        f_html    TYPE string.

  DATA: lo_send_request TYPE REF TO cl_bcs,
        lo_sender       TYPE REF TO cl_sapuser_bcs,
        lo_recipient    TYPE REF TO cl_cam_address_bcs,
        lo_document     TYPE REF TO cl_document_bcs,
        lwf_sent_to_all TYPE os_boolean.

  TRY.
      lo_send_request = cl_bcs=>create_persistent( ).

      lo_sender = cl_sapuser_bcs=>create( sy-uname ).
      lo_send_request->set_sender( i_sender = lo_sender ).

*     Full subject (the document subject below is cut at 50 characters)
      lo_send_request->set_message_subject( ip_subject = f_subject ).

*     To: Process Safety team
      LOOP AT gwl_to INTO DATA(lwf_smtp).
        TRY.
            lo_recipient = cl_cam_address_bcs=>create_internet_address(
              CONV ad_smtpadr( lwf_smtp ) ).
            lo_send_request->add_recipient(
              i_recipient = lo_recipient
              i_express   = abap_true ).
          CATCH cx_address_bcs.
            WRITE: / TEXT-006, 'Failed to add recipient:', lwf_smtp.
        ENDTRY.
      ENDLOOP.

*     CC: MOC Owner(s)
      LOOP AT gwl_recip INTO lwf_smtp.
        TRY.
            lo_recipient = cl_cam_address_bcs=>create_internet_address(
              CONV ad_smtpadr( lwf_smtp ) ).
            lo_send_request->add_recipient(
              i_recipient = lo_recipient
              i_express   = abap_true
              i_copy      = abap_true ).
          CATCH cx_address_bcs.
            WRITE: / TEXT-006, 'Failed to add CC recipient:', lwf_smtp.
        ENDTRY.
      ENDLOOP.

      lo_document = cl_document_bcs=>create_document(
        i_type    = 'HTM'
        i_text    = cl_bcs_convert=>string_to_soli( f_html )
        i_subject = CONV so_obj_des( f_subject ) ).
      lo_send_request->set_document( lo_document ).

      lo_send_request->set_send_immediately( i_send_immediately = abap_true ).
      lwf_sent_to_all = lo_send_request->send( ).

      IF lwf_sent_to_all = abap_true.
        COMMIT WORK AND WAIT.
        WRITE: / TEXT-007, f_subject.
      ELSE.
        WRITE: / TEXT-008, f_subject.
      ENDIF.

    CATCH cx_bcs INTO DATA(lx_bcs).
      WRITE: / TEXT-006, lx_bcs->get_text( ).
      RETURN.
  ENDTRY.

ENDFORM.
