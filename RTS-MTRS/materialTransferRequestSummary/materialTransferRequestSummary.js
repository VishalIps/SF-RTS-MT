import { LightningElement, wire, track, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

// Modal pop up method
import PopUpModal from 'c/popUpModal';

// Message Channel
import MaterialTransferChannel from '@salesforce/messageChannel/MaterialTransferChannel__c';
import {MessageContext, subscribe} from 'lightning/messageService';

import getMaterialTransferRequestAndDetails from '@salesforce/apex/MaterialTransferRequestSummaryController.getMaterialTransferRequestAndDetails';
import deleteMaterialTransferRequest from '@salesforce/apex/MaterialTransferRequestSummaryController.deleteMaterialTransferRequest';
import getUserVisibilityFromPublicGroups from '@salesforce/apex/MaterialTransferRequestFormController.getUserVisibilityFromPublicGroups';

export default class MaterialTransferRequestSummary extends LightningElement {

    // =============================
    // Properties
    // =============================
    subscription = null;
 
    @wire(MessageContext)
    messageContext;
    modalData = {};

    materialTransferRequests = []; // This variable is used to store the material transfer request records
    filterData = {}; // List to add variable for filter
    showRecordFilter = false;
    
    isLoad = false; // This variable is used to show spinner until data is loaded in datatable
    isAdmin; // User
    isStockroomUser;
    isApprovals;

    lightningDataTableTarget;   // This variable is used to store the lightning datatable element
    rowLimit = 50;
    rowOffSet = 0;
    isRefreshTable = true;

    // This variables are used to filter record in datatable
    status = ['In Progress', 'Ready for Process', 'Waiting for approval']; 

    // This variable is used to show filter of status
    allStatusOptions = [
        {label: 'In Progress', value:'In Progress'},
        {label: 'Ready for Process', value:'Ready for Process'},
        {label: 'Waiting For Approval', value:'Waiting for approval'},
        {label: 'Complete', value:'Complete'},
    ]; 

    // Stockroom users should NOT see "In Progress" status in filter
    get statusOptions() {
        if (this.isStockroomUser && !this.isAdmin) {
            return this.allStatusOptions.filter(
                option => option.value !== 'In Progress'
            );
        }

        // Admin & Requester see all
        return this.allStatusOptions;
    }
    
    get hideNewMTRButton() {
        // Only show "New MTR" button to users who are not stockroom users or are approval users
        return this.isStockroomUser;
    }

    // =============================
    // Datatable Columns
    // =============================
    
    // Row level delete action
    actions = [
        { label: 'Delete', name: 'delete' },
    ];

    // Columns for datatable
    columns = [
        {label: 'MTID', fieldName: 'formUrl', type: 'url',
            typeAttributes: {
                label: { fieldName: 'Name' },
                target: '_blank'
            }
        },
        { label: 'Requisitioned By', fieldName: 'requisitionedByUrl', type: 'url',
            typeAttributes: {
                label: { fieldName: 'requisitionedByName' },
                tooltip: { fieldName: 'Name' },
                target: '_blank'
            }
        },
        { label: 'Submit Date', fieldName: 'Submit_Date__c', type: 'date', 
            typeAttributes:{
                year: "numeric",
                month: "long",
                day: "2-digit"
            }
        },
        { label: 'Job Order', fieldName: 'jobOrderUrl', type: 'url',
            typeAttributes: {
                label: { fieldName: 'jobOrderName' },
                tooltip: { fieldName: 'name' },
                target: '_blank'
            }
        },
        { label: 'Completed Date', fieldName: 'Date_Completed__c', type: 'date', 
            typeAttributes:{
                year: "numeric",
                month: "long",
                day: "2-digit"
            }
        },
        { label: 'Status', fieldName: 'Status__c' },
        {   label: 'Action',
            type: 'action',
            fixedWidth:'30px',
            typeAttributes: { rowActions: this.actions },
        }
    ];

    // This method is used to get user visibility from public groups
    @wire(getUserVisibilityFromPublicGroups)
    wiredUserVisibility({ data, error }) {
        if (data) {
            this.isAdmin = data.isAdmin;
            this.isStockroomUser = data.isStockroom;
            this.isApprovals = data.isApprovals;
        } else if (error) {
            console.error('Error 1 '+JSON.stringify(error));
        }
    }

    // Lifecycle hook
    connectedCallback() {
        this.handleSubscribe();
        this.fetchMaterialTransferRequestAndDetails();
    }

    // =============================
    // This method is used to get material transfer request and details
    // =============================

    fetchMaterialTransferRequestAndDetails() {

        this.isLoad = false;

        // Reset pagination
        this.rowOffSet = 0;
        this.enableInfiniteLoading = true;
        this.materialTransferRequests = []; //Clear old data

        this.filterData = {
            status: this.status
        };

        getMaterialTransferRequestAndDetails({ filterData: JSON.stringify(this.filterData), limitSize: this.rowLimit, offset: this.rowOffSet})
        .then(result => {
            this.processRecords(result);
            this.isLoad = true;
        })
        .catch(error => {
            this.isLoad = true;
            console.error(error);
            this.showToast('Error', error.body?.message, 'error');
        });
    }

    // =============================
    // Infinite Loading
    // =============================
    loadMoreData(event) {

        if (!this.enableInfiniteLoading) return;

        const target = event.target;
        target.isLoading = true;

        this.rowOffSet += this.rowLimit;

        getMaterialTransferRequestAndDetails({ filterData: JSON.stringify(this.filterData), limitSize: this.rowLimit, offset: this.rowOffSet})
        .then(result => {
            if (result.length < this.rowLimit) {
                this.enableInfiniteLoading = false;
            }
            this.processRecords(result);
        })
        .catch(error => {
            console.error(error);
            this.showToast('Error', error.body?.message, 'error');
        })
        .finally(() => {
            target.isLoading = false;
        });
    }

     // =============================
    // Prepare Records
    // =============================
    processRecords(data) {

        if (!data || data.length === 0) {
            this.enableInfiniteLoading = false;
            return;
        }

        const updated = data.map(item => ({
            ...item,
            formUrl: '/lightning/n/Material_Transfer_Summary_Form?c__recordId=' + item.Id,
            jobOrderName: item.Job_Order__r?.Name || '',
            jobOrderUrl: item.Job_Order__c ? '/' + item.Job_Order__c : '',
            requisitionedByName: item.Requisitioned_By__r?.Name || '',
            requisitionedByUrl: item.Requisitioned_By__c ? '/' + item.Requisitioned_By__c : ''
        }));

        this.materialTransferRequests = [...this.materialTransferRequests, ...updated];
    }

    /*
    This subcribe method is used to get values from publisher.
    */
    handleSubscribe(){
        if(this.subscription){
            return;
        }
        this.subscription = subscribe(this.messageContext, MaterialTransferChannel, (message) => {
            let publisherMessage = message.message;
            if(publisherMessage == 'refresh-material-transfer-request'){
                this.fetchMaterialTransferRequestAndDetails();
            }
        });
    }

    /*
    This method is used to show hide record filter.
    */
    handleRecordFilterVisibility(){
        this.showRecordFilter = !this.showRecordFilter;

        this.statusOptions.forEach(optionInfo => {
            optionInfo.selected = (optionInfo.value == this.status);
        });
    }

    // Handle Status filter change
    handleStatusFilter(event){
        this.status = event.target.value;
    }
    
    // This method is used to apply filter
    applyFilterChange(){
        this.showRecordFilter = false;
        this.fetchMaterialTransferRequestAndDetails()
    }

    /*
    This method used to create new material request form
    */
    handleNewMaterialTransferRequest(){
        // To prepare modal data to for message channel
        this.counter = this.counter + 1;
        this.modalData ={};
        this.modalData.counter = this.counter;
        this.modalData.componentName = "materialTransferRequestForm";
        this.modalData.header = "Material Transfer Request Form";
        PopUpModal.open({
            size: 'large',
            modalData : this.modalData,
        });
    }

    /*
    This method used to handle row level action
    */
    handleRowAction(event) {
        const actionName = event.detail.action.name;
        const row = event.detail.row;
        if (actionName === 'delete') {
            if (row.Status__c == 'Complete') {
                this.dispatchEvent(
                    new ShowToastEvent({
                        title: 'Action Not Allowed',
                        message: 'You can not delete the record',
                        variant: 'warning'
                    })
                );
                return;
            }
            //Call method to delete record
            this.deleteMaterialTransferRequest(row.Id);
        }
    }

    /*
    This method used to delete the record
    */
    deleteMaterialTransferRequest(rowId){
        deleteMaterialTransferRequest({mtrId : rowId})
        .then(result => {
            this.showToast('Success', 'Form deleted successfully', 'success');

            // Re-fetch and load the updated data
            this.fetchMaterialTransferRequestAndDetails();
        })
        .catch(error => {
            this.showToast('Error', error.body, 'error', 'dismissible');
            console.error("Error  4 "+JSON.stringify(error));
        })
    }

    /*
    This method used to show Message
    */
    showToast(title, message, variant, mode){
        const evt = new ShowToastEvent({
            title: title,
            message: message,
            variant: variant,
            mode: mode
        });
        this.dispatchEvent(evt);
    }
}