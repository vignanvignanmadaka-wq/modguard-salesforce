import { LightningElement, track } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import MODGUARD_LOGO from '@salesforce/resourceUrl/modguardLogo';
import getDashboardMetrics from '@salesforce/apex/ModGuardModerationService.getDashboardMetrics';
import getModerationQueue from '@salesforce/apex/ModGuardModerationService.getModerationQueue';
import getMemberHistory from '@salesforce/apex/ModGuardModerationService.getMemberHistory';
import submitModerationDecision from '@salesforce/apex/ModGuardModerationService.submitModerationDecision';
import getAppealsQueue from '@salesforce/apex/ModGuardModerationService.getAppealsQueue';
import resolveAppeal from '@salesforce/apex/ModGuardModerationService.resolveAppeal';

const SEVERITY_CARD_CLASS = {
    Critical: 'sev-critical',
    High: 'sev-high',
    Medium: 'sev-medium',
    Low: 'sev-low'
};

const SEVERITY_BADGE_CLASS = {
    Critical: 'badge-critical',
    High: 'badge-high',
    Medium: 'badge-medium',
    Low: 'badge-low'
};

export default class ModGuardConsole extends LightningElement {
    logoUrl = MODGUARD_LOGO;

    @track metrics = {
        openQueueCount: 0,
        criticalHighCount: 0,
        slaBreachedCount: 0,
        openAppealsCount: 0,
        resolvedTodayCount: 0,
        averageOpenRiskScore: 0
    };
    @track queueItems = [];
    @track appeals = [];
    @track selectedItem = null;
    @track memberHistory = null;

    statusFilter = 'OPEN';
    severityFilter = 'ALL';
    searchTerm = '';
    selectedPolicyViolation = 'No Violation';
    moderatorNotes = '';
    appealDraftNotesById = {};
    isLoading = false;
    isSubmitting = false;

    statusOptions = [
        { label: 'All Open Cases', value: 'OPEN' },
        { label: 'All Statuses', value: 'ALL' },
        { label: 'New', value: 'New' },
        { label: 'In Review', value: 'In Review' },
        { label: 'Escalated', value: 'Escalated' },
        { label: 'Appealed', value: 'Appealed' },
        { label: 'Approved (Safe)', value: 'Approved (Safe)' },
        { label: 'Removed', value: 'Removed' }
    ];

    severityOptions = [
        { label: 'All Severities', value: 'ALL' },
        { label: 'Critical', value: 'Critical' },
        { label: 'High', value: 'High' },
        { label: 'Medium', value: 'Medium' },
        { label: 'Low', value: 'Low' }
    ];

    policyOptions = [
        { label: 'No Violation', value: 'No Violation' },
        { label: 'Community Guidelines - Spam', value: 'Community Guidelines - Spam' },
        { label: 'Community Guidelines - Harassment', value: 'Community Guidelines - Harassment' },
        { label: 'Community Guidelines - Hate Speech', value: 'Community Guidelines - Hate Speech' },
        { label: 'Community Guidelines - Fraud/Scam', value: 'Community Guidelines - Fraud/Scam' },
        { label: 'Community Guidelines - Adult/NSFW', value: 'Community Guidelines - Adult/NSFW' }
    ];

    connectedCallback() {
        this.loadConsoleData();
    }

    get hasQueueItems() {
        return this.queueItems && this.queueItems.length > 0;
    }

    get hasAppeals() {
        return this.appeals && this.appeals.length > 0;
    }

    get hasMemberActions() {
        return (
            this.memberHistory &&
            this.memberHistory.recentActions &&
            this.memberHistory.recentActions.length > 0
        );
    }

    async loadConsoleData() {
        this.isLoading = true;
        try {
            const [metricsData, queueData, appealsData] = await Promise.all([
                getDashboardMetrics(),
                getModerationQueue({
                    statusFilter: this.statusFilter,
                    severityFilter: this.severityFilter,
                    searchTerm: this.searchTerm
                }),
                getAppealsQueue()
            ]);

            this.metrics = metricsData;
            this.decorateQueueItems(queueData);
            this.decorateAppeals(appealsData);

            if (this.queueItems.length > 0) {
                const stillPresent = this.selectedItem
                    ? this.queueItems.find((i) => i.Id === this.selectedItem.Id)
                    : null;
                await this.selectQueueItem(stillPresent || this.queueItems[0]);
            } else {
                this.selectedItem = null;
                this.memberHistory = null;
            }
        } catch (error) {
            this.showToast('Error loading ModGuard data', this.extractError(error), 'error');
        } finally {
            this.isLoading = false;
        }
    }

    decorateQueueItems(rawItems) {
        const nowMs = Date.now();
        const selectedId = this.selectedItem ? this.selectedItem.Id : null;

        this.queueItems = (rawItems || []).map((item) => {
            const sevClass = SEVERITY_CARD_CLASS[item.Severity__c] || 'sev-medium';
            const isSelected = item.Id === selectedId;
            const dueMs = item.SLA_Due_Date__c ? new Date(item.SLA_Due_Date__c).getTime() : null;
            const isOverdue = dueMs !== null && dueMs < nowMs && !item.Resolved_Date__c;

            let slaLabel = 'No SLA';
            if (item.Resolved_Date__c) {
                slaLabel = 'Resolved';
            } else if (dueMs !== null) {
                const diffMins = Math.round((dueMs - nowMs) / 60000);
                slaLabel = diffMins < 0
                    ? `Overdue ${Math.abs(diffMins)}m`
                    : `SLA: ${diffMins}m left`;
            }

            return {
                ...item,
                memberHandle: item.Community_Member__r ? item.Community_Member__r.Name : 'Unknown Member',
                memberTrustScore: item.Community_Member__r ? item.Community_Member__r.Trust_Score__c : '-',
                memberStrikeCount: item.Community_Member__r ? item.Community_Member__r.Strike_Count__c : 0,
                memberAccountStatus: item.Community_Member__r ? item.Community_Member__r.Account_Status__c : '-',
                aiConfidenceFormatted: item.AI_Confidence__c != null ? `${item.AI_Confidence__c}%` : '0%',
                severityBadgeClass: SEVERITY_BADGE_CLASS[item.Severity__c] || 'badge-medium',
                cardClass: `queue-card slds-m-bottom_x-small ${sevClass} ${isSelected ? 'queue-card-selected' : ''}`,
                slaClass: isOverdue ? 'sla-overdue' : '',
                slaLabel
            };
        });
    }

