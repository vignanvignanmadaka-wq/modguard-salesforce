/**
 * Seeds realistic sample Community Members, Flagged Content items, Moderation Actions,
 * and Appeals for demos and evaluation in a Developer Edition org.
 * Run via Anonymous Apex: ModGuardSampleDataSeeder.seedSampleData();
 */
public with sharing class ModGuardSampleDataSeeder {
    public static void seedSampleData() {
        List<Community_Member__c> existing = [
            SELECT Id FROM Community_Member__c WHERE Name = '@alex_mercer' LIMIT 1
        ];
        if (!existing.isEmpty()) {
            return;
        }

        List<Community_Member__c> members = new List<Community_Member__c>{
            new Community_Member__c(
                Name = '@alex_mercer',
                Email__c = 'alex.mercer@example.com',
                Trust_Score__c = 92,
                Strike_Count__c = 0,
                Account_Status__c = 'Active'
            ),
            new Community_Member__c(
                Name = '@crypto_flash99',
                Email__c = 'flash99@example.com',
                Trust_Score__c = 38,
                Strike_Count__c = 2,
                Account_Status__c = 'Warned',
                Last_Violation_Date__c = Datetime.now().addDays(-3)
            ),
            new Community_Member__c(
                Name = '@nova_creator',
                Email__c = 'nova.creator@example.com',
                Trust_Score__c = 76,
                Strike_Count__c = 1,
                Account_Status__c = 'Active',
                Last_Violation_Date__c = Datetime.now().addDays(-12)
            ),
            new Community_Member__c(
                Name = '@shadow_bot_04',
                Email__c = 'shadow04@example.com',
                Trust_Score__c = 18,
                Strike_Count__c = 3,
                Account_Status__c = 'Suspended',
                Last_Violation_Date__c = Datetime.now().addDays(-1),
                Suspension_Until__c = Datetime.now().addDays(6)
            ),
            new Community_Member__c(
                Name = '@priya_dev',
                Email__c = 'priya.dev@example.com',
                Trust_Score__c = 98,
                Strike_Count__c = 0,
                Account_Status__c = 'Active'
            )
        };
        insert members;

        List<Flagged_Content__c> flags = new List<Flagged_Content__c>{
            new Flagged_Content__c(
                Community_Member__c = members[1].Id,
                Content_Type__c = 'Post',
                Source_Channel__c = 'Marketplace',
                Report_Reason__c = 'Scam / Phishing',
                AI_Confidence__c = 94,
                Reported_Count__c = 7,
                Status__c = 'New',
                Content_Snippet__c = 'URGENT: Claim your verified seller refund by logging in at http://bit.ly/verify-wallet-now within 30 mins!'
            ),
            new Flagged_Content__c(
                Community_Member__c = members[3].Id,
                Content_Type__c = 'Comment',
                Source_Channel__c = 'Public Forum',
                Report_Reason__c = 'Hate Speech',
                AI_Confidence__c = 91,
                Reported_Count__c = 5,
                Status__c = 'Escalated',
                Content_Snippet__c = 'Targeted slurs and abusive remarks directed at community newcomers in the onboarding thread.'
            ),
            new Flagged_Content__c(
                Community_Member__c = members[2].Id,
                Content_Type__c = 'Comment',
                Source_Channel__c = 'Group Chat',
                Report_Reason__c = 'Harassment',
                AI_Confidence__c = 78,
                Reported_Count__c = 3,
                Status__c = 'In Review',
                Content_Snippet__c = 'Repeatedly tagging user @alex_mercer across unrelated threads demanding personal contact info.'
            ),
            new Flagged_Content__c(
                Community_Member__c = members[0].Id,
                Content_Type__c = 'Post',
                Source_Channel__c = 'Support Community',
                Report_Reason__c = 'Spam',
                AI_Confidence__c = 42,
                Reported_Count__c = 1,
                Status__c = 'New',
                Content_Snippet__c = 'Check out my open-source CLI benchmark script on GitHub - solves the slow build issue!'
            ),
            new Flagged_Content__c(
                Community_Member__c = members[4].Id,
                Content_Type__c = 'Post',
                Source_Channel__c = 'Public Forum',
                Report_Reason__c = 'Misinformation',
                AI_Confidence__c = 65,
                Reported_Count__c = 2,
                Status__c = 'Removed',
                Resolved_Date__c = Datetime.now().addHours(-4),
                Content_Snippet__c = 'False claim stating account verification fees are mandatory starting tomorrow.'
            ),
            new Flagged_Content__c(
                Community_Member__c = members[2].Id,
                Content_Type__c = 'Media',
                Source_Channel__c = 'Marketplace',
                Report_Reason__c = 'NSFW',
                AI_Confidence__c = 84,
                Reported_Count__c = 4,
                Status__c = 'Appealed',
                Content_Snippet__c = 'Product listing image flagged by automated vision filter for policy review.'
            )
        };
        insert flags;

        List<Moderation_Action__c> actions = new List<Moderation_Action__c>{
            new Moderation_Action__c(
                Flagged_Content__c = flags[4].Id,
                Action_Type__c = 'Remove Content',
                Policy_Violation__c = 'Community Guidelines - Spam',
                Moderator_Notes__c = 'Removed misleading announcement post; author notified.',
                Strike_Delta__c = 1,
                Trust_Score_Delta__c = -15,
                Action_Timestamp__c = Datetime.now().addHours(-4)
            )
        };
        insert actions;

        List<Moderation_Appeal__c> appeals = new List<Moderation_Appeal__c>{
            new Moderation_Appeal__c(
                Flagged_Content__c = flags[5].Id,
                Community_Member__c = members[2].Id,
                Appeal_Status__c = 'Submitted',
                Appeal_Reason__c = 'This is a standard anatomical fitness poster for our sports gear listing—false positive from the image filter.'
            )
        };
        insert appeals;
    }
}
