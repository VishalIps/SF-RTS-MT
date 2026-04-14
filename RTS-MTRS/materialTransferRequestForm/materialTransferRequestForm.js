import { LightningElement, api, track, wire } from 'lwc';

import Id from '@salesforce/user/Id';
import { getRecord } from 'lightning/uiRecordApi';
import UserNameFIELD from '@salesforce/schema/User.Name';
import { CurrentPageReference } from 'lightning/navigation'; 
import { refreshApex } from '@salesforce/apex';
import LightningConfirm from 'lightning/confirm';

// Message Channel
import MaterialTransferChannel from '@salesforce/messageChannel/MaterialTransferChannel__c';
import {MessageContext, publish} from 'lightning/messageService';

import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getUserVisibilityFromPublicGroups from '@salesforce/apex/MaterialTransferRequestFormController.getUserVisibilityFromPublicGroups';
import getMaterialTransferRequestAndDetails from '@salesforce/apex/MaterialTransferRequestFormController.getMaterialTransferRequestAndDetails';
import upsertMaterialTransferRequest from '@salesforce/apex/MaterialTransferRequestFormController.upsertMaterialTransferRequest';
import getItemDetails from '@salesforce/apex/MaterialTransferRequestFormController.getItemDetails';
import submitForProcessing from '@salesforce/apex/MaterialTransferRequestFormController.submitForProcessing';
import markAsCompleted from '@salesforce/apex/MaterialTransferRequestFormController.markAsCompleted';
import submitForApproval from '@salesforce/apex/MaterialTransferRequestFormController.submitForApproval';
// import getPartNumbersForWorkOrder from '@salesforce/apex/MaterialTransferRequestFormController.getPartNumbersForWorkOrder';
import deleteMaterialTransferRequestDetails from '@salesforce/apex/MaterialTransferRequestFormController.deleteMaterialTransferRequestDetails';

export default class MaterialTransferRequestForm extends LightningElement {

    @api isModal;
    
    @wire(MessageContext)
    messageContext;

    @api isLoad; // to data load

    materialTransferRequestWireResult
    @track materialTransferRequest = {}; // stores all field values of material request transfer
    @track engineeringItemMasterId; // variable to stored engineering item master id
    @track partDetails = []; // variable to stored the part items details
    @api materialTransferRequestId; // Variable to stored the material transfer request id

    @track currentUserName; // variable to stored logged in user name
    currentUserId;

    @track isRequester = false; // Boolean variable to stored the requestor user
    @track isStockroom = false;
    // @track isAdmin = false;
    @track hasMTRPermissionSet = false;
    @track isApprovals = false;

     // Radio group flags
    isProduction = false;
    isEngineering = false;
    isRepair = false;

    isIssue = false;
    isScrap = false;
    isReturnToStock = false;
    isTransfer = false;

    todayDate = new Date().toISOString().split('T')[0];
    // partOptions = [];
    // partIds = [];    

    workOrderFilter = {
        criteria: [
            {
                fieldPath: 'rstk__wocst_ordsts_pl__c',
                operator: 'eq',
                value: '5-Pick List records generated'
            },
            {
                fieldPath: 'rstk__wocst_ordsts_pl__c',
                operator: 'eq',
                value: '7-Partial Receipt'
            },
            {
                fieldPath: 'rstk__wocst_ordsts_pl__c',
                operator: 'eq',
                value: '8-Receipts completed'
            }
        ],
        filterLogic: '1 OR 2 OR 3'
    };


    // get partItemsFilter() {
    //     if (!this.partIds || this.partIds.length === 0) {
    //         return null;
    //     }

    //     return {
    //         criteria: [
    //             {
    //                 fieldPath: 'Id',
    //                 operator: 'in',
    //                 value: this.partIds  
    //             }
    //         ]
    //     };
    // }
    
    // MTR Details Status options
    mtrDetailsStatusOptions =[
        {label: 'In Progress', value: 'In Progress'},
        {label: 'Ready for Processing', value: 'Ready for Processing'},
        {label: 'Complete', value: 'Complete'}
    ]

