/**
 * Computes normalized risk scores (0-100), severity tiers, and SLA deadlines
 * for flagged community content based on report context, AI confidence, and
 * member violation history.
 */
public with sharing class ModGuardRiskEngine {
    private static final Map<String, Decimal> REASON_WEIGHTS = new Map<String, Decimal>{
        'Hate Speech' => 45,
        'Scam / Phishing' => 42,
        'Harassment' => 36,
        'NSFW' => 30,
        'Misinformation' => 24,
        'Spam' => 18,
        'Other' => 15
    };

    private static final Map<String, Integer> SLA_HOURS_BY_SEVERITY = new Map<String, Integer>{
        'Critical' => 1,
        'High' => 4,
        'Medium' => 24,
        'Low' => 72
    };

    /**
     * Calculates a 0-100 risk score using report reason, AI confidence,
     * unique reporter volume, and the author's prior strike/trust profile.
     */
    public static Decimal calculateRiskScore(Flagged_Content__c item, Community_Member__c member) {
        if (item == null) {
            return 0;
        }

        Decimal score = REASON_WEIGHTS.containsKey(item.Report_Reason__c)
            ? REASON_WEIGHTS.get(item.Report_Reason__c)
            : 15;

        Decimal aiConfidence = item.AI_Confidence__c != null ? item.AI_Confidence__c : 0;
        score += (aiConfidence * 0.30);

        Decimal reports = item.Reported_Count__c != null && item.Reported_Count__c > 0
            ? item.Reported_Count__c
            : 1;
        score += Math.min(20, (reports - 1) * 4);

        if (member != null) {
            Decimal strikes = member.Strike_Count__c != null ? member.Strike_Count__c : 0;
            score += Math.min(15, strikes * 5);

            if (member.Trust_Score__c != null && member.Trust_Score__c < 50) {
                score += 8;
            }
        }

        return clampScore(score);
    }

    /**
     * Maps a calculated risk score and report reason to a severity tier.
     */
    public static String deriveSeverity(String reportReason, Decimal riskScore) {
        Decimal normalized = riskScore != null ? riskScore : 0;
        if (normalized >= 80 || reportReason == 'Hate Speech' && normalized >= 65) {
            return 'Critical';
        }
        if (normalized >= 55) {
            return 'High';
        }
        if (normalized >= 30) {
            return 'Medium';
        }
        return 'Low';
    }

    /**
     * Returns the SLA due timestamp for a given severity tier.
     */
    public static Datetime calculateSlaDueDate(String severity, Datetime baseline) {
        Datetime anchor = baseline != null ? baseline : Datetime.now();
        Integer hoursToAdd = SLA_HOURS_BY_SEVERITY.containsKey(severity)
            ? SLA_HOURS_BY_SEVERITY.get(severity)
            : 24;
        return anchor.addHours(hoursToAdd);
    }

    private static Decimal clampScore(Decimal rawScore) {
        if (rawScore < 0) {
            return 0;
        }
        if (rawScore > 100) {
            return 100;
        }
        return rawScore.setScale(2, RoundingMode.HALF_UP);
    }
}
