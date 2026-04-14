@isTest
public with sharing class MaterialTransferReqSummaryTest {
    /* -----------------------------
    Test Data Setup
    ------------------------------*/
    @TestSetup
    static void setupData() {
        
        // Create Users
        Profile adminProfile = [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1];
        Profile standardProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        
        User adminUser = new User(
            Alias = 'admin',
            Email = 'admin@rootstock.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Admin',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = adminProfile.Id,
            TimeZoneSidKey = 'Asia/Kolkata',
            UserName = 'adminuser@rootstock.com'
        );
        
        User requesterUser = new User(
            Alias = 'req',
            Email = 'req@rootstock.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Requester',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'Asia/Kolkata',
            UserName = 'requester@rootstock.com'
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
        
        insert new List<User>{ adminUser, requesterUser, stockroomUser, approverUser };
            
            // Add system runas to avoid mixed dml error
            System.runAs(adminUser) {
                // Create Stockroom Group
                Group stockroomGroup = new Group(Name = 'Stockroom Users', Type = 'Regular');
                insert stockroomGroup;
                
                // Create Group Member
                GroupMember groupMember = new GroupMember(GroupId = stockroomGroup.Id, UserOrGroupId = requesterUser.Id);
                insert groupMember;
            }
        
        // Create Material Transfer Requests
        List<Material_Transfer_Request__c> mtrs = new List<Material_Transfer_Request__c>();
        
        System.runAs(requesterUser) {
            mtrs.add(new Material_Transfer_Request__c(
                Date_Completed__c = System.today(),
                Requisitioned_By__c = UserInfo.getUserId(),
                Status__c = 'In Progress'
            ));
            mtrs.add(new Material_Transfer_Request__c(
                Date_Completed__c = System.today(),
                Requisitioned_By__c = UserInfo.getUserId(),
                Status__c = 'Waiting for Approval'
            ));
        }
        
        System.runAs(adminUser) {
            mtrs.add(new Material_Transfer_Request__c( 
                Date_Completed__c = System.today(), 
                Requisitioned_By__c = UserInfo.getUserId(), 
                Status__c = 'Complete'));
        }
        insert mtrs;
        
        /*-----------------------------
           Create Child Detail Records
        ------------------------------*/
        List<Material_Transfer_Request_Details__c> detailList = new List<Material_Transfer_Request_Details__c>();
        
        for (Material_Transfer_Request__c parentMtr : mtrs) {
            
            detailList.add(new Material_Transfer_Request_Details__c(
                Name = 'Detail 1 - ' + parentMtr.Id,
                Material_Transfer_Request__c = parentMtr.Id,
                Item_Cost__c = 500,
                Quantity_Issued__c = 5,
                Quantity_On_Hand__c = 20,
                Quantity_Required__c = 10,
                Status__c = 'Ready for Processing',
                Unit_of_Measure__c = 'Each'
            ));
            
            detailList.add(new Material_Transfer_Request_Details__c(
                Name = 'Detail 2 - ' + parentMtr.Id,
                Material_Transfer_Request__c = parentMtr.Id,
                Item_Cost__c = 50,
                Quantity_Issued__c = 2,
                Quantity_On_Hand__c = 15,
                Quantity_Required__c = 5,
                Status__c = 'In Progress',
                Unit_of_Measure__c = 'Each'
            ));
        }
        
        insert detailList;
    }
    
    /* -----------------------------
    Test: Requester User
    ------------------------------*/
    testMethod static void testRequesterView() {
        User requester = [SELECT Id FROM User WHERE UserName = 'requester@rootstock.com'];
        
        MaterialTransferRequestSummaryController.FilterData filter = new MaterialTransferRequestSummaryController.FilterData();
        filter.status = new List<String>{ 'In Progress', 'Waiting for Approval' };
            
            System.runAs(requester) {
                List<Material_Transfer_Request__c> result = MaterialTransferRequestSummaryController.getMaterialTransferRequestAndDetails( JSON.serialize(filter), 10, 0);
                System.assert(result.size() >= 1);
                System.assert(!result.isEmpty(), 'Requester should see own records');
            }
    }
    
    /* -----------------------------
    Test: Stockroom User
    ------------------------------*/
    testMethod static void testStockroomUserView() {
        User stockroom = [SELECT Id FROM User WHERE UserName = 'stockroom@rootstock.com'];
        
        MaterialTransferRequestSummaryController.FilterData filter = new MaterialTransferRequestSummaryController.FilterData();
        filter.status = new List<String>{ 'Waiting for Approval', 'Complete' };
            
            System.runAs(stockroom) {
                List<Material_Transfer_Request__c> result = MaterialTransferRequestSummaryController.getMaterialTransferRequestAndDetails(JSON.serialize(filter), 10, 0);
                for (Material_Transfer_Request__c m : result) {
                    System.assert(m.Status__c != 'In Progress', 'Stockroom should not see In Progress records');
                }
            }
    }
    
    /* -----------------------------
    Test: Approver User
    ------------------------------*/
    testMethod static void testApproverUser() {
    
        User approver = [SELECT Id FROM User WHERE UserName = 'approver@rootstock.com'];
    
        // Create record
        Material_Transfer_Request__c mtr = new Material_Transfer_Request__c(
            Date_Completed__c = System.today(),
            Requisitioned_By__c = approver.Id,
            Status__c = 'Waiting for Approval'
        );
        insert mtr;
    
        // approval ID
        MaterialTransferRequestSummaryController.testPendingApprovalIds = new Set<Id>{ mtr.Id };
    
        MaterialTransferRequestSummaryController.FilterData filter = new MaterialTransferRequestSummaryController.FilterData();
        filter.status = new List<String>{};
    
        System.runAs(approver) {
            List<Material_Transfer_Request__c> result = MaterialTransferRequestSummaryController.getMaterialTransferRequestAndDetails(JSON.serialize(filter), 20, 0);
            System.assert(result.size() > 0);
        }
    }
    
    /* -----------------------------
    Test: Delete Method
    ------------------------------*/
    testMethod static void testDeleteMTR() {
        // Get material transfer request
        Material_Transfer_Request__c mtr = [SELECT Id FROM Material_Transfer_Request__c LIMIT 1];
        
        // Call the method
        MaterialTransferRequestSummaryController.deleteMaterialTransferRequest(mtr.Id);
        
        // Check on assertEqual
        Integer countMTR = [SELECT COUNT() FROM Material_Transfer_Request__c WHERE Id = :mtr.Id];
        System.assertEquals(0, countMTR);
    }
}