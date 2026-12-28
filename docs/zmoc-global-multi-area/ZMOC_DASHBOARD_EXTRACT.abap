*&---------------------------------------------------------------------------*
*& Report ZMOC_DASHBOARD_EXTRACT
*&---------------------------------------------------------------------------*
*& Module              : EHSM - MOC                                          *
*& Package             : ZMOC                                                *
*& Description         : Daily MOC data extract for the Power BI MOC         *
*&                       Dashboard. One row per MOC, columns exactly as      *
*&                       template 11_MOC_Dashboard_Excel_Extract_Template    *
*&                       (sheet MOC). Output: ALV / PC file / server file,   *
*&                       optional e-mail with the XLSX attached.             *
*&---------------------------------------------------------------------------*
*& Modification History                                                      *
*&---------------------------------------------------------------------------*
*& Request    |   Date     | Developer    |    Description                   *
*&---------------------------------------------------------------------------*
*&            |            |              | Initial version                  *
*&---------------------------------------------------------------------------*
REPORT zmoc_dashboard_extract.

CONSTANTS:
  gc_file       TYPE string VALUE `MOC_Dashboard_Extract.xlsx`,
  gc_sheet      TYPE string VALUE `MOC`,
  gc_role_owner TYPE c LENGTH 10 VALUE 'ZMOC_OWN',
  gc_tmpl_su    TYPE c LENGTH 10 VALUE 'ZAM_SU_APP',
  gc_approved   TYPE c LENGTH 2  VALUE '07'.

* Helper fields for the selection screen
DATA: gv_type  TYPE chgmgmtreqtype,
      gv_stat  TYPE chgmgmtreqstatus,
      gv_crdat TYPE d,
      gv_mail  TYPE ad_smtpadr.

*----------------------------------------------------------------------------*
* Selection screen
*----------------------------------------------------------------------------*
SELECTION-SCREEN BEGIN OF BLOCK b1 WITH FRAME TITLE TEXT-b01.
  SELECT-OPTIONS: s_type  FOR gv_type,
                  s_stat  FOR gv_stat,
                  s_crdat FOR gv_crdat.
SELECTION-SCREEN END OF BLOCK b1.

SELECTION-SCREEN BEGIN OF BLOCK b2 WITH FRAME TITLE TEXT-b02.
  PARAMETERS: p_alv RADIOBUTTON GROUP out DEFAULT 'X',
              p_pc  RADIOBUTTON GROUP out,
              p_srv RADIOBUTTON GROUP out.
  PARAMETERS: p_pcdir TYPE c LENGTH 200 LOWER CASE,
              p_srdir TYPE c LENGTH 200 LOWER CASE.
SELECTION-SCREEN END OF BLOCK b2.

SELECTION-SCREEN BEGIN OF BLOCK b3 WITH FRAME TITLE TEXT-b03.
  PARAMETERS p_mail AS CHECKBOX.
  SELECT-OPTIONS s_mail FOR gv_mail NO INTERVALS LOWER CASE.
SELECTION-SCREEN END OF BLOCK b3.

*----------------------------------------------------------------------------*
* Extract class
*----------------------------------------------------------------------------*
CLASS lcl_extract DEFINITION FINAL.
  PUBLIC SECTION.
    "! One output row = one column of template sheet MOC (same order)
    TYPES:
      BEGIN OF ty_out,
        extract_date          TYPE d,
        moc_number            TYPE c LENGTH 20,
        moc_type              TYPE c LENGTH 60,
        moc_title             TYPE c LENGTH 255,
        moc_category          TYPE c LENGTH 60,
        area                  TYPE c LENGTH 255,
        unit                  TYPE c LENGTH 255,
        moc_owner             TYPE c LENGTH 80,
        status_code           TYPE c LENGTH 2,
        moc_status            TYPE c LENGTH 60,
        startup_approval_date TYPE d,
        closure_date          TYPE d,
        original_closure_date TYPE d,
        extension_count       TYPE i,
        moc_workflow_status   TYPE c LENGTH 255,
        created_on            TYPE d,
      END OF ty_out,
      tt_out TYPE STANDARD TABLE OF ty_out WITH EMPTY KEY.

    "! Work row = output row + internal keys (not written to the file)
    TYPES:
      BEGIN OF ty_work.
        INCLUDE TYPE ty_out.
    TYPES:
        issue_uuid TYPE /bobf/conf_key,
        type_code  TYPE c LENGTH 10,
      END OF ty_work,
      tt_work TYPE STANDARD TABLE OF ty_work WITH EMPTY KEY.

    METHODS run.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_head,
        field TYPE lvc_fname,
        text  TYPE scrtext_l,
      END OF ty_head,
      tt_head TYPE STANDARD TABLE OF ty_head WITH EMPTY KEY.

    DATA mt_work TYPE tt_work.
    DATA mt_out  TYPE tt_out.

    METHODS read_header.
    METHODS fill_scope_area.
    METHODS fill_owner.
    METHODS fill_startup_approval.
    METHODS fill_extension.
    METHODS build_output.
    METHODS set_headers
      IMPORTING io_salv TYPE REF TO cl_salv_table.
    METHODS to_xlsx
      RETURNING VALUE(rv_xlsx) TYPE xstring.
    METHODS rename_sheet
      IMPORTING iv_xlsx        TYPE xstring
      RETURNING VALUE(rv_xlsx) TYPE xstring.
    METHODS display_alv.
    METHODS download_pc
      IMPORTING iv_xlsx TYPE xstring.
    METHODS save_server
      IMPORTING iv_xlsx TYPE xstring.
    METHODS send_mail
      IMPORTING iv_xlsx TYPE xstring.
