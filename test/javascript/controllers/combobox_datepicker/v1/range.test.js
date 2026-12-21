import { Application } from "@hotwired/stimulus";
import { beforeEach, afterEach, describe, expect, it, vi } from "vitest";
import InputController from "../../../../../app/javascript/controllers/combobox_datepicker/v1/input_controller.js";
import CalendarController from "../../../../../app/javascript/controllers/combobox_datepicker/v1/calendar_controller.js";
import {
  renderRangeFixture,
  getDateNode,
  getFromHiddenInput,
  getToHiddenInput,
  getRangeStatus,
} from "./test_helpers.js";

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

  afterEach(() => {
    application?.stop();
    vi.useRealTimers();
    document.body.innerHTML = "";
  });

  it("typing a valid range directly into the input updates both hidden inputs", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const input = document.getElementById("test_id-input");

    input.value = "2026-05-01 - 2026-05-10";
    input.dispatchEvent(new Event("change", { bubbles: true }));

    expect(getFromHiddenInput().value).toBe("2026-05-01");
    expect(getToHiddenInput().value).toBe("2026-05-10");
    expect(input.value).toBe("2026-05-01 - 2026-05-10");
  });

  it("rejects a typed range where the from date is after the to date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const input = document.getElementById("test_id-input");

    input.value = "2026-05-10 - 2026-05-01";
    input.dispatchEvent(new Event("change", { bubbles: true }));

    expect(getFromHiddenInput().value).toBe("");
    expect(getToHiddenInput().value).toBe("");
  });

  it("selects a range by clicking a start date then an end date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const input = document.getElementById("test_id-input");
    input.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-05").click();

    // the visible input isn't updated until both dates are chosen
    expect(input.value).toBe("");
    expect(getFromHiddenInput().value).toBe("");
    expect(getToHiddenInput().value).toBe("");
    expect(getRangeStatus().innerText).toBe(
      "Start date selected. Choose the end date.",
    );
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");

    getDateNode("2026-05-12").click();

    expect(input.value).toBe("2026-05-05 - 2026-05-12");
    expect(getFromHiddenInput().value).toBe("2026-05-05");
    expect(getToHiddenInput().value).toBe("2026-05-12");
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-12")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-08")).toHaveClass("bg-primary-100");
    expect(getRangeStatus().innerText).toBe("Date range selected.");
  });

  it("previews the range by hovering/focusing dates after the start date is chosen", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const input = document.getElementById("test_id-input");
    input.click();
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
    expect(input.value).toBe("");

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
    const input = document.getElementById("test_id-input");
    input.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-05").click();
    getDateNode("2026-05-12").click();

    expect(input.value).toBe("2026-05-05 - 2026-05-12");
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-12")).toHaveClass("bg-primary-700");
    expect(getDateNode("2026-05-08")).toHaveClass("bg-primary-100");

    // completing the range hides the calendar; reopen it before starting a brand-new range
    input.click();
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
    const input = document.getElementById("test_id-input");
    input.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-20").click();
    getDateNode("2026-05-15").click();

    expect(input.value).toBe("2026-05-15 - 2026-05-20");
    expect(getFromHiddenInput().value).toBe("2026-05-15");
    expect(getToHiddenInput().value).toBe("2026-05-20");
  });

  it("undoes a pending start date with Escape on a date, keeping focus on that date and the calendar open", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const input = document.getElementById("test_id-input");
    const calendar = document.getElementById("test_id-calendar");
    input.click();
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
    expect(input.value).toBe("");
    expect(getRangeStatus().innerText).toBe("Start date selection cancelled.");

    // with nothing pending, Escape closes the calendar as before
    pressKey("Escape");
    expect(calendar.hasAttribute("hidden")).toBe(true);
  });

  it("restores the previous range with Escape and returns to its start date", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const input = document.getElementById("test_id-input");
    const calendar = document.getElementById("test_id-calendar");
    input.value = "2026-05-05 - 2026-05-12";
    input.dispatchEvent(new Event("change", { bubbles: true }));
    input.click();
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
    expect(input.value).toBe("2026-05-05 - 2026-05-12");
    expect(getFromHiddenInput().value).toBe("2026-05-05");
    expect(getToHiddenInput().value).toBe("2026-05-12");
  });

  it("undoes a pending anchor selection when Escape is pressed outside the date grid", async () => {
    vi.setSystemTime(new Date("2026-05-07T09:00:00-05:00"));
    renderRangeFixture();
    application = await startController();
    const input = document.getElementById("test_id-input");
    input.click();
    await vi.runOnlyPendingTimersAsync();

    getDateNode("2026-05-05").click();
    expect(input.value).toBe("");
    expect(getDateNode("2026-05-05")).toHaveClass("bg-primary-700");

    input.dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape", bubbles: true }),
    );

    expect(input.value).toBe("");
    expect(getFromHiddenInput().value).toBe("");
    expect(getToHiddenInput().value).toBe("");
    expect(getDateNode("2026-05-05")).not.toHaveClass("bg-primary-700");
    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(false);

    // with nothing pending, a second Escape closes the calendar and reverts any unsubmitted typing
    input.value = "2026-05-0";
    input.dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape", bubbles: true }),
    );

    expect(
      document.getElementById("test_id-calendar").hasAttribute("hidden"),
    ).toBe(true);
    expect(input.value).toBe("");
  });
});