    // Stockroom completed options
    get completedOptions() {
        return [
            { label: 'Yes', value: 'Yes' },
            { label: 'No', value: 'No' }
        ];
    }

    // Requester user
    get isRequesterUser() {
        return this.isRequester && !this.isStockroom;
    }


    // Section visibility
    get showRequestorSection() {
        return this.isRequester || this.isStockroom;
    }

    get showStockroomSection() {
        return this.isStockroom;
    }

    // Column-level visibility
    get showStockroomColumns() {
        return this.isStockroom;
    }

    // If status is 'Ready for Process', 'Waiting for Approval' or 'Complete', show read-only fields
    // This condition also used for to disable requeter buttons 
    get showReadOnlyFields() {
        const status = this.materialTransferRequest?.Status__c;
        return (
            status === 'Ready for Process' ||
            status === 'Waiting for Approval' ||
            status === 'Complete'
        );
    }

    get disableButton() {
        return (
            this.showReadOnlyFields
        );
    }

    // This method show Add Item button for requester only when record is not in read-only mode and hide for stockroom user
    get showAddItemForRequester() {
        return !this.isStockroom && !this.showReadOnlyFields;
    }

    // Disable stockroom actions when status is 'Waiting for Approval'
    get isStockroomReadOnly() {
        const status = this.materialTransferRequest?.Status__c;
        return status === 'Waiting for Approval';
    }

    // get isAnyPartItemIsCompleted(){
    //     return this.partDetails.some(item => item.status === 'Complete');
    // }

    // Hide part item actions based on user type and record status
    // get hidePartItemActions() {
    //     if(this.areAllPartItemsCompleted){
    //         return true;
    //     }

    //     if (this.isStockroom) {
    //         // Stockroom rule
    //         return this.isStockroomReadOnly;
    //     }

    //     // Requester rule
    //     return this.showReadOnlyFields;
    // }

    get hidePartItemActions() {
        return this.areAllPartItemsCompleted;
    }

    // Make fields read-only if stockroom has saved
    isStockroomSaved = false;
    get isStockroomFieldsReadOnly() {
        return this.isStockroomSaved;
    }

    // Hide Submit for Approval button if stockroom user or record has not created yet
    get hideHandleSubmitForApproval(){
        return this.isStockroom || !this.materialTransferRequestId;
    }

    // Disable Stockroom all buttons if status is waiting for approval or completed also check all part items are completed
    get disableStockroomButtons() {
        const status = this.materialTransferRequest?.Status__c;
        const isFinalStatus = status === 'Waiting for Approval' || status === 'Complete';

        return isFinalStatus || this.areAllPartItemsCompleted;
    }


    // This will check all part items are completed or not
    get areAllPartItemsCompleted() {
        return this.partDetails?.length > 0 && this.partDetails.every(item => item.status === 'Complete');
    }

    // This will check all the part items are completed and status 
    get isMarkAsCompletedDisabled() {
        const status = this.materialTransferRequest?.Status__c;
        const isFinalStatus = status === 'Waiting for Approval' || status === 'Complete';

        return !this.areAllPartItemsCompleted || isFinalStatus;
    }

    // This method will display lightning record or combobox on the basis of scrap action required and work order is selected or not
    get showLightningRecordPicker(){
        return this.materialTransferRequest?.Action_Required__c === 'Scrap' && !this.materialTransferRequest?.Job_Order__c;
    }

    // This method will disable job order field when action required is scrap
    get disableJobOrderField(){
        return this.materialTransferRequest?.Action_Required__c === 'Scrap';
    }

    get submitDate(){
        if(this.materialTransferRequest?.Submit_Date__c){
            return this.materialTransferRequest.Submit_Date__c;
        }
        return new Date().toISOString().split('T')[0];
    }

    get requisitionedByDisplayName() {
        return this.materialTransferRequest?.requisitionedByName || this.currentUserName;
    }