ENDCLASS.


CLASS lcl_extract IMPLEMENTATION.

  METHOD run.
    DATA lv_xlsx TYPE xstring.

    read_header( ).
    fill_scope_area( ).
    fill_owner( ).
    fill_startup_approval( ).
    fill_extension( ).
    build_output( ).

    IF p_alv = abap_false OR p_mail = abap_true.
      lv_xlsx = to_xlsx( ).
    ENDIF.

    CASE abap_true.
      WHEN p_pc.
        download_pc( lv_xlsx ).
      WHEN p_srv.
        save_server( lv_xlsx ).
    ENDCASE.

    IF p_mail = abap_true.
      send_mail( lv_xlsx ).
    ENDIF.

    IF p_alv = abap_true.
      display_alv( ).
    ELSE.
      MESSAGE |{ lines( mt_out ) } MOCs extracted| TYPE 'S'.
    ENDIF.
  ENDMETHOD.


  METHOD read_header.
*   Standard worklist of "Manage Change Requests" + ZMOC extension fields.
*   Texts in the logon language. All MOC statuses (Power BI decides open/closed).
    SELECT w~chgmgmtrequuid             AS issue_uuid,
           w~chgmgmtrequest             AS moc_number,
           w~chgmgmtreqtype             AS type_code,
           ty~chgmgmtreqtypetext        AS moc_type,
           w~chgmgmtreqdescriptiontext  AS moc_title,
           du~chgmgmtreqdurationtext    AS moc_category,
           w~z_area_name                AS area,
           w~z_unit_name                AS unit,
           w~chgmgmtreqstatus           AS status_code,
           st~chgmgmtreqstatustext      AS moc_status,
           w~chgmgmtreqreversaldate     AS closure_date,
           w~z_moc_asta_des             AS moc_workflow_status,
           w~chgmgmtreqcreationdate     AS created_on
      FROM c_chgmgmtreqworklist AS w
      LEFT OUTER JOIN i_chgmgmtreqtypetext AS ty
        ON  ty~chgmgmtreqtype = w~chgmgmtreqtype
        AND ty~language       = @sy-langu
      LEFT OUTER JOIN i_chgmgmtreqdurationtext AS du
        ON  du~chgmgmtreqdurationcode = w~chgmgmtreqdurationcode
        AND du~language               = @sy-langu
      LEFT OUTER JOIN i_chgmgmtreqstatustext AS st
        ON  st~chgmgmtreqstatus = w~chgmgmtreqstatus
        AND st~language         = @sy-langu
      WHERE w~chgmgmtreqtype         IN @s_type
        AND w~chgmgmtreqstatus       IN @s_stat
        AND w~chgmgmtreqcreationdate IN @s_crdat
      INTO CORRESPONDING FIELDS OF TABLE @mt_work.
  ENDMETHOD.


  METHOD fill_scope_area.
