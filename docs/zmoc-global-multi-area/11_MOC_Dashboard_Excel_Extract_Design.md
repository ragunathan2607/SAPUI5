# MOC Dashboard – Daily Excel Extract (instead of the OData connector)

Input checked: `IRM_data.xlsx` (sheets MOC 30 rows, RA 50 rows, RC 75 rows – sample data).
Target layout: `11_MOC_Dashboard_Excel_Extract_Template.xlsx` (same folder). It already contains your sample rows converted into the new layout, so the Power BI report can be built on it today.

## 1. Short answer

**Partly.** The MOC sheet covers most of the MOC page (counts by status, type, area, temporary, emergency, recent MOCs list). It is **not sufficient as it is** for three reasons:

1. Some columns would give **wrong numbers** after a few days (stored "Status/Overdue" column, mixed formats).
2. **RA and RC cannot be linked** to the MOCs (no common key / codes).
3. Data for three agreed KPIs is **missing**: Temporary MOC Extension, count per affected area (Multiple/Global), and activities / action items.

## 2. What is wrong in the current file

| # | Sheet | Finding | Effect on dashboard | Fix in extract |
|---|---|---|---|---|
| 1 | MOC | Column **Status** (Completed / In Progress / In Process / Overdue) is a fixed value | "Overdue" is true only on the day of the extract; also "In Process" and "In Progress" both exist | Remove. Power BI computes Overdue / Due in 15 days from Closure Date every refresh |
| 2 | MOC | Dates (Startup Approval, Closure, Due) stored as numbers (46154…), format *General* | Power BI reads them as numbers, not dates | Real Excel dates (`dd.mm.yyyy`) |
| 3 | MOC | Both **Due Date** and **Closure Date** | Agreed rule (decision 1): overdue = open and **Closure Date** < today. Due Date has no defined meaning | Keep Closure Date (+ Original Closure Date); drop Due Date unless business defines it |
| 4 | MOC | Startup Approval Date filled for Submitted / Awaiting Approval MOCs | Shows a startup approval that never happened | Blank until the Area Manager Startup Approval (ZAM_SU_APP) is approved |
| 5 | MOC | Only status **text** | Text can change; bucket mapping (decision 3) is by code | Add Status_Code (02, 03, 05, 11, 08 …) next to the text |
| 6 | MOC | One Area/Unit per row, duplicated as "Areaa/Unitt" | Multiple-Area and Global MOCs can't be counted per area (decision 5) | Area_ID + Area_Name, MOC_Scope, plus sheet **MOC_AREA** (one row per affected area) |
| 7 | All | Area/Unit codes differ: MOC `A1`/`Area 1`, RA/RC `Area1`/`Unit1` | One Area slicer can't filter MOC, RA and RC pages together | Same Area_ID / Unit_ID codes in every sheet |
| 8 | RA | **0 of 50** "Linked MOC Number" values exist in the MOC sheet | RA ↔ MOC relation is empty | Extract MOCs and RAs from the same system at the same time; link must match |
| 9 | RA | Two type columns (**RA Type** and **Type**) disagree in 41 of 50 rows; "Due Date Text" duplicates Due Date | Users see different types depending on the column used | One column RA_Method; drop the duplicates |
| 10 | RA | Closure Date contains "-" in 36 rows | Power BI turns the whole column into text | Blank cell |
| 11 | RC | No link to RA or MOC; "Overdue" stored as a status | Can't drill from MOC/RA to its actions; overdue goes stale | Add Linked_RA_ID, Linked_MOC_Number; status Open / Pending Approval / Completed, overdue computed |
| 12 | MOC | No Created date, Owner only as a name, no extension info, no activities | "Recent MOCs" sorting, Temporary Extension KPI, action-item views not possible | New columns + ACTIVITY sheet (section 3) |

## 3. Target extract (one workbook, 5 sheets, each an Excel table)

Full column list with SAP source and rule: sheet **COLUMNS** of the template.

| Sheet / table | One row per | Key columns | Used for |
|---|---|---|---|
| `MOC` (tbl_MOC) | MOC | MOC_Number | All MOC KPIs, Recent MOCs list, filters |
| `MOC_AREA` (tbl_MOC_AREA) | MOC × affected area | MOC_Number, Area_ID | *MOCs by Area* counting each area (Single = 1 row, Multiple = 1 per area, Global = "GLOBAL") |
| `ACTIVITY` (tbl_ACTIVITY) | activity / action item | Activity_ID, MOC_Number | Pre/Post-Startup and Pre-PSSR (Z34) action items, approvals, status (decision 6) |
| `RA` (tbl_RA) | risk assessment | RA_ID, Linked_MOC_Number | RA page |
| `RC` (tbl_RC) | recommendation / control | RC_ID, Linked_RA_ID, Linked_MOC_Number | RC page |