    // This method fetch the record id from url when it open from datatable
    @wire(CurrentPageReference)
    getStateParameters(currentPageReference){
        if(currentPageReference){
            if(currentPageReference.state.c__recordId){
                this.materialTransferRequestId = currentPageReference.state.c__recordId;
            }
        }
    }

    // This method used to get logged in user name and their profile
    @wire(getRecord, { recordId: Id, fields: [UserNameFIELD]}) 
    currentUserInfo({error, data}) {
        if (data) {
            this.currentUserName = data.fields.Name.value;
            // this.currentUserId = data.id;
        } else if (error) {
            console.error('Error 1 : ', JSON.stringify(error));
        }
    }

    @wire(getUserVisibilityFromPublicGroups)
    wiredUserVisibility({ data, error }) {
        if (data) {
            // this.isAdmin = data.isAdmin;
            this.isStockroom = data.isStockroom;
            this.isRequester = data.isRequester;
            this.hasMTRPermissionSet = data.hasMTRPermissionSet;
            this.isApprovals = data.isApprovals;
        } else if (error) {
            console.error('Error 2 : '+JSON.stringify(error));
        }
    }

    // Lifecycle hook
    connectedCallback() {
        // Show default rows on UI and initialize 3 empty rows
        this.partDetails = this.generateDefaultRows(3);

        // If record id is present, fetch the record details
        if(!this.materialTransferRequestId){
            this.isLoad = true;
        }
    }

    // Method to generate N rows
    generateDefaultRows(count) {
        const rows = [];
        for (let i = 0; i < count; i++) {
            rows.push(this.createEmptyRow());
        }
        return rows;
    }

    // Create empty row
    createEmptyRow() {
        return {
            id: Date.now() + Math.random(),
            partNumberId: null,
            invItemMaster: null,
            partNumberName: '',       
            qtyRequired: null,
            partDescription: '',
            itemCost: null,
            qtyOnHand: null,
            uom: '',
            qtyIssue: null,
            currentLocation: '',
            currentLocationName: '',
            locationNumber: '',
            qtyShort: null,
            comment: '',
            status: null,
            isDisablePartItemActions: false,
            isReadOnly: false, // new rows are editable
            isEditing: true,   // empty row starts in edit mode
            isEditQtyRequired:true
        };
    }

    // This method is used to display the record details after passing their record ids
    @wire(getMaterialTransferRequestAndDetails, {materialTransferRequestId: '$materialTransferRequestId'})
    wiredGetMaterialTransferRequest(result) {
        this.materialTransferRequestWireResult = result;
        // console.log('Wired materialTransferRequestWireResult : ', JSON.stringify(this.materialTransferRequestWireResult));
        const { data, error } = result;
        // console.log('Wired data : ', JSON.stringify(data));
        if (data) {

            this.materialTransferRequest = JSON.parse(JSON.stringify(data.materialTransferRequest));
            // Load Part Numbers if Job Order already exists
            if (this.materialTransferRequest.Job_Order__c) {
                // const jobOrderRecordId = this.materialTransferRequest.Job_Order__c;
                // this.loadPartNumbersForWorkOrder(jobOrderRecordId);
            }

            this.isStockroomSaved = !!this.materialTransferRequest.Material_Delivered_To__c || !!this.materialTransferRequest.Date_Completed__c;

            if (this.materialTransferRequest.Job_Order__r?.Name) {
                this.materialTransferRequest.jobOrderName = this.materialTransferRequest.Job_Order__r.Name;
            }

            if (this.materialTransferRequest.Requisitioned_By__r?.Name) {
                this.materialTransferRequest.requisitionedByName = this.materialTransferRequest.Requisitioned_By__r.Name;
            }

            this.setTypeRadioFlags(this.materialTransferRequest.Type__c);
            this.setActionRequiredRadioFlags(this.materialTransferRequest.Action_Required__c);

            const details = data.materialTransferRequestDetails || [];
            this.partDetails = details.map(detail => {
                const isAnyEditableFieldEmpty = !detail.Name;
                return {
                    id: Date.now() + Math.random(),
                    partNumberId: detail.Id,
                    partNumberName: detail.Name,
                    qtyRequired: detail.Quantity_Required__c,
                    partDescription: detail.Part_Description__c,
                    itemCost: detail.Item_Cost__c,
                    qtyOnHand: detail.Quantity_On_Hand__c,
                    uom: detail.Unit_of_Measure__c,
                    qtyIssue: detail.Quantity_Issued__c,
                    currentLocation: detail.Current_Location__c,
                    currentLocationName: detail.Current_Location__r?.Name || '',
                    locationNumber: detail.Location_Number__c,
                    qtyShort: detail.Quantity_Shortage__c,
                    comment: detail.Comment__c,
                    status: detail.Status__c,
                    isDisablePartItemActions: detail.Status__c === 'Complete',
                    isReadOnly: true,
                    isEditing: isAnyEditableFieldEmpty,
                    isEditQtyRequired: isAnyEditableFieldEmpty
                };
            });

            this.isLoad = true;
        } else if (error) {
            this.isLoad = true;
            console.error('Wire Error:', JSON.stringify(error));
        }
    }

