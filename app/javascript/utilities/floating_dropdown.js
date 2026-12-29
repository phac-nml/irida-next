import {
  autoUpdate,
  computePosition,
  flip,
  offset,
  shift,
  size,
} from "@floating-ui/dom";

export default class FloatingDropdown {
  // Private Fields

  #trigger; // DOM element that triggers the dropdown
  #triggerType; // Type of trigger (e.g. 'click', 'none')
  #dropdown; // DOM element of the floating dropdown
  #strategy; // Positioning strategy ('absolute' or 'fixed')
  #placement; // Floating UI placement relative to the trigger (e.g. 'bottom', 'bottom-start')
  #distance; // Distance in pixels between trigger and dropdown
  #manageAria; // Whether to manage ARIA attributes
  #autoSize; // Whether to autoSize dropdown based on available space or not
  #visible; // Current visibility state
  #cleanup; // Cleanup function for autoUpdate
  #onShow; // Callback fired when dropdown shows
  #onHide; // Callback fired when dropdown hides
  #boundHandleClickOutside; // Bound click outside handler
  #boundOnTriggerClick; // Bound click handler for trigger

  // Public Methods

  // Initialize floating dropdown with config options
  constructor({
    trigger,
    triggerType = "none",
    dropdown,
    strategy = "absolute",
    placement = "bottom",
    distance = 0,
    manageAria = true,
    autoSize = true,
    onShow,
    onHide,
  }) {
    this.#trigger = trigger;
    this.#triggerType = triggerType;
    this.#dropdown = dropdown;
    this.#strategy = strategy;
    this.#placement = placement;
    this.#distance = distance;
    this.#manageAria = manageAria;
    this.#autoSize = autoSize;
    this.#visible = false;
    this.#onShow = onShow;
    this.#onHide = onHide;
    this.#boundHandleClickOutside = this.#handleClickOutside.bind(this);
    this.#boundOnTriggerClick = this.#onTriggerClick.bind(this);

    this.#setupEventListeners();
  }

  // Returns boolean indicating if dropdown is currently visible
  isVisible() {
    return this.#visible;
  }

  // Show dropdown if hidden, hide if visible
  toggle() {
    if (this.isVisible()) {
      this.hide();
    } else {
      this.show();
    }
  }

  // Display dropdown, setup click listener, start position tracking
  show() {
    this.#visible = true;
    this.#applyVisibleState();
    this.#setupClickOutsideListener();

    if (this.#onShow) {
      this.#onShow();
    }

    this.#cleanup = autoUpdate(
      this.#trigger,
      this.#dropdown,
      this.update.bind(this),
    );
  }

  // Hide dropdown, remove click listener, stop position tracking
  hide() {
    this.#visible = false;
    this.#applyHiddenState();
    this.#removeClickOutsideListener();

    if (this.#onHide) {
      this.#onHide();
    }

    this.#cleanup?.();
  }

  // Cleanup and hide dropdown
  destroy() {
    if (this.isVisible()) {
      this.hide();
    }

    this.#removeEventListeners();

    this.#trigger = null;
    this.#dropdown = null;
    this.#strategy = null;
    this.#placement = null;
    this.#manageAria = null;
    this.#autoSize = null;
    this.#visible = false;
    this.#cleanup = null;
    this.#onShow = null;
    this.#onHide = null;
    this.#boundHandleClickOutside = null;
    this.#boundOnTriggerClick = null;
  }

  // Recalculate and apply dropdown position using Floating UI
  update() {
    // positioning settles asynchronously and destroy() may null these fields in the meantime, so capture them now
    const trigger = this.#trigger;
    const dropdown = this.#dropdown;
    const strategy = this.#strategy;
    const placement = this.#placement;

    computePosition(trigger, dropdown, {
      strategy,
      placement,
      middleware: [
        flip(),
        offset(this.#distance),
        shift(),
        ...(this.#autoSize
          ? [
              size({
                apply({ availableWidth, availableHeight, rects, elements }) {
                  Object.assign(elements.floating.style, {
                    maxWidth: `${Math.max(0, availableWidth)}px`,
                    maxHeight: `${Math.max(0, availableHeight)}px`,
                    minWidth: `${rects.reference.width}px`,
                  });
                },
              }),
            ]
          : []),
      ],
    })
      .then(({ x, y }) => {
        Object.assign(dropdown.style, {
          position: strategy,
          left: `${x}px`,
          top: `${y}px`,
        });
      })
      .catch(() => {
        // fallback for when Floating UI fails; we simply align below trigger
        const triggerRect = trigger.getBoundingClientRect();
        Object.assign(dropdown.style, {
          position: strategy,
          left: `${triggerRect.left}px`,
          top: `${triggerRect.bottom}px`,
        });
      });
  }

  // Private Methods

  // Attach click handler to trigger element
  #setupEventListeners() {
    if (this.#triggerType === "click") {
      this.#trigger.addEventListener("click", this.#boundOnTriggerClick);
    }
  }

  // Remove click handler from trigger element
  #removeEventListeners() {
    if (this.#triggerType === "click") {
      this.#trigger.removeEventListener("click", this.#boundOnTriggerClick);
    }
  }

  // Attach document click handler to detect outside clicks
  #setupClickOutsideListener() {
    document.body.addEventListener(
      "click",
      this.#boundHandleClickOutside,
      true,
    );
  }

  // Remove document click handler
  #removeClickOutsideListener() {
    document.body.removeEventListener(
      "click",
      this.#boundHandleClickOutside,
      true,
    );
  }

  // Hide dropdown if click occurs outside trigger or dropdown
  #handleClickOutside(event) {
    const clickedElement = event.target;
    if (
      clickedElement !== this.#dropdown &&
      !this.#dropdown.contains(clickedElement) &&
      !this.#trigger.contains(clickedElement) &&
      this.isVisible()
    ) {
      this.hide();
    }
  }

  // Toggle dropdown if trigger clicked
  #onTriggerClick() {
    this.toggle();
  }

  // Set ARIA attributes for visible state
  #applyVisibleState() {
    if (this.#manageAria) {
      this.#trigger.setAttribute("aria-expanded", "true");
      this.#dropdown.removeAttribute("aria-hidden");
      this.#dropdown.removeAttribute("hidden");
    }
  }

  // Set ARIA attributes for hidden state
  #applyHiddenState() {
    if (this.#manageAria) {
      this.#trigger.setAttribute("aria-expanded", "false");
      this.#dropdown.setAttribute("aria-hidden", "true");
      this.#dropdown.setAttribute("hidden", "");
    }
  }
}
