/**
 * Bulkified trigger handler for Flagged_Content__c that enriches risk scores,
 * assigns SLA deadlines, stamps resolution timestamps, and creates escalation tasks.
 */
public with sharing class ModGuardContentTriggerHandler {
    private static final Set<String> TERMINAL_STATUSES = new Set<String>{
        'Approved (Safe)',
        'Removed'
    };

    public static void handleBeforeInsert(List<Flagged_Content__c> newItems) {
        Map<Id, Community_Member__c> membersById = loadMembers(newItems);
        Datetime nowTs = Datetime.now();

        for (Flagged_Content__c item : newItems) {
            Community_Member__c member = membersById.get(item.Community_Member__c);
            enrichScoringAndSla(item, member, nowTs);
        }
    }

    public static void handleBeforeUpdate(
        List<Flagged_Content__c> newItems,
        Map<Id, Flagged_Content__c> oldMap
    ) {
        Map<Id, Community_Member__c> membersById = loadMembers(newItems);
        Datetime nowTs = Datetime.now();

        for (Flagged_Content__c item : newItems) {
            Flagged_Content__c oldItem = oldMap.get(item.Id);
            if (hasRiskInputsChanged(item, oldItem)) {
                Community_Member__c member = membersById.get(item.Community_Member__c);
                enrichScoringAndSla(item, member, item.CreatedDate != null ? item.CreatedDate : nowTs);
            }

            if (item.Status__c != oldItem.Status__c && TERMINAL_STATUSES.contains(item.Status__c)) {
                if (item.Resolved_Date__c == null) {
                    item.Resolved_Date__c = nowTs;
                }
            }
        }
    }

    public static void handleAfterUpdate(
        List<Flagged_Content__c> newItems,
        Map<Id, Flagged_Content__c> oldMap
    ) {
        List<Task> escalationTasks = new List<Task>();

        for (Flagged_Content__c item : newItems) {
            Flagged_Content__c oldItem = oldMap.get(item.Id);
            if (item.Status__c == 'Escalated' && oldItem.Status__c != 'Escalated') {
                escalationTasks.add(new Task(
                    Subject = 'Tier-2 Trust & Safety Escalation: ' + item.Name,
                    WhatId = item.Id,
                    OwnerId = item.Moderator__c != null ? item.Moderator__c : item.OwnerId,
                    Priority = 'High',
                    Status = 'Not Started',
                    ActivityDate = Date.today(),
                    Description = 'Flagged content escalated for Tier-2 review. Reason: '
                        + item.Report_Reason__c + ' | Risk Score: ' + String.valueOf(item.Risk_Score__c)
                ));
            }
        }

        if (!escalationTasks.isEmpty()) {
            insert escalationTasks;
        }
    }

    private static void enrichScoringAndSla(
        Flagged_Content__c item,
        Community_Member__c member,
        Datetime baseline
    ) {
        item.Risk_Score__c = ModGuardRiskEngine.calculateRiskScore(item, member);
        if (String.isBlank(item.Severity__c)) {
            item.Severity__c = ModGuardRiskEngine.deriveSeverity(item.Report_Reason__c, item.Risk_Score__c);
        } else if (item.Risk_Score__c >= 80 && item.Severity__c != 'Critical') {
            item.Severity__c = 'Critical';
        }
        if (item.SLA_Due_Date__c == null) {
            item.SLA_Due_Date__c = ModGuardRiskEngine.calculateSlaDueDate(item.Severity__c, baseline);
        }
    }

    private static Boolean hasRiskInputsChanged(Flagged_Content__c item, Flagged_Content__c oldItem) {
        return item.Report_Reason__c != oldItem.Report_Reason__c
            || item.AI_Confidence__c != oldItem.AI_Confidence__c
            || item.Reported_Count__c != oldItem.Reported_Count__c
            || item.Community_Member__c != oldItem.Community_Member__c;
    }

    private static Map<Id, Community_Member__c> loadMembers(List<Flagged_Content__c> items) {
        Set<Id> memberIds = new Set<Id>();
        for (Flagged_Content__c item : items) {
            if (item.Community_Member__c != null) {
                memberIds.add(item.Community_Member__c);
            }
        }
        if (memberIds.isEmpty()) {
            return new Map<Id, Community_Member__c>();
        }
        return new Map<Id, Community_Member__c>([
            SELECT Id, Trust_Score__c, Strike_Count__c, Account_Status__c
            FROM Community_Member__c
            WHERE Id IN :memberIds
        ]);
    }
}
