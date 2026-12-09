import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { startApplication, stopApplication } from "../helpers/stimulus.js";
import ClipboardController from "../../../app/javascript/controllers/clipboard_controller.js";

describe("clipboard feedback control", () => {
  let application, root, writeText;
  const target = (name) =>
    root.querySelector(`[data-clipboard-target="${name}"]`);
  beforeEach(() => {
    vi.useFakeTimers();
    writeText = vi.fn().mockResolvedValue(undefined);
    vi.stubGlobal("navigator", { clipboard: { writeText } });
  });
  afterEach(async () => {
    await stopApplication(application);
  });
  async function mount({ button = true, content = true } = {}) {
    document.body.innerHTML = `<div data-controller="clipboard" data-clipboard-copied-value="Copied">
      ${button ? '<button value="secret" data-clipboard-target="button" data-action="clipboard#copy"><span>Copy</span></button>' : ""}
      ${content ? '<div class="invisible" data-clipboard-target="content">Copied</div>' : ""}
      <div aria-live="polite" data-clipboard-target="ariaLive"></div>
    </div>`;
    root = document.body.firstElementChild;
    application = startApplication();
    application.register("clipboard", ClipboardController);
    await Promise.resolve();
  }
  it("copies the button value when a descendant is clicked and restores feedback", async () => {
    await mount();
    const button = target("button");
    const original = button.innerHTML;
    const bubbled = vi.fn();
    root.addEventListener("click", bubbled);
    button.querySelector("span").click();
    await Promise.resolve();
    expect(writeText).toHaveBeenCalledWith("secret");
    expect(bubbled).not.toHaveBeenCalled();
    expect(target("content")).not.toHaveClass("invisible");
    expect(button).toBeDisabled();
    expect(target("ariaLive").innerText).toBe("Copied");
    vi.advanceTimersByTime(1000);
    expect(target("content")).toHaveClass("invisible");
    expect(button).toBeEnabled();
    expect(button.innerHTML).toBe(original);
    expect(target("ariaLive").innerText).toBe("");
  });
  it("destroys its tooltip and clears feedback when removed", async () => {
    await mount();
    target("button").click();
    await Promise.resolve();
    root.remove();
    await Promise.resolve();
    await Promise.resolve();
    expect(vi.getTimerCount()).toBe(0);
    expect(target("button")).toBeEnabled();
    expect(target("ariaLive").innerText).toBe("");
  });
  it("does not report a stale write after reconnect", async () => {
    let resolve;
    writeText.mockReturnValue(
      new Promise((done) => {
        resolve = done;
      }),
    );
    await mount();
    target("button").click();
    root.remove();
    await Promise.resolve();
    await Promise.resolve();
    document.body.append(root);
    await Promise.resolve();
    resolve();
    await Promise.resolve();
    expect(target("content")).toHaveClass("invisible");
    expect(target("button")).toBeEnabled();
  });

  it("cleans up when the feedback target is replaced", async () => {
    await mount();
    target("content").remove();
    await Promise.resolve();
    await Promise.resolve();
    root.insertAdjacentHTML(
      "beforeend",
      '<div class="invisible" data-clipboard-target="content">Copied again</div>',
    );
    await Promise.resolve();
    target("button").click();
    await Promise.resolve();
    expect(target("content")).not.toHaveClass("invisible");
  });

  it("does not show feedback without its button", async () => {
    await mount({ button: false });
    expect(target("content")).toHaveClass("invisible");
  });

  it("copies without feedback when no content target exists", async () => {
    await mount({ content: false });
    target("button").click();
    await Promise.resolve();
    expect(writeText).toHaveBeenCalledWith("secret");
  });
  it("logs unavailable clipboard support", async () => {
    vi.stubGlobal("navigator", {});
    const log = vi.spyOn(console, "error").mockImplementation(() => {});
    await mount();
    target("button").click();
    expect(log).toHaveBeenCalledWith("Clipboard API not available");
    expect(target("content")).toHaveClass("invisible");
  });
  it("logs rejected writes without success feedback", async () => {
    const error = new Error("Denied");
    writeText.mockRejectedValue(error);
    const log = vi.spyOn(console, "error").mockImplementation(() => {});
    await mount();
    target("button").click();
    await Promise.resolve();
    expect(log).toHaveBeenCalledWith("Failed to copy text: ", error);
    expect(target("content")).toHaveClass("invisible");
  });
});