    handleMTRFormChange(event) {
        const field = event.target.dataset.field;

        // For record-picker, always use recordId
        const recordId = event.detail?.recordId;
        const value = recordId || event.target.value;

        // Update MTR field
        this.materialTransferRequest[field] = value;
        console.log('materialTransferRequest after change: ', JSON.stringify(this.materialTransferRequest));
        // When Job Order changes
        if (field === 'Job_Order__c') {
            this.materialTransferRequest.Job_Order__c = recordId;

            // Clear existing part selections
            this.partDetails = this.partDetails.map(row => ({
                ...row,
                partNumberId: null,
                partNumberName: '',
                invItemMaster: null,
                partDescription: '',
                uom: '',
                qtyOnHand: null,
                itemCost: null,
                currentLocation: null,
                locationNumber: '',
                qtyRequired: null,
                qtyIssue: null,
                qtyShort: null,
                comment: '',
                status: null
            }));

            // Fetch Part Numbers related to selected Work Order
            // this.loadPartNumbersForWorkOrder(recordId);
        }
    }

          
    // Get Part Numbers for selected Work Order
    // loadPartNumbersForWorkOrder(workOrderId) {
    //     console.log('workOrderId: ', workOrderId);
    //     if (!workOrderId) {
    //         // this.partOptions = [];
    //         this.partIds = [];
    //         return;
    //     }

    //     getPartNumbersForWorkOrder({ workOrderId : workOrderId })
    //     .then(result => {    
    //         // No part items found
    //         if (!result || result.length === 0) {
    //             this.partOptions = [{
    //                 label: 'No part items found',
    //                 value: 'NO_PARTS',
    //                 disabled: true
    //             }];
    //             return;
    //         }
            
    //         this.partIds = result.map(item => item.Id);
    //         // Get part options
    //         // this.partOptions = result.map(item => ({
    //         //     label: item.Name,
    //         //     value: item.Id
    //         // }));
    //     })
    //     .catch(error => {
    //         console.error('Error loading part numbers', JSON.stringify(error));
    //         this.showToast( 'Error', 'Failed to load Part Numbers for the selected Work Order.', 'error');
    //     });
    // }

    // Type radio handler
    handleTypeChange(event) {
        const value = event.target.value;

        // Update radio flags
        this.setTypeRadioFlags(value);
        this.materialTransferRequest.Type__c = value;
    }

    // logic for setting type radio buttons
    setTypeRadioFlags(typeValue) {
        this.isProduction  = typeValue === 'Production';
        this.isEngineering = typeValue === 'Engineering';
        this.isRepair      = typeValue === 'Repair';
    }

    // Action Required radio handler
    handleRadioChange(event) {
        const value = event.target.value;

        // Update radio flags
        this.setActionRequiredRadioFlags(value);
        this.materialTransferRequest[event.target.dataset.field] = value;
    }

