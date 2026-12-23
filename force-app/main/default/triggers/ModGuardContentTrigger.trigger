trigger ModGuardContentTrigger on Flagged_Content__c (
    before insert,
    before update,
    after update
) {
    if (Trigger.isBefore && Trigger.isInsert) {
        ModGuardContentTriggerHandler.handleBeforeInsert(Trigger.new);
    } else if (Trigger.isBefore && Trigger.isUpdate) {
        ModGuardContentTriggerHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    } else if (Trigger.isAfter && Trigger.isUpdate) {
        ModGuardContentTriggerHandler.handleAfterUpdate(Trigger.new, Trigger.oldMap);
    }
}
