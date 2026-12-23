/**
 * Service controller powering the ModGuard Trust & Safety Console LWC.
 * Handles prioritized queue queries, aggregate KPIs, atomic moderation
 * decisions with member trust updates, and appeal resolutions.
 */
public with sharing class ModGuardModerationService {
    private static final Set<String> OPEN_STATUSES = new Set<String>{
        'New',
        'In Review',
        'Escalated',
        'Appealed'
    };

    private static final Map<String, ActionPolicy> ACTION_POLICIES = new Map<String, ActionPolicy>{
        'Dismiss / Approve' => new ActionPolicy('Approved (Safe)', 0, 2, null, 0),
        'Issue Warning' => new ActionPolicy('Removed', 1, -10, 'Warned', 0),
        'Remove Content' => new ActionPolicy('Removed', 1, -15, 'Warned', 0),
        'Suspend Member (7d)' => new ActionPolicy('Removed', 2, -30, 'Suspended', 7),
        'Permanent Ban' => new ActionPolicy('Removed', 3, -100, 'Banned', 0),
        'Escalate to Tier-2' => new ActionPolicy('Escalated', 0, 0, null, 0)
    };

    private class ActionPolicy {
        public String contentStatus;
        public Integer strikeDelta;
        public Decimal trustDelta;
        public String memberStatus;
        public Integer suspensionDays;

        public ActionPolicy(
            String contentStatus,
            Integer strikeDelta,
            Decimal trustDelta,
            String memberStatus,
            Integer suspensionDays
        ) {
            this.contentStatus = contentStatus;
            this.strikeDelta = strikeDelta;
            this.trustDelta = trustDelta;
            this.memberStatus = memberStatus;
            this.suspensionDays = suspensionDays;
        }
    }

    public class DashboardMetricsWrapper {
        @AuraEnabled public Integer openQueueCount;
        @AuraEnabled public Integer criticalHighCount;
        @AuraEnabled public Integer slaBreachedCount;
        @AuraEnabled public Integer openAppealsCount;
        @AuraEnabled public Integer resolvedTodayCount;
        @AuraEnabled public Decimal averageOpenRiskScore;
    }

    public class MemberHistoryWrapper {
        @AuraEnabled public Id memberId;
        @AuraEnabled public String memberHandle;
        @AuraEnabled public Decimal trustScore;
        @AuraEnabled public Decimal strikeCount;
        @AuraEnabled public String accountStatus;
        @AuraEnabled public List<Flagged_Content__c> recentFlags;
        @AuraEnabled public List<Moderation_Action__c> recentActions;
    }

    public class DecisionResultWrapper {
        @AuraEnabled public Id flaggedContentId;
        @AuraEnabled public String updatedStatus;
        @AuraEnabled public Id actionRecordId;
        @AuraEnabled public String updatedMemberStatus;
        @AuraEnabled public Decimal updatedTrustScore;
    }

    @AuraEnabled
    public static DashboardMetricsWrapper getDashboardMetrics() {
        DashboardMetricsWrapper metrics = new DashboardMetricsWrapper();
        Datetime nowTs = Datetime.now();
        Date todayDate = Date.today();
        Datetime startOfDay = Datetime.newInstance(todayDate, Time.newInstance(0, 0, 0, 0));

        metrics.openQueueCount = [
            SELECT COUNT()
            FROM Flagged_Content__c
            WHERE Status__c IN :OPEN_STATUSES
            WITH USER_MODE
        ];
        metrics.criticalHighCount = [
            SELECT COUNT()
            FROM Flagged_Content__c
            WHERE Status__c IN :OPEN_STATUSES AND Severity__c IN ('Critical', 'High')
            WITH USER_MODE
        ];
        metrics.slaBreachedCount = [
            SELECT COUNT()
            FROM Flagged_Content__c
            WHERE Status__c IN :OPEN_STATUSES AND SLA_Due_Date__c < :nowTs
            WITH USER_MODE
        ];
        metrics.openAppealsCount = [
            SELECT COUNT()
            FROM Moderation_Appeal__c
            WHERE Appeal_Status__c IN ('Submitted', 'Under Review')
            WITH USER_MODE
        ];
        metrics.resolvedTodayCount = [
            SELECT COUNT()
            FROM Flagged_Content__c
            WHERE Resolved_Date__c >= :startOfDay
            WITH USER_MODE
        ];

        AggregateResult[] agg = [
            SELECT AVG(Risk_Score__c) avgRisk
            FROM Flagged_Content__c
            WHERE Status__c IN :OPEN_STATUSES
            WITH USER_MODE
        ];
        Decimal avgRisk = (Decimal) agg[0].get('avgRisk');
        metrics.averageOpenRiskScore = avgRisk != null ? avgRisk.setScale(1, RoundingMode.HALF_UP) : 0;

        return metrics;
    }

    @AuraEnabled
    public static List<Flagged_Content__c> getModerationQueue(
        String statusFilter,
        String severityFilter,
        String searchTerm
    ) {
        List<String> conditions = new List<String>();

        if (String.isBlank(statusFilter) || statusFilter == 'OPEN') {
            conditions.add('Status__c IN :OPEN_STATUSES');
        } else if (statusFilter != 'ALL') {
            conditions.add('Status__c = :statusFilter');
        }

        if (String.isNotBlank(severityFilter) && severityFilter != 'ALL') {
            conditions.add('Severity__c = :severityFilter');
        }

        String likePattern;
        if (String.isNotBlank(searchTerm)) {
            likePattern = '%' + String.escapeSingleQuotes(searchTerm.trim()) + '%';
            conditions.add('(Name LIKE :likePattern OR Community_Member__r.Name LIKE :likePattern)');
        }

        String soql = 'SELECT Id, Name, Content_Type__c, Content_Snippet__c, Source_Channel__c, '
            + 'Report_Reason__c, Severity__c, Risk_Score__c, Status__c, AI_Confidence__c, '
            + 'Reported_Count__c, SLA_Due_Date__c, Resolved_Date__c, CreatedDate, '
            + 'Moderator__c, Moderator__r.Name, '
            + 'Community_Member__c, Community_Member__r.Name, Community_Member__r.Email__c, '
            + 'Community_Member__r.Trust_Score__c, Community_Member__r.Strike_Count__c, '
            + 'Community_Member__r.Account_Status__c '
            + 'FROM Flagged_Content__c';

        if (!conditions.isEmpty()) {
            soql += ' WHERE ' + String.join(conditions, ' AND ');
        }
        soql += ' WITH USER_MODE ORDER BY Risk_Score__c DESC, SLA_Due_Date__c ASC LIMIT 100';

        return Database.query(soql);
    }

    @AuraEnabled
    public static MemberHistoryWrapper getMemberHistory(Id memberId) {
        if (memberId == null) {
            throw new AuraHandledException('Member ID is required.');
        }

        List<Community_Member__c> members = [
            SELECT Id, Name, Trust_Score__c, Strike_Count__c, Account_Status__c
            FROM Community_Member__c
            WHERE Id = :memberId
            WITH USER_MODE
            LIMIT 1
        ];
        if (members.isEmpty()) {
            throw new AuraHandledException('Community Member not found.');
        }

        Community_Member__c member = members[0];
        MemberHistoryWrapper history = new MemberHistoryWrapper();
        history.memberId = member.Id;
        history.memberHandle = member.Name;
        history.trustScore = member.Trust_Score__c;
        history.strikeCount = member.Strike_Count__c;
        history.accountStatus = member.Account_Status__c;

        history.recentFlags = [
            SELECT Id, Name, Report_Reason__c, Severity__c, Status__c, Risk_Score__c, CreatedDate
            FROM Flagged_Content__c
            WHERE Community_Member__c = :memberId
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 5
        ];

        history.recentActions = [
            SELECT Id, Name, Action_Type__c, Policy_Violation__c, Moderator_Notes__c, Action_Timestamp__c
            FROM Moderation_Action__c
            WHERE Flagged_Content__r.Community_Member__c = :memberId
            WITH USER_MODE
            ORDER BY Action_Timestamp__c DESC
            LIMIT 5
        ];

        return history;
    }

    @AuraEnabled
    public static DecisionResultWrapper submitModerationDecision(
        Id flaggedContentId,
        String actionType,
        String policyViolation,
        String moderatorNotes
    ) {
        if (flaggedContentId == null || String.isBlank(actionType)) {
            throw new AuraHandledException('Flagged Content ID and Action Type are required.');
        }
        if (!ACTION_POLICIES.containsKey(actionType)) {
            throw new AuraHandledException('Unsupported moderation action: ' + actionType);
        }
        if ((actionType == 'Permanent Ban' || actionType == 'Escalate to Tier-2') && String.isBlank(moderatorNotes)) {
            throw new AuraHandledException('Moderator Notes are required for Permanent Ban or Escalation.');
        }

        ActionPolicy policy = ACTION_POLICIES.get(actionType);
        Datetime nowTs = Datetime.now();

        Flagged_Content__c content = [
            SELECT Id, Status__c, Community_Member__c, Moderator__c, Resolved_Date__c
            FROM Flagged_Content__c
            WHERE Id = :flaggedContentId
            WITH USER_MODE
            LIMIT 1
        ];

        content.Status__c = policy.contentStatus;
        content.Moderator__c = UserInfo.getUserId();
        if (policy.contentStatus == 'Approved (Safe)' || policy.contentStatus == 'Removed') {
            content.Resolved_Date__c = nowTs;
        }

        Moderation_Action__c auditAction = new Moderation_Action__c(
            Flagged_Content__c = content.Id,
            Action_Type__c = actionType,
            Policy_Violation__c = String.isNotBlank(policyViolation) ? policyViolation : 'No Violation',
            Moderator_Notes__c = moderatorNotes,
            Strike_Delta__c = policy.strikeDelta,
            Trust_Score_Delta__c = policy.trustDelta,
            Action_Timestamp__c = nowTs
        );

        DecisionResultWrapper result = new DecisionResultWrapper();
        result.flaggedContentId = content.Id;
        result.updatedStatus = content.Status__c;

        Savepoint sp = Database.setSavepoint();
        try {
            update as user content;
            insert as user auditAction;
            result.actionRecordId = auditAction.Id;

            if (content.Community_Member__c != null) {
                Community_Member__c member = applyMemberPenalty(
                    content.Community_Member__c,
                    policy,
                    nowTs
                );
                result.updatedMemberStatus = member.Account_Status__c;
                result.updatedTrustScore = member.Trust_Score__c;
            }
        } catch (Exception ex) {
            Database.rollback(sp);
            throw new AuraHandledException(ex.getMessage());
        }

        return result;
    }

    @AuraEnabled
    public static List<Moderation_Appeal__c> getAppealsQueue() {
        return [
            SELECT Id, Name, Appeal_Reason__c, Appeal_Status__c, Reviewer_Decision_Notes__c,
                CreatedDate, Reviewed_By__r.Name,
                Flagged_Content__c, Flagged_Content__r.Name, Flagged_Content__r.Content_Snippet__c,
                Flagged_Content__r.Report_Reason__c, Flagged_Content__r.Status__c,
                Community_Member__c, Community_Member__r.Name, Community_Member__r.Trust_Score__c,
                Community_Member__r.Strike_Count__c, Community_Member__r.Account_Status__c
            FROM Moderation_Appeal__c
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 50
        ];
    }

    @AuraEnabled
    public static Moderation_Appeal__c resolveAppeal(
        Id appealId,
        String decision,
        String reviewerNotes
    ) {
        if (appealId == null || (decision != 'Upheld' && decision != 'Overturned')) {
            throw new AuraHandledException('Valid Appeal ID and decision (Upheld or Overturned) are required.');
        }

        Moderation_Appeal__c appeal = [
            SELECT Id, Appeal_Status__c, Flagged_Content__c, Community_Member__c,
                Reviewer_Decision_Notes__c, Reviewed_By__c
            FROM Moderation_Appeal__c
            WHERE Id = :appealId
            WITH USER_MODE
            LIMIT 1
        ];

        appeal.Appeal_Status__c = decision;
        appeal.Reviewer_Decision_Notes__c = reviewerNotes;
        appeal.Reviewed_By__c = UserInfo.getUserId();

        Savepoint sp = Database.setSavepoint();
        try {
            update as user appeal;

            if (decision == 'Overturned') {
                restoreAfterAppeal(appeal, reviewerNotes);
            }
        } catch (Exception ex) {
            Database.rollback(sp);
            throw new AuraHandledException(ex.getMessage());
        }

        return appeal;
    }

    private static Community_Member__c applyMemberPenalty(
        Id memberId,
        ActionPolicy policy,
        Datetime nowTs
    ) {
        Community_Member__c member = [
            SELECT Id, Trust_Score__c, Strike_Count__c, Account_Status__c,
                Last_Violation_Date__c, Suspension_Until__c
            FROM Community_Member__c
            WHERE Id = :memberId
            WITH USER_MODE
            LIMIT 1
        ];

        Decimal currentTrust = member.Trust_Score__c != null ? member.Trust_Score__c : 100;
        Decimal currentStrikes = member.Strike_Count__c != null ? member.Strike_Count__c : 0;

        Decimal nextTrust = Math.max(0, Math.min(100, currentTrust + policy.trustDelta));
        member.Trust_Score__c = nextTrust.setScale(2, RoundingMode.HALF_UP);
        member.Strike_Count__c = Math.max(0, currentStrikes + policy.strikeDelta);

        if (policy.strikeDelta > 0) {
            member.Last_Violation_Date__c = nowTs;
        }
        if (policy.memberStatus != null && member.Account_Status__c != 'Banned') {
            member.Account_Status__c = policy.memberStatus;
        }
        if (policy.suspensionDays > 0) {
            member.Suspension_Until__c = nowTs.addDays(policy.suspensionDays);
        }

        update as user member;
        return member;
    }

    private static void restoreAfterAppeal(Moderation_Appeal__c appeal, String reviewerNotes) {
        Datetime nowTs = Datetime.now();
        if (appeal.Flagged_Content__c != null) {
            Flagged_Content__c content = new Flagged_Content__c(
                Id = appeal.Flagged_Content__c,
                Status__c = 'Approved (Safe)',
                Resolved_Date__c = nowTs
            );
            update as user content;

            insert as user new Moderation_Action__c(
                Flagged_Content__c = appeal.Flagged_Content__c,
                Action_Type__c = 'Overturn Appeal',
                Policy_Violation__c = 'No Violation',
                Moderator_Notes__c = reviewerNotes,
                Strike_Delta__c = -1,
                Trust_Score_Delta__c = 15,
                Action_Timestamp__c = nowTs
            );
        }

        if (appeal.Community_Member__c != null) {
            Community_Member__c member = [
                SELECT Id, Trust_Score__c, Strike_Count__c, Account_Status__c, Suspension_Until__c
                FROM Community_Member__c
                WHERE Id = :appeal.Community_Member__c
                WITH USER_MODE
                LIMIT 1
            ];
            Decimal currentTrust = member.Trust_Score__c != null ? member.Trust_Score__c : 0;
            Decimal currentStrikes = member.Strike_Count__c != null ? member.Strike_Count__c : 0;
            member.Trust_Score__c = Math.min(100, currentTrust + 15);
            member.Strike_Count__c = Math.max(0, currentStrikes - 1);
            member.Account_Status__c = 'Active';
            member.Suspension_Until__c = null;
            update as user member;
        }
    }
}