    // Logic for setting action required radio buttons
    setActionRequiredRadioFlags(actionRequiredValue){
        this.isIssue = actionRequiredValue === 'Issue';
        this.isScrap = actionRequiredValue === 'Scrap';
        this.isReturnToStock = actionRequiredValue === 'Return to Stock';
    }

    // Add new row
    addRow() {
        this.partDetails = [...this.partDetails, this.createEmptyRow()];
    }

    async removeRow(event) {

        const idToRemove = event.target.dataset.id;

        const row = this.partDetails.find(r => r.id == idToRemove);

        // If record does NOT exist in Salesforce (no Id)
        if (!row || !row.partNumberId) {

            // Just remove from UI (no confirmation needed)
            this.partDetails = this.partDetails.filter(r => r.id != idToRemove);
            return;
        }

        // If record exists in Salesforce then Ask confirmation
        const confirmed = await LightningConfirm.open({
            message: 'Are you sure you want to delete this part item?',
            variant: 'header',
            label: 'Confirm Delete',
            theme: 'warning'
        });

        if (!confirmed) {
            return;
        }

        try {
            await deleteMaterialTransferRequestDetails({ detailIds: [row.partNumberId]});
            // Remove from UI after successful delete
            this.partDetails = this.partDetails.filter(r => r.id != idToRemove);
            this.showToast('Success', 'Part item deleted successfully', 'success');

        } catch (error) {
            console.error('Error deleting:', error);
        }
    }


    // This method is used to add part items in the rows and also it will populate their syetem generated values
    handlePartNumber(event) {
        const rowId = Number(event.target.dataset.id);
        const recordId = event.detail?.recordId;
        const selectedRecordId = recordId || event.detail.value;
       
        if (!rowId || !selectedRecordId) {
            console.warn('Row ID or Selected Record ID missing.');
            return;
        }

        getItemDetails({ engineeringItemMasterId: selectedRecordId })
            .then(result => {
                console.log('result : ', JSON.stringify(result));
                // Get item details
                const item = result.item;
                
                this.partDetails = this.partDetails.map(row => {
                    if (row.id !== rowId) return row;

                    return {
                        ...row,

                        partNumberName: item?.Name ?? '',
                        invItemMaster: item?.Id ?? '',

                        partDescription: item?.rstk__icitem_descr__c ?? '',
                        uom: item?.rstk__icitem_invuom__r?.Name ?? '',
                        qtyOnHand: item?.rstk__icitem_icitemcst__r?.rstk__icitemcst_qtyoh__c ?? 0,
                        itemCost: item.rstk__icitem_icitemstd__r?.rstk__icitemstd_stducsttot__c ?? 0,
                        currentLocation: result.locationId ?? '',
                        locationNumber: result.locationNumber ?? '',
                    };
                });
            })
            .catch(error => {
                console.error('Error 4: ', JSON.stringify(error));
            });
    }

    // This is used to get data from html to js to save the user data
    handleTableInput(event) {
        const id = Number(event.target.dataset.id);
        const field = event.target.dataset.field;
        let value;

        if(event.detail && event.detail.recordId){
            value = event.detail.recordId;
        } else{
            value = event.target.type === 'number' ? (event.target.value === '' ? null : Number(event.target.value)) : event.detail.value;
        }
        this.partDetails = this.partDetails.map(row => {
            return row.id === id
                ? { ...row, [field]: value }
                : row;
        });
    }

    // Edit the fields for existing part items
    handleEditRow(event) {
        console.log('Edit Row Event : ', JSON.stringify(event));
        const rowId = Number(event.target.dataset.id);
        this.partDetails = this.partDetails.map(row => ({
            ...row,
            isEditing: row.id === rowId,
            isEditQtyRequired: row.id === rowId && (this.isRequesterUser || this.isAdmin)
        }));
    }

    // Save button to create the material transfer request  and part items record
    handleSaveForRequester() {

        // Call method
        this.upsertMaterialTransferRequest('In Progress');

        // After click on save button, all rows will be read-only
        this.partDetails = this.partDetails.map(row => ({
            ...row,
            isEditing: false,
            isAnyEditableFieldEmpty: false
        }));
    }

