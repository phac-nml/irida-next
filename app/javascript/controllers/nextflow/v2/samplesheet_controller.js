import { Controller } from "@hotwired/stimulus";
import {
  createHiddenInput,
  formDataToJsonParams,
  normalizeParams,
} from "utilities/form";
import { FIELD_CLASSES } from "utilities/styles";
import { focusWhenVisible } from "utilities/focus";
import { announce } from "utilities/live_region";
import merge from "deepmerge";

export default class extends Controller {
  static targets = [
    "tableBody",
    "submit",
    "error",
    "errorMessage",
    "errorList",
    "form",
    "formFieldError",
    "samplesheetMessagesContainer",
    "submissionSpinner",
    "samplesheetSpinner",
    "updateSamplesSpinner",
    "samplesheetProperties",
    "fileAttributes",
    "trTemplate",
    "thTemplate",
    "tdTemplate",
    "sampleIdentifierTemplate",
    "dropdownTemplate",
    "fileTemplate",
    "metadataTemplate",
    "textInputTemplate",
    "previousBtn",
    "nextBtn",
    "pageNum",
    "dataPayload",
    "filter",
    "paginationTemplate",
    "paginationContainer",
    "emptyState",
    "metadataHeaderForm",
    "filterClearButton",
    "filterSearchButton",
    "updateSamplesCheckbox",
    "updateSamplesLabel",
    "sampleAttributes",
    "samplesheetParamsFormTemplate",
    "samplesheetReadyTemplate",
    "ariaLive",
  ];

  static values = {
    dataMissingErrorOne: { type: String },
    dataMissingErrorOther: { type: String },
    formError: { type: String },
    formErrorSummaryTitleOne: { type: String },
    formErrorSummaryTitleOther: { type: String },
    url: { type: String },
    noSelectedFile: { type: String },
    nameMissing: { type: String },
    errorFormat: { type: String },
    errorBlank: { type: String },
    allowedToUpdateSamplesString: { type: String },
    notAllowedToUpdateSamplesString: { type: String },
    processingError: { type: String },
    loadingCompleteAnnouncement: { type: String },
  };

  static outlets = ["selection"];

