import { beforeEach, afterEach, describe, expect, it, vi } from "vitest";
import InputController from "../../../../../app/javascript/controllers/combobox_datepicker/v1/input_controller.js";
import CalendarController from "../../../../../app/javascript/controllers/combobox_datepicker/v1/calendar_controller.js";
import {
  startApplication,
  stopApplication,
} from "../../../helpers/stimulus.js";
import {
  renderRangeFixture,
  renderBaseFixture,
  getDateNode,
  getStartHiddenInput,
  getEndHiddenInput,
  getRangeInputs,
  getRangeStatus,
  renderMinDate,
  renderMaxDate,
  inputControllerInstance,
  calendarControllerInstance,
  keypressOnDateNode,
} from "./test_helpers.js";

function typeDate(input, value) {
  input.value = value;
  input.dispatchEvent(new Event("change", { bubbles: true }));
}

function getInputError() {
  return document.querySelector(
    '[data-combobox-datepicker--v1--input-target="inputError"]',
  );
}

async function startController() {
  const application = startApplication();
  application.register("combobox-datepicker--v1--input", InputController);
  application.register("combobox-datepicker--v1--calendar", CalendarController);
  await Promise.resolve();
  return application;
}

describe("combobox_datepicker range selection", () => {
  let application;

  beforeEach(() => {
    window.requestAnimationFrame = (callback) => setTimeout(callback, 0);
    vi.useFakeTimers();
  });

  afterEach(async () => {
    await stopApplication(application);
    vi.useRealTimers();
  });

  it("typing valid dates into the two inputs updates both hidden inputs", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();

    start.value = "2026-05-01";
    start.dispatchEvent(new Event("change", { bubbles: true }));
    end.value = "2026-05-10";
    end.dispatchEvent(new Event("change", { bubbles: true }));

    expect(getStartHiddenInput().value).toBe("2026-05-01");
    expect(getEndHiddenInput().value).toBe("2026-05-10");
    expect(start.value).toBe("2026-05-01");
    expect(end.value).toBe("2026-05-10");
  });

  it("rejects a typed range where the start date is after the end date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();

    start.value = "2026-05-10";
    start.dispatchEvent(new Event("change", { bubbles: true }));
    end.value = "2026-05-01";
    end.dispatchEvent(new Event("change", { bubbles: true }));

    expect(getStartHiddenInput().value).toBe("2026-05-10");
    expect(getEndHiddenInput().value).toBe("");
    expect(end.value).toBe("");
    expect(getInputError().textContent).toBe(
      "End date must be on or after the start date.",
    );
  });

  it("rejects a typed start date that is after the end date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();

    typeDate(end, "2026-05-01");
    typeDate(start, "2026-05-10");

    expect(start.value).toBe("");
    expect(getEndHiddenInput().value).toBe("2026-05-01");
    expect(getInputError().textContent).toBe(
      "Start date must be on or before the end date.",
    );
  });

  it("anchors the calendar on a typed start date so the end date can be picked", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();

    typeDate(start, "2026-06-03");
    start.click();
    await vi.runOnlyPendingTimersAsync();

    expect(getStartHiddenInput().value).toBe("2026-06-03");
    expect(getDateNode("2026-06-03")).toHaveClass("bg-primary-700");

    getDateNode("2026-06-10").click();

    expect(start.value).toBe("2026-06-03");
    expect(end.value).toBe("2026-06-10");
    expect(getEndHiddenInput().value).toBe("2026-06-10");
  });

  it("anchors on a typed end date when no start date is entered, then picks the start date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();

    typeDate(end, "2026-05-20");
    end.click();
    await vi.runOnlyPendingTimersAsync();

    expect(getStartHiddenInput().value).toBe("");
    expect(getEndHiddenInput().value).toBe("2026-05-20");
    expect(getDateNode("2026-05-20")).toHaveClass("bg-primary-700");

    getDateNode("2026-05-11").click();

    expect(start.value).toBe("2026-05-11");
    expect(end.value).toBe("2026-05-20");
    expect(getStartHiddenInput().value).toBe("2026-05-11");
    expect(getEndHiddenInput().value).toBe("2026-05-20");
  });

  it.each([
    ["an invalid format", "2026/05/01", "Enter a valid date."],
    ["a date that doesn't exist", "2026-02-30", "Enter a valid date."],
    [
      "a date before the min date",
      "2026-04-30",
      "Enter a date on or after 2026-05-01.",
    ],
    [
      "a date after the max date",
      "2026-06-01",
      "Enter a date on or before 2026-05-31.",
    ],
  ])("clears %s and shows an error", async (_label, value, error) => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    renderMinDate("2026-05-01");
    renderMaxDate("2026-05-31");
    application = await startController();
    const { start } = getRangeInputs();

    typeDate(start, value);

    expect(start.value).toBe("");
    expect(getStartHiddenInput().value).toBe("");
    expect(start).toHaveAttribute("aria-invalid", "true");
    expect(getInputError().textContent).toBe(error);

    typeDate(start, "2026-05-02");

    expect(start).not.toHaveAttribute("aria-invalid");
    expect(getInputError().textContent).toBe("");
    expect(getStartHiddenInput().value).toBe("2026-05-02");
  });

  it("keeps a server-side error flagged after a client-side error is resolved", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    const { start, end } = getRangeInputs();
    start.setAttribute("aria-invalid", "true");
    end.setAttribute("aria-invalid", "true");
    application = await startController();

    typeDate(start, "2026/05/01");
    typeDate(start, "2026-05-02");

    expect(getInputError().textContent).toBe("");
    expect(start).toHaveAttribute("aria-invalid", "true");
    expect(end).toHaveAttribute("aria-invalid", "true");
  });

  it("only keeps the server-side error on the input it was rendered on", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    const { start, end } = getRangeInputs();
    end.setAttribute("aria-invalid", "true");
    application = await startController();

    typeDate(start, "2026/05/01");
    expect(start).toHaveAttribute("aria-invalid", "true");

    typeDate(start, "2026-05-02");

    expect(start).not.toHaveAttribute("aria-invalid");
    expect(end).toHaveAttribute("aria-invalid", "true");
  });

  it("clearing a typed date removes it without showing an error", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();
    typeDate(start, "2026-05-01");
    typeDate(end, "2026-05-10");

    typeDate(start, "");

    expect(getStartHiddenInput().value).toBe("");
    expect(getEndHiddenInput().value).toBe("2026-05-10");
    expect(getInputError().textContent).toBe("");
  });

  it("discards an unfinished calendar pick when the calendar closes", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();
    typeDate(start, "2026-05-05");
    typeDate(end, "2026-05-12");
    start.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-20").click();
    end.dispatchEvent(
      new KeyboardEvent("keydown", { key: "Tab", bubbles: true }),
    );
    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(true);

    start.click();
    await vi.runOnlyPendingTimersAsync();

    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-12")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-20")).not.toHaveClass("bg-primary-700");

    // the next click starts a new range rather than completing the discarded one
    getDateNode("2026-05-25").click();

    expect(start.value).toBe("2026-05-05");
    expect(end.value).toBe("2026-05-12");
    expect(getStartHiddenInput().value).toBe("2026-05-05");
    expect(getEndHiddenInput().value).toBe("2026-05-12");
  });

  it("closes the calendar on Escape and keeps a lone typed date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start } = getRangeInputs();
    const calendar = document.getElementById("test_id-calendar");
    typeDate(start, "2026-05-05");
    start.click();
    await vi.runOnlyPendingTimersAsync();

    start.dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape", bubbles: true }),
    );

    expect(calendar.hasAttribute("hidden")).toBe(true);
    expect(getRangeStatus().innerText).not.toBe(
      "Start date selection cancelled.",
    );
    expect(start.value).toBe("2026-05-05");
    expect(getStartHiddenInput().value).toBe("2026-05-05");

    // reopening still anchors on the typed date, so one click completes the range
    start.click();
    await vi.runOnlyPendingTimersAsync();
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");
    getDateNode("2026-05-09").click();

    expect(getEndHiddenInput().value).toBe("2026-05-09");
  });

  it("selects a range by clicking a start date then an end date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();
    start.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-05").click();

    // the visible input isn't updated until both dates are chosen
    expect(start.value).toBe("");
    expect(end.value).toBe("");
    expect(getStartHiddenInput().value).toBe("");
    expect(getEndHiddenInput().value).toBe("");
    expect(getRangeStatus().innerText).toBe(
      "Start date selected. Choose the end date.",
    );
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");

    getDateNode("2026-05-12").click();

    expect(start.value).toBe("2026-05-05");
    expect(end.value).toBe("2026-05-12");
    expect(getStartHiddenInput().value).toBe("2026-05-05");
    expect(getEndHiddenInput().value).toBe("2026-05-12");
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-12")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-08")).toHaveClass("bg-primary-100");
    expect(getDateNode("2026-05-08")).toHaveAttribute("aria-selected", "true");
    expect(getRangeStatus().innerText).toBe("Date range selected.");
  });

  it("previews the range by hovering/focusing dates after the start date is chosen", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start } = getRangeInputs();
    start.click();
    await vi.runOnlyPendingTimersAsync();

    // hovering before an anchor is chosen has no effect
    getDateNode("2026-05-12").dispatchEvent(
      new Event("mouseover", { bubbles: true }),
    );
    expect(getDateNode("2026-05-12")).not.toHaveClass("bg-primary-100");

    getDateNode("2026-05-15").click();
    getDateNode("2026-05-10").dispatchEvent(
      new Event("mouseover", { bubbles: true }),
    );

    expect(getDateNode("2026-05-15")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-10")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-12")).toHaveClass("bg-primary-100");
    // input remains untouched while only previewing
    expect(start.value).toBe("");

    // moving the mouse to a date on the other side of the anchor clears the previous preview and shows the new one
    getDateNode("2026-05-10").dispatchEvent(
      new Event("mouseleave", { bubbles: false }),
    );
    getDateNode("2026-05-20").dispatchEvent(
      new Event("mouseover", { bubbles: true }),
    );

    expect(getDateNode("2026-05-10")).not.toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-12")).not.toHaveClass("bg-primary-100");
    expect(getDateNode("2026-05-20")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-17")).toHaveClass("bg-primary-100");

    // leaving the grid entirely reverts to showing just the anchor
    getDateNode("2026-05-20").dispatchEvent(
      new Event("mouseleave", { bubbles: false }),
    );

    expect(getDateNode("2026-05-15")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-20")).not.toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-17")).not.toHaveClass("bg-primary-100");
  });

  it("clears the previous committed range's highlighting as soon as a new anchor is chosen", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();
    start.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-05").click();
    getDateNode("2026-05-12").click();

    expect(start.value).toBe("2026-05-05");
    expect(end.value).toBe("2026-05-12");
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-12")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-08")).toHaveClass("bg-primary-100");

    // completing the range hides the calendar; reopen it before starting a brand-new range
    start.click();
    await vi.runOnlyPendingTimersAsync();

    // starting a brand-new range should immediately hide the previous committed range's highlighting
    getDateNode("2026-05-20").click();

    expect(getDateNode("2026-05-05")).not.toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-12")).not.toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-08")).not.toHaveClass("bg-primary-100");
    expect(getDateNode("2026-05-20")).toHaveClass("bg-primary-700");
  });

  it("normalizes the range when the end date is selected before the start date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();
    start.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-20").click();
    getDateNode("2026-05-15").click();

    expect(start.value).toBe("2026-05-15");
    expect(end.value).toBe("2026-05-20");
    expect(getStartHiddenInput().value).toBe("2026-05-15");
    expect(getEndHiddenInput().value).toBe("2026-05-20");
  });

  it("undoes a pending start date with Escape on a date, keeping focus on that date and the calendar open", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start } = getRangeInputs();
    const calendar = document.getElementById("test_id-calendar");
    start.click();
    await vi.runOnlyPendingTimersAsync();

    const pressKey = (key) =>
      document.activeElement.dispatchEvent(
        new KeyboardEvent("keydown", { key, bubbles: true }),
      );

    getDateNode("2026-05-07").focus();
    pressKey("Enter");
    pressKey("ArrowRight");
    pressKey("ArrowRight");
    expect(document.activeElement).toBe(getDateNode("2026-05-09"));
    expect(getDateNode("2026-05-08")).toHaveClass("bg-primary-100");

    pressKey("Escape");

    expect(calendar.hasAttribute("hidden")).toBe(false);
    expect(document.activeElement).toBe(getDateNode("2026-05-09"));
    expect(getDateNode("2026-05-07")).not.toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-08")).not.toHaveClass("bg-primary-100");
    expect(start.value).toBe("");
    expect(getRangeStatus().innerText).toBe("Start date selection cancelled.");

    // with nothing pending, Escape closes the calendar as before
    pressKey("Escape");
    expect(calendar.hasAttribute("hidden")).toBe(true);
  });

  it("restores the previous range with Escape and returns to its start date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();
    const calendar = document.getElementById("test_id-calendar");
    start.value = "2026-05-05";
    start.dispatchEvent(new Event("change", { bubbles: true }));
    end.value = "2026-05-12";
    end.dispatchEvent(new Event("change", { bubbles: true }));
    start.click();
    await vi.runOnlyPendingTimersAsync();

    const pressKey = (key) =>
      document.activeElement.dispatchEvent(
        new KeyboardEvent("keydown", { key, bubbles: true }),
      );

    // start a new range in the next month
    getDateNode("2026-05-05").focus();
    pressKey("PageDown");
    await vi.runOnlyPendingTimersAsync();
    pressKey("Enter");
    expect(getDateNode("2026-06-05")).toHaveClass("bg-primary-700");

    pressKey("Escape");

    expect(calendar.hasAttribute("hidden")).toBe(false);
    expect(document.activeElement).toBe(getDateNode("2026-05-05"));
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-12")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-08")).toHaveClass("bg-primary-100");
    expect(start.value).toBe("2026-05-05");
    expect(end.value).toBe("2026-05-12");
    expect(getStartHiddenInput().value).toBe("2026-05-05");
    expect(getEndHiddenInput().value).toBe("2026-05-12");
  });

  it("undoes a pending anchor selection when Escape is pressed outside the date grid", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start } = getRangeInputs();
    start.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-05").click();
    expect(start.value).toBe("");
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");

    start.dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape", bubbles: true }),
    );

    expect(start.value).toBe("");
    expect(getStartHiddenInput().value).toBe("");
    expect(getEndHiddenInput().value).toBe("");
    expect(getDateNode("2026-05-05")).not.toHaveClass("bg-primary-700");
    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(false);

    // with nothing pending, a second Escape closes the calendar and reverts any unsubmitted typing
    start.value = "2026-05-0";
    start.dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape", bubbles: true }),
    );

    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(true);
    expect(start.value).toBe("");
  });

  it("does not preview a disabled date while hovering during range selection", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    renderMinDate("2026-05-10");
    application = await startController();
    const { start } = getRangeInputs();
    start.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-15").click();
    expect(getDateNode("2026-05-15")).toHaveClass("bg-primary-700");

    getDateNode("2026-05-05").dispatchEvent(
      new Event("mouseover", { bubbles: true }),
    );

    expect(getDateNode("2026-05-05")).not.toHaveClass("bg-primary-100");
    expect(getDateNode("2026-05-05")).not.toHaveAttribute("aria-selected");
  });

  it("ignores setRangeAnchor/clearRangeAnchor calls outside of range mode", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderBaseFixture();
    application = await startController();
    const calendar = calendarControllerInstance(application);

    expect(() => calendar.setRangeAnchor("2026-05-05")).not.toThrow();
    expect(() => calendar.clearRangeAnchor()).not.toThrow();
    expect(getDateNode("2026-05-05")).not.toHaveClass("bg-primary-700");
  });

  it("completes a range selection using the keyboard on both the anchor and completing date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();
    start.click();
    await vi.runOnlyPendingTimersAsync();

    keypressOnDateNode("2026-05-05", " ");
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");
    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(false);

    keypressOnDateNode("2026-05-12", " ");
    expect(getDateNode("2026-05-12")).toHaveClass("bg-primary-700");
    expect(start.value).toBe("2026-05-05");
    expect(end.value).toBe("2026-05-12");
    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(false);
  });

  it("updates range status safely when no range status target is present", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    document
      .querySelector(
        'template[data-combobox-datepicker--v1--input-target="calendarTemplate"]',
      )
      .content.querySelector(
        '[data-combobox-datepicker--v1--calendar-target="rangeStatus"]',
      )
      .remove();
    application = await startController();
    const { start } = getRangeInputs();
    start.click();
    await vi.runOnlyPendingTimersAsync();

    expect(() => getDateNode("2026-05-05").click()).not.toThrow();
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");
  });

  it("clears a committed range via the clear-selection button", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();
    const clearSelectionButton = document.querySelector(
      'button[aria-label="Clear date selection"]',
    );
    start.click();
    await vi.runOnlyPendingTimersAsync();
    getDateNode("2026-05-05").click();
    getDateNode("2026-05-12").click();

    expect(start.value).toBe("2026-05-05");
    expect(end.value).toBe("2026-05-12");

    start.click();
    await vi.runOnlyPendingTimersAsync();
    clearSelectionButton.click();

    expect(start.value).toBe("");
    expect(end.value).toBe("");
    expect(getStartHiddenInput().value).toBe("");
    expect(getEndHiddenInput().value).toBe("");
    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(true);

    // a new anchor can be picked right after clearing, proving the pending anchor was reset
    start.click();
    await vi.runOnlyPendingTimersAsync();
    getDateNode("2026-05-20").click();
    expect(getDateNode("2026-05-20")).toHaveClass("bg-primary-700");
  });

  it("returns focus to the last-focused range input when the calendar closes", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { end } = getRangeInputs();

    end.dispatchEvent(new FocusEvent("focus"));
    end.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-05").click();
    getDateNode("2026-05-12").click();

    expect(document.activeElement).toBe(end);
  });

  it("keeps the calendar open when clicking between the start and end inputs", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start, end } = getRangeInputs();
    start.click();
    await vi.runOnlyPendingTimersAsync();

    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(false);

    end.click();

    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(false);
  });

  it("closes the calendar when shift-tabbing out of the start input", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { start } = getRangeInputs();
    start.click();
    await vi.runOnlyPendingTimersAsync();

    start.dispatchEvent(
      new KeyboardEvent("keydown", {
        key: "Tab",
        shiftKey: true,
        bubbles: true,
      }),
    );

    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(true);
  });

  it("safely clears the range value when the calendar outlet isn't connected yet", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    document
      .getElementById("test_id-datepicker")
      .removeAttribute(
        "data-combobox-datepicker--v1--input-combobox-datepicker--v1--calendar-outlet",
      );
    application = await startController();
    const { start, end } = getRangeInputs();
    start.value = "2026-05-05";
    start.dispatchEvent(new Event("change", { bubbles: true }));
    end.value = "2026-05-12";
    end.dispatchEvent(new Event("change", { bubbles: true }));

    expect(getStartHiddenInput().value).toBe("2026-05-05");
    expect(getEndHiddenInput().value).toBe("2026-05-12");

    expect(() =>
      inputControllerInstance(application).clearRangeValue(),
    ).not.toThrow();

    expect(start.value).toBe("");
    expect(end.value).toBe("");
    expect(getStartHiddenInput().value).toBe("");
    expect(getEndHiddenInput().value).toBe("");
  });

  it("keeps working when the hidden range form inputs are absent", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    getStartHiddenInput().remove();
    getEndHiddenInput().remove();
    application = await startController();
    const { start, end } = getRangeInputs();

    expect(() => {
      start.value = "2026-05-05";
      start.dispatchEvent(new Event("change", { bubbles: true }));
      end.value = "2026-05-12";
      end.dispatchEvent(new Event("change", { bubbles: true }));
    }).not.toThrow();

    expect(start.value).toBe("2026-05-05");
    expect(end.value).toBe("2026-05-12");
  });

  it("silently skips the range input error alert when it isn't present", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    document
      .querySelector(
        '[data-combobox-datepicker--v1--input-target="inputError"]',
      )
      .remove();
    application = await startController();
    const { start } = getRangeInputs();

    expect(() => typeDate(start, "2026/05/01")).not.toThrow();
    expect(start).toHaveAttribute("aria-invalid", "true");

    expect(() => typeDate(start, "2026-05-01")).not.toThrow();
    expect(start).not.toHaveAttribute("aria-invalid");
  });

  it("positions the calendar relative to the inputs when no input container wrapper is present", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    document
      .querySelector(
        '[data-combobox-datepicker--v1--input-target="inputContainer"]',
      )
      .removeAttribute("data-combobox-datepicker--v1--input-target");
    application = await startController();
    const { start } = getRangeInputs();

    expect(() => start.click()).not.toThrow();

    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(false);
  });
});
