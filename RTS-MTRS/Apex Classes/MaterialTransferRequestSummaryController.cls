/**
* @File Name : materialTransferRequestSummaryController.cls
* @Description :
* @Author :
* @Last Modified By :
* @Last Modified On : December 22, 2025
* @Modification Log :
*==============================================================================
* Ver | Date | Author | Modification
*==============================================================================
* 1.0 | December 22, 2025 |   | Initial Version
**/

public without sharing class MaterialTransferRequestSummaryController {
    
    @TestVisible public static Set<Id> testPendingApprovalIds;
	/*
    * Purpose: This method is used to get Material Transfer Requests and their details based on filter criteria 
    * Paramter:
    * UnitTests:
    */
	@AuraEnabled
	public static List<Material_Transfer_Request__c> getMaterialTransferRequestAndDetails(String filterData, Integer limitSize, Integer offset) {

		try {
			// Deserialize filter
			FilterData filter = (FilterData) JSON.deserialize(filterData, FilterData.class);

			Id currentUserId = UserInfo.getUserId();

			// Get current user profile
			String currentUserProfileName = [SELECT Profile.Name FROM User WHERE Id = :currentUserId].Profile.Name;

			// Stockroom group check
			Boolean isStockroomUser = [
				SELECT COUNT() 
				FROM GroupMember 
				WHERE Group.Name = 'Stockroom Users' AND UserOrGroupId = :currentUserId
			] > 0;

			// Check if current user is a pending approver
			Set<Id> pendingApprovalRecordIds = new Set<Id>();

            if (Test.isRunningTest() && testPendingApprovalIds != null) {
                pendingApprovalRecordIds = testPendingApprovalIds;
            } else {
                for (ProcessInstanceWorkitem piw : [
                    SELECT ProcessInstance.TargetObjectId
                    FROM ProcessInstanceWorkitem
                    WHERE ActorId = :currentUserId
                ]) {
                    pendingApprovalRecordIds.add(piw.ProcessInstance.TargetObjectId);
                }
            }

            System.debug('@@ pendingApprovalRecordIds'+pendingApprovalRecordIds);
			// Base query
			String query =
				'SELECT Id, Name, Date_Completed__c, ' +
				'Requisitioned_By__c, Requisitioned_By__r.Name, Job_Order__c, Job_Order__r.Name, ' +
				'Status__c, Submit_Date__c ' +
				'FROM Material_Transfer_Request__c ' +
				'WHERE Id != null';

			// Determine user type
            Boolean isApprover = !pendingApprovalRecordIds.isEmpty();
            
            
            // Apply visibility rules
            if (isStockroomUser) {
                
                // Stockroom → see all except In Progress
                query += ' AND Status__c != \'In Progress\'';
            
            } else if (!pendingApprovalRecordIds.isEmpty()) {
				// Approver → see records pending for their approval + records created by them
				List<String> idStrings = new List<String>();
    
				for (Id recordId : pendingApprovalRecordIds) {
					idStrings.add('\'' + String.escapeSingleQuotes(recordId) + '\'');
				}

				query += ' AND (';

				// Records pending for approval
				query += ' Id IN (' + String.join(idStrings, ',') + ')';

				// OR records created by the same user
				query += ' OR CreatedById = \'' + String.escapeSingleQuotes(currentUserId) + '\'';

				query += ')';
            } else {
                
                // Requester → see only their own records
                query += ' AND CreatedById = \'' + String.escapeSingleQuotes(currentUserId) + '\'';
            }

			// Status filter
			if (filter != null && filter.status != null && !filter.status.isEmpty()) {
				List<String> escapedStatuses = new List<String>();
				for (String s : filter.status) {
					escapedStatuses.add('\'' + String.escapeSingleQuotes(s) + '\'');
				}

				query +=' AND Status__c IN (' + String.join(escapedStatuses, ',') + ')';
			}

			query += ' ORDER BY CreatedDate DESC';
			
			// Add limit and offset for scroll pagination
			if (limitSize != null && offset != null) {
				query += ' LIMIT ' + limitSize + ' OFFSET ' + offset;
			}
			System.debug('@@ query'+query);
			List<Material_Transfer_Request__c> materialTransferRequests = Database.query(query);
			System.debug('@@ materialTransferRequests: '+materialTransferRequests);
			return materialTransferRequests;

		} catch (Exception e) {
			throw new AuraHandledException(e.getMessage());
		}
	}

	/*
	* Purpose: This method is used to delete Material Transfer Request record also delete thier related details records
	* Paramter:
	* UnitTests:
	*/
	@AuraEnabled
	public static void deleteMaterialTransferRequest(String mtrId){
		try{
			Material_Transfer_Request__c mtr = [SELECT Id FROM Material_Transfer_Request__c WHERE Id = :mtrId LIMIT 1];
			delete mtr;
		} catch (DmlException e) {
			throw new AuraHandledException('Delete failed: ' + e.getDmlMessage(0));
		}

	}

	public class FilterData{
		@AuraEnabled public List<String> status {get; set;}
	}
}