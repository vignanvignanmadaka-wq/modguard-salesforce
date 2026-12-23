@IsTest
private class ModGuardRiskEngineTest {
    @IsTest
    static void testHighRiskCalculationAndCriticalSeverity() {
        Community_Member__c repeatOffender = new Community_Member__c(
            Name = '@repeat_offender',
            Trust_Score__c = 30,
            Strike_Count__c = 3,
            Account_Status__c = 'Warned'
        );

        Flagged_Content__c item = new Flagged_Content__c(
            Report_Reason__c = 'Hate Speech',
            AI_Confidence__c = 95,
            Reported_Count__c = 6
        );

        Decimal score = ModGuardRiskEngine.calculateRiskScore(item, repeatOffender);
        System.assertEquals(100, score, 'Score should clamp at 100 for critical repeat offenders');
        System.assertEquals('Critical', ModGuardRiskEngine.deriveSeverity(item.Report_Reason__c, score));
    }

    @IsTest
    static void testLowRiskAndSlaDueDates() {
        Community_Member__c cleanMember = new Community_Member__c(
            Name = '@clean_user',
            Trust_Score__c = 98,
            Strike_Count__c = 0,
            Account_Status__c = 'Active'
        );

        Flagged_Content__c item = new Flagged_Content__c(
            Report_Reason__c = 'Spam',
            AI_Confidence__c = 20,
            Reported_Count__c = 1
        );

        Decimal score = ModGuardRiskEngine.calculateRiskScore(item, cleanMember);
        System.assertEquals(24.00, score, 'Expected base spam + 20*0.30 = 24.00');
        System.assertEquals('Low', ModGuardRiskEngine.deriveSeverity(item.Report_Reason__c, score));

        Datetime baseline = Datetime.newInstanceGmt(2026, 6, 1, 12, 0, 0);
        System.assertEquals(baseline.addHours(1), ModGuardRiskEngine.calculateSlaDueDate('Critical', baseline));
        System.assertEquals(baseline.addHours(4), ModGuardRiskEngine.calculateSlaDueDate('High', baseline));
        System.assertEquals(baseline.addHours(24), ModGuardRiskEngine.calculateSlaDueDate('Medium', baseline));
        System.assertEquals(baseline.addHours(72), ModGuardRiskEngine.calculateSlaDueDate('Low', baseline));
    }

    @IsTest
    static void testTriggerEscalationCreatesTask() {
        Community_Member__c member = new Community_Member__c(
            Name = '@trigger_user',
            Trust_Score__c = 80,
            Strike_Count__c = 0,
            Account_Status__c = 'Active'
        );
        insert member;

        Flagged_Content__c flag = new Flagged_Content__c(
            Community_Member__c = member.Id,
            Report_Reason__c = 'Harassment',
            AI_Confidence__c = 85,
            Reported_Count__c = 3,
            Status__c = 'New',
            Content_Snippet__c = 'Abusive comment sample'
        );
        insert flag;

        Flagged_Content__c inserted = [
            SELECT Risk_Score__c, Severity__c, SLA_Due_Date__c
            FROM Flagged_Content__c
            WHERE Id = :flag.Id
        ];
        System.assert(inserted.Risk_Score__c > 50, 'Trigger should compute risk score');
        System.assertNotEquals(null, inserted.SLA_Due_Date__c, 'Trigger should compute SLA due date');

        flag.Status__c = 'Escalated';
        update flag;

        List<Task> tasks = [SELECT Id, Subject, Priority FROM Task WHERE WhatId = :flag.Id];
        System.assertEquals(1, tasks.size(), 'Escalation should create a Tier-2 review Task');
        System.assertEquals('High', tasks[0].Priority);
    }
}
