# MOC Dashboard – Daily Excel Extract (MOC only)

Scope: the **MOC Dashboard** page only (RA and RC belong to another dashboard).
Template: `11_MOC_Dashboard_Excel_Extract_Template.xlsx` (same folder). It contains your sample MOC rows converted into the new layout.

## 1. What the dashboard shows → data needed

| Dashboard element | Rule | Columns needed |
|---|---|---|
| Open MOCs | Status not Closed / Not Applicable / Rejected (08, 06, D3) | Status_Code |
| Overdue MOCs | Open **and** Closure Date < extract date | Status_Code, Closure_Date, Extract_Date |
| Overdue within 15 days | Open **and** Closure Date between extract date and +15 days | Status_Code, Closure_Date, Extract_Date |
| Temporary MOCs | Open **and** Category = Temporary | MOC_Category |
| Temporary MOCs Extension | Temporary **and** closure date extended at least once | Extension_Count (+ Original_Closure_Date) |
| Emergency MOCs | Type = Emergency | MOC_Type |
| Emergency MOCs not registered as Permanent | Type = Emergency **and** Category ≠ Permanent | MOC_Type, MOC_Category |
| MOCs by Status | 02 Submitted, 11 Awaiting Approval, 03/04/05/D2 In Process, 08 Closed | Status_Code, MOC_Status |
| MOCs by Type | count by type | MOC_Type |
| MOCs by Area | each affected area counted (Multiple-Area MOC in every area) | sheet MOC_AREA |
| Recent MOCs | newest first | the 11 table columns + Created_On |
| Filters | Area, Unit, Type, Category, Status, Owner, dates | MOC + MOC_AREA |

On your screenshot, **Overdue within 15 days ("--")** and **Temporary MOCs Extension (0)** are empty. This is because the current file has no extract date and no extension column.

## 2. The template: 2 data sheets

### Sheet `MOC` (table `tbl_MOC`): one row per MOC

| # | Column | Type | Note |
|---|---|---|---|
| 1 | Extract_Date | Date | day the data was taken; same on all rows; Power BI uses it as "today" |
| 2 | MOC_Number | Text | key |
| 3 | MOC_Type | Text | MOC / Alternate / Emergency |
| 4 | MOC_Title | Text | |
| 5 | MOC_Category | Text | Permanent / Temporary |
| 6 | MOC_Scope | Text | Single / Multiple / Global |
| 7 | Area | Text | code, e.g. A1 |
| 8 | Unit | Text | code, e.g. U2 |
| 9 | MOC_Owner | Text | owner name, all statuses |
| 10 | Status_Code | Text | 02, 03, 04, 05, 11, D2, 08, 06, D3 |
| 11 | MOC_Status | Text | status text |
| 12 | Startup_Approval_Date | Date | **blank** until Area Manager Startup Approval is approved |
| 13 | Closure_Date | Date | current closure date (after extensions) |
| 14 | Original_Closure_Date | Date | blank if never extended |
| 15 | Extension_Count | Number | 0 if none |
| 16 | MOC_Workflow_Status | Text | e.g. Area Manager Review - In Process |
| 17 | Created_On | Date | for "Recent MOCs" sorting |

### Sheet `MOC_AREA` (table `tbl_MOC_AREA`): one row per MOC per affected area

| Column | Note |
|---|---|
| MOC_Number | link to MOC |
| Area | Single = 1 row, Multiple = 1 row per selected area, Global = 1 row "GLOBAL" |
| Area_Name | label on the chart (Area 1 …) |

The other sheets are for help only: README (rules), DASHBOARD_MAP (tile → columns) and COLUMNS (SAP source of each column).

## 3. Changes compared with the current MOC sheet

| Current column | Action | Why |
|---|---|---|
| Status (Completed / In Progress / Overdue) | **remove** | Overdue changes every day; Power BI computes it |
| Due Date | **remove** (unless business defines it) | agreed overdue rule uses Closure Date |
| Areaa / Unitt | **move** to MOC_AREA (Area_Name) | per-area counting |
| Dates as numbers (46154 …) | **real dates** dd.mm.yyyy | Power BI must read them as dates |
| Startup Approval Date for Submitted MOCs | **blank** until approved | otherwise shows an approval that didn't happen |
| – | **add** Extract_Date, Status_Code, MOC_Scope, Original_Closure_Date, Extension_Count, Created_On | needed for the empty tiles and sorting |

## 4. Rules for the daily upload

1. Same file name every day, overwritten in the same SharePoint/OneDrive folder. Power BI then refreshes on a schedule without a gateway.
2. Don't rename sheets, tables or column headers.
3. Real Excel dates; empty = blank cell (never "-").
4. No calculated columns in Excel.

## 5. Power BI measures

```DAX
AsOf           = MAX ( tbl_MOC[Extract_Date] )
Open MOCs      = CALCULATE ( COUNTROWS ( tbl_MOC ), NOT tbl_MOC[Status_Code] IN { "08", "06", "D3" } )
Overdue MOCs   = CALCULATE ( [Open MOCs], tbl_MOC[Closure_Date] < [AsOf] )
Overdue 15d    = CALCULATE ( [Open MOCs], tbl_MOC[Closure_Date] >= [AsOf], tbl_MOC[Closure_Date] <= [AsOf] + 15 )
Temporary MOCs = CALCULATE ( [Open MOCs], tbl_MOC[MOC_Category] = "Temporary" )
Temp Extension = CALCULATE ( [Temporary MOCs], tbl_MOC[Extension_Count] >= 1 )
Emergency MOCs = CALCULATE ( COUNTROWS ( tbl_MOC ), tbl_MOC[MOC_Type] = "Emergency" )
Emergency not Permanent = CALCULATE ( [Emergency MOCs], tbl_MOC[MOC_Category] <> "Permanent" )
MOCs by Area   = DISTINCTCOUNT ( tbl_MOC_AREA[MOC_Number] )   -- axis: tbl_MOC_AREA[Area_Name]
Status Bucket (column) =
  SWITCH ( tbl_MOC[Status_Code],
    "02", "Submitted", "11", "Awaiting Approval", "08", "Closed",
    "06", "Not Applicable", "D3", "Rejected", "In Process" )
```

Relationship: `tbl_MOC_AREA[MOC_Number]` many → 1 `tbl_MOC[MOC_Number]`, with **both directions** filtering, so the Area filter also filters the tiles.

## 6. Where each column comes from in SAP

| Column | SAP source |
|---|---|
| MOC_Number, Title, Type, Category, Status | standard MOC header (`/IAM/D_I_ROOT`; worklist `C_ChgMgmtReqWorklist`) |
| Area, Unit, MOC_Scope, Workflow status | ZMOC custom fields on the MOC header |
| MOC_AREA rows | header area (Single), `ZMOC_D_ISS_AREA` (Multiple), "GLOBAL" (Global) |
| MOC_Owner | MOC party with role `ZMOC_OWN` |
| Startup_Approval_Date | `ZMOC_ACT_CMT_LOG`: date activity `ZAM_SU_APP` reached status 07 |
| Closure_Date | MOC closure date (`DATE_LOCAL_RV`) |
| Extension_Count, Original_Closure_Date | extension activities with Proposed Date (`ZPROPDAT`); template to confirm |
| Created_On | MOC creation date |

## 7. Open points

1. Which activity template is the **closure-date extension**? This is needed for Extension_Count.
2. Who produces the file daily: a manual export, or a small ABAP extract report run as a background job? The report is recommended, about 2 days to build.
3. Which SharePoint folder will the file go to?
