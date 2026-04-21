*&---------------------------------------------------------------------*
*& Program     : ZSHINJINI_TEST_DATA
*& Title       : Test Data Setup for ZSHINJINI_ALV_O2C
*& Author      : Shinjini Ghosh | KIIT | Roll: 23051380
*& Description : Utility report to validate table availability and
*&               display sample records from VBAK, VBAP, LIKP, VBRK.
*&               Run this BEFORE the main ALV report to check that
*&               the SAP system contains usable SD data.
*&---------------------------------------------------------------------*

REPORT zshinjini_test_data NO STANDARD PAGE HEADING.

START-OF-SELECTION.

  DATA: lv_vbak_cnt TYPE i,
        lv_vbap_cnt TYPE i,
        lv_likp_cnt TYPE i,
        lv_vbrk_cnt TYPE i.

  " Count records in each SD table
  SELECT COUNT(*) FROM vbak WHERE vbtyp = 'C' INTO lv_vbak_cnt.
  SELECT COUNT(*) FROM vbap                   INTO lv_vbap_cnt.
  SELECT COUNT(*) FROM likp                   INTO lv_likp_cnt.
  SELECT COUNT(*) FROM vbrk WHERE fkart <> 'S1' INTO lv_vbrk_cnt.

  WRITE: / '=== SAP SD Table Availability Check ==='.
  WRITE: /5 'VBAK (Sales Order Headers) :', lv_vbak_cnt, 'records'.
  WRITE: /5 'VBAP (Sales Order Items)   :', lv_vbap_cnt, 'records'.
  WRITE: /5 'LIKP (Delivery Headers)    :', lv_likp_cnt, 'records'.
  WRITE: /5 'VBRK (Billing Headers)     :', lv_vbrk_cnt, 'records'.
  WRITE: / ''.

  IF lv_vbak_cnt = 0.
    WRITE: / '>>> WARNING: No Standard Sales Orders in VBAK.'.
    WRITE: / '>>> Create test data via VA01 or use a training client.'.
  ELSE.
    WRITE: / '>>> Data available. You may run ZSHINJINI_ALV_O2C.'.
  ENDIF.

  " Show 5 sample sales orders
  WRITE: / ''.
  WRITE: / '=== Sample Sales Orders (up to 5) ==='.
  DATA: BEGIN OF ls_sample,
          vbeln TYPE vbak-vbeln,
          audat TYPE vbak-audat,
          kunnr TYPE vbak-kunnr,
          vkorg TYPE vbak-vkorg,
          netwr TYPE vbak-netwr,
          waerk TYPE vbak-waerk,
        END OF ls_sample.

  SELECT vbeln audat kunnr vkorg netwr waerk
    FROM vbak
    INTO ls_sample
    UP TO 5 ROWS
    WHERE vbtyp = 'C'.
    WRITE: /3 ls_sample-vbeln,
              ls_sample-audat,
              ls_sample-kunnr,
              ls_sample-vkorg,
              ls_sample-netwr CURRENCY ls_sample-waerk,
              ls_sample-waerk.
  ENDSELECT.
