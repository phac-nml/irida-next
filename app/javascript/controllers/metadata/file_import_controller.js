import * as XLSX from "xlsx";

import { Controller } from "@hotwired/stimulus";
import { notifyRefreshControllers } from "utilities/refresh";

const DEFAULT_SAMPLE_COLUMN_HEADERS = [
  "sample_name",
  "sample name",
  "sample",
  "sample_id",
  "sample id",
  "sample_puid",
  "sample puid",
];

const IGNORE_LIST = [
  "sample_name",
  "sample name",
  "sample",
  "sample_id",
  "sample id",
  "sample_puid",
  "sample puid",
  "project id",
  "project_id",
  "project_puid",
  "project puid",
  "created_at",
  "updated_at",
  "last_updated_at",
  "description",
];
export default class extends Controller {
  // Identifies the latest file read so stale results are ignored.
  #fileProcessingToken;

  static outlets = ["sortable-lists--v1--two-lists-selection", "refresh"];
  static targets = [
    "fileInput",
    "sampleIdColumn",
    "metadataColumns",
    "submitButton",
    "error",
  ];

  connect() {
    this.headers = [];
    this.columns = [];
    // Dialog is Turbo-injected; a file picked before connect misses the change event, so handle it here.
    // Call readFile (not #processFile) so subclasses that override readFile run their own logic.
    if (this.hasFileInputTarget && this.fileInputTarget.files.length) {
      this.readFile({ target: this.fileInputTarget });
    }
  }

  changeSampleIDInput(event) {
    const { value } = event.target;
    if (value) {
      this.#enableDialogState();
      this.#sortableListsConnect();
    } else {
      this.resetDialogState();
    }
  }

  readFile(event) {
    this.#processFile(event.target.files);
  }

  #processFile(files) {
    const processingToken = Symbol();
    this.#fileProcessingToken = processingToken;
    this.removeSampleIDInputOptions();
    this.resetDialogState();
    this.disableErrorState();
    if (!files.length) {
      return;
    }

    const reader = new FileReader();
    reader.readAsArrayBuffer(files[0]);

    reader.onload = () => {
      if (this.#fileProcessingToken !== processingToken) {
        return;
      }

      const workbook = XLSX.read(reader.result, { sheetRows: 1 });
      const worksheetName = workbook.SheetNames[0];
      const worksheet = workbook.Sheets[worksheetName];
      this.headers = XLSX.utils.sheet_to_json(worksheet, { header: 1 })[0];
      this.addSampleIDInputOptions();
    };
  }

  removeSampleIDInputOptions() {
    this.#removeInputOptions(this.sampleIdColumnTarget);
    this.#disableTarget(this.sampleIdColumnTarget);
  }

  addSampleIDInputOptions() {
    for (const header of this.headers) {
      const option = document.createElement("option");
      option.value = header;
      option.text = header;
      this.sampleIdColumnTarget.append(option);
    }
    // lower case to test for case insensitivity
    const allHeadersToLowerCase = this.headers.map((header) =>
      String(header).toLowerCase(),
    );
    for (const sampleColumnHeader of DEFAULT_SAMPLE_COLUMN_HEADERS) {
      const sampleIndex = allHeadersToLowerCase.indexOf(sampleColumnHeader);
      if (sampleIndex > -1) {
        this.sampleIdColumnTarget.value = this.headers[sampleIndex];
        this.#enableDialogState();
        this.#sortableListsConnect();
        break;
      }
    }
    this.#enableTarget(this.sampleIdColumnTarget);
  }

  #addMetadataColumns() {
    this.columns = this.headers.filter(
      (header) =>
        !IGNORE_LIST.includes(String(header).toLowerCase()) &&
        String(header).toLowerCase() !=
          this.sampleIdColumnTarget.value.toLowerCase(),
    );

    if (this.columns.length > 0) {
      this.#unhideElement(this.metadataColumnsTarget);

      this.dispatch("sendMetadata", {
        detail: { content: { metadata: this.columns } },
      });

      this.submitButtonTarget.disabled = !this.columns.length;
    } else {
      this.#hideElement(this.metadataColumnsTarget);
      this.#enableErrorState();
    }
  }

  #removeInputOptions(target) {
    while (target.options.length > 1) {
      target.remove(target.options.length - 1);
    }
  }

  #disableTarget(target) {
    target.disabled = true;
    target.setAttribute("aria-disabled", "true");
  }

  #enableTarget(target) {
    target.disabled = false;
    target.removeAttribute("aria-disabled");
  }

  resetDialogState() {
    this.#disableTarget(this.submitButtonTarget);
    if (this.hasMetadataColumnsTarget) {
      this.#hideElement(this.metadataColumnsTarget);
      this.errorTarget.setAttribute("aria-disabled", "true");
    }
  }

  #enableDialogState() {
    this.#enableTarget(this.submitButtonTarget);
    if (this.hasMetadataColumnsTarget) {
      this.#addMetadataColumns();
    }
  }

  disableErrorState() {
    this.#hideElement(this.errorTarget);
  }

  #enableErrorState() {
    this.#unhideElement(this.errorTarget);
    this.#disableTarget(this.submitButtonTarget);
  }

  #hideElement(element) {
    element.classList.add("hidden");
    element.setAttribute("aria-hidden", "true");
  }

  #unhideElement(element) {
    element.classList.remove("hidden");
    element.removeAttribute("aria-hidden");
  }

  #sortableListsConnect() {
    if (this.hasSortableListsV1TwoListsSelectionOutlet) {
      this.sortableListsV1TwoListsSelectionOutlet.idempotentConnect();
    }
  }

  handleSubmit() {
    notifyRefreshControllers(this);
  }
}
