*&---------------------------------------------------------------------*
*& Program     : ZSHINJINI_ALV_O2C
*& Title       : Custom ALV Report - Order-to-Cash Analysis (SAP ABAP)
*& Author      : Shinjini Ghosh
*& University  : Kalinga Institute of Industrial Technology (KIIT)
*& Roll No     : 23051380
*& Batch       : 2023-2027
*& Description : Reads SAP SD tables (VBAK, VBAP, LIKP, VBRK) and
*&               displays a comprehensive Order-to-Cash ALV report with
*&               SLA breach colour-coding, KPI summary, column totals,
*&               and hotspot drill-down to VA03.
*&---------------------------------------------------------------------*

REPORT zshinjini_alv_o2c
  NO STANDARD PAGE HEADING
  LINE-SIZE 255.

*----------------------------------------------------------------------*
* TYPE DECLARATIONS
*----------------------------------------------------------------------*
TYPES:
  BEGIN OF ty_o2c_line,
    vbeln_so     TYPE vbak-vbeln,       " Sales Order Number
    audat        TYPE vbak-audat,       " Order Creation Date
    kunnr        TYPE vbak-kunnr,       " Customer Number
    vkorg        TYPE vbak-vkorg,       " Sales Organisation
    posnr        TYPE vbap-posnr,       " Item Number
    matnr        TYPE vbap-matnr,       " Material Number
    matkl        TYPE vbap-matkl,       " Material Group
    kwmeng       TYPE vbap-kwmeng,      " Order Quantity
    meins        TYPE vbap-meins,       " Unit of Measure
    netpr        TYPE vbap-netpr,       " Net Item Price
    netwr_itm    TYPE vbap-netwr,       " Net Item Value (VBAP)
    waerk        TYPE vbak-waerk,       " Currency
    vbeln_dlv    TYPE likp-vbeln,       " Delivery Document Number
    lfdat        TYPE likp-lfdat,       " Planned Delivery Date
    wadat_ist    TYPE likp-wadat_ist,   " Actual Goods Issue Date
    vbeln_bill   TYPE vbrk-vbeln,       " Billing Document Number
    fkdat        TYPE vbrk-fkdat,       " Billing Date
    netwr_bill   TYPE vbrk-netwr,       " Billed Amount (VBRK)
    lead_days    TYPE i,                " Lead Time in Calendar Days
    sla_status   TYPE char15,           " SLA Status Text
    is_delivered TYPE abap_bool,        " Delivery Flag
    is_billed    TYPE abap_bool,        " Billing Flag
    color_key    TYPE char4,            " Row colour key for ALV
  END OF ty_o2c_line.

TYPES: ty_t_o2c TYPE STANDARD TABLE OF ty_o2c_line WITH DEFAULT KEY.

*----------------------------------------------------------------------*
* SELECTION SCREEN
*----------------------------------------------------------------------*
SELECTION-SCREEN BEGIN OF BLOCK b1 WITH FRAME TITLE TEXT-t01.
  SELECT-OPTIONS: s_audat  FOR vbak-audat   DEFAULT '20240101' TO '20241231',
                  s_vkorg  FOR vbak-vkorg,
                  s_kunnr  FOR vbak-kunnr,
                  s_matnr  FOR vbap-matnr.
SELECTION-SCREEN END OF BLOCK b1.

SELECTION-SCREEN BEGIN OF BLOCK b2 WITH FRAME TITLE TEXT-t02.
  PARAMETERS: p_sla   TYPE i DEFAULT 7  OBLIGATORY,   " SLA Target Days
              p_warn  TYPE i DEFAULT 14 OBLIGATORY.   " Warning Threshold Days
SELECTION-SCREEN END OF BLOCK b2.

*----------------------------------------------------------------------*
* TEXT ELEMENTS (embedded in code for portability)
*   TEXT-t01 = 'Selection Criteria'
*   TEXT-t02 = 'SLA Configuration'
*----------------------------------------------------------------------*

*----------------------------------------------------------------------*
* GLOBAL DATA
*----------------------------------------------------------------------*
DATA: gt_o2c        TYPE ty_t_o2c,
      gs_o2c        TYPE ty_o2c_line.