    decorateAppeals(rawAppeals) {
        this.appeals = (rawAppeals || []).map((apl) => ({
            ...apl,
            caseName: apl.Flagged_Content__r ? apl.Flagged_Content__r.Name : 'N/A',
            reportReason: apl.Flagged_Content__r ? apl.Flagged_Content__r.Report_Reason__c : 'N/A',
            memberHandle: apl.Community_Member__r ? apl.Community_Member__r.Name : 'Unknown',
            memberTrustScore: apl.Community_Member__r ? apl.Community_Member__r.Trust_Score__c : '-',
            isOpen: apl.Appeal_Status__c === 'Submitted' || apl.Appeal_Status__c === 'Under Review',
            draftNotes: this.appealDraftNotesById[apl.Id] || ''
        }));
    }

    async selectQueueItem(item) {
        this.selectedItem = item;
        this.queueItems = this.queueItems.map((q) => ({
            ...q,
            cardClass: `queue-card slds-m-bottom_x-small ${SEVERITY_CARD_CLASS[q.Severity__c] || 'sev-medium'} ${
                q.Id === item.Id ? 'queue-card-selected' : ''
            }`
        }));
        this.moderatorNotes = '';
        this.selectedPolicyViolation = this.mapReasonToPolicy(item.Report_Reason__c);

        if (item.Community_Member__c) {
            try {
                this.memberHistory = await getMemberHistory({ memberId: item.Community_Member__c });
            } catch (error) {
                this.memberHistory = null;
            }
        } else {
            this.memberHistory = null;
        }
    }

    mapReasonToPolicy(reason) {
        const mapping = {
            Spam: 'Community Guidelines - Spam',
            Harassment: 'Community Guidelines - Harassment',
            'Hate Speech': 'Community Guidelines - Hate Speech',
            'Scam / Phishing': 'Community Guidelines - Fraud/Scam',
            NSFW: 'Community Guidelines - Adult/NSFW'
        };
        return mapping[reason] || 'No Violation';
    }

    handleRefresh() {
        this.loadConsoleData();
    }

    handleStatusFilterChange(event) {
        this.statusFilter = event.detail.value;
    }

    handleSeverityFilterChange(event) {
        this.severityFilter = event.detail.value;
    }

    handleSearchChange(event) {
        this.searchTerm = event.detail.value;
    }

    handleApplyFilters() {
        this.loadConsoleData();
    }

    async handleSelectItem(event) {
        const recordId = event.currentTarget.dataset.id;
        const found = this.queueItems.find((item) => item.Id === recordId);
        if (found) {
            await this.selectQueueItem(found);
        }
    }

    handlePolicyChange(event) {
        this.selectedPolicyViolation = event.detail.value;
    }

    handleNotesChange(event) {
        this.moderatorNotes = event.detail.value;
    }

    async handleDecisionClick(event) {
        if (!this.selectedItem) {
            return;
        }
        const actionType = event.currentTarget.dataset.action;

        this.isSubmitting = true;
        try {
            const res = await submitModerationDecision({
                flaggedContentId: this.selectedItem.Id,
                actionType,
                policyViolation: this.selectedPolicyViolation,
                moderatorNotes: this.moderatorNotes
            });

            this.showToast(
                'Moderation Action Recorded',
                `${this.selectedItem.Name} updated to "${res.updatedStatus}". Member status: ${res.updatedMemberStatus || 'Unchanged'}.`,
                'success'
            );
            this.moderatorNotes = '';
            await this.loadConsoleData();
        } catch (error) {
            this.showToast('Action Failed', this.extractError(error), 'error');
        } finally {
            this.isSubmitting = false;
        }
    }

    handleAppealNotesChange(event) {
        const appealId = event.currentTarget.dataset.id;
        this.appealDraftNotesById = {
            ...this.appealDraftNotesById,
            [appealId]: event.detail.value
        };
    }

    async handleResolveAppeal(event) {
        const appealId = event.currentTarget.dataset.id;
        const decision = event.currentTarget.dataset.decision;
        const reviewerNotes = this.appealDraftNotesById[appealId] || `Appeal ${decision} via ModGuard Desk.`;

        this.isLoading = true;
        try {
            await resolveAppeal({ appealId, decision, reviewerNotes });
            this.showToast('Appeal Resolved', `Appeal marked as ${decision}.`, 'success');
            await this.loadConsoleData();
        } catch (error) {
            this.showToast('Appeal Update Failed', this.extractError(error), 'error');
        } finally {
            this.isLoading = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    extractError(error) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }
        return error && error.message ? error.message : 'Unexpected error occurred.';
    }
}