  #metadata_parameter_updated_state = [
    "ring-2",
    "ring-primary-500",
    "dark:ring-primary-600",
  ];

  #columnNames;
  #requiredColumns = [];

  // pagination page params
  #currentPage;
  #lastPage;

  // sample data within the samplesheet is centered around which index they're at.
  // Main use case for having an array of sample indexes is for filtering,
  // where we can easily access samples via a wide range of indexes when the sample list is filtered down
  #currentSampleIndexes = [];

  #filterableColumns = [];
  #totalSamples;

  // samplesheetProperties contains all the parameters of each field type to the associated pipeline
  #samplesheetProperties;

  // samplesheetAttributes contains the specific sample values for table rendering and form submission
  #samplesheetAttributes;

  // sample data is contained within a nested object, so we'll extract the sample_ids from the object and utilize
  // allSampleIds array for indexes on the samplesheet table
  #allSampleIds;

  // samplesheetAttributes will contain the file global IDs, however we still require the file IDs and filenames for
  // the file_selector when users want to change the selected file, which will be contained in fileAttributes
  #fileAttributes;

  // tracks filter state of search/clear buttons on filter
  #filterEnabled = false;

  #queuedMetadataChanges = {};

  #samplesheetReady = false;
  #allowedToUpdateSamples;

  // current sample 'indexes' present on table, used by metadata and table loading
  #startingIndex;
  #lastIndex;

  #selectedSamples;
  #chunkedSelectedSamples;

  // to prevent submitting all the sample chunks at once, we'll keep a counter and as the chunked requests connect
  // the counter will be updated until the number of counters === chunkedSamples.length
  #currentChunkedCounter = 0;

  // fallback in case fetching samples failed
  #sampleAttributesRequestFailed = false;

  // tracks metadata values manually added by the user
  #userEditedMetadata = {};

  connect() {
    this.#updateMetadataColumnHeaderNames();
    this.element.setAttribute("data-controller-connected", "true");
  }

  #processSamplesheetAttributes() {
    this.sampleAttributesTargets.forEach((sampleAttributesTarget) => {
      const dataAttributes = sampleAttributesTarget.dataset;
      const sampleAttributes = JSON.parse(
        /* v8 ignore next -- defensive: the server always provides data-sample-attributes */
        dataAttributes.sampleAttributes || "{}",
      );
      Object.assign(this.#samplesheetAttributes, sampleAttributes);

      const allowedToUpdateSamples = JSON.parse(
        /* v8 ignore next -- defensive: the server always provides data-allowed-to-update-samples */
        dataAttributes.allowedToUpdateSamples || "false",
      );

      if (this.#allowedToUpdateSamples && !allowedToUpdateSamples) {
        this.#allowedToUpdateSamples = false;
      }
      sampleAttributesTarget.remove();
    });
  }

  #processFileAttributes() {
    this.fileAttributesTargets.forEach((fileAttributeTarget) => {
      Object.assign(
        this.#fileAttributes,
        JSON.parse(fileAttributeTarget.innerHTML),
      );
      fileAttributeTarget.remove();
    });
  }

  #processSamplesheet() {
    this.#setSamplesheetParametersAndData();
    this.#disableProcessingState();
    this.#changeSamplesheetToReadyState();
  }

  #changeSamplesheetToReadyState() {
    this.#samplesheetReady = true;
    const metadataChanges = { ...this.#queuedMetadataChanges };
    if (Object.keys(metadataChanges).length > 0) {
      this.#submitMetadataChange(metadataChanges);
      this.#queuedMetadataChanges = {};
    }
    this.#addLoadingCompleteMessage();
  }

  #addLoadingCompleteMessage() {
    this.#clearMessagesContainer();

    const samplesheetReadyMessage =
      this.samplesheetReadyTemplateTarget.content.cloneNode(true);
    this.samplesheetMessagesContainerTarget.appendChild(
      samplesheetReadyMessage,
    );
    announce(this.loadingCompleteAnnouncementValue, {
      element: this.ariaLiveTarget,
    });
  }

  #setSamplesheetParametersAndData() {
    this.#totalSamples = Object.keys(this.#samplesheetAttributes).length;
    this.#columnNames = Object.keys(this.#samplesheetProperties);

    // set required columns
    for (const column in this.#samplesheetProperties) {
      // automatically autoloaded into samplesheet
      if (column === "sample") {
        continue;
      }
      if (this.#samplesheetProperties[column]["required"]) {
        this.#requiredColumns.push(column);
      }
    }

    // set initial sample indexes to include all samples
    this.#setCurrentSampleIndexesToAll();

    // specify the available columns for filtering
    this.#setFilterableColumns();

    // setup pagination
    this.#setPagination();
    // render samplesheet table
    this.#loadTableData();
  }

  validateFormInputs(event) {
    if (this.#validateRequiredFormInputs()) {
      this.#disableFormFieldErrorState();
    } else {
      event.preventDefault();
    }
  }

  submitSamplesheet(event) {
    event.preventDefault();
    this.#enableSubmissionState();
    // 50ms timeout allows the browser to update the DOM elements enabling the overlay prior to starting the submission
    setTimeout(() => {
      const requiredFieldsValid = this.#validateRequiredFormInputs({
        focusFirstMissing: true,
      });
      if (!requiredFieldsValid) {
        this.#disableSubmissionState();
        return;
      }

      this.#disableFormFieldErrorState();

      const missingData = this.#validateData();
      if (Object.keys(missingData).length > 0) {
        this.#disableSubmissionState();
        this.#enableMissingDataErrorState(missingData);
      } else {
        this.#disableErrorState();

        this.formTarget.addEventListener(
          "turbo:before-fetch-request",
          (event) => {
            event.detail.fetchOptions.body = JSON.stringify(
              this.#compactFormData(),
            );
            event.detail.fetchOptions.headers["Content-Type"] =
              "application/json";

            event.detail.resume();
          },
          {
            once: true,
          },
        );
        this.formTarget.requestSubmit();
      }
    }, 50);
  }

  #validateData() {
    const missingData = {};
    this.#requiredColumns.forEach((requiredColumn) => {
      for (const sampleId of this.#allSampleIds) {
        if (!this.#retrieveSampleData(sampleId, requiredColumn)) {
          const sample = this.#retrieveSampleData(sampleId, "sample");
          if (sample in missingData) {
            missingData[sample].push(requiredColumn);
          } else {
            missingData[sample] = [requiredColumn];
          }
        }
      }
    });
    return missingData;
  }

  #disableProcessingState() {
    this.submitTarget.disabled = false;
    this.samplesheetSpinnerTarget.remove();
    this.updateSamplesSpinnerTarget.remove();
    /* v8 ignore next -- defensive: the update-samples label target is always rendered in the form */
    if (this.hasUpdateSamplesLabelTarget) {
      const container = this.updateSamplesLabelTarget.parentNode;
      container.classList.remove("hidden");
      container.setAttribute("aria-hidden", false);
      this.updateSamplesLabelTarget.innerHTML = "";
      if (this.#allowedToUpdateSamples) {
        this.updateSamplesLabelTarget.innerText =
          this.allowedToUpdateSamplesStringValue;
        this.updateSamplesCheckboxTarget.disabled = false;
        this.updateSamplesCheckboxTarget.setAttribute("aria-disabled", "false");
      } else {
        this.updateSamplesLabelTarget.innerText =
          this.notAllowedToUpdateSamplesStringValue;
        this.updateSamplesLabelTarget.classList.add("pointer-events-none");
        this.updateSamplesCheckboxTarget.checked = false;
        this.updateSamplesCheckboxTarget.disabled = true;
        this.updateSamplesCheckboxTarget.setAttribute("aria-disabled", "true");
      }
    }
  }

  #enableSubmissionState() {
    this.submitTarget.disabled = true;
    this.submissionSpinnerTarget.classList.remove("hidden");
  }

  #disableSubmissionState() {
    this.submissionSpinnerTarget.classList.add("hidden");
    this.submitTarget.disabled = false;
  }

  #disableErrorState() {
    this.errorTarget.classList.add("hidden");
    this.errorMessageTarget.textContent = "";
    this.#renderErrorList([]);
  }

  #enableMissingDataErrorState(missingData) {
    const items = Object.entries(missingData).map(([sample, columns]) => {
      const item = document.createElement("li");
      const identifier = document.createElement("span");
      identifier.classList.add("font-semibold");
      identifier.textContent = sample;
      item.append(identifier, `: ${columns.join(", ")}`);
      return item;
    });

    const message =
      items.length === 1
        ? this.dataMissingErrorOneValue
        : this.dataMissingErrorOtherValue.replace("%{count}", items.length);

    this.#enableErrorState(message, items);
  }

  #renderErrorList(items) {
    const fragment = document.createDocumentFragment();
    items.forEach((item) => fragment.appendChild(item));
    this.errorListTarget.replaceChildren(fragment);
    this.errorListTarget.classList.toggle("hidden", items.length === 0);
    this.errorListTarget.scrollTop = 0;
  }

  #enableErrorState(message, items = []) {
    this.errorTarget.classList.remove("hidden");
    this.errorMessageTarget.textContent = message;
    this.#renderErrorList(items);
    this.errorMessageTarget.scrollIntoView({
      behavior: "smooth",
      block: "start",
    });
  }

  #enableFormFieldErrorState(entries) {
    this.formFieldErrorTarget.classList.remove("hidden");
    this.#renderFormFieldErrorEntries(entries);
    this.formFieldErrorTarget.scrollIntoView({
      behavior: "smooth",
      block: "start",
    });
    this.#clearMessagesContainer();
  }

  #disableFormFieldErrorState() {
    this.formFieldErrorTarget.classList.add("hidden");
    this.#renderFormFieldErrorEntries([]);
  }

  #renderProcessingError() {
    if (this.hasSamplesheetSpinnerTarget) {
      this.samplesheetSpinnerTarget.remove();
    }
    this.#enableErrorState(this.processingErrorValue);
  }

  #clearMessagesContainer() {
    if (this.hasSamplesheetMessagesContainerTarget) {
      this.samplesheetMessagesContainerTarget.innerHTML = "";
    }
  }

  #setSampleData(sampleId, columnName, value) {
    this.#samplesheetAttributes[sampleId]["samplesheet_params"][columnName] =
      value;
  }

  #retrieveSampleData(sampleId, columnName) {
    return this.#samplesheetAttributes[sampleId]["samplesheet_params"][
      columnName
    ];
  }

  // handles changes to text and dropdown cells
  updateEditableSamplesheetData(event) {
    const sampleId = event.params.sampleId;
    const columnName = event.params.columnName;
    const value = event.target.value;
    this.#setSampleData(sampleId, columnName, value);

    // track metadata value added manually by user
    if (
      Object.hasOwn(this.#userEditedMetadata, columnName) &&
      !this.#userEditedMetadata[columnName].includes(sampleId)
    ) {
      this.#userEditedMetadata[columnName].push(sampleId);
    }
  }

  // handles changes to file cells; triggered by nextflow/file_controller.js
  #updateFileData(files) {
    const sample_id = files["attachable_id"];
    files["files"].forEach((file, index) => {
      this.#fileAttributes[sample_id][file["property"]].attachment_id = file.id;
      this.#fileAttributes[sample_id][file["property"]].filename = file[
        "filename"
      ]
        ? file["filename"]
        : this.noSelectedFileValue;

      this.#samplesheetAttributes[sample_id]["samplesheet_params"][
        file["property"]
      ] = file.global_id;
      this.#updateCell(file["property"], sample_id, "file_cell", index === 0);
    });
  }

  #updateMetadata(metadata, headers) {
    this.#samplesheetAttributes = merge(this.#samplesheetAttributes, metadata);
    for (let i = this.#startingIndex; i < this.#lastIndex; i++) {
      headers.forEach((header) => {
        this.#updateCell(
          header,
          this.#allSampleIds[this.#currentSampleIndexes[i]],
          "metadata_cell",
          false,
        );
      });
    }
  }

  #loadTableData() {
    if (this.#currentSampleIndexes.length > 0) {
      this.emptyStateTarget.classList.add("hidden");
      this.#startingIndex = (this.#currentPage - 1) * 5;
      this.#lastIndex = this.#startingIndex + 5;
      if (
        this.#currentPage == this.#lastPage &&
        this.#currentSampleIndexes.length % 5 != 0
      ) {
        this.#lastIndex =
          (this.#currentSampleIndexes.length % 5) + this.#startingIndex;
      }
      for (let i = this.#startingIndex; i < this.#lastIndex; i++) {
        const sampleId = this.#allSampleIds[this.#currentSampleIndexes[i]];
        const tableRow = this.#generateTableRow();

        this.#columnNames.forEach((columnName) => {
          const cell = this.#generateTableCell(
            columnName,
            sampleId,
            this.#columnNames.indexOf(columnName) == 0,
          );
          switch (this.#samplesheetProperties[columnName]["cell_type"]) {
            case "sample_cell":
            case "sample_name_cell":
              this.#insertSampleContent(cell, columnName, sampleId);
              break;
            case "dropdown_cell":
              this.#insertDropdownContent(
                cell,
                columnName,
                sampleId,
                this.#samplesheetProperties[columnName]["enum"],
              );
              break;
            case "fastq_cell":
            case "file_cell":
              this.#insertFileContent(cell, columnName, sampleId);
              break;
            case "metadata_cell":
              this.#insertMetadataContent(cell, columnName, sampleId);
              break;
            case "input_cell":
              this.#insertTextInputContent(cell, columnName, sampleId);
              break;
          }
          // add cell content to the row
          tableRow.appendChild(cell);
        });
        // add row to tbody once row contains all content
        this.tableBodyTarget.appendChild(tableRow);
      }
    } else {
      this.emptyStateTarget.classList.remove("hidden");
    }
  }

  #generateTableRow() {
    const template = this.trTemplateTarget.content.cloneNode(true);
    const tableRow = template.firstElementChild;
    return tableRow;
  }

  #generateTableCell(columnName, sampleId, headerCell) {
    const template = headerCell
      ? this.thTemplateTarget.content.cloneNode(true)
      : this.tdTemplateTarget.content.cloneNode(true);
    const cell = template.firstElementChild;
    cell.id = `${sampleId}_${columnName}`;
    return cell;
  }

  #insertSampleContent(cell, columnName, sampleId) {
    const sampleContent =
      this.sampleIdentifierTemplateTarget.content.cloneNode(true);

    sampleContent.querySelector("div").textContent = this.#retrieveSampleData(
      sampleId,
      columnName,
    );

    cell.appendChild(sampleContent);
  }

  #insertDropdownContent(cell, columnName, sampleId, options) {
    const name = `${sampleId}_${columnName}`;
    const id = `${sampleId}_${columnName}_dropdown`;

    const dropdownContent = this.dropdownTemplateTarget.content.cloneNode(true);
    const selectNode = dropdownContent.querySelector("select");
    selectNode.setAttribute("aria-label", columnName);
    this.#setDataAttributes(selectNode, name, id, sampleId, columnName);

    for (let j = 0; j < options.length; j++) {
      const option = document.createElement("option");
      option.value = options[j];
      option.textContent = options[j];
      dropdownContent.querySelector("select").appendChild(option);
    }

    dropdownContent.querySelector("select").value = this.#retrieveSampleData(
      sampleId,
      columnName,
    );

    cell.appendChild(dropdownContent);
  }

  #insertFileContent(cell, columnName, sampleId) {
    const fileContent = this.fileTemplateTarget.content.cloneNode(true);
    const fileLink = fileContent.querySelector("a");
    // Build URL parameters
    const params = new URLSearchParams({
      "file_selector[attachable_id]": sampleId,
      "file_selector[attachable_type]": "Sample",
      "file_selector[pattern]": this.#samplesheetProperties[columnName].pattern,
      "file_selector[property]": columnName,
      "file_selector[selected_id]":
        this.#fileAttributes[sampleId][columnName].attachment_id,
      "file_selector[namespace_id]": fileLink.getAttribute("data-namespace-id"),
    });

    // Add required properties
    const requiredProperties = [...this.#requiredColumns];

    // Check if sample column is required
    /* v8 ignore next -- defensive: supported samplesheets always include a required sample column */
    if (this.#samplesheetProperties.sample?.required) {
      requiredProperties.push("sample");
    }

    // Add required properties to params
    requiredProperties.forEach((prop) => {
      params.append("file_selector[required_properties][]", prop);
    });

    // Set link attributes
    const href = `${fileLink.getAttribute("data-base-path")}?${params.toString()}`;
    const linkId = `${sampleId}_${columnName}_file_link`;
    const filename = this.#fileAttributes[sampleId][columnName].filename;
    fileLink.setAttribute("href", href);
    fileLink.id = linkId;
    fileLink.textContent = filename;

    // Append to cell
    cell.appendChild(fileContent);
  }

  #insertMetadataContent(cell, columnName, sampleId) {
    const metadataValue = this.#retrieveSampleData(sampleId, columnName);
    if (
      metadataValue &&
      Object.hasOwn(this.#userEditedMetadata, columnName) &&
      !this.#userEditedMetadata[columnName].includes(sampleId)
    ) {
      const metadataContent =
        this.metadataTemplateTarget.content.cloneNode(true);
      metadataContent.querySelector("span").textContent = metadataValue;
      cell.appendChild(metadataContent);
    } else {
      this.#insertTextInputContent(cell, columnName, sampleId);
    }
  }

  #insertTextInputContent(cell, columnName, sampleId) {
    const textInputContent =
      this.textInputTemplateTarget.content.cloneNode(true);
    const name = `${sampleId}_${columnName}`;
    const id = `${sampleId}_${columnName}_input`;
    const input = textInputContent.querySelector("input");
    const label = textInputContent.querySelector("label");

    this.#setDataAttributes(input, name, id, sampleId, columnName);

    label.setAttribute("for", id);
    label.textContent = name;

    const inputValue = this.#retrieveSampleData(sampleId, columnName);
    if (inputValue) {
      input.value = inputValue;
    }

    cell.appendChild(textInputContent);
  }

  #setDataAttributes(node, name, id, sampleId, columnName) {
    node.setAttribute("name", name);
    node.setAttribute("id", id);
    node.setAttribute(
      "data-nextflow--v2--samplesheet-sample-id-param",
      sampleId,
    );
    node.setAttribute(
      "data-nextflow--v2--samplesheet-column-name-param",
      columnName,
    );
  }

  #setPagination() {
    this.#currentPage = 1;
    this.paginationContainerTarget.innerHTML = "";
    // set last page based on number of samples
    this.#lastPage = Math.ceil(this.#currentSampleIndexes.length / 5);
    // create the page dropdown options if there's more than one page
    if (this.#lastPage > 1) {
      this.paginationContainerTarget.insertAdjacentHTML(
        "beforeend",
        this.paginationTemplateTarget.innerHTML,
      );
      this.#generatePageNumberDropdown();
      this.#verifyPaginationButtonStates();
    }
  }

  previousPage() {
    this.#currentPage -= 1;
    this.pageNumTarget.value = this.#currentPage;
    this.#updatePageData();
  }

  nextPage() {
    this.#currentPage += 1;
    this.pageNumTarget.value = this.#currentPage;
    this.#updatePageData();
  }

  pageSelected() {
    this.#currentPage = parseInt(this.pageNumTarget.value);
    this.#updatePageData();
  }

  #updatePageData() {
    if (this.#lastPage > 1) {
      this.#verifyPaginationButtonStates();
    }
    // delete the table data and reload with new indexes
    this.tableBodyTarget.innerHTML = "";
    this.#loadTableData();
  }

  #verifyPaginationButtonStates() {
    if (this.#currentPage == 1) {
      this.previousBtnTarget.disabled = true;
      this.nextBtnTarget.disabled = false;
    } else if (this.#currentPage == this.#lastPage) {
      this.previousBtnTarget.disabled = false;
      this.nextBtnTarget.disabled = true;
    } else {
      this.previousBtnTarget.disabled = false;
      this.nextBtnTarget.disabled = false;
    }
  }

  #generatePageNumberDropdown() {
    // page 1 is already added by default
    for (let i = 2; i < this.#lastPage + 1; i++) {
      const option = document.createElement("option");
      option.value = i;
      option.innerHTML = i;
      this.pageNumTarget.appendChild(option);
    }
  }

  #updateCell(columnName, sampleId, cellType, focusCell) {
    const cell = document.getElementById(`${sampleId}_${columnName}`);
    if (cell) {
      cell.innerHTML = "";
      if (cellType == "file_cell") {
        this.#insertFileContent(cell, columnName, sampleId);
      } else {
        this.#insertMetadataContent(cell, columnName, sampleId);
      }
      if (focusCell) {
        cell.firstElementChild.focus();
      }
    }
  }

  #setCurrentSampleIndexesToAll() {
    this.#currentSampleIndexes = [
      ...Array(Object.keys(this.#allSampleIds).length).keys(),
    ];
  }

  // when filtering samples, we will add the indexes of samples that fit the filter into the #currentSampleIndexes array.
  // we can then easily access each sample's data via its index and still paginate in pages of 5
  filter() {
    // 50ms timeout allows the browser to update the DOM elements enabling the overlay prior to starting the filtering process
    setTimeout(() => {
      if (this.filterTarget.value) {
        this.#filterEnabled = true;
        this.#currentSampleIndexes = [];
        for (let i = 0; i < this.#totalSamples; i++) {
          for (let j = 0; j < this.#filterableColumns.length; j++) {
            if (
              this.#samplesheetAttributes[this.#allSampleIds[i]][
                "samplesheet_params"
              ][this.#filterableColumns[j]]
                .toLowerCase()
                .includes(this.filterTarget.value.toLowerCase())
            ) {
              this.#currentSampleIndexes.push(i);
              break;
            }
          }
        }
      } else {
        this.#filterEnabled = false;
        // reset table to include all samples if filter is empty
        this.#setCurrentSampleIndexesToAll();
      }

      this.#setPagination();
      this.#updatePageData();
      this.#updateFilterButtons();
      focusWhenVisible(this.filterTarget);
    }, 50);
  }

  clearFilter() {
    this.filterTarget.value = "";
    this.filter();
  }

  #updateFilterButtons() {
    if (this.#filterEnabled) {
      this.filterClearButtonTarget.classList.remove("hidden");
      this.filterSearchButtonTarget.classList.add("hidden");
    } else {
      this.filterClearButtonTarget.classList.add("hidden");
      this.filterSearchButtonTarget.classList.remove("hidden");
    }
  }
  // check samplesheet properties for sample and sample_name and add them as filterable if present
  #setFilterableColumns() {
    /* v8 ignore next -- defensive: samplesheet properties always include the sample column */
    if (Object.hasOwn(this.#samplesheetProperties, "sample")) {
      this.#filterableColumns.push("sample");
    }

    /* v8 ignore next -- defensive: samplesheet properties always include the sample_name column */
    if (Object.hasOwn(this.#samplesheetProperties, "sample_name")) {
      this.#filterableColumns.push("sample_name");
    }
  }

  handleMetadataSelection(event) {
    const metadataSamplesheetColumn = event.target.getAttribute(
      "data-metadata-header",
    );
    const metadataField = event.target.value;
    const metadataParameter = document.querySelector(
      `input[data-metadata-header-name="${metadataSamplesheetColumn}"]`,
    );

    // updates parameter below samplesheet if it exists
    if (metadataParameter) {
      metadataParameter.value = metadataField;
      metadataParameter.classList.add(
        ...this.#metadata_parameter_updated_state,
      );

      setTimeout(() => {
        metadataParameter.classList.remove(
          ...this.#metadata_parameter_updated_state,
        );
      }, 1000);
    }

    // for large sample batches, users will be able to select metadata headers prior to the samplesheet loading in
    // we will add those changes to the #queuedMetadataChanges object, and that will be submitted once
    // the samplesheet is ready
    if (this.#samplesheetReady) {
      this.#submitMetadataChange({
        [metadataSamplesheetColumn]: metadataField,
      });
      // reset metadata manually added by user
      this.#userEditedMetadata[metadataSamplesheetColumn] = [];
    } else {
      this.#queuedMetadataChanges[metadataSamplesheetColumn] = metadataField;
    }
  }

  #updateMetadataColumnHeaderNames() {
    // Update the values for the fields under 'The column header names of the metadata columns'

    const metadataSamplesheetColumns = this.element.querySelectorAll(
      ".metadata_field-header",
    );

    if (metadataSamplesheetColumns.length > 0) {
      metadataSamplesheetColumns.forEach((metadataSamplesheetColumn) => {
        const columnName = metadataSamplesheetColumn.getAttribute(
          "data-metadata-header",
        );
        const metadataField = metadataSamplesheetColumn.value;

        const metadataParameter = this.element.querySelector(
          `input[data-metadata-header-name="${columnName}"]`,
        );

        if (metadataParameter && metadataParameter.value !== metadataField) {
          metadataParameter.value = metadataField;
        }
        this.#userEditedMetadata[columnName] = [];
      });
    }
  }

  #appendInputsToMetadataForm(metadataFormContent, metadataParams) {
    // add turbo_stream, which metadata column and the selected metadata field inputs
    const formInputValues = [
      {
        name: "format",
        value: "turbo_stream",
      },
      {
        name: "metadata_fields",
        value: JSON.stringify(metadataParams),
      },
      {
        name: "sample_ids",
        value: this.#allSampleIds,
      },
    ];

    const form = metadataFormContent.querySelector("form");
    formInputValues.forEach((inputValue) => {
      form.appendChild(this.#createMetadataFormInput(inputValue));
    });

    return metadataFormContent;
  }

  #submitMetadataChange(metadataParams) {
    const metadataFormContent =
      this.metadataHeaderFormTarget.content.cloneNode(true);

    const filledMetadataForm = this.#appendInputsToMetadataForm(
      metadataFormContent,
      metadataParams,
    );
    this.element.appendChild(filledMetadataForm);

    this.element.lastElementChild.addEventListener(
      "turbo:before-fetch-request",
      (event) => {
        event.detail.fetchOptions.body = JSON.stringify(
          formDataToJsonParams(new FormData(this.element.lastElementChild)),
        );
        event.detail.fetchOptions.headers["Content-Type"] = "application/json";

        event.detail.resume();
      },
      {
        once: true,
      },
    );

    this.element.lastElementChild.requestSubmit();
    this.element.lastElementChild.remove();
  }

  #createMetadataFormInput(inputValue) {
    const input = document.createElement("input");
    input.setAttribute("name", inputValue["name"]);
    input.setAttribute("value", inputValue["value"]);
    input.setAttribute("type", "hidden");
    return input;
  }

  #compactFormData() {
    const compactFormData = new FormData(this.formTarget);

    const params = formDataToJsonParams(compactFormData);
    params["workflow_execution"]["samples_workflow_executions_attributes"] =
      Object.values(this.#samplesheetAttributes);
    return params;
  }

  #validateRequiredFormInputs({ focusFirstMissing = false } = {}) {
    const requiredFields = this.formTarget.querySelectorAll(
      "[aria-required='true'], input[type='hidden'][data-required='true']",
    );

    const missingEntries = [];

    requiredFields.forEach((field) => {
      let message = null;
      if (field.value.trim() === "") {
        message = this.#formatRequiredFieldErrorMessage(
          this.#requiredFieldLabel(field),
        );
        missingEntries.push({
          message,
          hiddenField: field.type === "hidden",
          targetId:
            field.type === "hidden"
              ? this.#fileSelectorLink(field)?.id
              : field.id,
        });
      }
      this.#setRequiredFieldErrorState(field, message);
    });

    if (missingEntries.length === 0) {
      return true;
    }

    const shouldFocusFirstMissing =
      focusFirstMissing ||
      (missingEntries.length === 1 && missingEntries[0].hiddenField);
    if (shouldFocusFirstMissing) {
      this.#focusFirstMissingEntry(missingEntries);
    }
    this.#enableFormFieldErrorState(missingEntries);
    return false;
  }

  #focusFirstMissingEntry(entries) {
    const targetId = entries.find((entry) => entry.targetId)?.targetId;
    if (!targetId) {
      return;
    }

    const target = this.formTarget.querySelector(`#${CSS.escape(targetId)}`);
    focusWhenVisible(target, { focusOptions: { focusVisible: true } });
  }

  #renderFormFieldErrorEntries(entries) {
    const title = this.formFieldErrorTarget.querySelector("h2");
    const description = this.formFieldErrorTarget.querySelector("p");
    const list = this.formFieldErrorTarget.querySelector("ul");
    if (!title || !description || !list) {
      return;
    }

    title.textContent = this.#formErrorSummaryTitle(entries.length);
    description.textContent = this.formErrorValue;
    list.innerHTML = "";

    entries.forEach((entry) => {
      const item = document.createElement("li");
      const link = document.createElement("a");
      link.className = "font-medium underline underline-offset-2";
      link.textContent = entry.message;
      if (entry.targetId) {
        link.href = `#${entry.targetId}`;
        link.dataset.action = "form-error-summary#focusField";
        link.dataset.formErrorSummaryTargetIdParam = entry.targetId;
      } else {
        link.href = "#";
      }
      item.appendChild(link);
      list.appendChild(item);
    });
  }

  #formErrorSummaryTitle(count) {
    if (count === 1) {
      return this.formErrorSummaryTitleOneValue;
    }

    return this.formErrorSummaryTitleOtherValue.replace(
      "%{count}",
      count.toString(),
    );
  }

  // A null message clears the error state.
  #setRequiredFieldErrorState(field, message) {
    if (field.id === "workflow_execution_name") {
      if (message) {
        this.#addNameFieldErrorState();
      } else {
        this.#removeNameFieldErrorState();
      }
      return;
    }

    // Workflow param controls are styled from aria-invalid. Hidden file inputs are not exposed to
    // assistive technology (and may not carry aria-* attributes), so their selector link is flagged.
    const elements =
      field.type === "hidden" ? [this.#fileSelectorLink(field)] : [field];
    elements.forEach((element) => {
      if (!element) {
        return;
      }
      if (message) {
        element.setAttribute("aria-invalid", "true");
      } else {
        element.removeAttribute("aria-invalid");
      }
    });

    // Inline error text, referenced by the control's aria-describedby
    const fieldError = this.#relatedElement(field, "error");
    if (fieldError) {
      fieldError.querySelector(".grow").textContent = message ?? "";
      fieldError.classList.toggle("hidden", !message);
    }
  }

  #fileSelectorLink(field) {
    return this.#relatedElement(field, "link");
  }

  // Elements rendered alongside a workflow param share its id with a suffix, e.g. `_link` or `_legend`.
  #relatedElement(field, suffix) {
    return this.formTarget.querySelector(
      `#${CSS.escape(`${field.id}_${suffix}`)}`,
    );
  }

  #requiredFieldLabel(field) {
    // Hidden file inputs are labelled by their fieldset legend.
    const label =
      field.type === "hidden"
        ? this.#relatedElement(field, "legend")
        : this.formTarget.querySelector(`label[for='${CSS.escape(field.id)}']`);
    if (!label) {
      return field.name;
    }

    // Drop the required asterisk and its visually hidden text.
    const labelText = label.cloneNode(true);
    labelText
      .querySelectorAll("[aria-hidden='true'], [data-required-indicator]")
      .forEach((node) => node.remove());
    return labelText.textContent.trim();
  }

  #formatRequiredFieldErrorMessage(fieldLabel) {
    // Use replacer functions so `$` sequences in labels aren't treated as special patterns
    return this.errorFormatValue
      .replaceAll("%{attribute}", () => fieldLabel)
      .replaceAll("%{message}", () => this.errorBlankValue);
  }

  #addNameFieldErrorState() {
    const nameError = document.getElementById(
      "workflow_execution_name_error",
    ).lastElementChild;
    const nameErrorSpan = nameError.getElementsByClassName("grow")[0];
    const name = document.getElementById("workflow_execution_name");
    const nameHint = document.getElementById("workflow_execution_name_hint");
    const nameField = document.getElementById("workflow_execution_name_field");

    name.setAttribute("autofocus", true);
    name.setAttribute("aria-invalid", true);
    name.setAttribute("aria-describedBy", "workflow_execution_name_error");
    name.classList.remove(...FIELD_CLASSES["VALID"]);
    name.classList.add(...FIELD_CLASSES["ERROR"]);
    nameError.classList.remove("hidden");
    nameErrorSpan.textContent = this.nameMissingValue;
    nameErrorSpan.classList.add(...FIELD_CLASSES["ERROR_SPAN"]);
    nameHint.classList.add("hidden");
    nameField.classList.add("invalid");
  }

  #removeNameFieldErrorState() {
    const nameError = document.getElementById(
      "workflow_execution_name_error",
    ).lastElementChild;
    const nameErrorSpan = nameError.getElementsByClassName("grow")[0];
    const name = document.getElementById("workflow_execution_name");
    const nameHint = document.getElementById("workflow_execution_name_hint");
    const nameField = document.getElementById("workflow_execution_name_field");

    name.removeAttribute("autofocus", false);
    name.removeAttribute("aria-invalid");
    name.removeAttribute("aria-describedBy");
    name.classList.remove(...FIELD_CLASSES["ERROR"]);
    name.classList.add(...FIELD_CLASSES["VALID"]);
    nameError.classList.add("hidden");
    nameErrorSpan.innerHTML = "";
    nameErrorSpan.classList.remove(...FIELD_CLASSES["ERROR_SPAN"]);
    nameHint.classList.remove("hidden");
    nameField.classList.remove("invalid");
  }

  samplesheetPropertiesTargetConnected() {
    this.#samplesheetProperties =
      this.samplesheetPropertiesTarget.dataset.properties;
    // to prevent browser timeouts on large (10k+) sample requests, samples will be chunked and batched into
    // 1000 sample requests
    if (this.hasSelectionOutlet) {
      this.#selectedSamples = this.selectionOutlet.getOrCreateStoredItems();
      if (this.#selectedSamples.length !== 0) {
        this.#resetAttributes();
        this.#chunkedSelectedSamples = this.#chunkSamples();
        this.#submitSamplesheetParams(this.#currentChunkedCounter);
        return;
      }
    }
    this.#renderProcessingError();
  }

  #resetAttributes() {
    this.#samplesheetAttributes = {};
    this.#fileAttributes = {};
    this.#allowedToUpdateSamples = true;
    this.#sampleAttributesRequestFailed = false;
    this.#currentChunkedCounter = 0;
  }

  // example: a 3000 sample request will be chunked into:
  // [[sample0...sample999], [sample1000...sample1999], [sample2000...sample2999]]
  #chunkSamples() {
    const chunkSize = 1000;
    const chunkedArray = [];
    for (let i = 0; i < this.#selectedSamples.length; i += chunkSize) {
      chunkedArray.push(this.#selectedSamples.slice(i, i + chunkSize));
    }
    return chunkedArray;
  }

  #toJson(formData, index) {
    const params = formDataToJsonParams(formData);
    normalizeParams(
      params,
      "sample_ids[]",
      this.#chunkedSelectedSamples[index],
      0,
    );
    return params;
  }

  #submitSamplesheetParams(index) {
    // a separate form is created for each sample chunk, and a fetch request is made to retrieve the sample data
    const formFragment =
      this.samplesheetParamsFormTemplateTarget.content.cloneNode(true);
    const fragment = document.createDocumentFragment();

    fragment.appendChild(
      createHiddenInput("properties", this.#samplesheetProperties),
    );

    this.element.appendChild(formFragment);

    const form = this.element.lastElementChild;
    form.appendChild(fragment);

    form.addEventListener(
      "submit",
      (event) => {
        event.preventDefault();
        this.#sampleAttributesFetch(form, index);
      },
      { once: true },
    );
    form.requestSubmit();
    form.remove();
  }

  #sampleAttributesFetch(form, index) {
    const formData = new FormData(form);
    fetch(form.action, {
      credentials: "same-origin",
      method: "POST",
      body: JSON.stringify(this.#toJson(formData, index)),
      headers: {
        "Content-Type": "application/json",
        Accept: "text/vnd.turbo-stream.html",
      },
    })
      .then((r) => {
        if (!r.ok) {
          this.#sampleAttributesRequestFailed = true;
          throw new Error(`samplesheet request failed: ${r.status}`);
        }
        return r.text();
      })
      .then((html) => Turbo.renderStreamMessage(html))
      .catch(() => this.#renderProcessingError());
  }

  sampleAttributesTargetConnected() {
    /* v8 ignore next -- defensive: guards a stale chunk target connecting after a failed fetch */
    if (this.#sampleAttributesRequestFailed) return;
    this.#currentChunkedCounter += 1;
    /* v8 ignore next -- scale path: exercised only with >1000 selected samples (multi-chunk batching) */
    if (this.#currentChunkedCounter < this.#chunkedSelectedSamples.length) {
      this.#submitSamplesheetParams(this.#currentChunkedCounter);
    } else {
      this.#samplesheetProperties = JSON.parse(this.#samplesheetProperties);

      // // clear the now unnecessary DOM element
      this.samplesheetPropertiesTarget.remove();
      this.#processSamplesheetAttributes();
      this.#processFileAttributes();

      this.#allSampleIds = Object.keys(this.#samplesheetAttributes);
      if (this.#allSampleIds.length !== this.#selectedSamples.length) {
        this.#renderProcessingError();
      } else {
        this.#processSamplesheet();
      }
    }
  }

  dataPayloadTargetConnected() {
    const payloadType =
      this.dataPayloadTarget.getAttribute("data-payload-type");
    if (payloadType === "metadata") {
      const metadata = JSON.parse(
        this.dataPayloadTarget.getAttribute("data-metadata"),
      );
      const headers = JSON.parse(
        this.dataPayloadTarget.getAttribute("data-headers"),
      );
      this.#updateMetadata(metadata, headers);
    } else if (payloadType === "files") {
      const files = JSON.parse(
        this.dataPayloadTarget.getAttribute("data-files"),
      );
      this.#updateFileData(files);
    }

    this.dataPayloadTarget.remove();
  }
}