*   Single : area / unit name of the MOC header (already filled)
*   Multiple: all selected area names "Area 1, Area 3", unit blank
*   Global  : "Global", unit blank
    CHECK mt_work IS NOT INITIAL.

    SELECT db_key, z_moc_scope
      FROM /iam/d_i_root
      FOR ALL ENTRIES IN @mt_work
      WHERE db_key = @mt_work-issue_uuid
      INTO TABLE @DATA(lt_root).
    SORT lt_root BY db_key.

    SELECT parent_key, area_name
      FROM zmoc_d_iss_area
      FOR ALL ENTRIES IN @mt_work
      WHERE parent_key = @mt_work-issue_uuid
      INTO TABLE @DATA(lt_area).
    SORT lt_area BY parent_key area_name.

    LOOP AT mt_work ASSIGNING FIELD-SYMBOL(<ls_work>).
      READ TABLE lt_root INTO DATA(ls_root)
           WITH KEY db_key = <ls_work>-issue_uuid BINARY SEARCH.
      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.

      CASE ls_root-z_moc_scope.
        WHEN 'G'.
          <ls_work>-area = 'Global'.
          CLEAR <ls_work>-unit.
        WHEN 'M'.
          <ls_work>-area = concat_lines_of(
                             table = VALUE string_table(
                                       FOR ls_area IN lt_area
                                       WHERE ( parent_key = <ls_work>-issue_uuid )
                                       ( condense( CONV string( ls_area-area_name ) ) ) )
                             sep   = `, ` ).
          CLEAR <ls_work>-unit.
      ENDCASE.
    ENDLOOP.
  ENDMETHOD.


  METHOD fill_owner.
*   MOC Owner = person involved with role ZMOC_OWN (all statuses)
    CHECK mt_work IS NOT INITIAL.

    SELECT p~chgmgmtrequuid, v~personfullname
      FROM i_chgmgmtreqpersoninvolved AS p
      LEFT OUTER JOIN c_chgmgmtpersoninvolvedvh AS v
        ON v~businesspartner = p~businesspartner
      WHERE p~chgmgmtpersninvolvedrole = @gc_role_owner
      INTO TABLE @DATA(lt_owner).
    SORT lt_owner BY chgmgmtrequuid.

    LOOP AT mt_work ASSIGNING FIELD-SYMBOL(<ls_work>).
      READ TABLE lt_owner INTO DATA(ls_owner)
           WITH KEY chgmgmtrequuid = <ls_work>-issue_uuid BINARY SEARCH.
      IF sy-subrc = 0.
        <ls_work>-moc_owner = ls_owner-personfullname.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD fill_startup_approval.
*   Date when the "Area Manager Startup Approval" activity (ZAM_SU_APP)
*   was approved (comment log status 07). Latest approval wins.
*   Blank when not approved yet.
    DATA lv_ts TYPE timestamp.

    CHECK mt_work IS NOT INITIAL.

    SELECT a~par_issue_uuid        AS issue_uuid,
           MAX( l~zcreated_time )  AS approved_at
      FROM /iam/d_act_root AS a
      INNER JOIN zmoc_act_cmt_log AS l
        ON l~zact_id = a~activity_id
      WHERE a~act_template = @gc_tmpl_su
        AND l~zstatus      = @gc_approved
      GROUP BY a~par_issue_uuid
      INTO TABLE @DATA(lt_su).
    SORT lt_su BY issue_uuid.

    LOOP AT mt_work ASSIGNING FIELD-SYMBOL(<ls_work>).
      READ TABLE lt_su INTO DATA(ls_su)
           WITH KEY issue_uuid = <ls_work>-issue_uuid BINARY SEARCH.
      IF sy-subrc = 0 AND ls_su-approved_at IS NOT INITIAL.
        lv_ts = ls_su-approved_at.
        CONVERT TIME STAMP lv_ts TIME ZONE sy-zonlo
                INTO DATE <ls_work>-startup_approval_date.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD fill_extension.
