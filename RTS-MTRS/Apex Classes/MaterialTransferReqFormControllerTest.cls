@isTest(SeeAllData=true)
//@isTest
public with sharing class MaterialTransferReqFormControllerTest {
    
    testMethod static void testGetUserVisibilityFromPublicGroups() {
        
        
        // Get profiles
        Profile adminProfile = [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1];
        Profile standardProfile = [ SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];

        // Create users
        User adminUser = new User(
            Alias = 'admin',
            Email = 'admin@rootstock.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Admin',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = adminProfile.Id,
            TimeZoneSidKey = 'Asia/Kolkata',
            UserName = 'admin@rootstock.com'
        );

        User stockroomUser = new User(
            Alias = 'stk',
            Email = 'stk@rootstock.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Stockroom',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'Asia/Kolkata',
            UserName = 'stockroom@rootstock.com'
        );

        User requesterUser = new User(
            Alias = 'usr',
            Email = 'usr@rootstock.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Normal',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'Asia/Kolkata',
            UserName = 'normal@rootstock.com'
        );
        
        User approverUser = new User(
            Alias = 'aprv',
            Email = 'approver@rootstock.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Approver',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'Asia/Kolkata',
            UserName = 'approver@rootstock.com'
        );

        insert new List<User>{ adminUser, stockroomUser, requesterUser, approverUser };

        // Setup objects MUST be inside runAs
        System.runAs(adminUser) {

            Group stockroomGroup = new Group(
                Name = 'Stockroom Users',
                Type = 'Regular'
            );
            insert stockroomGroup;

            insert new GroupMember(
                GroupId = stockroomGroup.Id,
                UserOrGroupId = stockroomUser.Id
            );
        }
        
        adminUser = [SELECT Id FROM User WHERE UserName = 'admin@rootstock.com'];
        stockroomUser = [SELECT Id FROM User WHERE UserName = 'stockroom@rootstock.com'];
        requesterUser = [SELECT Id FROM User WHERE UserName = 'normal@rootstock.com'];

        System.runAs(adminUser) {
            Map<String, Boolean> result = MaterialTransferRequestFormController.getUserVisibilityFromPublicGroups();
            System.assertEquals(true, result.get('isAdmin'),'Admin user should be admin');
            System.assertEquals(false, result.get('isStockroom'),'Admin should not be stockroom');
        }
        
        System.runAs(stockroomUser) {
            Map<String, Boolean> result = MaterialTransferRequestFormController.getUserVisibilityFromPublicGroups();
            System.assertEquals(false, result.get('isAdmin'),'Stockroom user should not be admin');
            System.assertEquals(true, result.get('isStockroom'),'Stockroom user should be detected correctly');
        }
        
        System.runAs(requesterUser) {
            Map<String, Boolean> result = MaterialTransferRequestFormController.getUserVisibilityFromPublicGroups();
            System.assertEquals(false, result.get('isStockroom'), 'Normal user should not be stockroom');
        }
    }

    testMethod static void testUpsertMaterialTransferRequest() {
        
        // Insert material transfer request
        Material_Transfer_Request__c mtr = new Material_Transfer_Request__c();
        mtr.Status__c = 'In Progress';
        mtr.Type__c = 'Production';
        mtr.Comment__c = 'Test 1234567';
        mtr.Action_Required__c = 'Issue';
        mtr.Date_Completed__c = System.today();
        mtr.Requisitioned_By__c = UserInfo.getUserId();
        
        // Insert part details
        Map<String, Object> row1 = new Map<String, Object>{
            'partNumberName' => 'Part-001',
            'qtyRequired' => 25,
            'qtyIssue' => 5,
            'comment' => 'First item',
            'partDescription' => 'Test Desc 1',
            'itemCost' => 100,
            'qtyOnHand' => 10,
            'uom' => 'EA',
            'status' => 'In Progress'
        };

        Map<String, Object> row2 = new Map<String, Object>{
            'partNumberName' => 'Part-002',
            'qtyRequired' => 8,
            'qtyIssue' => 3,
            'comment' => 'Second item',
            'partDescription' => 'Test Desc 2',
            'itemCost' => 150,
            'qtyOnHand' => 15,
            'uom' => 'EA',
            'status' => 'In Progress'
        };

        List<Object> rows = new List<Object>{ row1, row2 };
        String jsonData = JSON.serialize(rows);
            
        // Insert the material transfer request and details
        MaterialTransferRequestFormController.upsertMaterialTransferRequest(mtr, jsonData, 'In Progress');

        List<Material_Transfer_Request__c> mtrForm = [SELECT Id, Status__c FROM Material_Transfer_Request__c WHERE Id = :mtr.Id];
        
        // Check mtr in assert
        System.assertEquals('In Progress', mtrForm[0].Status__c);
        System.assertEquals(1, mtrForm.size());
        
        List<Material_Transfer_Request_Details__c> details = [SELECT Id, Quantity_Required__c, Quantity_Issued__c, Quantity_Shortage__c, Status__c
             FROM Material_Transfer_Request_Details__c
             WHERE Material_Transfer_Request__c = :mtr.Id];
        
        // Check mtr details in assert
        System.assertEquals(2, details.size());
        System.assertEquals(20, details[0].Quantity_Shortage__c);
        
        // Update the part details
        Map<String, Object> rowUpdate = new Map<String, Object>{
            'partNumberId' => details[0].Id,
            'qtyRequired' => 10,
            'qtyIssue' => 10,
            'status' => 'Ready for Processing'
        };

        String updateJson = JSON.serialize(new List<Object>{ rowUpdate });
        
        // Update material transfer request
        MaterialTransferRequestFormController.upsertMaterialTransferRequest(mtr, updateJson, 'In Progress');
        
        List<Material_Transfer_Request_Details__c> updatedDetails = [SELECT Quantity_Shortage__c, Status__c FROM Material_Transfer_Request_Details__c WHERE Id = :details[0].Id];
        
        System.assertEquals(0, updatedDetails[0].Quantity_Shortage__c);
        System.assertEquals('Ready for Processing', updatedDetails[0].Status__c);
        
        //Get the MTR and details
        Material_Transfer_Request__c getMTR = [ SELECT Id, Type__c, Status__c FROM Material_Transfer_Request__c WHERE Id = :mtr.Id LIMIT 1];
        MaterialTransferRequestFormController.MaterialRequestTransferData materialTransferRequestData = MaterialTransferRequestFormController.getMaterialTransferRequestAndDetails(getMTR.Id);
        
        System.assertEquals('Production', materialTransferRequestData.materialTransferRequest.Type__c);
        System.assertEquals(2, materialTransferRequestData.materialTransferRequestDetails.size());
        
                
        // Call submitForApproval
        MaterialTransferRequestFormController.submitForApproval(mtr.Id);
    
        // Assert status
        Material_Transfer_Request__c updatedMtr = [ SELECT Status__c FROM Material_Transfer_Request__c WHERE Id = :mtr.Id];
        System.assertEquals('Ready for Process', updatedMtr.Status__c);
        
        details[0].Item_Cost__c = 200;
        update details;
        
        // Call submitForApproval
        MaterialTransferRequestFormController.submitForApproval(mtr.Id);
        
        // Assert status
        updatedMtr = [ SELECT Status__c FROM Material_Transfer_Request__c WHERE Id = :mtr.Id];
        System.assertEquals('Waiting for Approval', updatedMtr.Status__c);
    }
    
    testMethod static void testDeleteMaterialTransferRequestDetails() {
        
        // Create Parent
        Material_Transfer_Request__c mtr = new Material_Transfer_Request__c(
            Date_Completed__c = System.today(),
            Requisitioned_By__c = UserInfo.getUserId(),
            Status__c = 'Waiting for Approval'
        );
        insert mtr;
        
        // Create Child
        Material_Transfer_Request_Details__c mtrd =
            new Material_Transfer_Request_Details__c(
                Name = 'Detail 1 - ' + mtr.Id,
                Material_Transfer_Request__c = mtr.Id,
                Item_Cost__c = 500,
                Quantity_Issued__c = 5,
                Quantity_On_Hand__c = 20,
                Quantity_Required__c = 10,
                Status__c = 'Ready for Processing'
            );
        insert mtrd;
        
        // Call delete method
        MaterialTransferRequestFormController.deleteMaterialTransferRequestDetails(new List<Id>{ mtrd.Id });
        
        // Assert record deleted
        Integer countDetails = [SELECT COUNT() FROM Material_Transfer_Request_Details__c WHERE Id = :mtrd.Id];
        
        System.assertEquals(0, countDetails,'Child record should be deleted');
    }
    
    testMethod static void testSubmitForProcessingForWorkOrderIssue(){
        Material_Transfer_Request__c mtr = new Material_Transfer_Request__c(
            //Job_Order__c = workOrder.Id,
            Job_Order__c = 'a9jUJ000000EbfjYAC',
            Status__c = 'Ready for Process',
            Type__c = 'Production',
            Comment__c = 'Approval Test',
            Action_Required__c = 'Issue',
            Date_Completed__c = System.today(),
            Requisitioned_By__c = UserInfo.getUserId()
        );
        insert mtr;
        
        // Create Detail Records
        List<Material_Transfer_Request_Details__c> details = new List<Material_Transfer_Request_Details__c>{
            new Material_Transfer_Request_Details__c(
                Material_Transfer_Request__c = mtr.Id,
                Name = 'Part-001',
                Item_Cost__c = 100,
                Status__c = 'Ready for Processing',
                Inventory_Item_Master_Id__c = 'a1g46000000ujWQAAY',
                Current_Location__c = 'a8x46000000GpQ9AAK',
                Location_Number__c = 'OS-SONIC',
                Quantity_Required__c = 1,
                Quantity_Issued__c = 1
            )
        };
        insert details;
        
        // Submit for processing for issue action required
        Test.startTest();
        MaterialTransferRequestFormController.submitForProcessing(mtr.Id);
        Test.stopTest();
     }
    
    testMethod static void testSubmitForProcessingForWorkOrderIssueForFailuare(){
        
        // Enable forced error
        RootstockSYDATAQueueable.FORCE_ERROR_IN_TEST = true;
        
        Material_Transfer_Request__c mtr = new Material_Transfer_Request__c(
            //Job_Order__c = workOrder.Id,
            Job_Order__c = 'a9jUJ000000EbfjYAC',
            Status__c = 'Ready for Process',
            Type__c = 'Production',
            Comment__c = 'Approval Test',
            Action_Required__c = 'Issue',
            Date_Completed__c = System.today(),
            Requisitioned_By__c = UserInfo.getUserId()
        );
        insert mtr;
        
        // Create Detail Records
        List<Material_Transfer_Request_Details__c> details = new List<Material_Transfer_Request_Details__c>{
            new Material_Transfer_Request_Details__c(
                Material_Transfer_Request__c = mtr.Id,
                Name = 'Part-001',
                Item_Cost__c = 100,
                Status__c = 'Ready for Processing',
                Inventory_Item_Master_Id__c = 'a1gUJ0000004wdKYAQ',
                Current_Location__c = 'a8x46000000GpPVAA0',
                Location_Number__c = 'MG-FINISH',
                Quantity_Required__c = 1,
                Quantity_Issued__c = 1
            )
        };
        insert details;
        
        // Submit for processing for issue action required
        Test.startTest();
        MaterialTransferRequestFormController.submitForProcessing(mtr.Id);
        Test.stopTest();
        
        // Verify error was applied
        details = [
            SELECT Status__c, Error_Message__c
            FROM Material_Transfer_Request_Details__c
            WHERE Id = :details[0].Id
        ];
        
        System.assertEquals('In Progress', details[0].Status__c);
        System.assertNotEquals(null, details[0].Error_Message__c);
        
        // Reset flag
        RootstockSYDATAQueueable.FORCE_ERROR_IN_TEST = false;
    }
    
    testMethod static void testSubmitForProcessingForWOIssueReversal(){
        
        Material_Transfer_Request__c mtr = new Material_Transfer_Request__c(
            //Job_Order__c = workOrder.Id,
            Job_Order__c = 'a9jUJ000000EbfjYAC',
            Status__c = 'Ready for Process',
            Type__c = 'Production',
            Comment__c = 'Approval Test',
            Action_Required__c = 'Return to Stock',
            Date_Completed__c = System.today(),
            Requisitioned_By__c = UserInfo.getUserId()
        );
        insert mtr;
        
        // Create Detail Records
        List<Material_Transfer_Request_Details__c> details = new List<Material_Transfer_Request_Details__c>{
            new Material_Transfer_Request_Details__c(
                Material_Transfer_Request__c = mtr.Id,
                Name = 'Part-001',
                Item_Cost__c = 100,
                Status__c = 'Ready for Processing',
                Inventory_Item_Master_Id__c = 'a1g46000000ujWQAAY',
                Current_Location__c = 'a8x46000000GpQ9AAK',
                Location_Number__c = 'OS-SONIC',
                Quantity_Required__c = 1,
                Quantity_Issued__c = 1
            )
        };
        insert details;
        
        // Submit for processing for action required
        Test.startTest();
        MaterialTransferRequestFormController.submitForProcessing(mtr.Id);
        Test.stopTest();
    }
    
    testMethod static void testSubmitForProcessingForWOInventoryAdjustment(){
        
        rstk__iclocitem__c inventoryItembyLocation = [SELECT Id, rstk__iclocitem_icitem__c, rstk__iclocitem_locid__c, rstk__iclocitem_locnum__c FROM rstk__iclocitem__c LIMIT 1];
        
        // Create MTR
        Material_Transfer_Request__c mtr = new Material_Transfer_Request__c(
            Status__c = 'Ready for Process',
            Type__c = 'Production',
            Comment__c = 'Approval Test',
            Action_Required__c = 'Scrap',
            Date_Completed__c = System.today(),
            Requisitioned_By__c = UserInfo.getUserId()
        );
        insert mtr;
    
        // Create Detail Records
        List<Material_Transfer_Request_Details__c> details = new List<Material_Transfer_Request_Details__c>{
            new Material_Transfer_Request_Details__c(
                Material_Transfer_Request__c = mtr.Id,
                Name = 'Part-001',
                Item_Cost__c = 100,
                Quantity_Issued__c = 1,
                Status__c = 'Ready for Processing',
                Inventory_Item_Master_Id__c = inventoryItembyLocation.rstk__iclocitem_icitem__c,
                Current_Location__c = inventoryItembyLocation.rstk__iclocitem_locid__c,
                Location_Number__c = inventoryItembyLocation.rstk__iclocitem_locnum__c
            )
        };
        
        insert details;
            
        // Submit for processing for action required
        Test.startTest();
        MaterialTransferRequestFormController.submitForProcessing(mtr.Id);
        Test.stopTest();
    }
    
    testMethod static void testMarkAsCompleted() {
        
        // Create MTR
        Material_Transfer_Request__c mtr = new Material_Transfer_Request__c(
            Status__c = 'In Progress',
            Type__c = 'Production',
            Comment__c = 'Approval Test',
            Action_Required__c = 'Issue',
            Date_Completed__c = System.today(),
            Requisitioned_By__c = UserInfo.getUserId(),
            Completed__c = 'No'
        );
        insert mtr;
        
        // Create Detail Records (Total cost > 300 → approval required)
        List<Material_Transfer_Request_Details__c> details = new List<Material_Transfer_Request_Details__c>{
            new Material_Transfer_Request_Details__c(Material_Transfer_Request__c = mtr.Id, Name = 'Part-001', Item_Cost__c = 200, Quantity_Issued__c = 1, Status__c = 'Ready for Processing'),
            new Material_Transfer_Request_Details__c(Material_Transfer_Request__c = mtr.Id, Name = 'Part-002', Item_Cost__c = 150, Quantity_Issued__c = 1, Status__c = 'Complete')
        };
        insert details;
        
        // Call submitForApproval
        MaterialTransferRequestFormController.markAsCompleted(mtr.Id);
        
        // Assert status
        Material_Transfer_Request__c updatedMtr = [ SELECT Status__c, Completed__c FROM Material_Transfer_Request__c WHERE Id = :mtr.Id];
        System.assertNotEquals('Complete', updatedMtr.Status__c);
        System.assertEquals('No', updatedMtr.Completed__c);
        
        details[0].Status__c = 'Complete';
        update details;
        
        
        // Call submitForApproval
        MaterialTransferRequestFormController.markAsCompleted(mtr.Id);
        
        updatedMtr = [ SELECT Status__c, Completed__c FROM Material_Transfer_Request__c WHERE Id = :mtr.Id];
        System.assertEquals('Complete', updatedMtr.Status__c);
        System.assertEquals('Yes', updatedMtr.Completed__c);
    }
    
    /*testMethod static void testGetPartNumbersForWorkOrder(){
        rstk__wocst__c workOrder = [SELECT Id FROM rstk__wocst__c LIMIT 1];
        
        //Call method
        MaterialTransferRequestFormController.getPartNumbersForWorkOrder(workOrder.Id);
    }*/
    
    testMethod static void testGetItemDetails(){
        rstk__peitem__c engineeringItemMaster = [SELECT Id FROM rstk__peitem__c LIMIT 1];
    
        //Call method
        MaterialTransferRequestFormController.ItemDetailsWrapper result = MaterialTransferRequestFormController.getItemDetails(engineeringItemMaster.Id);
    }
}