    // Submit for Approval button
    handleSubmitForApproval() {
        // Prevent submission if status is already 'Ready for Process'
        if(this.materialTransferRequest.Status__c == 'Ready for Process'){
            this.showToast('Info', 'This request already ready for process', 'info');
            return;
        }

        // Prevent submission if status is 'Complete'
        if(this.materialTransferRequest.Status__c == 'Complete'){
            this.showToast('Info', 'This request is already completed, Do not process again', 'info');
            return;
        }

        if (this.materialTransferRequestId) {
            submitForApproval({ materialTransferRequestId: this.materialTransferRequestId })
            .then(() => {
                this.showToast('Success', 'Material Transfer Request submitted for approval', 'success');
                this.isLoad = false;
                refreshApex(this.materialTransferRequestWireResult);
                this.isLoad = true;
            })
            .catch(error => {
                console.error('Error 5 : ' + JSON.stringify(error));
                this.showToast('Error', error.body.message, 'error');
            });
        } 
    }
   
    // Call method to create and update the records
    upsertMaterialTransferRequest(statusValue) {

        // Validation for Type and action required
        if(!this.materialTransferRequest.Type__c ){
            this.showToast('Error', 'Select the type', 'error');
            return;
        }

        if(!this.materialTransferRequest.Action_Required__c ){ 
            this.showToast('Error', 'Select the action required', 'error');
            return;
        }

        // Validation for add job order
        if(!this.materialTransferRequest.Job_Order__c && this.materialTransferRequest.Action_Required__c != 'Scrap'){
            this.showToast('Error', 'Add the Job Order', 'error');
            return;
        }

        // Prevent requester from updating if status is not 'In Progress'
        if(this.isRequesterUser && this.materialTransferRequest != null && (this.materialTransferRequest.Status__c == 'Ready for Process' || this.materialTransferRequest.Status__c == 'Waiting for Approval' || this.materialTransferRequest.Status__c == 'Complete' )){
            this.showToast('Info', 'You already submit the record so you can not update it.', 'info');
            return;
        }

        // Function to detect empty rows and those rows should not saved
        const isRowEmpty = (row) => {
            return (
                !row.partNumberId &&
                !row.invItemMaster &&
                !row.partNumberName &&
                !row.qtyRequired &&
                !row.partDescription &&
                !row.itemCost &&
                !row.qtyOnHand &&
                !row.uom &&
                !row.qtyIssue &&
                !row.currentLocation &&
                !row.currentLocationName &&
                !row.locationNumber &&
                !row.qtyShort &&
                !row.comment &&
                !row.status
            );
        };

        // Filter out empty rows
        const filteredRows = this.partDetails.filter(row => !isRowEmpty(row));

        const hasValidRow = filteredRows.some(row => row.partNumberName && row.qtyRequired);

        // Validate that at least one row has both Part Number and Quantity Required
        if (!hasValidRow) {
            this.showToast('Error', 'Please enter a Part Number and Quantity Required.', 'error');
            return;
        }

        // const hasQtyIssue = filteredRows.some(row => row.qtyIssue !== null && row.qtyIssue !== undefined && Number(row.qtyIssue) > 0);
        // if (!hasQtyIssue) {
        //     this.showToast( 'Error', 'Please enter Qty Issue greater than 0', 'error');
        //     return;
        // }

        this.isLoad = false;
        // Call method from apex
        upsertMaterialTransferRequest({materialTransferRequest: this.materialTransferRequest, jsonData: JSON.stringify(filteredRows), statusToSet: statusValue})
        .then(() => {

            this.showToast('Success', 'Material Transfer Request saved successfully', 'success');

            // Publish message to refresh the datatable
            let message = {message: 'refresh-material-transfer-request'};
            publish(this.messageContext, MaterialTransferChannel, message);
            if(this.isModal){
                var saveSuccessEvent = new CustomEvent('savesuccess', {});
                // Call event
                this.dispatchEvent(saveSuccessEvent);
            }
            refreshApex(this.materialTransferRequestWireResult);
            this.isLoad = true; 
        })
        .catch(error => {
            this.isLoad = true; 
            console.error('Error 6 : ' + JSON.stringify(error));

            let errorMessage = 'An unexpected error occurred';

            if (error && error.body) {
                // AuraHandledException & standard Apex errors
                if (typeof error.body.message === 'string') {
                    errorMessage = error.body.message;
                }
                // Page errors
                else if (error.body.pageErrors && error.body.pageErrors.length > 0) {
                    errorMessage = error.body.pageErrors[0].message;
                }
            } else if (error && error.message) {
                errorMessage = error.message;
            }

            this.showToast('Error', errorMessage, 'error');
        });
    }

