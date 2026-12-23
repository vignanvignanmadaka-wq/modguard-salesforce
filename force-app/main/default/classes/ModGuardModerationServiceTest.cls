@IsTest
private class ModGuardModerationServiceTest {
    @TestSetup
    static void setupData() {
        ModGuardSampleDataSeeder.seedSampleData();
    }

    @IsTest
    static void testDashboardMetricsAndQueueFilters() {
        ModGuardModerationService.DashboardMetricsWrapper metrics =
            ModGuardModerationService.getDashboardMetrics();
        System.assert(metrics.openQueueCount >= 4, 'Expected seeded open items');
        System.assertEquals(1, metrics.openAppealsCount, 'Expected one seeded open appeal');

        List<Flagged_Content__c> openItems =
            ModGuardModerationService.getModerationQueue('OPEN', 'ALL', '');
        System.assert(!openItems.isEmpty(), 'Open queue should return items');

        List<Flagged_Content__c> searched =
            ModGuardModerationService.getModerationQueue('ALL', 'ALL', 'crypto_flash99');
        System.assertEquals(1, searched.size(), 'Search should match member handle');
    }

    @IsTest
    static void testSubmitModerationDecisionAndMemberHistory() {
        Flagged_Content__c target = [
            SELECT Id, Community_Member__c
            FROM Flagged_Content__c
            WHERE Status__c = 'New'
            LIMIT 1
        ];

        ModGuardModerationService.DecisionResultWrapper res =
            ModGuardModerationService.submitModerationDecision(
                target.Id,
                'Suspend Member (7d)',
                'Community Guidelines - Fraud/Scam',
                'Confirmed phishing link.'
            );

        System.assertEquals('Removed', res.updatedStatus);
        System.assertEquals('Suspended', res.updatedMemberStatus);

        ModGuardModerationService.MemberHistoryWrapper history =
            ModGuardModerationService.getMemberHistory(target.Community_Member__c);
        System.assertEquals('Suspended', history.accountStatus);
        System.assert(!history.recentActions.isEmpty(), 'Audit action should be recorded');
    }

    @IsTest
    static void testResolveAppealOverturnedRestoresMember() {
        Moderation_Appeal__c appeal = [
            SELECT Id, Flagged_Content__c, Community_Member__c
            FROM Moderation_Appeal__c
            WHERE Appeal_Status__c = 'Submitted'
            LIMIT 1
        ];

        Test.startTest();
        Moderation_Appeal__c updated = ModGuardModerationService.resolveAppeal(
            appeal.Id,
            'Overturned',
            'Confirmed false positive from automated image classifier.'
        );
        Test.stopTest();

        System.assertEquals('Overturned', updated.Appeal_Status__c);
        Flagged_Content__c restoredContent = [
            SELECT Status__c FROM Flagged_Content__c WHERE Id = :appeal.Flagged_Content__c
        ];
        System.assertEquals('Approved (Safe)', restoredContent.Status__c);

        Community_Member__c restoredMember = [
            SELECT Account_Status__c FROM Community_Member__c WHERE Id = :appeal.Community_Member__c
        ];
        System.assertEquals('Active', restoredMember.Account_Status__c);
    }

    @IsTest
    static void testValidationGuardForBanWithoutNotes() {
        Flagged_Content__c target = [
            SELECT Id FROM Flagged_Content__c WHERE Status__c = 'New' LIMIT 1
        ];

        Boolean threw = false;
        try {
            ModGuardModerationService.submitModerationDecision(
                target.Id,
                'Permanent Ban',
                'Community Guidelines - Hate Speech',
                ''
            );
        } catch (AuraHandledException ex) {
            threw = true;
        }
        System.assert(threw, 'Permanent Ban without notes should throw AuraHandledException');
    }
}
