import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { startApplication, stopApplication } from "../helpers/stimulus.js";
import LinelistImportController from "../../../app/javascript/controllers/linelist_import_controller.js";
import RefreshController from "../../../app/javascript/controllers/refresh_controller.js";

// The controller imports `xlsx` (CDN-only in production); mock it so the test
// controls the parsed worksheet and headers.
const { mockRead, mockSheetToJson } = vi.hoisted(() => ({
  mockRead: vi.fn(),
  mockSheetToJson: vi.fn(),
}));

vi.mock("xlsx", () => ({
  read: mockRead,
  utils: { sheet_to_json: mockSheetToJson },
}));

// onload is assigned after readAsArrayBuffer in the controller, so defer it.
class FakeFileReader {
  static instances = [];

  constructor() {
    this.result = null;
    this.onload = null;
    FakeFileReader.instances.push(this);
  }

  readAsArrayBuffer() {
    this.result = new ArrayBuffer(0);
  }

  load(result) {
    this.result = result;
    this.onload?.();
  }
}

class FakeWorker {
  static instances = [];

  constructor(source, options) {
    this.source = source;
    this.options = options;
    this.posted = [];
    this.terminated = false;
    this.onmessage = null;
    this.onerror = null;
    FakeWorker.instances.push(this);
  }

  postMessage(payload) {
    this.posted.push(payload);
  }

  terminate() {
    this.terminated = true;
  }
}

const PROGRESS_TEMPLATE = `
	<template data-linelist-import-target="progressTemplate">
		<div>
			<p data-linelist-import-progress-message></p>
			<div data-linelist-import-progress-bar></div>
			<span data-linelist-import-progress-percent></span>
			<button type="button" data-linelist-import-dismiss="true" aria-label="Cancel import"></button>
		</div>
	</template>`;

function markup({ withRefreshOutlet = false } = {}) {
  return `
    ${withRefreshOutlet ? '<div data-controller="refresh"><div data-refresh-target="source"></div><div class="hidden" data-refresh-target="notice"></div></div>' : ""}
		<div data-controller="linelist-import"
				 data-linelist-import-graphql-url-value="/graphql"
				 data-linelist-import-group-puid-value="group-1"
				 data-linelist-import-project-puid-value="project-1"
         data-linelist-import-refresh-outlet="[data-controller='refresh']">
			<select data-linelist-import-target="sampleIdColumn">
				<option value="">Select a sample column</option>
			</select>
			<button data-linelist-import-target="submitButton" type="submit"></button>
			<div data-linelist-import-target="metadataColumns"></div>
			<div data-linelist-import-target="error" class="hidden"></div>
      <div data-linelist-import-target="errorMessage"></div>
			<input name="file_import[metadata_columns][]" value="age">
			<input name="file_import[metadata_columns][]" value="empty_field">
			<input name="file_import[ignore_empty_values]" type="checkbox" checked>
			<template data-linelist-import-target="alertTemplate">
				<li>PLACEHOLDER</li>
			</template>
			<template data-linelist-import-target="dialogTemplate">
				<div><ul id="error-messages"></ul></div>
			</template>
			<template data-linelist-import-target="flashTemplate">
				<div>Import complete</div>
			</template>
			<div id="flashes"></div>
			${PROGRESS_TEMPLATE}
		</div>`;
}