" KPI accumulators
DATA: gv_total_orders    TYPE i,
      gv_delivered       TYPE i,
      gv_billed_cnt      TYPE i,
      gv_total_rev       TYPE vbap-netwr,
      gv_billed_rev      TYPE vbrk-netwr,
      gv_avg_lead        TYPE p DECIMALS 1,
      gv_ontime_rate     TYPE p DECIMALS 1.

*----------------------------------------------------------------------*
* CONSTANTS
*----------------------------------------------------------------------*
CONSTANTS:
  c_col_green  TYPE char4 VALUE 'C510',  " ALV row colour: green
  c_col_yellow TYPE char4 VALUE 'C310',  " ALV row colour: yellow/amber
  c_col_red    TYPE char4 VALUE 'C610',  " ALV row colour: red
  c_col_blue   TYPE char4 VALUE 'C410'.  " ALV row colour: blue (open)

*----------------------------------------------------------------------*
* START-OF-SELECTION
*----------------------------------------------------------------------*
START-OF-SELECTION.

  PERFORM validate_parameters.
  PERFORM fetch_o2c_data.
  PERFORM compute_lead_times_and_colors.
  PERFORM compute_kpis.
  PERFORM display_kpi_header.
  PERFORM display_alv_report.

*----------------------------------------------------------------------*
* FORM: VALIDATE_PARAMETERS
*----------------------------------------------------------------------*
FORM validate_parameters.

  IF p_sla <= 0 OR p_warn <= 0.
    MESSAGE 'SLA and Warning values must be positive integers.' TYPE 'E'.
  ENDIF.

  IF p_sla >= p_warn.
    MESSAGE 'Warning threshold must be strictly greater than the SLA target days.' TYPE 'E'.
  ENDIF.

ENDFORM.