*=========================================================================*
*  CLOSURE DATE EXTENSION   >>>>>>>>>>  ADD YOUR LOGIC HERE  <<<<<<<<<<   *
*-------------------------------------------------------------------------*
*  Fill for every MOC in MT_WORK:                                         *
*    <ls_work>-original_closure_date  first closure date before any       *
*                                     extension (leave INITIAL if the     *
*                                     closure date was never extended)    *
*    <ls_work>-extension_count        number of approved extensions       *
*                                     (0 if none)                         *
*  Available in each row:                                                 *
*    <ls_work>-issue_uuid    = /IAM/D_I_ROOT-DB_KEY                       *
*                            = /IAM/D_ACT_ROOT-PAR_ISSUE_UUID             *
*    <ls_work>-closure_date  = current closure date (after extensions)    *
*  Rule: read the extension data in ONE select (FOR ALL ENTRIES IN        *
*  mt_work), then fill the 2 fields in the loop - no SELECT in the loop.  *
*-------------------------------------------------------------------------*
*  Example skeleton (replace <...>):                                      *
*                                                                         *
*    CHECK mt_work IS NOT INITIAL.                                        *
*    SELECT par_issue_uuid, <proposed date / old date field>, ...         *
*      FROM /iam/d_act_root                                               *
*      FOR ALL ENTRIES IN @mt_work                                        *
*      WHERE par_issue_uuid = @mt_work-issue_uuid                         *
*        AND act_template   = '<extension template>'                      *
*        AND lcycle_cd      = '<approved/completed status>'               *
*      INTO TABLE @DATA(lt_ext).                                          *
*    LOOP AT mt_work ASSIGNING FIELD-SYMBOL(<ls_work>).                   *
*      <ls_work>-extension_count = REDUCE i( INIT n = 0                   *
*                                    FOR e IN lt_ext                      *
*                                    WHERE ( par_issue_uuid =             *
*                                            <ls_work>-issue_uuid )       *
*                                    NEXT n = n + 1 ).                    *
*      <ls_work>-original_closure_date = <first old closure date>.        *
*    ENDLOOP.                                                             *
*=========================================================================*

*   Default until the extension logic is added: no extension
    LOOP AT mt_work ASSIGNING FIELD-SYMBOL(<ls_work>).
      <ls_work>-extension_count = 0.
      CLEAR <ls_work>-original_closure_date.
    ENDLOOP.
  ENDMETHOD.


  METHOD build_output.
    LOOP AT mt_work ASSIGNING FIELD-SYMBOL(<ls_work>).
      <ls_work>-extract_date = sy-datum.
*     Fixed dashboard texts (template / DAX use MOC, Alternate, Emergency)
      <ls_work>-moc_type = SWITCH #( <ls_work>-type_code
                                     WHEN 'ZC1' THEN 'MOC'
                                     WHEN 'ZC2' THEN 'Alternate'
                                     WHEN 'ZC3' THEN 'Emergency'
                                     ELSE <ls_work>-moc_type ).
    ENDLOOP.

*   Newest first (Recent MOCs)
    SORT mt_work BY created_on DESCENDING moc_number DESCENDING.
    mt_out = CORRESPONDING #( mt_work ).
  ENDMETHOD.


  METHOD set_headers.
*   Column headers exactly as in the template
    DATA(lt_head) = VALUE tt_head(
      ( field = 'EXTRACT_DATE'          text = 'Extract_Date' )
      ( field = 'MOC_NUMBER'            text = 'MOC_Number' )
      ( field = 'MOC_TYPE'              text = 'MOC_Type' )
      ( field = 'MOC_TITLE'             text = 'MOC_Title' )
      ( field = 'MOC_CATEGORY'          text = 'MOC_Category' )
      ( field = 'AREA'                  text = 'Area' )
      ( field = 'UNIT'                  text = 'Unit' )
      ( field = 'MOC_OWNER'             text = 'MOC_Owner' )
      ( field = 'STATUS_CODE'           text = 'Status_Code' )
      ( field = 'MOC_STATUS'            text = 'MOC_Status' )
      ( field = 'STARTUP_APPROVAL_DATE' text = 'Startup_Approval_Date' )
      ( field = 'CLOSURE_DATE'          text = 'Closure_Date' )
      ( field = 'ORIGINAL_CLOSURE_DATE' text = 'Original_Closure_Date' )
      ( field = 'EXTENSION_COUNT'       text = 'Extension_Count' )
      ( field = 'MOC_WORKFLOW_STATUS'   text = 'MOC_Workflow_Status' )
      ( field = 'CREATED_ON'            text = 'Created_On' ) ).

    DATA(lo_cols) = io_salv->get_columns( ).
    lo_cols->set_optimize( abap_true ).

    LOOP AT lt_head INTO DATA(ls_head).
      TRY.
          DATA(lo_col) = lo_cols->get_column( ls_head-field ).
          lo_col->set_long_text( ls_head-text ).
          lo_col->set_medium_text( CONV scrtext_m( ls_head-text ) ).
          lo_col->set_short_text( CONV scrtext_s( ls_head-text ) ).
          lo_col->set_fixed_header_text( 'L' ).
        CATCH cx_salv_not_found.
          CONTINUE.
      ENDTRY.
    ENDLOOP.
  ENDMETHOD.


  METHOD to_xlsx.
    DATA lo_salv TYPE REF TO cl_salv_table.

    TRY.
        cl_salv_table=>factory( IMPORTING r_salv_table = lo_salv
                                CHANGING  t_table      = mt_out ).
      CATCH cx_salv_msg INTO DATA(lx_salv).
        MESSAGE lx_salv TYPE 'E'.
    ENDTRY.

    set_headers( lo_salv ).
    rv_xlsx = lo_salv->to_xml( xml_type = if_salv_bs_xml=>c_type_xlsx ).
    rv_xlsx = rename_sheet( rv_xlsx ).
  ENDMETHOD.


  METHOD rename_sheet.
