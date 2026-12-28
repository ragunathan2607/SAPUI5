# Report `ZMOC_DASHBOARD_EXTRACT` – Step by Step

The report writes the daily file for the Power BI MOC Dashboard. It contains one row per MOC, with the same 16 columns and order as sheet **MOC** of `11_MOC_Dashboard_Excel_Extract_Template.xlsx`.
Full source: `ZMOC_DASHBOARD_EXTRACT.abap` (same folder).

## Step 0 – What the report does

| Column | Where it comes from |
|---|---|
| Extract_Date | today (run date) |
| MOC_Number, MOC_Title, Status_Code, Closure_Date, Created_On | standard worklist `C_ChgMgmtReqWorklist` (the same data as *Manage Change Requests*) |
| MOC_Type | type code ZC1 → `MOC`, ZC2 → `Alternate`, ZC3 → `Emergency` |
| MOC_Category, MOC_Status | standard texts (Permanent / Temporary, status text) |
| Area, Unit | `z_area_name` / `z_unit_name`. Multiple-area MOC: all area names from `ZMOC_D_ISS_AREA` as `Area 1, Area 3`, with Unit blank. Global MOC: `Global`, with Unit blank |
| MOC_Owner | person involved with role `ZMOC_OWN` |
| Startup_Approval_Date | date `ZAM_SU_APP` was approved (`ZMOC_ACT_CMT_LOG` status 07); blank if not approved |
| MOC_Workflow_Status | `z_moc_asta_des` |
| Original_Closure_Date, Extension_Count | **your logic** in method `FILL_EXTENSION` (Step 5). Until then: blank / 0 |

Output options:
- **ALV** on screen (you can check the data and export it).
- **PC file** (`MOC_Dashboard_Extract.xlsx`).
- **Server file** (AL11).
- **E-mail** with the XLSX attached, which can be combined with any of the above.

The file name is always the same and the sheet is always named `MOC`.

## Step 1 – Create the report

1. SE38 → Program `ZMOC_DASHBOARD_EXTRACT` → **Create**.
2. Title: `MOC Dashboard - daily data extract`. Type: **Executable program**. Status: Customer production program. Save in package **ZMOC** with your TR.
3. Delete the generated lines, then paste the **whole** content of `ZMOC_DASHBOARD_EXTRACT.abap`.
4. Save (Ctrl+S). **Check** (Ctrl+F2).

## Step 2 – Text elements

Menu **Goto → Text Elements**:

**Text Symbols** tab:

| Sym | Text |
|---|---|
| B01 | Selection |
| B02 | Output |
| B03 | E-mail |

**Selection Texts** tab:

| Name | Text |
|---|---|
| S_TYPE | MOC Type |
| S_STAT | MOC Status |
| S_CRDAT | Created On |
| P_ALV | Show list (ALV) |
| P_PC | Save to PC folder |
| P_SRV | Save to server folder (AL11) |
| P_PCDIR | PC folder |
| P_SRDIR | Server folder |
| P_MAIL | Send by e-mail |
| S_MAIL | E-mail address |

Save → **Activate** the text elements and the program (Ctrl+F3).

## Step 3 – First test (dialog)

1. SE38 → `ZMOC_DASHBOARD_EXTRACT` → F8. Leave all selections empty → **Show list (ALV)** → F8.
2. Check:
   - The column headers are exactly `Extract_Date … Created_On`.
   - The number of rows equals the number of MOCs in *Manage Change Requests*, with no filter.
   - A Multiple-area MOC shows `Area 1, Area 3`, and a Global MOC shows `Global`.
   - The Owner is filled for all statuses.
   - Startup_Approval_Date is only filled where the Area Manager Startup Approval is approved.
3. Run again → **Save to PC folder** → F4 to choose a folder → F8. Open the file and check:
   - The sheet name is `MOC` and row 1 holds the template headers.
   - Dates are real dates, and empty dates are blank cells.
   - Extension_Count is 0 (until Step 5).

> If a header in the file shows a shortened text, check that `set_fixed_header_text( 'L' )` is in method `SET_HEADERS`.

## Step 4 – Daily background job

1. **Variant**: SE38 → F8 → no selections → choose **Save to server folder** (folder from AL11, e.g. `/usr/sap/<SID>/MOC/`) and/or tick **Send by e-mail** with the mailbox address → **Save as Variant** `DAILY`.
2. **Job**: SM36 → Job name `ZMOC_DASHBOARD_EXTRACT_DAILY` → Step → ABAP program `ZMOC_DASHBOARD_EXTRACT`, variant `DAILY` → Start condition **Date/Time**, e.g. 05:00, **Periodic job → Daily** → Save.
3. **Batch user** (step user) needs:
   - MOC display authorization for **all** MOCs. `C_ChgMgmtReqWorklist` has access control, so missing authorization means missing rows. Use the same role as the Power BI service user (guide 07).
   - `S_DATASET` write for the server folder.
   - An e-mail address in SU01 if the mail option is used (sender), and SCOT configured.
4. To get the file to SharePoint:
   - **Option A:** a Power Automate flow on the receiving mailbox saves the attachment `MOC_Dashboard_Extract.xlsx` to the SharePoint folder and overwrites it.
   - **Option B:** Basis moves the server file to SharePoint/OneDrive.

## Step 5 – Closure date extension: where you add your code

Open the report → method **`FILL_EXTENSION`** (search for `ADD YOUR LOGIC HERE`).

- Fill **2 fields** per MOC:
  - `<ls_work>-original_closure_date`: the first closure date before any extension. Leave it blank if the date was never extended.
  - `<ls_work>-extension_count`: the number of approved extensions (0 if none).
- Use the MOC key `<ls_work>-issue_uuid`. It equals `/IAM/D_I_ROOT-DB_KEY` and `/IAM/D_ACT_ROOT-PAR_ISSUE_UUID`.
- Read the data with **one** SELECT before the loop (`FOR ALL ENTRIES IN @mt_work`), then fill the fields in the loop. A commented skeleton is already in the method.
- Delete the default loop at the end of the method (the one that sets `extension_count = 0`) once your logic fills both fields.

Nothing else in the report needs to change for the extension.

## Step 6 – Power BI

- Source: the same file, `MOC_Dashboard_Extract.xlsx` → sheet **MOC** → *Use first row as headers*.
- The template used the Excel table `tbl_MOC`; the report file has the plain sheet `MOC`. In Power Query, pick the item **MOC (Sheet)** instead of the table. The column names and order are the same, so all measures from guide 11 work unchanged.

## Step 7 – Tests

| # | Test | Expected |
|---|---|---|
| 1 | ALV, no selection | All MOCs, newest first, 16 columns with template headers |
| 2 | Single / Multiple / Global MOC | Area = name / `Area 1, Area 3` / `Global`; Unit blank for Multiple and Global |
| 3 | MOC in preparation | Owner filled, Startup_Approval_Date blank |
| 4 | MOC with ZAM_SU_APP approved | Startup_Approval_Date = approval date |
| 5 | PC file | Sheet `MOC`, real dates, blanks not "-" |
| 6 | Server file, then AL11 | File `MOC_Dashboard_Extract.xlsx` in the folder, overwritten on the second run |
| 7 | E-mail option | SOST shows the mail with the XLSX attachment |
| 8 | Background job (SM37) | Finished, spool message "<n> MOCs extracted" |
| 9 | Selection MOC Type = ZC3 | Only Emergency MOCs |
| 10 | After Step 5 | Extended temporary MOC shows Extension_Count ≥ 1 and Original_Closure_Date |