*----------------------------------------------------------------------*
* FORM: FETCH_O2C_DATA
*  Join strategy mirrors SAP SD open-items logic:
*  1. VBAK INNER JOIN VBAP   -> only valid orders with line items
*  2. Result LEFT JOIN LIKP   -> preserve undelivered (open) orders
*  3. Result LEFT JOIN VBRK   -> preserve delivered-but-unbilled orders
*----------------------------------------------------------------------*
FORM fetch_o2c_data.

  TYPES:
    BEGIN OF ty_vbak_local,
      vbeln TYPE vbak-vbeln,
      audat TYPE vbak-audat,
      kunnr TYPE vbak-kunnr,
      vkorg TYPE vbak-vkorg,
      netwr TYPE vbak-netwr,
      waerk TYPE vbak-waerk,
    END OF ty_vbak_local,

    BEGIN OF ty_vbap_local,
      vbeln  TYPE vbap-vbeln,
      posnr  TYPE vbap-posnr,
      matnr  TYPE vbap-matnr,
      matkl  TYPE vbap-matkl,
      kwmeng TYPE vbap-kwmeng,
      meins  TYPE vbap-meins,
      netpr  TYPE vbap-netpr,
      netwr  TYPE vbap-netwr,
    END OF ty_vbap_local,

    BEGIN OF ty_likp_local,
      vbeln     TYPE likp-vbeln,
      vgbel     TYPE likp-vgbel,
      lfdat     TYPE likp-lfdat,
      wadat_ist TYPE likp-wadat_ist,
    END OF ty_likp_local,

    BEGIN OF ty_vbrk_local,
      vbeln TYPE vbrk-vbeln,
      zuonr TYPE vbrk-zuonr,
      fkdat TYPE vbrk-fkdat,
      netwr TYPE vbrk-netwr,
    END OF ty_vbrk_local.

  DATA: lt_vbak  TYPE STANDARD TABLE OF ty_vbak_local,
        lt_vbap  TYPE STANDARD TABLE OF ty_vbap_local,
        lt_likp  TYPE STANDARD TABLE OF ty_likp_local,
        lt_vbrk  TYPE STANDARD TABLE OF ty_vbrk_local,
        ls_vbak  TYPE ty_vbak_local,
        ls_vbap  TYPE ty_vbap_local,
        ls_likp  TYPE ty_likp_local,
        ls_vbrk  TYPE ty_vbrk_local.

  " Fetch Sales Order Headers
  SELECT vbeln audat kunnr vkorg netwr waerk
    FROM vbak
    INTO CORRESPONDING FIELDS OF TABLE lt_vbak
    WHERE audat IN s_audat
      AND vkorg IN s_vkorg
      AND kunnr IN s_kunnr
      AND vbtyp = 'C'.       " C = Standard Sales Order document type

  IF lt_vbak IS INITIAL.
    MESSAGE 'No sales order headers found for the given criteria.' TYPE 'I'.
    LEAVE LIST-PROCESSING.
  ENDIF.

  " Build a range of selected sales order numbers for downstream selects
  DATA: lr_vbeln TYPE RANGE OF vbak-vbeln,
        ls_range LIKE LINE OF lr_vbeln.
  ls_range-sign   = 'I'.
  ls_range-option = 'EQ'.
  LOOP AT lt_vbak INTO ls_vbak.
    ls_range-low = ls_vbak-vbeln.
    APPEND ls_range TO lr_vbeln.
  ENDLOOP.

  " Fetch Sales Order Items
  SELECT vbeln posnr matnr matkl kwmeng meins netpr netwr
    FROM vbap
    INTO CORRESPONDING FIELDS OF TABLE lt_vbap
    WHERE vbeln IN lr_vbeln
      AND matnr IN s_matnr.

  " Fetch Delivery Headers (LIKP.VGBEL references VBAK.VBELN)
  SELECT vbeln vgbel lfdat wadat_ist
    FROM likp
    INTO CORRESPONDING FIELDS OF TABLE lt_likp
    WHERE vgbel IN lr_vbeln.

  " Fetch Billing Headers (VBRK.ZUONR references VBAK.VBELN)
  SELECT vbeln zuonr fkdat netwr
    FROM vbrk
    INTO CORRESPONDING FIELDS OF TABLE lt_vbrk
    WHERE zuonr IN lr_vbeln
      AND fkart <> 'S1'.     " Exclude credit memo reversals

  " Sort all tables for binary search
  SORT lt_vbak BY vbeln.
  SORT lt_likp BY vgbel.
  SORT lt_vbrk BY zuonr.

  " Assemble output: iterate VBAP items, enrich from VBAK / LIKP / VBRK
  LOOP AT lt_vbap INTO ls_vbap.

    " INNER JOIN: VBAP -> VBAK (sales order must exist)
    READ TABLE lt_vbak INTO ls_vbak
         WITH KEY vbeln = ls_vbap-vbeln BINARY SEARCH.
    IF sy-subrc <> 0. CONTINUE. ENDIF.

    CLEAR gs_o2c.

    " Sales Order Header fields
    gs_o2c-vbeln_so  = ls_vbak-vbeln.
    gs_o2c-audat     = ls_vbak-audat.
    gs_o2c-kunnr     = ls_vbak-kunnr.
    gs_o2c-vkorg     = ls_vbak-vkorg.
    gs_o2c-waerk     = ls_vbak-waerk.

    " Sales Order Item fields
    gs_o2c-posnr     = ls_vbap-posnr.
    gs_o2c-matnr     = ls_vbap-matnr.
    gs_o2c-matkl     = ls_vbap-matkl.
    gs_o2c-kwmeng    = ls_vbap-kwmeng.
    gs_o2c-meins     = ls_vbap-meins.
    gs_o2c-netpr     = ls_vbap-netpr.
    gs_o2c-netwr_itm = ls_vbap-netwr.

    " LEFT JOIN: LIKP via VGBEL (delivery)
    READ TABLE lt_likp INTO ls_likp
         WITH KEY vgbel = ls_vbak-vbeln BINARY SEARCH.
    IF sy-subrc = 0.
      gs_o2c-vbeln_dlv  = ls_likp-vbeln.
      gs_o2c-lfdat      = ls_likp-lfdat.
      gs_o2c-wadat_ist  = ls_likp-wadat_ist.
      gs_o2c-is_delivered = abap_true.
    ELSE.
      gs_o2c-is_delivered = abap_false.
    ENDIF.

    " LEFT JOIN: VBRK via ZUONR (billing)
    READ TABLE lt_vbrk INTO ls_vbrk
         WITH KEY zuonr = ls_vbak-vbeln BINARY SEARCH.
    IF sy-subrc = 0.
      gs_o2c-vbeln_bill = ls_vbrk-vbeln.
      gs_o2c-fkdat      = ls_vbrk-fkdat.
      gs_o2c-netwr_bill = ls_vbrk-netwr.
      gs_o2c-is_billed  = abap_true.
    ELSE.
      gs_o2c-is_billed  = abap_false.
    ENDIF.

    APPEND gs_o2c TO gt_o2c.

  ENDLOOP.

  IF gt_o2c IS INITIAL.
    MESSAGE 'No O2C data found after joining SD tables.' TYPE 'I'.
    LEAVE LIST-PROCESSING.
  ENDIF.

