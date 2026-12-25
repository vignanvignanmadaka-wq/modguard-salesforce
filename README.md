<div align="center">
  <img src="assets/modguard-app-banner.png" alt="ModGuard Trust and Safety Console Banner" width="100%" />
</div>

# ModGuard: Community Content Moderation & Trust-Safety Console

[![Salesforce SFDX](https://img.shields.io/badge/Salesforce-SFDX_API_v62.0-00A1E0?style=flat-square&logo=salesforce&logoColor=white)](sfdx-project.json)
[![Apex](https://img.shields.io/badge/Backend-Apex_%26_Triggers-1798C1?style=flat-square)](force-app/main/default/classes)
[![LWC](https://img.shields.io/badge/UI-Lightning_Web_Components-032D60?style=flat-square)](force-app/main/default/lwc/modGuardConsole)
[![License: MIT](https://img.shields.io/badge/License-MIT-10b981?style=flat-square)](LICENSE)

A complete Salesforce Developer (SFDX) application for managing community content moderation queues, automated risk scoring, SLA tracking, enforcement audit logs, member trust scores, and user appeals.

```mermaid
flowchart LR
  Flagged["Flagged_Content__c Insert/Update"] --> Trigger["ModGuardContentTrigger"]
  Trigger --> Risk["ModGuardRiskEngine (Risk Score, Severity, SLA)"]
  LWC["modGuardConsole LWC"] --> Service["ModGuardModerationService (with sharing / USER_MODE)"]
  Service --> Audit["Moderation_Action__c Immutable Audit Log"]
  Service --> Appeals["Moderation_Appeal__c Resolution & Trust Restore"]
```

---

## Architecture Overview

### 1. Data Model (`force-app/main/default/objects/`)
- **`Community_Member__c`**: Stores member handle (`Name`), `Email__c`, `Trust_Score__c` (0–100), `Strike_Count__c`, `Account_Status__c` (`Active`, `Warned`, `Suspended`, `Banned`), `Last_Violation_Date__c`, and `Suspension_Until__c`.
- **`Flagged_Content__c`** (`MOD-{0000}`): Moderation queue record with `Content_Type__c`, `Content_Snippet__c`, `Source_Channel__c`, `Report_Reason__c`, `Severity__c`, `Risk_Score__c`, `Status__c`, `AI_Confidence__c`, `Reported_Count__c`, `SLA_Due_Date__c`, `Resolved_Date__c`, and validation rule `Risk_Score_Range`.
- **`Moderation_Action__c`** (`ACT-{0000}`): Master-Detail child of `Flagged_Content__c` serving as an immutable audit trail (`Action_Type__c`, `Policy_Violation__c`, `Moderator_Notes__c`, `Strike_Delta__c`, `Trust_Score_Delta__c`, `Action_Timestamp__c`) with validation rule `Notes_Required_For_Severe_Action`.
- **`Moderation_Appeal__c`** (`APL-{0000}`): Appeal submissions (`Appeal_Reason__c`, `Appeal_Status__c`, `Reviewer_Decision_Notes__c`, `Reviewed_By__c`) linked to `Flagged_Content__c` and `Community_Member__c`.

### 2. Apex Business Logic (`force-app/main/default/classes/` & `triggers/`)
- **`ModGuardRiskEngine`**: Calculates risk scores (0–100) from report reason, AI confidence, reporter count, and member strike/trust history; derives severity (`Low`, `Medium`, `High`, `Critical`); and sets SLA due timestamps (+1h / +4h / +24h / +72h).
- **`ModGuardContentTrigger` / `ModGuardContentTriggerHandler`**: Bulkified trigger that enriches `Risk_Score__c`, `Severity__c`, `SLA_Due_Date__c`, stamps `Resolved_Date__c`, and creates high-priority Tier-2 `Task` records on escalation.
- **`ModGuardModerationService`**: `@AuraEnabled` controller (`with sharing`, `WITH USER_MODE`, `as user` DML) powering queue filtering, KPI metrics, member history lookup, atomic moderation enforcement, and appeal resolution/restoration.
- **`ModGuardSampleDataSeeder`**: Seeds realistic sample members, flagged content, actions, and appeals for immediate testing.
- **Apex Tests**: `ModGuardRiskEngineTest` and `ModGuardModerationServiceTest`.

### 3. Lightning UI & Security
- **`modGuardConsole` LWC**: Interactive split-pane Trust & Safety Console with live KPI cards, queue filtering, member enforcement history, one-click enforcement actions, and an Appeals Desk tab.
- **`ModGuard_Trust_Safety` Lightning App & `ModGuard_Console` Tab**: Ready-to-use Lightning navigation.
- **`ModGuard_Moderator` Permission Set**: Grants object, field, tab, app, and Apex class permissions.

---

## Deploying to Your Salesforce Developer Edition Org

### Prerequisites
1. Sign up for a free [Salesforce Developer Edition](https://developer.salesforce.com/signup) org (or use a Trailhead Playground).
2. Install **Salesforce CLI (`sf`)** from <https://developer.salesforce.com/tools/salesforcecli>.

### Deployment Steps (PowerShell)
From the project root (`modguard-salesforce`):

```powershell
# 1. Authenticate to your Salesforce Developer Org
sf org login web --alias modguard-dev

# 2. Deploy all metadata to the org
sf project deploy start --source-dir force-app --target-org modguard-dev

# 3. Assign the ModGuard Moderator permission set to your user
sf org assign permset --name ModGuard_Moderator --target-org modguard-dev

# 4. Run Apex unit tests
sf apex run test --class-names ModGuardRiskEngineTest,ModGuardModerationServiceTest --result-format human --wait 10 --target-org modguard-dev

# 5. Seed sample moderation data (optional, recommended for demo)
sf apex run --target-org modguard-dev
# Then enter: ModGuardSampleDataSeeder.seedSampleData();

# 6. Open your org and select "ModGuard Trust & Safety" from the App Launcher
sf org open --target-org modguard-dev
```
