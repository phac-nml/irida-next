import { Application } from "@hotwired/stimulus";
import { beforeEach, afterEach, describe, expect, it, vi } from "vitest";
import InputController from "../../../../../app/javascript/controllers/combobox_datepicker/v1/input_controller.js";
import CalendarController from "../../../../../app/javascript/controllers/combobox_datepicker/v1/calendar_controller.js";
import {
  renderRangeFixture,
  getDateNode,
  getFromHiddenInput,
  getToHiddenInput,
  getRangeInputs,
  getRangeStatus,
  renderMinDate,
  renderMaxDate,
  stopApplication,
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
  const application = Application.start();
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
    const { from, to } = getRangeInputs();

    from.value = "2026-05-01";
    from.dispatchEvent(new Event("change", { bubbles: true }));
    to.value = "2026-05-10";
    to.dispatchEvent(new Event("change", { bubbles: true }));

    expect(getFromHiddenInput().value).toBe("2026-05-01");
    expect(getToHiddenInput().value).toBe("2026-05-10");
    expect(from.value).toBe("2026-05-01");
    expect(to.value).toBe("2026-05-10");
  });

  it("rejects a typed range where the from date is after the to date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { from, to } = getRangeInputs();

    from.value = "2026-05-10";
    from.dispatchEvent(new Event("change", { bubbles: true }));
    to.value = "2026-05-01";
    to.dispatchEvent(new Event("change", { bubbles: true }));

    expect(getFromHiddenInput().value).toBe("2026-05-10");
    expect(getToHiddenInput().value).toBe("");
    expect(to.value).toBe("");
    expect(getInputError().textContent).toBe(
      "End date must be on or after the start date.",
    );
  });

  it("rejects a typed start date that is after the end date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { from, to } = getRangeInputs();

    typeDate(to, "2026-05-01");
    typeDate(from, "2026-05-10");

    expect(from.value).toBe("");
    expect(getToHiddenInput().value).toBe("2026-05-01");
    expect(getInputError().textContent).toBe(
      "Start date must be on or before the end date.",
    );
  });

  it("anchors the calendar on a typed start date so the end date can be picked", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { from, to } = getRangeInputs();

    typeDate(from, "2026-06-03");
    from.click();
    await vi.runOnlyPendingTimersAsync();

    expect(getFromHiddenInput().value).toBe("2026-06-03");
    expect(getDateNode("2026-06-03")).toHaveClass("bg-primary-700");

    getDateNode("2026-06-10").click();

    expect(from.value).toBe("2026-06-03");
    expect(to.value).toBe("2026-06-10");
    expect(getToHiddenInput().value).toBe("2026-06-10");
  });

  it("anchors on a typed end date when no start date is entered, then picks the start date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { from, to } = getRangeInputs();

    typeDate(to, "2026-05-20");
    to.click();
    await vi.runOnlyPendingTimersAsync();

    expect(getFromHiddenInput().value).toBe("");
    expect(getToHiddenInput().value).toBe("2026-05-20");
    expect(getDateNode("2026-05-20")).toHaveClass("bg-primary-700");

    getDateNode("2026-05-11").click();

    expect(from.value).toBe("2026-05-11");
    expect(to.value).toBe("2026-05-20");
    expect(getFromHiddenInput().value).toBe("2026-05-11");
    expect(getToHiddenInput().value).toBe("2026-05-20");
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
    const { from } = getRangeInputs();

    typeDate(from, value);

    expect(from.value).toBe("");
    expect(getFromHiddenInput().value).toBe("");
    expect(from).toHaveAttribute("aria-invalid", "true");
    expect(getInputError().textContent).toBe(error);

    typeDate(from, "2026-05-02");

    expect(from).not.toHaveAttribute("aria-invalid");
    expect(getInputError().textContent).toBe("");
    expect(getFromHiddenInput().value).toBe("2026-05-02");
  });

  it("keeps a server-side error flagged after a client-side error is resolved", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    const { from, to } = getRangeInputs();
    from.setAttribute("aria-invalid", "true");
    to.setAttribute("aria-invalid", "true");
    application = await startController();

    typeDate(from, "2026/05/01");
    typeDate(from, "2026-05-02");

    expect(getInputError().textContent).toBe("");
    expect(from).toHaveAttribute("aria-invalid", "true");
    expect(to).toHaveAttribute("aria-invalid", "true");
  });

  it("only keeps the server-side error on the input it was rendered on", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    const { from, to } = getRangeInputs();
    to.setAttribute("aria-invalid", "true");
    application = await startController();

    typeDate(from, "2026/05/01");
    expect(from).toHaveAttribute("aria-invalid", "true");

    typeDate(from, "2026-05-02");

    expect(from).not.toHaveAttribute("aria-invalid");
    expect(to).toHaveAttribute("aria-invalid", "true");
  });

  it("clearing a typed date removes it without showing an error", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { from, to } = getRangeInputs();
    typeDate(from, "2026-05-01");
    typeDate(to, "2026-05-10");

    typeDate(from, "");

    expect(getFromHiddenInput().value).toBe("");
    expect(getToHiddenInput().value).toBe("2026-05-10");
    expect(getInputError().textContent).toBe("");
  });

  it("discards an unfinished calendar pick when the calendar closes", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { from, to } = getRangeInputs();
    typeDate(from, "2026-05-05");
    typeDate(to, "2026-05-12");
    from.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-20").click();
    to.dispatchEvent(
      new KeyboardEvent("keydown", { key: "Tab", bubbles: true }),
    );
    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(true);

    from.click();
    await vi.runOnlyPendingTimersAsync();

    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-12")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-20")).not.toHaveClass("bg-primary-700");

    // the next click starts a new range rather than completing the discarded one
    getDateNode("2026-05-25").click();

    expect(from.value).toBe("2026-05-05");
    expect(to.value).toBe("2026-05-12");
    expect(getFromHiddenInput().value).toBe("2026-05-05");
    expect(getToHiddenInput().value).toBe("2026-05-12");
  });

  it("closes the calendar on Escape and keeps a lone typed date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { from } = getRangeInputs();
    const calendar = document.getElementById("test_id-calendar");
    typeDate(from, "2026-05-05");
    from.click();
    await vi.runOnlyPendingTimersAsync();

    from.dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape", bubbles: true }),
    );

    expect(calendar.hasAttribute("hidden")).toBe(true);
    expect(getRangeStatus().innerText).not.toBe(
      "Start date selection cancelled.",
    );
    expect(from.value).toBe("2026-05-05");
    expect(getFromHiddenInput().value).toBe("2026-05-05");

    // reopening still anchors on the typed date, so one click completes the range
    from.click();
    await vi.runOnlyPendingTimersAsync();
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");
    getDateNode("2026-05-09").click();

    expect(getToHiddenInput().value).toBe("2026-05-09");
  });

  it("selects a range by clicking a start date then an end date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { from, to } = getRangeInputs();
    from.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-05").click();

    // the visible input isn't updated until both dates are chosen
    expect(from.value).toBe("");
    expect(to.value).toBe("");
    expect(getFromHiddenInput().value).toBe("");
    expect(getToHiddenInput().value).toBe("");
    expect(getRangeStatus().innerText).toBe(
      "Start date selected. Choose the end date.",
    );
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");

    getDateNode("2026-05-12").click();

    expect(from.value).toBe("2026-05-05");
    expect(to.value).toBe("2026-05-12");
    expect(getFromHiddenInput().value).toBe("2026-05-05");
    expect(getToHiddenInput().value).toBe("2026-05-12");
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
    const { from } = getRangeInputs();
    from.click();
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
    expect(from.value).toBe("");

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
    const { from, to } = getRangeInputs();
    from.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-05").click();
    getDateNode("2026-05-12").click();

    expect(from.value).toBe("2026-05-05");
    expect(to.value).toBe("2026-05-12");
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-12")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-08")).toHaveClass("bg-primary-100");

    // completing the range hides the calendar; reopen it before starting a brand-new range
    from.click();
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
    const { from, to } = getRangeInputs();
    from.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-20").click();
    getDateNode("2026-05-15").click();

    expect(from.value).toBe("2026-05-15");
    expect(to.value).toBe("2026-05-20");
    expect(getFromHiddenInput().value).toBe("2026-05-15");
    expect(getToHiddenInput().value).toBe("2026-05-20");
  });

  it("undoes a pending start date with Escape on a date, keeping focus on that date and the calendar open", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { from } = getRangeInputs();
    const calendar = document.getElementById("test_id-calendar");
    from.click();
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
    expect(from.value).toBe("");
    expect(getRangeStatus().innerText).toBe("Start date selection cancelled.");

    // with nothing pending, Escape closes the calendar as before
    pressKey("Escape");
    expect(calendar.hasAttribute("hidden")).toBe(true);
  });

  it("restores the previous range with Escape and returns to its start date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { from, to } = getRangeInputs();
    const calendar = document.getElementById("test_id-calendar");
    from.value = "2026-05-05";
    from.dispatchEvent(new Event("change", { bubbles: true }));
    to.value = "2026-05-12";
    to.dispatchEvent(new Event("change", { bubbles: true }));
    from.click();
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
    expect(from.value).toBe("2026-05-05");
    expect(to.value).toBe("2026-05-12");
    expect(getFromHiddenInput().value).toBe("2026-05-05");
    expect(getToHiddenInput().value).toBe("2026-05-12");
  });

  it("undoes a pending anchor selection when Escape is pressed outside the date grid", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const { from } = getRangeInputs();
    from.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-05").click();
    expect(from.value).toBe("");
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");

    from.dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape", bubbles: true }),
    );

    expect(from.value).toBe("");
    expect(getFromHiddenInput().value).toBe("");
    expect(getToHiddenInput().value).toBe("");
    expect(getDateNode("2026-05-05")).not.toHaveClass("bg-primary-700");
    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(false);

    // with nothing pending, a second Escape closes the calendar and reverts any unsubmitted typing
    from.value = "2026-05-0";
    from.dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape", bubbles: true }),
    );

    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(true);
    expect(from.value).toBe("");
  });
});