ENDFORM.

*----------------------------------------------------------------------*
* FORM: COMPUTE_LEAD_TIMES_AND_COLORS
*----------------------------------------------------------------------*
FORM compute_lead_times_and_colors.

  FIELD-SYMBOLS: <ls_o2c> TYPE ty_o2c_line.
  DATA: lv_diff TYPE i.

  LOOP AT gt_o2c ASSIGNING <ls_o2c>.

    IF <ls_o2c>-is_delivered = abap_true
       AND <ls_o2c>-wadat_ist IS NOT INITIAL
       AND <ls_o2c>-audat     IS NOT INITIAL.

      " Date arithmetic: DATS fields subtract to give integer days
      lv_diff = <ls_o2c>-wadat_ist - <ls_o2c>-audat.
      <ls_o2c>-lead_days = lv_diff.

      " SLA classification with thresholds from selection screen
      IF lv_diff <= p_sla.
        <ls_o2c>-sla_status = 'On-Time'.
        <ls_o2c>-color_key  = c_col_green.
      ELSEIF lv_diff <= p_warn.
        <ls_o2c>-sla_status = 'At Risk'.
        <ls_o2c>-color_key  = c_col_yellow.
      ELSE.
        <ls_o2c>-sla_status = 'SLA Breach'.
        <ls_o2c>-color_key  = c_col_red.
      ENDIF.

    ELSE.
      " Open (undelivered) order
      <ls_o2c>-lead_days  = 0.
      <ls_o2c>-sla_status = 'Open Order'.
      <ls_o2c>-color_key  = c_col_blue.
    ENDIF.

  ENDLOOP.

ENDFORM.

*----------------------------------------------------------------------*
* FORM: COMPUTE_KPIS
*----------------------------------------------------------------------*
FORM compute_kpis.

  FIELD-SYMBOLS: <ls_o2c> TYPE ty_o2c_line.
  DATA: lv_lead_sum  TYPE i,
        lv_ontime    TYPE i,
        lv_del_count TYPE i.

  " Sorted table to track unique sales orders without duplicates
  DATA: lt_so_seen TYPE SORTED TABLE OF vbak-vbeln
                   WITH UNIQUE KEY table_line.

  LOOP AT gt_o2c ASSIGNING <ls_o2c>.

    " Count unique sales orders
    INSERT <ls_o2c>-vbeln_so INTO TABLE lt_so_seen.   " ignores SY-SUBRC 4

    " Revenue accumulation (item level)
    gv_total_rev = gv_total_rev + <ls_o2c>-netwr_itm.

    IF <ls_o2c>-is_delivered = abap_true.
      lv_del_count = lv_del_count + 1.
      IF <ls_o2c>-lead_days > 0.
        lv_lead_sum = lv_lead_sum + <ls_o2c>-lead_days.
      ENDIF.
      IF <ls_o2c>-lead_days <= p_sla AND <ls_o2c>-lead_days > 0.
        lv_ontime = lv_ontime + 1.
      ENDIF.
    ENDIF.

    IF <ls_o2c>-is_billed = abap_true.
      gv_billed_cnt = gv_billed_cnt + 1.
      gv_billed_rev = gv_billed_rev + <ls_o2c>-netwr_bill.
    ENDIF.

  ENDLOOP.

  gv_total_orders = LINES( lt_so_seen ).
  gv_delivered    = lv_del_count.

  IF lv_del_count > 0.
    gv_avg_lead    = lv_lead_sum / lv_del_count.
    gv_ontime_rate = ( lv_ontime * 100 ) / lv_del_count.
  ENDIF.

ENDFORM.