New MOC columns compared with today's file: Extract_Date, MOC_Type_Code, MOC_Sub_Type, MOC_Scope, Status_Code, Created_On, Est_Startup_Date, Original_Closure_Date, Extension_Count, Closed_On.

Rules for every sheet:
- Same file name every day, overwritten in the same **SharePoint / OneDrive** folder. Power BI then refreshes on a schedule **without a gateway**.
- Do not rename sheets, tables or columns (Power BI depends on them).
- Real dates; empty = blank cell.
- No calculated status columns in Excel.

## 4. Power BI model on the Excel file

| Table | Relationship |
|---|---|
| tbl_MOC | fact (key MOC_Number) |
| tbl_MOC_AREA | many → 1 tbl_MOC on MOC_Number |
| tbl_ACTIVITY | many → 1 tbl_MOC on MOC_Number |
| tbl_RA | many → 1 tbl_MOC on Linked_MOC_Number |
| tbl_RC | many → 1 tbl_RA on Linked_RA_ID |
| Dim_Area (Area_ID, Area_Name) | 1 → many to MOC_AREA, RA, RC |

Measures (same logic as guide 06 §7.2, column names adapted):

```DAX
AsOf            = MAX ( tbl_MOC[Extract_Date] )
Open MOCs       = CALCULATE ( COUNTROWS ( tbl_MOC ),
                     NOT tbl_MOC[Status_Code] IN { "08", "06", "D3" } )
Overdue MOCs    = CALCULATE ( [Open MOCs], tbl_MOC[Closure_Date] < [AsOf] )
Due in 15 days  = CALCULATE ( [Open MOCs],
                     tbl_MOC[Closure_Date] >= [AsOf],
                     tbl_MOC[Closure_Date] <= [AsOf] + 15 )
Temporary MOCs  = CALCULATE ( [Open MOCs], tbl_MOC[MOC_Category] = "Temporary" )
Temp. Extended  = CALCULATE ( [Temporary MOCs], tbl_MOC[Extension_Count] >= 1 )
Emergency MOCs  = CALCULATE ( COUNTROWS ( tbl_MOC ), tbl_MOC[MOC_Type_Code] = "ZC3" )
Emergency not Permanent = CALCULATE ( [Emergency MOCs], tbl_MOC[MOC_Category] <> "Permanent" )
MOCs by Area    = DISTINCTCOUNT ( tbl_MOC_AREA[MOC_Number] )      -- by Dim_Area[Area_Name]
```

Use **AsOf** (the extract date) instead of TODAY(), so the numbers match the data date when an upload is missed.

## 5. How to produce the file every day

| Option | Effort | Recommendation |
|---|---|---|
| A. Manual exports (Fiori "Manage Change Requests" → Export, SE16N for activities) and copy into the template | none in ABAP, ~30–45 min daily, error-prone; Owner, Startup Approval Date, MOC_AREA and Extension can't be exported directly | only as a stop-gap for a few days |
| B. **ABAP report `ZMOC_DASHBOARD_EXTRACT`** that reads the same sources as the planned OData (worklist CDS, `ZMOC_I_ChgMgmtReqArea`, `/IAM/D_ACT_ROOT`, `ZMOC_ACT_CMT_LOG`) and writes the 5 tables into one XLSX (`CL_XLSX_DOCUMENT`/`XCO_CP_XLSX`); background job daily, file mailed to a mailbox/folder synced to SharePoint | ~2–3 days build + test | **recommended**: same logic as the OData plan, reusable when the connector is ready |
| C. Same report with ALV output, user presses *Export → Spreadsheet* | ~1–2 days | if mailing/SharePoint drop is not allowed |

The batch user of option B needs the same MOC display authorizations as the Power BI service user (guide 07), otherwise rows are missing.

## 6. Open points to agree

1. Meaning of **Due Date** in the current MOC sheet – keep or drop?
2. Which template is the **extension** activity (for Extension_Count / Original_Closure_Date)?
3. Are **RA and RC** pages part of this dashboard? If yes, from which system/report are they extracted (they must use the same MOC numbers and area codes)?
4. Who receives / uploads the file, and to which SharePoint folder?