    // Save by stockroom person
    handleSaveByStockroom(){
        // Call method
        this.upsertMaterialTransferRequest('SAVE_BY_STOCKROOM');

        // After click on save button, all rows will be read-only
        this.partDetails = this.partDetails.map(row => ({
            ...row,
            isEditing: false,
            isEditQtyRequired: false,
        }));
        this.isStockroomSaved = true;
    }

    // Submit for Processing
    handleSubmitForProcessing() {

        // Prevent submission if status is 'Waiting for Approval' or 'Complete'
        if(this.materialTransferRequest.Status__c == 'Waiting for Approval'){
            this.showToast('Info', 'This request is under approval.', 'info');
            return;
        }

        // Prevent submission if already completed
        if(this.materialTransferRequest.Status__c == 'Complete' && this.materialTransferRequest.Completed__c == 'Yes'){
            this.showToast('Info', 'This request is already completed, Do not process again', 'info');
            return;
        }

        //  At least one part must be Ready for Processing
        const hasReadyForProcessing = this.partDetails?.some(row => row.status === 'Ready for Processing');
        if (!hasReadyForProcessing) {
            this.showToast('Error', 'At least one part item must be in "Ready for Processing" status.','error');
            return;
        }

        // Call Method
        submitForProcessing({materialTransferRequestId : this.materialTransferRequestId })
        .then(() => {
            this.showToast('Success', 'Material Transfer Request is Processing', 'success');
            this.isLoad = false;
            refreshApex(this.materialTransferRequestWireResult);
            this.isLoad = true;
        })
        .catch(error => {
            console.error('Error 7 : ' + JSON.stringify(error));
            const message = error?.body?.message || error?.message || 'Something went wrong. Please contact your administrator.';
            this.showToast('Error', message, 'error');
        });
    }

    // Handle mark as completed
    handleMarkAsCompleted(){
        // Prevent submission if status is 'Waiting for Approval' or 'Complete'
        if(this.materialTransferRequest.Status__c == 'Waiting for Approval'){
            this.showToast('Info', 'This request is under approval.', 'info');
            return;
        }

        // Prevent marking as completed if status is 'Waiting for Approval'
        if(this.materialTransferRequest.Status__c == 'Complete' && this.materialTransferRequest.Completed__c == 'Yes'){
            this.showToast('Info', 'This request is already completed.', 'info');
            return;
        }

        if (!this.partDetails || this.partDetails.length === 0) {
            this.showToast('Error', 'No part items found to complete.', 'error' );
            return;
        }

        // All part items must be Complete
        const allCompleted = this.partDetails.every( row => row.status === 'Complete');
        if(!allCompleted){
            this.showToast('Error', 'All part items must be completed before marking this request as complete.', 'error');
            return;
        }

        // Call Method
        markAsCompleted({materialTransferRequestId : this.materialTransferRequestId})
        .then(() => {
            this.showToast('Success', 'Material Transfer Request has been completed', 'success');
            this.isLoad = false;
            refreshApex(this.materialTransferRequestWireResult);
            this.isLoad = true;
        })
        .catch(error => {
            console.error('Error 8 : ' + JSON.stringify(error));
        });
    }

    // Toast message
    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}