*----------------------------------------------------------------------*
* FORM: DISPLAY_KPI_HEADER
*  Prints a formatted KPI summary panel using classic ABAP WRITE
*  (visible as the list header above the ALV Grid).
*----------------------------------------------------------------------*
FORM display_kpi_header.

  DATA: lv_unbilled TYPE vbrk-netwr.
  lv_unbilled = gv_total_rev - gv_billed_rev.

  WRITE: / '================================================================'.
  WRITE: / ' CUSTOM ALV REPORT: SAP SD ORDER-TO-CASH ANALYSIS'.
  WRITE: / ' Author : Shinjini Ghosh | KIIT | Roll: 23051380 | 2023-2027'.
  WRITE: / '================================================================'.
  WRITE: / ' -- KPI SUMMARY --'.
  WRITE: /5 'Total Unique Sales Orders   :', gv_total_orders.
  WRITE: /5 'Total Delivered Order Lines :', gv_delivered.
  WRITE: /5 'Total Billed Lines          :', gv_billed_cnt.
  WRITE: /5 'Total Order Revenue (INR)   :', gv_total_rev   CURRENCY 'INR'.
  WRITE: /5 'Total Billed Revenue (INR)  :', gv_billed_rev  CURRENCY 'INR'.
  WRITE: /5 'Unbilled Exposure (INR)     :', lv_unbilled    CURRENCY 'INR'.
  WRITE: /5 'Average Lead Time (days)    :', gv_avg_lead.
  WRITE: /5 'On-Time Delivery Rate (%)   :', gv_ontime_rate.
  WRITE: /5 'SLA Target (days)           :', p_sla.
  WRITE: /5 'Warning Threshold (days)    :', p_warn.
  WRITE: / '================================================================'.
  WRITE: / ' Colour Key: Green=On-Time  Yellow=At Risk  Red=SLA Breach  Blue=Open'.
  WRITE: / '================================================================'.
  SKIP 1.

ENDFORM.

*----------------------------------------------------------------------*
* FORM: DISPLAY_ALV_REPORT
*  Uses CL_SALV_TABLE (SALV framework) — modern, screen-independent ALV.
*  Configures columns, colours, sorting, aggregations, and events.
*----------------------------------------------------------------------*
FORM display_alv_report.

  " Sort output before display
  SORT gt_o2c BY vbeln_so ASCENDING posnr ASCENDING.

  DATA: lo_salv       TYPE REF TO cl_salv_table,
        lo_funcs      TYPE REF TO cl_salv_functions_list,
        lo_cols       TYPE REF TO cl_salv_columns_table,
        lo_col        TYPE REF TO cl_salv_column_table,
        lo_sorts      TYPE REF TO cl_salv_sorts,
        lo_aggreg     TYPE REF TO cl_salv_aggregations,
        lo_layout_obj TYPE REF TO cl_salv_layout,
        lo_display    TYPE REF TO cl_salv_display_settings,
        ls_layout_key TYPE salv_s_layout_key.

  TRY.

    " --- Create ALV table object ---
    cl_salv_table=>factory(
      EXPORTING
        list_display = abap_false         " Use GUI grid, not classic list
      IMPORTING
        r_salv_table = lo_salv
      CHANGING
        t_table      = gt_o2c ).

    " --- Enable all toolbar functions ---
    lo_funcs = lo_salv->get_functions( ).
    lo_funcs->set_all( abap_true ).

    " --- Display settings ---
    lo_display = lo_salv->get_display_settings( ).
    lo_display->set_striped_pattern( abap_true ).       " Zebra rows
    lo_display->set_list_header( 'SAP O2C Analysis — Shinjini Ghosh | KIIT | 23051380' ).

    " --- Column configuration ---
    lo_cols = lo_salv->get_columns( ).
    lo_cols->set_optimize( abap_true ).                " Auto-width

    " Hide technical / flag fields
    DATA: lt_hide TYPE TABLE OF string.
    APPEND 'IS_DELIVERED' TO lt_hide.
    APPEND 'IS_BILLED'    TO lt_hide.
    LOOP AT lt_hide INTO DATA(lv_fname).
      TRY.
        lo_col ?= lo_cols->get_column( CONV lvc_fname( lv_fname ) ).
        lo_col->set_visible( abap_false ).
        lo_col->set_technical( abap_true ).
      CATCH cx_salv_not_found. "#EC NO_HANDLER
      ENDTRY.
    ENDLOOP.

    " Row-colour field: tell SALV which field holds the colour key
    " The field COLOR_KEY contains values like 'C510' (SAP colour codes)
    " CL_SALV_TABLE uses set_color_column for this purpose.
    TRY.
      lo_cols->set_color_column( 'COLOR_KEY' ).
    CATCH cx_salv_not_found cx_salv_data_error. "#EC NO_HANDLER
    ENDTRY.

    " Set hotspot on Sales Order column for drill-down navigation
    TRY.
      lo_col ?= lo_cols->get_column( 'VBELN_SO' ).
      lo_col->set_cell_type( if_salv_c_cell_type=>hotspot ).
      lo_col->set_long_text( 'Sales Order No.' ).
      lo_col->set_short_text( 'SO No.' ).
    CATCH cx_salv_not_found. "#EC NO_HANDLER
    ENDTRY.

    " Set descriptive column headers
    PERFORM set_column_headers USING lo_cols.

    " --- Sorting: worst SLA breaches at the top ---
    lo_sorts = lo_salv->get_sorts( ).
    TRY.
      lo_sorts->add_sort(
        columnname = 'LEAD_DAYS'
        order      = if_salv_c_sort_order=>descending
        subtotal   = abap_false ).
    CATCH cx_salv_not_found cx_salv_existing cx_salv_data_error. "#EC NO_HANDLER
    ENDTRY.

    " --- Aggregations (column totals) ---
    lo_aggreg = lo_salv->get_aggregations( ).
    TRY.
      lo_aggreg->add_aggregation( columnname  = 'NETWR_ITM'
                                  aggregation = if_salv_c_aggregation=>total ).
      lo_aggreg->add_aggregation( columnname  = 'NETWR_BILL'
                                  aggregation = if_salv_c_aggregation=>total ).
      lo_aggreg->add_aggregation( columnname  = 'KWMENG'
                                  aggregation = if_salv_c_aggregation=>total ).
    CATCH cx_salv_not_found cx_salv_existing cx_salv_data_error. "#EC NO_HANDLER
    ENDTRY.

    " --- Layout persistence ---
    lo_layout_obj = lo_salv->get_layout( ).
    ls_layout_key-report = sy-repid.
    lo_layout_obj->set_key( ls_layout_key ).
    lo_layout_obj->set_save_restriction( if_salv_c_layout=>restrict_none ).

    " --- Event handler for hotspot click (drill-down to VA03) ---
    DATA: lo_events TYPE REF TO cl_salv_events_table.
    lo_events = lo_salv->get_event( ).
    SET HANDLER lcl_event_handler=>on_link_click FOR lo_events.

    " --- Display the ALV grid ---
    lo_salv->display( ).

  CATCH cx_salv_msg INTO DATA(lx_salv).
    MESSAGE lx_salv->get_text( ) TYPE 'E'.
  ENDTRY.

