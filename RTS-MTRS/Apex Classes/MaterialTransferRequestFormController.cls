/**
* @File Name : MaterialTransferRequestFormController.cls
* @Description :
* @Author :
* @Last Modified By :
* @Last Modified On : December 23, 2025
* @Modification Log :
*==============================================================================
* Ver | Date | Author | Modification
*==============================================================================
* 1.0 | December 23, 2025 |   | Initial Version
**/

public without sharing class MaterialTransferRequestFormController {
	/*
    * Purpose: This method is used to get logged in users 
    * Paramter:
    * UnitTests:
    */
	@AuraEnabled(cacheable=true)
	public static Map<String, Boolean> getUserVisibilityFromPublicGroups() {

		Id userId = UserInfo.getUserId();

		// Permission Set assignment check for running user
		Boolean hasMTRPermissionSet = [
			SELECT COUNT()
			FROM PermissionSetAssignment
			WHERE AssigneeId = :userId
			AND PermissionSet.Name = 'Material_Transfer_Request_Permission_Set'
		] > 0;

		// Profile check
		String profileName = [SELECT Profile.Name FROM User WHERE Id = :userId].Profile.Name;

		Boolean isAdmin = (profileName == 'System Administrator');

		// Stockroom group check
		Boolean isStockroom = [SELECT COUNT() FROM GroupMember WHERE Group.Name = 'Stockroom Users' AND UserOrGroupId = :userId] > 0;

		// Manufacturing users(Requester) check
		Boolean isRequester = [SELECT COUNT() FROM rstk__syusr__c WHERE rstk__syusr_employee__c = :userId] > 0;

		Boolean isApprovals = [SELECT COUNT() FROM ProcessInstanceWorkitem WHERE ActorId = :userId] > 0;

		return new Map<String, Boolean>{
			'isAdmin'                 => isAdmin,
			'isStockroom'             => isStockroom,
			'isRequester'             => isRequester,
			'hasMTRPermissionSet'     => hasMTRPermissionSet,
			'isApprovals'             => isApprovals
		};
	}

	/*
    * Purpose: This method is used to get Material Transfer Request and  Material Transfer Request Details when it open from datatable by passing record id 
    * Paramter:
    * UnitTests:
    */
	@AuraEnabled(cacheable=true)
	public static MaterialTransferRequestFormController.MaterialRequestTransferData getMaterialTransferRequestAndDetails(String materialTransferRequestId){
		if(String.isBlank(materialTransferRequestId)){
			return null;
		}
		MaterialRequestTransferData materialRequestTransferData = new MaterialRequestTransferData();
		
		List<Material_Transfer_Request__c> materialTransferRequests = [
		SELECT Id, Name, Action_Required__c, Comment__c, Completed__c, Date_Completed__c, Issue_To__c, 
			Job_Order__c, Job_Order__r.Name, Status__c, Submit_Date__c, Type__c, Material_Delivered_To__c, 
			Requisitioned_By__c, Requisitioned_By__r.Name
		FROM Material_Transfer_Request__c
		WHERE Id  = :materialTransferRequestId LIMIT 1];

		if(!materialTransferRequests.isEmpty()){
			materialRequestTransferData.materialTransferRequest = materialTransferRequests[0];
		}
		
		List<Material_Transfer_Request_Details__c> materialTransferRequestDetails = [
		SELECT Id, Name, Current_Location__c, Current_Location__r.Name, Location_Number__c, Comment__c, Part_Description__c, 
			Item_Cost__c, Quantity_On_Hand__c, Status__c, Unit_of_Measure__c,  Material_Transfer_Request__c, 
			Quantity_Issued__c, Quantity_Required__c, Quantity_Shortage__c 
		FROM Material_Transfer_Request_Details__c 
		WHERE Material_Transfer_Request__c =: materialTransferRequestId];
		if(!materialTransferRequestDetails.isEmpty()){
			materialRequestTransferData.materialTransferRequestDetails = materialTransferRequestDetails;
		}
		return materialRequestTransferData;
	}

	/*
    * Purpose: This method is used to insert and update the MTR and MTR Details also if user delete the MTR Details( Part Number) then it will delete that record. 
    * Paramter:
    * UnitTests:
    */
	@AuraEnabled
	public static void upsertMaterialTransferRequest(Material_Transfer_Request__c materialTransferRequest, String jsonData, String statusToSet) {
		try {
			// Approval check - Prevent the edit if under approval
			if(materialTransferRequest.Id != null && !String.isBlank(materialTransferRequest.Id)){
				List<ProcessInstance> piList = [SELECT Id, Status FROM ProcessInstance WHERE TargetObjectId = :materialTransferRequest.Id
					AND Status IN ('Pending', 'Approved')
					ORDER BY CreatedDate DESC
					LIMIT 1
				];
				
				if (!piList.isEmpty()) {
					if (piList[0].Status == 'Pending') {
						throw new AuraHandledException(
							'This request is currently under approval and is locked.'
						);
					}
				}
			}

			// On Save → In Progress status => Do not changing status if saved by stockroom user
			if (statusToSet != 'SAVE_BY_STOCKROOM') {
				materialTransferRequest.Status__c = statusToSet;
			}

			// Insert or Update parent record
			if (materialTransferRequest.Id == null) {
					materialTransferRequest.Submit_Date__c = System.today();
					materialTransferRequest.Requisitioned_By__c = UserInfo.getUserId();
				insert materialTransferRequest;
			} else {
				update materialTransferRequest;
			}

			// Prepare child records
			List<Object> rawList = (List<Object>) JSON.deserializeUntyped(jsonData);
			List<Material_Transfer_Request_Details__c> detailsToUpsert = new List<Material_Transfer_Request_Details__c>();

			for (Object obj : rawList) {
				Map<String, Object> row = (Map<String, Object>) obj;
				Material_Transfer_Request_Details__c detail = new Material_Transfer_Request_Details__c();

				// Existing record
				if (row.containsKey('partNumberId') && row.get('partNumberId') != null) {
					detail.Id = Id.valueOf((String) row.get('partNumberId'));
				}

				detail.Material_Transfer_Request__c = materialTransferRequest.Id;

				if (!String.isBlank((String) row.get('invItemMaster'))) {
					detail.Inventory_Item_Master_Id__c = (String) row.get('invItemMaster');
				}

				if (row.containsKey('partNumberName') && !String.isBlank((String) row.get('partNumberName'))) {
					detail.Name = (String) row.get('partNumberName');
				}

				if (row.containsKey('qtyRequired') && row.get('qtyRequired') != null) {
					detail.Quantity_Required__c = (Decimal) row.get('qtyRequired');
				}

				if (row.containsKey('qtyIssue') && row.get('qtyIssue') != null) {
					detail.Quantity_Issued__c = (Decimal) row.get('qtyIssue');
				}
				
				if (detail.Quantity_Required__c != null && detail.Quantity_Issued__c != null) {
					detail.Quantity_Shortage__c = detail.Quantity_Required__c - detail.Quantity_Issued__c;
				}

				if (row.containsKey('comment') && !String.isBlank((String) row.get('comment'))) {
					detail.Comment__c = (String) row.get('comment');
				}

				if (row.containsKey('partDescription') && !String.isBlank((String) row.get('partDescription'))) {
					detail.Part_Description__c = (String) row.get('partDescription');
				}

				if (row.containsKey('itemCost') && row.get('itemCost') != null) {
					detail.Item_Cost__c = (Decimal) row.get('itemCost');
				}

				if (row.containsKey('qtyOnHand') && row.get('qtyOnHand') != null) {
					detail.Quantity_On_Hand__c = (Decimal) row.get('qtyOnHand');
				}

				if (row.containsKey('uom') && !String.isBlank((String) row.get('uom'))) {
					detail.Unit_of_Measure__c = (String) row.get('uom');
				}
				
				String currentLocation = (String) row.get('currentLocation');
				detail.Current_Location__c = String.isBlank(currentLocation) ? null : currentLocation;

				detail.Location_Number__c = (String) row.get('locationNumber');

				if (row.containsKey('status') && !String.isBlank((String) row.get('status'))) {
					detail.Status__c = (String) row.get('status');
				}

				detailsToUpsert.add(detail);
			}

			// Upsert child records
			if (!detailsToUpsert.isEmpty()) {
				upsert detailsToUpsert;
			}
		} catch (AuraHandledException ahe) {
			throw ahe;
		} catch (Exception e) {
			throw new AuraHandledException(
				'Error in upsertMaterialTransferRequest: ' + e.getMessage()
			);
		}
	}

	/*
	* Purpose: This method is used to delete the MTR Details records when user click on delete icon on datatable
	* Paramter:
	* UnitTests:
	*/
	@AuraEnabled
	public static void deleteMaterialTransferRequestDetails(List<Id> detailIds) {

		if (detailIds == null || detailIds.isEmpty()) {
			return;
		}

		try {
			List<Material_Transfer_Request_Details__c> recordsToDelete = [
				SELECT Id
				FROM Material_Transfer_Request_Details__c
				WHERE Id IN :detailIds
			];

			if (!recordsToDelete.isEmpty()) {
				delete recordsToDelete;
			}

		} catch (Exception e) {
			throw new AuraHandledException('Error while deleting part items: ' + e.getMessage());
		}
	}


	/*
    * Purpose: This method is used to populate the values of Inventory Item Master related to the Part number (Engineering Master Item)
    * Paramter:
    * UnitTests:
    */
	@AuraEnabled(cacheable=true)
	public static ItemDetailsWrapper getItemDetails(String engineeringItemMasterId) {

		ItemDetailsWrapper result = new ItemDetailsWrapper();

		// Inventory Item Master
        List<rstk__icitem__c> itemList = [
            SELECT Id, Name, rstk__icitem_descr__c, // Description
			rstk__icitem_invuom__r.Name, // Inventory UOM
            rstk__icitem_icitemcst__r.rstk__icitemcst_qtyoh__c,  // Inventory Item Costs/Qty=>Quantity On-Hand
			rstk__icitem_rcptlocid__c, // Default Receiving Location ID
			rstk__icitem_rcptlocnum__c, // Default Receiving Location Number
            rstk__icitem_icitemstd__r.rstk__icitemstd_stducsttot__c // Inventory Item Standard Costs => Standard Total Cost
            FROM rstk__icitem__c
            WHERE rstk__icitem_item__c = :engineeringItemMasterId
        ];

		if (itemList.isEmpty()) {
			return null;
		}

		rstk__icitem__c item = itemList[0];
		result.item = item;

		// Inventory Item by Location - Get the location with highest quantity available for the item, and location type is not 'Non-nettable'
		List<rstk__iclocitem__c> inventoryItemByLocations = [
			SELECT rstk__iclocitem_locid__c,
				rstk__iclocitem_locnum__c,
				rstk__iclocitem_locqty__c
			FROM rstk__iclocitem__c
			WHERE rstk__iclocitem_icitem__c = :item.Id
				AND rstk__iclocitem_loctype_pl__c != 'Non-nettable'
			ORDER BY rstk__iclocitem_locqty__c DESC
			LIMIT 1
		];

		if (!inventoryItemByLocations.isEmpty()) {

			// Add first inventroy location which has the quantity available
			rstk__iclocitem__c invLoc = inventoryItemByLocations[0];
			result.locationId = invLoc.rstk__iclocitem_locid__c;
			result.locationNumber = invLoc.rstk__iclocitem_locnum__c;

		} else if (item.rstk__icitem_rcptlocid__c != null) {

			// If no inventory location found, then use default receiving location from item master if available
			result.locationId = item.rstk__icitem_rcptlocid__c;
			result.locationNumber = item.rstk__icitem_rcptlocnum__c;

		} else {

			// Nothing available
			result.locationId = null;
			result.locationNumber = null;
		}

		return result;
	}

	/*
    * Purpose: This method is used by requester to submit the MTR for approval
    * Paramter:
    * UnitTests:
    */
	@AuraEnabled
	public static void submitForApproval(Id materialTransferRequestId) {
		if (materialTransferRequestId == null) {
			return;
		}

		// Prevent the edit if under approval
		List<ProcessInstance> piList = [
			SELECT Id, Status 
			FROM ProcessInstance 
			WHERE TargetObjectId = :materialTransferRequestId
			AND Status IN ('Pending', 'Approved')
			ORDER BY CreatedDate DESC
			LIMIT 1
		];

		if (!piList.isEmpty()) {
			if (piList[0].Status == 'Pending') {
				throw new AuraHandledException(
					'This request is currently under approval and is locked.'
				);
			}
		}

		// Get detail records
		List<Material_Transfer_Request_Details__c> details = [
            SELECT Id, Item_Cost__c, Quantity_Required__c
            FROM Material_Transfer_Request_Details__c
            WHERE Material_Transfer_Request__c = :materialTransferRequestId
        ];

		if (details.isEmpty()) {
			throw new AuraHandledException('No line items found.');
		}

		// Calculate total cost
		Decimal totalCost = 0;
		 for (Material_Transfer_Request_Details__c d : details) {
            if (d.Item_Cost__c != null && d.Quantity_Required__c != null) {
				// Logic Updated for calculation Item * Quantity Required
                totalCost += d.Item_Cost__c * d.Quantity_Required__c; 
            }
        }

		// CASE 1: Auto approve
		if (totalCost <= 300) {
			update new Material_Transfer_Request__c(Id = materialTransferRequestId, Status__c = 'Ready for Process');
			return;
		}

		// CASE 2: Needs approval
		update new Material_Transfer_Request__c(Id = materialTransferRequestId, Status__c = 'Waiting for Approval');

		// Submit for approval
		Approval.ProcessSubmitRequest request = new Approval.ProcessSubmitRequest();
		request.setComments('Submitting request for approval.');
		request.setObjectId(materialTransferRequestId);
		request.setSkipEntryCriteria(false);

		Approval.ProcessResult result = Approval.process(request);

		if (!result.isSuccess()) {
			throw new AuraHandledException('Failed to submit for approval.');
		}
	}

	/*
    * Purpose: This method is used to process the MTR and create SYDATA records based on Action Required and after sucessfuly creation of SYDATA
    * Paramter:
    * UnitTests:
    */
	@AuraEnabled
	public static void submitForProcessing(String materialTransferRequestId ){
		if(String.isBlank(materialTransferRequestId)){
			return;
		}

		try {

			Material_Transfer_Request__c materialTransferRequest = [SELECT Id, Name, Action_Required__c, Status__c, Type__c 
			FROM Material_Transfer_Request__c
			WHERE Id  = :materialTransferRequestId LIMIT 1];

				if(materialTransferRequest.Action_Required__c == 'Issue'){
					// Create the WO Issue
					RootstockMaterialProcessingService.createWorkOrderMaterialIssue(materialTransferRequest.Id);
				} else if(materialTransferRequest.Action_Required__c == 'Scrap'){	
					// Create the Inventory Adjustment(Location Adjustment in SYDATA tranc type)
					RootstockMaterialProcessingService.createWorkOrderForInventoryScrap(materialTransferRequest.Id);
				} else if(materialTransferRequest.Action_Required__c == 'Return to Stock'){
					// Created the WO Issue reversal
					RootstockMaterialProcessingService.createWorkOrderMaterialIssueReversal(materialTransferRequest.Id);
				} 
            	//else if(materialTransferRequest.Action_Required__c == 'Transfer'){
				//}
		}  catch (AuraHandledException e) {
			throw e;
		}catch (Exception e){
				throw new AuraHandledException('Error : ' + e.getMessage());
		}
	}

	/*
    * Purpose: This method is used to update the Status of MTR Form when user click on "Mark As Completed button"
    * Paramter:
    * UnitTests:
    */
	@AuraEnabled
	public static void markAsCompleted(String materialTransferRequestId) {
		if (String.isBlank(materialTransferRequestId)) {
			return;
		}

		// Get parent record
		Material_Transfer_Request__c mtr = [
			SELECT Id, Status__c, Completed__c
			FROM Material_Transfer_Request__c
			WHERE Id = :materialTransferRequestId
			LIMIT 1
		];

		// Get related detail records
		List<Material_Transfer_Request_Details__c> detailsList = [
			SELECT Id, Status__c
			FROM Material_Transfer_Request_Details__c
			WHERE Material_Transfer_Request__c = :materialTransferRequestId
		];

		// If no detail records exist, do not mark complete
		if (detailsList.isEmpty()) {
			return;
		}

		// Check if all detail records are Complete
		Boolean allCompleted = true;

		for (Material_Transfer_Request_Details__c detail : detailsList) {
			if (detail.Status__c != 'Complete') {
				allCompleted = false;
				break;
			}
		}

		// Update parent only if all are completed
		if (allCompleted) {
			mtr.Status__c = 'Complete';
			mtr.Completed__c = 'Yes';
			mtr.Date_Completed__c = System.today();
			update mtr;
		}

		mtr = [SELECT Id, Name, Status__c, OwnerId, Owner.Email FROM Material_Transfer_Request__c WHERE Id = :mtr.Id LIMIT 1];

		// Send email notification to owner
		if (mtr.Status__c == 'Complete') {
			MaterialTransferRequestFormController.sendMaterialTransferCompleteEmail(mtr.Id);
		}
	}
   
	public static void sendMaterialTransferCompleteEmail(String mtrId) {

		// Get Email Template
		EmailTemplate template = [
			SELECT Id
			FROM EmailTemplate
			WHERE DeveloperName = 'Material_Transfer_Request_Complete'
			LIMIT 1
		];

		// Get MTR Record
		Material_Transfer_Request__c mtr = [
			SELECT Id, Name, Status__c, OwnerId, Owner.Email
			FROM Material_Transfer_Request__c
			WHERE Id = :mtrId
			LIMIT 1
		];

		List<OrgWideEmailAddress> oweaList = [
			SELECT Id
			FROM OrgWideEmailAddress
			LIMIT 1
		];

		// Render Template (Important for merge fields)
		Messaging.SingleEmailMessage renderedEmail = Messaging.renderStoredEmailTemplate(template.Id, null, mtr.Id);

		// Create final email
		Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();

		// Send to Owner Email
		email.setToAddresses(new String[] { mtr.Owner.Email});

		// Set subject
		email.setSubject(renderedEmail.getSubject());

		// Set body
		if (renderedEmail.getHtmlBody() != null) {
			email.setHtmlBody(renderedEmail.getHtmlBody());
		} else {
			email.setPlainTextBody(renderedEmail.getPlainTextBody());
		}
		if (!oweaList.isEmpty()) {
			email.setOrgWideEmailAddressId(oweaList[0].Id);
		}
		email.setSaveAsActivity(true);
		Messaging.SendEmailResult[] results = Messaging.sendEmail(new Messaging.SingleEmailMessage[] { email });
		if (results != null && results.size() > 0) {
			if (results[0].isSuccess()) {
				System.debug(' Email sent successfully.');
			} else {
				for (Messaging.SendEmailError err : results[0].getErrors()) {
					System.debug('Error Message: ' + err.getMessage());
					System.debug('Error Code: ' + err.getStatusCode());
				}
			}
		}
	}

	/*
    * Purpose: Wrapper class to send the data of Material Transfer Request
    */
	public class MaterialRequestTransferData{
		@AuraEnabled public Material_Transfer_Request__c materialTransferRequest{get; set;}
		@AuraEnabled public List<Material_Transfer_Request_Details__c> materialTransferRequestDetails{get; set;}
	} 

	/*
    * Purpose: Wrapper class to display part items details
    */
	public class ItemDetailsWrapper {
		@AuraEnabled public rstk__icitem__c item {get; set;}
		@AuraEnabled public Id locationId {get; set;}
		@AuraEnabled public String locationNumber {get; set;}
	}
}