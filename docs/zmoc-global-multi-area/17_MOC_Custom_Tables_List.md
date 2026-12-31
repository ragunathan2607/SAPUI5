# MOC custom tables – list and use in the code

Source: ABAP package `ZMOC` in DVJ (client 130). The list covers the Z database tables the MOC code reads or writes. Structures, BOPF append structures and CDS views are not tables and are listed separately at the end.

## 1. Configuration / master data tables (maintained by the team, read by the code)

These three tables drive the MOC logic. They have delivery class **C** (customizing, transported with a customizing request) and a table maintenance dialog, so they're maintained in **SM30**.

| # | Table | What it holds | Key | Rows in DVJ | Read by (code) |
|---|---|---|---|---|---|
| 1 | **`ZMOC_NOTF_TBL`** – MOC Activity Notification Table | **Notification content**: for each activity event + activity type + receiving role, which SO10 text (mail body) and which subject to use, and whether the mail is active | `ZEVENT` (e.g. APPROVE, NOTIFY, REJECT), `ZACT_TYPE` (Z04, Z06 …), `ZPART_ROLE` (ZMOC_OWN, ZMOC_AM …) | 52 | `ZMOC_CL_ACT_NOTIFICATION` → `GET_NOTIF_CONFIG` (used by `SEND_NOTIFICATION`, called from the activity workflow `ZMOC_CL_ACTIVITY_WF_CONNECT`) |
| 2 | **`ZMOC_ACT_CUS_STA`** – MOC Activity Custom Status | **Activity / MOC status control**: for each activity type + event + template, the custom status code and its text (*"Area Manager Approved – Waiting for MOC Owner"*), the deferral status, and the MOC lifecycle status to set | `ACT_TYPE`, `EVENT`, `ACT_TEMPLATE`, `ACT_CSTATUS` | 58 | FM `ZMOC_ACT_CUSTOM_STATUS_CHNG` (fills the MOC's `Z_MOC_ACT_STA` / `Z_MOC_ASTA_DES` shown on the screen and worklist) |
| 3 | **`ZMOC_ACT_CONFIG`** – Activity Config Table | **Activity control / sequence**: an activity (template) can only be processed when the required activity (template) has reached a given status. Example: `ZIRA` needs `ZAM_INI_RE` in status 07 (approved) | `ZACT_TEMP`, `ZACT_R_TEMP` (required template), `ZACT_STATUS` | 36 | Enhancements `ZENH_MOC_ACT_NOTIFY` and `ZENH_MOC_FLDS_VISIB_VALD` (block notify / processing until the prerequisite is done) |

Fields in detail:

| Table | Fields |
|---|---|
| `ZMOC_NOTF_TBL` | `ZEVENT`, `ZACT_TYPE`, `ZPART_ROLE`, `ZTEXT_ID` (SO10 text name, e.g. `ZMOC_ACT_APPROVE_Z04_HTM`), `ZSUBJECT` (with placeholders `&TYPE&`, `&ROLE_LABEL&`, `&MOC_NO&`), `ACTIVE`, created/changed by/on |
| `ZMOC_ACT_CUS_STA` | `ACT_TYPE`, `EVENT`, `ACT_TEMPLATE`, `ACT_CSTATUS`, `ACT_DEF_STATUS`, `STAT_DESC`, `CR_STATUS` (MOC lifecycle status), created/changed by/on |
| `ZMOC_ACT_CONFIG` | `ZACT_TEMP`, `ZACT_R_TEMP`, `ZACT_STATUS` |

## 2. Master data from outside ZMOC used by MOC code

| Table | What it holds | Used by |
|---|---|---|
| `ZEST00012` – Safety Measure of Location Master (another package, delivery class A) | Safety measures per location | FM `ZMOC_IRA_CHECK_RECOMM_STATUS` (IRA recommendation status check) |

## 3. Application data and log tables (filled by the code, not maintained by hand)

Delivery class **A**. These hold transaction data, so don't maintain them as configuration.

| # | Table | What it holds | Written / read by |
|---|---|---|---|
| 4 | `ZMOC_D_ISS_AREA` – MOC Area Table | Areas of a Multiple-Area MOC (BOPF sub-node `ZZ_AREA`: area ID, code, name, location) | BOPF node of the MOC, `ZCL_MOC_SCOPE_SERVICE`, CDS `ZMOC_I_CHGMGMTREQAREA`, report `ZMOC_DASHBOARD_EXTRACT` |
| 5 | `ZMOC_ACT_CMT_LOG` – MOC Activity Comments Log | Status and comment history per activity (who, when, status, comment). Used for the startup approval date and the comments in mails | `ZMOC_SAVE_ACT_COM_STA_LOG`, `ZMOC_PARTY_ACT_CREATE`, `ZMOC_CL_ACT_NOTIFICATION`, `ZMOC_CL_ACTIVITY_WF_CONNECT`, WD `ZMOC_COMMENTS_COMP`, OData `ZCL_ZEHS_MOC_MANCHGREQ_DPC_EXT`, reports `ZMOC_REMINDER_NOTIFICATION`, `ZMOC_BG_EXE_REMINDER_NOTIF`, `ZMOC_DASHBOARD_EXTRACT` |
| 6 | `ZMOC_REMIND_LOG` – MOC Reminder Log | Which reminder level was already sent for an activity (so it isn't sent twice) | Report `ZMOC_BG_EXE_REMINDER_NOTIF` |
| 7 | `ZMOC_SUBACT_LOG` – MoC Subactivity Creation Log | Sub-activities planned / created from a questionnaire (description, due date, person, type, new activity ID, status) | `ZMOC_SUBACTIVITY_CREATE_ALL`, `ZMOC_ACTIVITY_DELETE`, `ZMOC_ACTIVITY_SWITCH`, WD `ZMOC_SUBACT_COMP`, `ZMOC_SWITCH_COMP` |

> `ZMOC_NOTIF_TBL` (with an "I") appears only in **commented-out** code in FM `ZMOC_ACT_NOTIFICATION`. It's an old name, replaced by `ZMOC_NOTF_TBL`.

## 4. Configuration kept in TVARVC (STVARV), also read by the MOC code

| Variable | Value in DVJ | Used for |
|---|---|---|
| `ZEHS_MOC_ADMIN_ROLE` | `YMOC_IRM_ADMIN_CHANGE` | Admin / Process Safety role: Closure Date edit, owner change |
| `ZEHS_PROC_SAF_TEAM_EMAIL` | process safety team mailbox | To / CC of closure reminders and overdue mails |
| `ZMOC_ACTION_ACT_TYPE` | Z09 → ZPSAI, Z11 → ZPAI | Action-item activity per activity type |
| `ZMOC_ALTERNATE_ACTIVITY` | 01 → ZIRA_PCS, 02 → ZIRA_TLR, 03 → ZIRA_BLD | IRA template per Alternate sub-type |
| `ZMOC_ALTERNATE_PSSR_ACTIVITY` | 01 → ZPCS_PSSR, 02 → ZTLR_PSSR, 03 → ZBLD_PSSR | PSSR template per Alternate sub-type |
| `ZMOC_PSI_ACTIVITY` | ZD2 → ZPS1_V_ACT | PSI update activity for category ZD2 (Permanent) |
| `ZMOC_USER_GUIDE_LINK` | SharePoint link | User manual link on the MOC screen |
| `ZMOC_BT_TEAM_GLOBAL` | (empty) | Global team list |

## 5. Not tables (for completeness)

- **BOPF append structures** (extra fields on standard MOC tables): `ZMOC_ROOT_S` (MOC root: area, unit, classification, sub-type, custom status …), `ZMOC_PREACT_S` (activity: pre-gate flag, Proposed Date, risk link …), `ZMOC_PARTY_FLDS` / `ZMOC_PARTY_A_FLDS` (department on MOC and activity parties).
- **Structures**: `ZMOC_AREA_ACT_S`, `ZMOC_PARTY_S`, `ZMOC_PARTY_DET_S`, `ZMOC_QUESTEMP_S`, `ZMOC_SWITCH_S`, `ZMOC_S_ISS_AREA(_D)`, `ZMOC_UNAR_S`, `ZMOC_ACT_STATUS_LOG_S`.
- **CDS extensions**: `ZMOC_EX_1/2/3`, `ZMOC_EX_A1/A2/A3` (worklist fields), `ZMOCIREQAREA` (MOC per area).
- **Standard SAP customizing that the Z code also reads**: `/IAM/C_ACTPTY` (roles per activity type), `/IAM/C_ACTIVTYP` (template → type), `/IAM/C_ISSUETYPT` (MOC type texts).