ENDFORM.

*----------------------------------------------------------------------*
* FORM: SET_COLUMN_HEADERS
*  Assigns human-readable long/medium/short texts to each ALV column.
*----------------------------------------------------------------------*
FORM set_column_headers USING io_cols TYPE REF TO cl_salv_columns_table.

  TYPES: BEGIN OF ty_hdr,
           fname TYPE lvc_fname,
           long  TYPE char40,
           med   TYPE char20,
           shrt  TYPE char10,
         END OF ty_hdr.

  DATA: lt_hdr TYPE TABLE OF ty_hdr,
        ls_hdr TYPE ty_hdr,
        lo_col TYPE REF TO cl_salv_column_table.

  lt_hdr = VALUE #(
    ( fname = 'VBELN_SO'   long = 'Sales Order No.'         med = 'Sales Order'    shrt = 'SO No.' )
    ( fname = 'AUDAT'      long = 'Order Creation Date'     med = 'Order Date'     shrt = 'Ord.Date' )
    ( fname = 'KUNNR'      long = 'Customer Number'         med = 'Customer'       shrt = 'Customer' )
    ( fname = 'VKORG'      long = 'Sales Organisation'      med = 'Sales Org'      shrt = 'SOrg' )
    ( fname = 'POSNR'      long = 'Item Number'             med = 'Item No.'       shrt = 'Item' )
    ( fname = 'MATNR'      long = 'Material Number'         med = 'Material'       shrt = 'Material' )
    ( fname = 'MATKL'      long = 'Material Group'          med = 'Mat.Group'      shrt = 'MatGrp' )
    ( fname = 'KWMENG'     long = 'Order Quantity'          med = 'Quantity'       shrt = 'Qty' )
    ( fname = 'MEINS'      long = 'Unit of Measure'         med = 'UoM'            shrt = 'UoM' )
    ( fname = 'NETPR'      long = 'Net Unit Price (INR)'    med = 'Unit Price'     shrt = 'UnitPr' )
    ( fname = 'NETWR_ITM'  long = 'Net Item Revenue (INR)'  med = 'Item Revenue'   shrt = 'Itm.Rev' )
    ( fname = 'WAERK'      long = 'Document Currency'       med = 'Currency'       shrt = 'Curr' )
    ( fname = 'VBELN_DLV'  long = 'Delivery Document'       med = 'Delivery Doc'   shrt = 'Delivery' )
    ( fname = 'LFDAT'      long = 'Planned Delivery Date'   med = 'Plan.Del.Date'  shrt = 'PlanDel' )
    ( fname = 'WADAT_IST'  long = 'Actual Goods Issue Date' med = 'Actual GI Date' shrt = 'ActGI' )
    ( fname = 'LEAD_DAYS'  long = 'Lead Time (Days)'        med = 'Lead Days'      shrt = 'LeadDays' )
    ( fname = 'SLA_STATUS' long = 'SLA Delivery Status'     med = 'SLA Status'     shrt = 'SLA Stat' )
    ( fname = 'VBELN_BILL' long = 'Billing Document'        med = 'Billing Doc'    shrt = 'Bill.Doc' )
    ( fname = 'FKDAT'      long = 'Billing Date'            med = 'Bill.Date'      shrt = 'Bill.Dt' )
    ( fname = 'NETWR_BILL' long = 'Billed Amount (INR)'     med = 'Billed Amt'     shrt = 'Billed' )
  ).

  LOOP AT lt_hdr INTO ls_hdr.
    TRY.
      lo_col ?= io_cols->get_column( ls_hdr-fname ).
      lo_col->set_long_text(  ls_hdr-long ).
      lo_col->set_medium_text( ls_hdr-med ).
      lo_col->set_short_text( ls_hdr-shrt ).
    CATCH cx_salv_not_found. "#EC NO_HANDLER
    ENDTRY.
  ENDLOOP.