*   The XLSX of SALV has a default sheet name - rename it to "MOC",
*   so Power BI always finds the same sheet.
    DATA lv_old TYPE string.

    rv_xlsx = iv_xlsx.
    TRY.
        DATA(lo_zip) = NEW cl_abap_zip( ).
        lo_zip->load( EXPORTING  zip             = iv_xlsx
                      EXCEPTIONS zip_parse_error = 1
                                 OTHERS          = 2 ).
        IF sy-subrc <> 0.
          RETURN.
        ENDIF.
        DATA lv_xml_x TYPE xstring.
        lo_zip->get( EXPORTING  name    = 'xl/workbook.xml'
                     IMPORTING  content = lv_xml_x
                     EXCEPTIONS OTHERS  = 1 ).
        IF sy-subrc <> 0.
          RETURN.
        ENDIF.
        DATA(lv_xml) = cl_abap_codepage=>convert_from( lv_xml_x ).

        FIND FIRST OCCURRENCE OF REGEX `<sheet name="([^"]*)"` IN lv_xml
             SUBMATCHES lv_old.
        IF sy-subrc <> 0 OR lv_old IS INITIAL OR lv_old = gc_sheet.
          RETURN.
        ENDIF.

        REPLACE ALL OCCURRENCES OF |"{ lv_old }"|  IN lv_xml WITH |"{ gc_sheet }"|.
        REPLACE ALL OCCURRENCES OF |'{ lv_old }'!| IN lv_xml WITH |'{ gc_sheet }'!|.
        REPLACE ALL OCCURRENCES OF |>{ lv_old }!|  IN lv_xml WITH |>{ gc_sheet }!|.

        lo_zip->delete( EXPORTING name = 'xl/workbook.xml'
                        EXCEPTIONS OTHERS = 1 ).
        lo_zip->add( name    = 'xl/workbook.xml'
                     content = cl_abap_codepage=>convert_to( lv_xml ) ).
        rv_xlsx = lo_zip->save( ).
      CATCH cx_root.
        rv_xlsx = iv_xlsx.        " keep the file with the default sheet name
    ENDTRY.
  ENDMETHOD.


  METHOD display_alv.
    DATA lo_salv TYPE REF TO cl_salv_table.

    TRY.
        cl_salv_table=>factory( IMPORTING r_salv_table = lo_salv
                                CHANGING  t_table      = mt_out ).
      CATCH cx_salv_msg INTO DATA(lx_salv).
        MESSAGE lx_salv TYPE 'E'.
    ENDTRY.

    set_headers( lo_salv ).
    lo_salv->get_functions( )->set_all( abap_true ).
    lo_salv->get_display_settings( )->set_list_header(
      CONV #( |MOC Dashboard Extract - { lines( mt_out ) } MOCs| ) ).
    lo_salv->display( ).
  ENDMETHOD.


  METHOD download_pc.
    DATA(lt_solix) = cl_bcs_convert=>xstring_to_solix( iv_xlsx ).
    DATA(lv_dir)   = condense( CONV string( p_pcdir ) ).
    IF lv_dir CP '*\'.
      lv_dir = substring( val = lv_dir len = strlen( lv_dir ) - 1 ).
    ENDIF.
    DATA(lv_path) = |{ lv_dir }\\{ gc_file }|.

    cl_gui_frontend_services=>gui_download(
      EXPORTING
        bin_filesize = xstrlen( iv_xlsx )
        filename     = lv_path
        filetype     = 'BIN'
      CHANGING
        data_tab     = lt_solix
      EXCEPTIONS
        OTHERS       = 1 ).
    IF sy-subrc <> 0.
      MESSAGE |File could not be saved to { lv_path }| TYPE 'E'.
    ENDIF.
  ENDMETHOD.


  METHOD save_server.
    DATA(lv_dir) = condense( CONV string( p_srdir ) ).
    IF lv_dir CP '*/'.
      lv_dir = substring( val = lv_dir len = strlen( lv_dir ) - 1 ).
    ENDIF.
    DATA(lv_path) = |{ lv_dir }/{ gc_file }|.

    TRY.
        OPEN DATASET lv_path FOR OUTPUT IN BINARY MODE.
        IF sy-subrc <> 0.
          MESSAGE |Server file { lv_path } could not be opened| TYPE 'E'.
        ENDIF.
        TRANSFER iv_xlsx TO lv_path.
        CLOSE DATASET lv_path.
      CATCH cx_root INTO DATA(lx_file).
        MESSAGE lx_file TYPE 'E'.
    ENDTRY.
  ENDMETHOD.


  METHOD send_mail.
    TRY.
        DATA(lo_send) = cl_bcs=>create_persistent( ).

        DATA(lt_body) = VALUE soli_tab(
          ( line = |MOC Dashboard extract of { sy-datum DATE = USER }.| )
          ( line = |Number of MOCs: { lines( mt_out ) }| )
          ( line = |This mail was sent automatically by report ZMOC_DASHBOARD_EXTRACT.| ) ).

        DATA(lo_doc) = cl_document_bcs=>create_document(
                         i_type    = 'RAW'
                         i_text    = lt_body
                         i_subject = CONV so_obj_des( |MOC Dashboard Extract { sy-datum DATE = USER }| ) ).

        lo_doc->add_attachment(
          i_attachment_type    = 'BIN'
          i_attachment_subject = CONV so_obj_des( gc_file )
          i_attachment_size    = CONV so_obj_len( xstrlen( iv_xlsx ) )
          i_att_content_hex    = cl_bcs_convert=>xstring_to_solix( iv_xlsx )
          i_attachment_header  = VALUE soli_tab( ( line = |&SO_FILENAME={ gc_file }| ) ) ).

        lo_send->set_document( lo_doc ).

        LOOP AT s_mail INTO DATA(ls_mail) WHERE low IS NOT INITIAL.
          lo_send->add_recipient(
            i_recipient = cl_cam_address_bcs=>create_internet_address( ls_mail-low ) ).
        ENDLOOP.

        lo_send->set_send_immediately( abap_true ).
        lo_send->send( ).
        COMMIT WORK.
      CATCH cx_bcs INTO DATA(lx_bcs).
        MESSAGE lx_bcs TYPE 'E'.
    ENDTRY.
  ENDMETHOD.

ENDCLASS.

*----------------------------------------------------------------------------*
* Events
*----------------------------------------------------------------------------*
AT SELECTION-SCREEN ON VALUE-REQUEST FOR p_pcdir.
  DATA lv_folder TYPE string.
  cl_gui_frontend_services=>directory_browse(
    CHANGING  selected_folder = lv_folder
    EXCEPTIONS OTHERS         = 1 ).
  IF sy-subrc = 0 AND lv_folder IS NOT INITIAL.
    p_pcdir = lv_folder.
  ENDIF.

AT SELECTION-SCREEN.
  IF sy-ucomm = 'ONLI' OR sy-ucomm = 'SJOB' OR sy-batch = abap_true.
    IF p_pc = abap_true AND p_pcdir IS INITIAL.
      MESSAGE 'Enter the PC folder' TYPE 'E'.
    ENDIF.
    IF p_srv = abap_true AND p_srdir IS INITIAL.
      MESSAGE 'Enter the server folder (AL11)' TYPE 'E'.
    ENDIF.
    IF p_mail = abap_true AND s_mail[] IS INITIAL.
      MESSAGE 'Enter at least one e-mail address' TYPE 'E'.
    ENDIF.
  ENDIF.

START-OF-SELECTION.
  IF sy-batch = abap_true AND p_pc = abap_true.
    MESSAGE 'PC download is not possible in background - use server file or e-mail' TYPE 'E'.
  ENDIF.
  NEW lcl_extract( )->run( ).