describe("linelist import controller", () => {
  let application;

  async function mount(options = {}) {
    document.body.innerHTML = markup(options);
    application = startApplication();
    if (options.withRefreshOutlet) {
      application.register("refresh", RefreshController);
    }
    application.register("linelist-import", LinelistImportController);
    await Promise.resolve();
    return application.getControllerForElementAndIdentifier(
      document.querySelector('[data-controller="linelist-import"]'),
      "linelist-import",
    );
  }

  const messageText = () =>
    document.querySelector("[data-linelist-import-progress-message]")
      ?.textContent;
  const refreshNotice = () =>
    document.querySelector('[data-refresh-target="notice"]');
  const refreshSource = () =>
    document.querySelector('[data-refresh-target="source"]');

  function broadcastRefresh() {
    refreshSource()?.dispatchEvent(
      new MessageEvent("message", {
        data: '<turbo-stream action="refresh"></turbo-stream>',
      }),
    );
  }

  function buildBeforeUnloadEvent() {
    const event = new Event("beforeunload", { cancelable: true });
    Object.defineProperty(event, "returnValue", {
      configurable: true,
      writable: true,
      value: undefined,
    });
    return event;
  }

  beforeEach(() => {
    FakeFileReader.instances = [];
    FakeWorker.instances = [];
    vi.stubGlobal("FileReader", FakeFileReader);
    vi.stubGlobal("Worker", FakeWorker);
    document.head.innerHTML = '<meta name="csrf-token" content="csrf-token-1">';
  });

  afterEach(async () => {
    for (const worker of FakeWorker.instances) {
      if (!worker.terminated && typeof worker.onmessage === "function") {
        worker.onmessage({ data: { type: "done" } });
      }
    }

    await stopApplication(application);
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
    document.head.replaceChildren();
  });

  it("returns early when no file is selected", async () => {
    const controller = await mount();
    controller._fileType = "text/csv";
    controller.readFile({ target: { files: [] } });

    expect(controller._fileType).toBe("text/csv");
  });

  it("reads the first worksheet and populates the sample id options", async () => {
    const controller = await mount();
    const file = { type: "text/csv", name: "samples.csv" };

    controller.readFile({
      target: { files: [file] },
    });
    const worker = FakeWorker.instances[0];
    worker.onmessage({
      data: { type: "headers", headers: ["sample_id", "age"] },
    });

    expect(controller._fileType).toBe("text/csv");
    expect(worker.posted).toEqual([
      { type: "read_headers", mime_type: "text/csv", file },
    ]);
    expect(controller.headers).toEqual(["sample_id", "age"]);
    expect(controller.sampleIdColumnTarget.value).toBe("sample_id");
    expect(controller.sampleIdColumnTarget.options).toHaveLength(3);
    expect(controller.sampleIdColumnTarget.disabled).toBe(false);
  });

  it("rejects duplicate headers and disables importing", async () => {
    const controller = await mount();

    controller.readFile({
      target: { files: [{ type: "text/csv", name: "samples.csv" }] },
    });
    FakeWorker.instances[0].onmessage({
      data: { type: "headers", headers: ["sample_id", " Age ", "age"] },
    });

    expect(controller.errorMessageTarget.textContent).toBe(
      "The uploaded spreadsheet contains duplicate column headers. Please rename them before importing.",
    );
    expect(controller.errorTarget).not.toHaveClass("hidden");
    expect(controller.errorTarget).not.toHaveAttribute("aria-hidden");
    expect(controller.submitButtonTarget).toBeDisabled();
    expect(controller.submitButtonTarget).toHaveAttribute(
      "aria-disabled",
      "true",
    );
    expect(controller.sampleIdColumnTarget.options).toHaveLength(1);
  });

  it("sends selected rows and import settings to the worker", async () => {
    const controller = await mount();
    const file = { type: "text/csv", name: "samples.csv" };
    controller._file = file;
    controller._fileType = "text/csv";
    controller.sampleIdColumnTarget.append(
      new Option("sample_id", "sample_id"),
    );
    controller.sampleIdColumnTarget.value = "sample_id";
    controller.handleSubmit(new Event("submit", { cancelable: true }));
    const worker = FakeWorker.instances[0];

    expect(worker.posted).toEqual([
      {
        csrf_token: "csrf-token-1",
        mime_type: "text/csv",
        graphql_url: "/graphql",
        group_puid: "group-1",
        project_puid: "project-1",
        file,
        sample_id_column: "sample_id",
        metadata_columns: ["age", "empty_field"],
        ignore_empty_values: true,
      },
    ]);
    expect(messageText()).toBe("Starting metadata import...");
  });

  it("suppresses refresh notices during an active import and restores them afterward", async () => {
    const controller = await mount({ withRefreshOutlet: true });
    const file = { type: "text/csv", name: "samples.csv" };
    controller._file = file;
    controller._fileType = "text/csv";
    controller.sampleIdColumnTarget.append(
      new Option("sample_id", "sample_id"),
    );
    controller.sampleIdColumnTarget.value = "sample_id";

    controller.handleSubmit(new Event("submit", { cancelable: true }));
    const worker = FakeWorker.instances[0];

    broadcastRefresh();
    expect(refreshNotice()).toHaveClass("hidden");
    broadcastRefresh();
    expect(refreshNotice()).toHaveClass("hidden");

    worker.onmessage({ data: { type: "done" } });
    broadcastRefresh();
    expect(refreshNotice()).not.toHaveClass("hidden");
  });

  it("reapplies unload and refresh guards when reconnecting during an active import", async () => {
    const controller = await mount({ withRefreshOutlet: true });
    controller._file = { type: "text/csv", name: "samples.csv" };
    controller._fileType = "text/csv";
    controller.sampleIdColumnTarget.append(
      new Option("sample_id", "sample_id"),
    );
    controller.sampleIdColumnTarget.value = "sample_id";

    controller.handleSubmit(new Event("submit", { cancelable: true }));
    const worker = FakeWorker.instances[0];

    controller.connect();
    broadcastRefresh();
    expect(refreshNotice()).toHaveClass("hidden");

    const unloadEvent = buildBeforeUnloadEvent();
    window.dispatchEvent(unloadEvent);
    expect(unloadEvent.defaultPrevented).toBe(true);

    worker.onmessage({ data: { type: "done" } });
  });

  it("sends an empty CSRF token when the page has no CSRF meta tag", async () => {
    const controller = await mount();
    controller.headers = ["sample_id"];
    controller._worksheet = {};
    document.head.replaceChildren();
    const xlsx = await vi.importMock("xlsx");
    vi.spyOn(xlsx.utils, "sheet_to_json").mockReturnValue([]);

    controller.handleSubmit(new Event("submit", { cancelable: true }));

    expect(FakeWorker.instances[0].posted[0].csrf_token).toBe("");
  });

  it("adds successful completion to the flash path on the final progress event", async () => {
    const controller = await mount();
    controller.headers = ["sample_id"];
    controller._worksheet = {};
    const xlsx = await vi.importMock("xlsx");
    xlsx.utils.sheet_to_json.mockReturnValue([]);
    controller.handleSubmit(new Event("submit", { cancelable: true }));
    const worker = FakeWorker.instances[0];

    worker.onmessage({
      data: {
        type: "progress",
        current: 1,
        total: 1,
        result: { overallStatus: "successful" },
      },
    });

    expect(messageText()).toBe("Imported 1 of 1 records");
    expect(worker.terminated).toBe(false);
  });

  it("updates progress for non-final and unrecognized results", async () => {
    const controller = await mount();
    controller.headers = ["sample_id"];
    controller._worksheet = {};
    const xlsx = await vi.importMock("xlsx");
    xlsx.utils.sheet_to_json.mockReturnValue([]);
    controller.handleSubmit(new Event("submit", { cancelable: true }));
    const worker = FakeWorker.instances[0];

    worker.onmessage({
      data: {
        type: "progress",
        current: 1,
        total: 2,
        result: { overallStatus: "successful" },
      },
    });

    worker.onmessage({
      data: { type: "progress", current: 1, total: 2, result: {} },
    });

    expect(messageText()).toBe("Imported 1 of 2 records");
  });

  it("reports transient retry progress from the worker", async () => {
    const controller = await mount();
    controller.headers = ["sample_id"];
    controller._file = { type: "text/csv", name: "samples.csv" };
    controller._fileType = "text/csv";
    controller.sampleIdColumnTarget.append(
      new Option("sample_id", "sample_id"),
    );
    controller.sampleIdColumnTarget.value = "sample_id";

    controller.handleSubmit(new Event("submit", { cancelable: true }));
    const worker = FakeWorker.instances[0];

    worker.onmessage({
      data: {
        type: "retry",
        current: 100,
        total: 200,
        attempt: 1,
        maxAttempts: 3,
      },
    });

    expect(messageText()).toBe("Retrying import (attempt 1 of 3)");
  });

  it("keeps importing after the dialog controller disconnects", async () => {
    const controller = await mount();
    controller.headers = ["sample_id"];
    controller._file = { type: "text/csv", name: "samples.csv" };
    controller._fileType = "text/csv";
    controller.sampleIdColumnTarget.append(
      new Option("sample_id", "sample_id"),
    );
    controller.sampleIdColumnTarget.value = "sample_id";

    controller.handleSubmit(new Event("submit", { cancelable: true }));
    const worker = FakeWorker.instances[0];
    controller.disconnect();

    worker.onmessage({
      data: {
        type: "progress",
        current: 1,
        total: 2,
        result: { overallStatus: "successful" },
      },
    });

    expect(worker.terminated).toBe(false);
    expect(messageText()).toBe("Imported 1 of 2 records");
  });

  it("reports worker errors and terminates the worker", async () => {
    const controller = await mount();
    controller.headers = ["sample_id"];
    controller._worksheet = {};
    const xlsx = await vi.importMock("xlsx");
    xlsx.utils.sheet_to_json.mockReturnValue([]);
    controller.handleSubmit(new Event("submit", { cancelable: true }));
    const worker = FakeWorker.instances[0];

    worker.onmessage({ data: { type: "error", message: "Import failed" } });

    expect(messageText()).toBe(
      "Unexpected error while importing metadata: Import failed",
    );
    expect(worker.terminated).toBe(true);
  });

  it("renders import errors from an unsuccessful progress result", async () => {
    const controller = await mount();
    controller.headers = ["sample_id"];
    controller._worksheet = {};
    const xlsx = await vi.importMock("xlsx");
    xlsx.utils.sheet_to_json.mockReturnValue([]);
    controller.handleSubmit(new Event("submit", { cancelable: true }));
    const worker = FakeWorker.instances[0];

    worker.onmessage({
      data: {
        type: "progress",
        current: 1,
        total: 1,
        result: {
          overallStatus: "successful with errors",
          errors: [{ message: "Invalid value" }],
        },
      },
    });

    expect(document.querySelector("#error-messages li").textContent).toBe(
      "Invalid value",
    );
  });

  it("handles non-final errors without opening the dialog", async () => {
    const controller = await mount();
    controller.headers = ["sample_id"];
    controller._worksheet = {};
    const xlsx = await vi.importMock("xlsx");
    xlsx.utils.sheet_to_json.mockReturnValue([]);
    controller.handleSubmit(new Event("submit", { cancelable: true }));
    const worker = FakeWorker.instances[0];

    worker.onmessage({
      data: {
        type: "progress",
        current: 1,
        total: 2,
        result: { overallStatus: "unsuccessful", errors: [] },
      },
    });

    expect(messageText()).toBe("Imported 1 of 2 records");
  });

  it("ignores errors when no dialog or error list is available", async () => {
    const controller = await mount();
    controller.headers = ["sample_id"];
    controller._worksheet = {};
    const xlsx = await vi.importMock("xlsx");
    xlsx.utils.sheet_to_json.mockReturnValue([]);
    controller.handleSubmit(new Event("submit", { cancelable: true }));
    const worker = FakeWorker.instances[0];

    controller._operationId = null;
    worker.onmessage({
      data: {
        type: "progress",
        current: 1,
        total: 1,
        result: { overallStatus: "unsuccessful", errors: [] },
      },
    });

    controller._operationId = "without-list";
    controller.dialogTemplateTarget.innerHTML = "<div></div>";
    worker.onmessage({
      data: {
        type: "progress",
        current: 1,
        total: 1,
        result: { overallStatus: "unsuccessful", errors: [{ message: "Bad" }] },
      },
    });

    expect(
      document.querySelector('[id^="linelist-import-dialog-"]'),
    ).not.toBeNull();
  });

  it("handles empty worker messages and worker failures", async () => {
    const consoleError = vi
      .spyOn(console, "error")
      .mockImplementation(() => {});
    const controller = await mount();
    controller.headers = ["sample_id"];
    controller._worksheet = {};
    const xlsx = await vi.importMock("xlsx");
    xlsx.utils.sheet_to_json.mockReturnValue([]);
    controller.handleSubmit(new Event("submit", { cancelable: true }));
    const worker = FakeWorker.instances[0];

    worker.onmessage({});
    worker.onerror({ message: "worker crashed" });

    expect(worker.terminated).toBe(true);
    expect(consoleError).toHaveBeenCalledWith(
      "Worker failed:",
      "worker crashed",
    );
  });

  it("keeps unload warnings active until all concurrent imports complete", async () => {
    document.body.innerHTML = `${markup()}${markup()}`;
    application = startApplication();
    application.register("linelist-import", LinelistImportController);
    await Promise.resolve();

    const controllers = Array.from(
      document.querySelectorAll('[data-controller="linelist-import"]'),
      (element) =>
        application.getControllerForElementAndIdentifier(
          element,
          "linelist-import",
        ),
    );

    const xlsx = await vi.importMock("xlsx");
    xlsx.utils.sheet_to_json.mockReturnValue([]);
    controllers.forEach((controller) => {
      controller.headers = ["sample_id"];
      controller._worksheet = {};
      controller.handleSubmit(new Event("submit", { cancelable: true }));
    });
    const [firstWorker, secondWorker] = FakeWorker.instances.slice(-2);

    const firstUnload = buildBeforeUnloadEvent();
    window.dispatchEvent(firstUnload);
    expect(firstUnload.defaultPrevented).toBe(true);

    firstWorker.onmessage({ data: { type: "done" } });
    const secondUnload = buildBeforeUnloadEvent();
    window.dispatchEvent(secondUnload);
    expect(secondUnload.defaultPrevented).toBe(true);

    secondWorker.onmessage({ data: { type: "done" } });
    const finalUnload = buildBeforeUnloadEvent();
    window.dispatchEvent(finalUnload);
    expect(finalUnload.defaultPrevented).toBe(false);
  });

  it("clears stale guard state when the listener is already missing", async () => {
    const controller = await mount();
    const worker = await startImport(controller);
    worker.onmessage({ data: { type: "done" } });

    controller._importActive = true;
    controller._beforeUnloadGuardActive = true;
    worker.onmessage({ data: { type: "done" } });

    const unloadEvent = buildBeforeUnloadEvent();
    window.dispatchEvent(unloadEvent);
    expect(unloadEvent.defaultPrevented).toBe(false);
  });

  it("ignores stale suppressed outlets that do not implement refresh suppression", async () => {
    const controller = await mount();
    const worker = await startImport(controller);
    controller._suppressedRefreshOutlets = [{}];

    worker.onmessage({ data: { type: "done" } });

    expect(controller._suppressedRefreshOutlets).toEqual([]);
  });

  it("clears suppressed refresh state for outlets that implement suppression", async () => {
    const controller = await mount();
    const worker = await startImport(controller);
    const outlet = { setRefreshSuppressed: vi.fn() };
    controller._suppressedRefreshOutlets = [outlet];

    worker.onmessage({ data: { type: "done" } });

    expect(outlet.setRefreshSuppressed).toHaveBeenCalledWith(false);
    expect(controller._suppressedRefreshOutlets).toEqual([]);
  });

  it("terminates header workers that fail before import starts", async () => {
    const consoleError = vi
      .spyOn(console, "error")
      .mockImplementation(() => {});
    const controller = await mount();

    controller.readFile({
      target: { files: [{ type: "text/csv", name: "samples.csv" }] },
    });
    const worker = FakeWorker.instances[0];
    worker.onerror({ message: "header read failed" });

    expect(worker.terminated).toBe(true);
    expect(consoleError).toHaveBeenCalledWith(
      "Worker failed:",
      "header read failed",
    );
  });

  it("does not submit when workers are unavailable", async () => {
    vi.stubGlobal("Worker", undefined);
    const consoleError = vi
      .spyOn(console, "error")
      .mockImplementation(() => {});
    const controller = await mount();

    expect(() =>
      controller.handleSubmit(new Event("submit", { cancelable: true })),
    ).not.toThrow();
    expect(consoleError).toHaveBeenCalledWith(
      "Web Workers are not supported in this browser.",
    );
  });

  it("reports completion and terminates the worker", async () => {
    const controller = await mount();
    controller.headers = ["sample_id"];
    controller._worksheet = {};
    const xlsx = await vi.importMock("xlsx");
    xlsx.utils.sheet_to_json.mockReturnValue([]);
    controller.handleSubmit(new Event("submit", { cancelable: true }));
    const worker = FakeWorker.instances[0];

    worker.onmessage({ data: { type: "done" } });

    expect(messageText()).toBe("The metadata import is complete");
    expect(worker.terminated).toBe(true);
  });

  async function startImport(controller) {
    controller.headers = ["sample_id"];
    controller._worksheet = {};
    const xlsx = await vi.importMock("xlsx");
    xlsx.utils.sheet_to_json.mockReturnValue([]);
    controller.handleSubmit(new Event("submit", { cancelable: true }));
    return FakeWorker.instances.at(-1);
  }

  const dismissButton = () =>
    document.querySelector('[data-linelist-import-dismiss="true"]');

  it("confirms before canceling an active import and terminates the worker when confirmed", async () => {
    const confirmMock = vi.fn().mockResolvedValue(true);
    vi.stubGlobal("Turbo", { config: { forms: { confirm: confirmMock } } });
    const controller = await mount();
    const worker = await startImport(controller);

    dismissButton().click();

    expect(confirmMock).toHaveBeenCalledWith(
      "Cancel this import? Metadata already saved for processed records will not be reverted, and the remaining records will not be imported.",
      controller.element,
    );
    await vi.waitFor(() => expect(worker.terminated).toBe(true));
    expect(messageText()).toBe("The metadata import was canceled");
  });

  it("keeps the import running when cancellation is declined", async () => {
    const confirmMock = vi.fn().mockResolvedValue(false);
    vi.stubGlobal("Turbo", { config: { forms: { confirm: confirmMock } } });
    const controller = await mount();
    const worker = await startImport(controller);

    dismissButton().click();
    await vi.waitFor(() => expect(confirmMock).toHaveBeenCalled());
    await new Promise((resolve) => setTimeout(resolve, 0));

    expect(worker.terminated).toBe(false);
  });

  it("dismisses the progress window without confirmation once the import is done", async () => {
    const confirmMock = vi.fn();
    vi.stubGlobal("Turbo", { config: { forms: { confirm: confirmMock } } });
    const controller = await mount();
    const worker = await startImport(controller);

    worker.onmessage({ data: { type: "done" } });
    dismissButton().click();

    expect(confirmMock).not.toHaveBeenCalled();
    expect(
      document.getElementById(`${controller.identifier}-progress-window`),
    ).toBeNull();
  });

  it("warns before unloading while an import is running", async () => {
    const controller = await mount();
    const worker = await startImport(controller);
    const activeUnload = buildBeforeUnloadEvent();

    window.dispatchEvent(activeUnload);
    expect(activeUnload.defaultPrevented).toBe(true);
    expect(activeUnload.returnValue).toBe("");

    worker.onmessage({ data: { type: "done" } });
    const completedUnload = buildBeforeUnloadEvent();
    window.dispatchEvent(completedUnload);

    expect(completedUnload.defaultPrevented).toBe(false);
    expect(completedUnload.returnValue).toBeUndefined();
  });
});