ENDFORM.

*----------------------------------------------------------------------*
* LOCAL CLASS: EVENT HANDLER
*  Handles hotspot click on the Sales Order column to navigate to VA03.
*----------------------------------------------------------------------*
CLASS lcl_event_handler DEFINITION.
  PUBLIC SECTION.
    CLASS-METHODS:
      on_link_click
        FOR EVENT link_click OF cl_salv_events_table
        IMPORTING row column.
ENDCLASS.

CLASS lcl_event_handler IMPLEMENTATION.
  METHOD on_link_click.
    " Navigate to VA03 (Display Sales Order) using SET PARAMETER / CALL TRANSACTION
    DATA: ls_o2c      TYPE ty_o2c_line,
          lv_vbeln    TYPE vbak-vbeln.

    IF column = 'VBELN_SO'.
      READ TABLE gt_o2c INTO ls_o2c INDEX row.
      IF sy-subrc = 0.
        lv_vbeln = ls_o2c-vbeln_so.
        SET PARAMETER ID 'AUN' FIELD lv_vbeln.
        CALL TRANSACTION 'VA03' AND SKIP FIRST SCREEN.
      ENDIF.
    ELSEIF column = 'VBELN_DLV'.
      READ TABLE gt_o2c INTO ls_o2c INDEX row.
      IF sy-subrc = 0 AND ls_o2c-vbeln_dlv IS NOT INITIAL.
        SET PARAMETER ID 'VL' FIELD ls_o2c-vbeln_dlv.
        CALL TRANSACTION 'VL03N' AND SKIP FIRST SCREEN.
      ENDIF.
    ELSEIF column = 'VBELN_BILL'.
      READ TABLE gt_o2c INTO ls_o2c INDEX row.
      IF sy-subrc = 0 AND ls_o2c-vbeln_bill IS NOT INITIAL.
        SET PARAMETER ID 'BLN' FIELD ls_o2c-vbeln_bill.
        CALL TRANSACTION 'VF03' AND SKIP FIRST SCREEN.
      ENDIF.
    ENDIF.
  ENDMETHOD.
ENDCLASS.
