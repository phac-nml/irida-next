import { Controller } from "@hotwired/stimulus";
import FloatingDropdown from "utilities/floating_dropdown";

export default class extends Controller {
  static targets = ["trigger", "menu", "caret"];
  static values = {
    distance: Number,
  };

  #floatingDropdown = null;

  initialize() {
    this.boundOnButtonKeyDown = this.onButtonKeyDown.bind(this);
    this.boundOnButtonClick = this.onButtonClick.bind(this);
    this.boundOnMenuItemKeyDown = this.onMenuItemKeyDown.bind(this);
    this.boundOnMorph = this.onMorph.bind(this);
  }

  connect() {
    this.idempotentConnect();

    document.addEventListener("turbo:morph", this.boundOnMorph);

    this.element.setAttribute("data-controller-connected", "true");
  }

  idempotentConnect() {
    this.#floatingDropdown = new FloatingDropdown({
      trigger: this.triggerTarget,
      dropdown: this.menuTarget,
      distance: this.distanceValue,
      onShow: () => this.#onShow(),
      onHide: () => this.#onHide(),
    });
  }

  disconnect() {
    this.#floatingDropdown?.destroy();
    this.#floatingDropdown = null;

    document.removeEventListener("turbo:morph", this.boundOnMorph);
  }

  onMorph() {
    this.idempotentConnect();
  }

  menuTargetConnected(element) {
    element.setAttribute("aria-hidden", "true");
    element.addEventListener("keydown", this.boundOnMenuItemKeyDown);
    this.#menuItems(element).forEach((menuitem) => {
      menuitem.setAttribute("tabindex", "-1");
    });
  }

  menuTargetDisconnected(element) {
    element.removeEventListener("keydown", this.boundOnMenuItemKeyDown);
  }

  triggerTargetConnected(element) {
    element.addEventListener("keydown", this.boundOnButtonKeyDown);
    element.addEventListener("click", this.boundOnButtonClick, {
      capture: true,
    });
  }

  triggerTargetDisconnected(element) {
    element.removeEventListener("keydown", this.boundOnButtonKeyDown);
    element.removeEventListener("click", this.boundOnButtonClick, {
      capture: true,
    });
  }

  #onShow() {
    this.application
      .getControllerForElementAndIdentifier(this.element, "pathogen--tooltip")
      ?.hide();
    if (this.hasCaretTarget) {
      this.caretTarget.classList.add("rotate-180");
    }
  }

  // Note: does not refocus the trigger here. This runs for every hide reason,
  // including another dropdown's outside-click closing this one; refocusing
  // unconditionally would steal focus back and re-trigger this trigger's
  // tooltip (it shows on focusin). Callers that want the trigger refocused
  // on close (e.g. toggle-click, Escape) do so explicitly.
  #onHide() {
    this.#menuItems(this.menuTarget).forEach((menuitem) => {
      menuitem.setAttribute("tabindex", "-1");
    });
    if (this.hasCaretTarget) {
      this.caretTarget.classList.remove("rotate-180");
    }
  }

  onButtonClick(event) {
    event.preventDefault();
    event.stopPropagation();

    if (this.#floatingDropdown.isVisible()) {
      this.#floatingDropdown.hide();
      this.triggerTarget.focus();
    } else {
      this.#openMenuAndFocusMenuItem(0);
    }
  }

  onButtonKeyDown(event) {
    switch (event.key) {
      case "Enter":
      case " ":
      case "ArrowDown":
        event.preventDefault();
        this.#openMenuAndFocusMenuItem(0);
        break;
      case "ArrowUp":
        event.preventDefault();
        this.#openMenuAndFocusMenuItem(-1);
        break;
    }
  }

  #openMenuAndFocusMenuItem(index) {
    const menuItems = this.#menuItems(this.menuTarget);

    if (menuItems.length === 0) {
      // lazy loaded menu
      document.addEventListener(
        "turbo:frame-load",
        () => {
          const menuItems = this.#menuItems(this.menuTarget);
          // initialize tab index to -1 on lazy load
          menuItems.forEach((menuItem) => {
            menuItem.setAttribute("tabindex", "-1");
          });
          this.#focusMenuItem(menuItems.at(index));
        },
        { once: true },
      );
      this.#floatingDropdown.show();
      this.#focusMenuItem(this.menuTarget);
    } else {
      this.#floatingDropdown.show();
      this.#focusMenuItem(menuItems.at(index));
    }
  }

  onMenuItemKeyDown(event) {
    const menuItems = this.#menuItems(this.menuTarget);
    const currentIndex = menuItems.indexOf(document.activeElement);
    this.#focusByKey(event, menuItems, currentIndex);
  }

  #focusByKey(event, menuItems, currentIndex) {
    switch (event.key) {
      case "Enter":
      case " ":
        event.preventDefault();
        if (menuItems[currentIndex].nodeName === "LI") {
          // find first clickable target
          const clickableTarget = menuItems[currentIndex].querySelector(
            'a, button, input[type="submit"]',
          );
          // fire click or close dropdown
          if (clickableTarget) {
            clickableTarget.click();
          } else {
            this.#floatingDropdown.hide();
          }
        } else {
          menuItems[currentIndex].click();
        }
        return document.addEventListener(
          "turbo:morph",
          () => {
            this.triggerTarget.focus();
          },
          { once: true },
        );
      case "Escape":
        event.preventDefault();
        this.#floatingDropdown.hide();
        this.triggerTarget.focus();
        break;
      case "ArrowUp": {
        event.preventDefault();
        let prevIndex = menuItems.length - 1;
        if (currentIndex > 0) {
          prevIndex = Math.max(0, currentIndex - 1);
        }
        menuItems[currentIndex].tabIndex = "-1";
        this.#focusMenuItem(menuItems.at(prevIndex));
        break;
      }
      case "ArrowDown": {
        event.preventDefault();
        let nextIndex = 0;
        if (currentIndex < menuItems.length - 1) {
          nextIndex = Math.min(menuItems.length - 1, currentIndex + 1);
        }
        menuItems[currentIndex].tabIndex = "-1";
        this.#focusMenuItem(menuItems.at(nextIndex));
        break;
      }
      case "Home":
        event.preventDefault();
        menuItems[currentIndex].tabIndex = "-1";
        this.#focusMenuItem(menuItems.at(0));
        break;
      case "End":
        event.preventDefault();
        menuItems[currentIndex].tabIndex = "-1";
        this.#focusMenuItem(menuItems.at(-1));
        break;
      case "Tab":
        if (event.shiftKey) {
          event.preventDefault();
          this.triggerTarget.focus();
        }

        this.#floatingDropdown.hide();
        break;
    }
  }

  #focusMenuItem(menuItem) {
    menuItem.tabIndex = "0";
    menuItem.focus();
  }

  #menuItems(menu) {
    return [
      ...menu.querySelectorAll(
        '[role="menuitem"]:not([disabled]), [role="menuitemcheckbox"]:not([disabled]), [role="menuitemradio"]:not([disabled])',
      ),
    ];
  }
}
