import { Controller } from "@hotwired/stimulus";
import {
  DAYS_IN_MONTH,
  CALENDAR_CLASSES,
} from "controllers/combobox_datepicker/constants";

import {
  getDayOfWeek,
  verifyDateIsInMonth,
  getDateNode,
  getFirstOfMonthNode,
  focusDate,
} from "controllers/combobox_datepicker/utils";

export default class extends Controller {
  static outlets = ["combobox-datepicker--v1--input"];
  static targets = [
    "backButton",
    "forwardButton",
    "monthsArray",
    "monthSelect",
    "monthSelectContainer",
    "monthSelectTemplate",
    "year",
    "calendar",
    "inMonthDateTemplate",
    "outOfMonthDateTemplate",
    "clearButton",
    "headerAriaLive",
    "rangeStatus",
  ];

  static values = {
    months: Array,
    locale: String,
    range: Boolean,
    rangeStartAnnouncement: String,
    rangeCompleteAnnouncement: String,
    rangeCancelAnnouncement: String,
  };

  // today's date attributes for quick access
  #todaysYear;
  #todaysMonthIndex;
  #todaysDate;
  #todaysFormattedFullDate;

  // the currently displayed year/month on datepicker
  #selectedDate;
  #selectedYear;
  #selectedMonthIndex;

  // range mode only: the committed start/end dates of the selected range, and the first-clicked
  // "anchor" date while a second date hasn't yet been chosen
  #selectedStartDate;
  #selectedEndDate;
  #rangeAnchor;

  #maxDate;
  #minDate;

  idempotentConnect() {
    // set the months dropdown in case we're in the year of the minimum date
    this.setMonths();
    // set the month and year inputs
    this.monthSelectTarget.value = this.monthsValue[this.#selectedMonthIndex];
    this.yearTarget.value = this.#selectedYear;

    this.headerAriaLiveTarget.innerText = `${this.monthSelectTarget.value} ${this.yearTarget.value}`;
    this.#loadCalendar();
  }

  setMonths() {
    this.monthSelectContainerTarget.innerHTML = "";
    const monthSelectTemplate =
      this.monthSelectTemplateTarget.content.cloneNode(true);
    const monthSelect = monthSelectTemplate.querySelector("select");
    // if 2025 is #selectedYear and minDate = 2025-06-01, we remove Jan -> May from select template and append
    if (this.#minDate && this.#minDate.includes(this.#selectedYear)) {
      const minDateMonthIndex = new Date(this.#minDate).getUTCMonth();
      for (let i = 0; i < minDateMonthIndex; i++) {
        monthSelect.firstElementChild.remove();
      }
      // if current calendar is Feb 2026 and our minDate is July 2025, if the user clicks 'down' on year input to go to
      // Feb 2025, we need to check that Feb index is less than July index, and if true, set index to July
      if (this.#selectedMonthIndex < minDateMonthIndex) {
        this.#selectedMonthIndex = minDateMonthIndex;
      }
    }

    if (this.#maxDate && this.#maxDate.includes(this.#selectedYear)) {
      const maxDateMonthIndex = new Date(this.#maxDate).getUTCMonth();
      for (let i = maxDateMonthIndex + 1; i < 12; i++) {
        monthSelect.lastElementChild.remove();
      }

      if (this.#selectedMonthIndex > maxDateMonthIndex) {
        this.#selectedMonthIndex = maxDateMonthIndex;
      }
    }

    this.monthSelectContainerTarget.appendChild(monthSelect);
  }

  // receive shared params from datepicker/input_controller.js upon connection of this controller
  shareParamsWithCalendarByInput(params) {
    this.#todaysYear = params["todaysYear"];
    this.#todaysMonthIndex = params["todaysMonthIndex"];
    this.#todaysDate = params["todaysDate"];
    this.#todaysFormattedFullDate = params["todaysFormattedFullDate"];
    this.#selectedDate = params["selectedDate"];
    this.#selectedYear = params["selectedYear"];
    this.#selectedMonthIndex = params["selectedMonthIndex"];
    this.#minDate = params["minDate"];
    this.#maxDate = params["maxDate"];
    this.#selectedStartDate = params["selectedStartDate"];
    this.#selectedEndDate = params["selectedEndDate"];
    this.#todaysFormattedFullDate = `${this.#getFormattedStringDate(this.#todaysYear, this.#todaysMonthIndex, this.#todaysDate)}`;
    this.idempotentConnect();
  }

  #loadCalendar() {
    this.calendarTarget.innerHTML = "";
    // fullCalendar will contain all the current month's dates and any previous/next months dates to 'fill-out' the
    // first and last week of dates
    const fullCalendar = [];

    // add last month's dates to fill first week (eg: if the 1st lands on a Tuesday, we'll add Sunday 30th, Monday 31st)
    fullCalendar.push(...this.#getPreviousMonthsDates());
    // get all of this months dates
    fullCalendar.push(...this.#getThisMonthsDates());
    // add all next month's dates to fill out last week of calendar
    fullCalendar.push(
      ...this.#getNextMonthsDates(fullCalendar[fullCalendar.length - 1]),
    );
    this.#fillCalendarWithDates(fullCalendar);

    // style date <td> based on if they're inMonth, outOfMonth, today's date, selected date or disabled due to minDate
    this.#addStylingToDates();
    // only 1 date is tabbable (either the currently selected date, today's date, or the 1st)
    this.#setTabIndex();
    // verify if month nav buttons should be disabled (due to min/maxDate)
    this.#setMonthNavButtons();
  }

  #getPreviousMonthsDates() {
    const firstDayOfMonthIndex = getDayOfWeek(
      this.#selectedYear,
      this.#selectedMonthIndex,
      1,
    );

    // if first day lands on Sunday, we don't need to backfill dates
    if (firstDayOfMonthIndex === 0) {
      return [];
    } else {
      let lastDate;
      // check previous month's last date
      if (this.#selectedMonthIndex == 2) {
        lastDate = this.#getFebLastDate(this.#selectedYear);
      } else {
        const previousMonthIndex =
          this.#selectedMonthIndex == 0 ? 11 : this.#selectedMonthIndex - 1;
        lastDate = DAYS_IN_MONTH[previousMonthIndex];
      }

      // add 1 to starting date to offset real date vs index
      return this.#getDateRange(lastDate - firstDayOfMonthIndex + 1, lastDate);
    }
  }

  // return full range of selected month's dates (1st to last date)
  #getThisMonthsDates() {
    let thisMonthsLastDate;

    // if february, check for leap year
    if (this.#selectedMonthIndex == 1) {
      thisMonthsLastDate = this.#getFebLastDate(this.#selectedYear);
    } else {
      thisMonthsLastDate = DAYS_IN_MONTH[this.#selectedMonthIndex];
    }

    return this.#getDateRange(1, thisMonthsLastDate);
  }

  #getNextMonthsDates(thisMonthsLastDate) {
    const lastDayOfMonthDay = getDayOfWeek(
      this.#selectedYear,
      this.#selectedMonthIndex,
      thisMonthsLastDate,
    );

    // if lastDay == 6, last day is on a saturday and we don't need to fill out the rest of the week
    if (lastDayOfMonthDay === 6) {
      return [];
    } else {
      // 6 - lastDay and not 7 because of index offset
      // example: if last date lands on thursday (index = 4), we want 2 more dates (6 - 4), starting from date 1
      return this.#getDateRange(1, 6 - lastDayOfMonthDay);
    }
  }

  /**
   * 🗓️ Fill the calendar grid with table rows and date cells for the given sequence of day numbers.
   *
   * Contract
   * - Input: dates = number[] (length divisible by 7), composed of:
   *   [tail of previous month], [1..last day of current month], [head of next month]
   * - Side effects: Appends <tr> elements with <td> date cells into this.calendarTarget.
   * - Each <td> gets data-date="YYYY-MM-DD" computed against the correct year/month:
   *   previous month, current month, or next month.
   *
   * How it works
   * - 🔎 Find the first 1 (start of current month) and the next 1 (start of next month, if any).
   * - 🧭 Classify each day as prev/current/next via indices—no boolean toggling.
   * - 🧱 Build rows of 7 cells per week to keep the grid predictable and accessible.
   *
   * Edge cases
   * - If the month starts on Sunday, there’s no “previous” tail (first 1 at index 0).
   * - If the month ends on Saturday, there’s no “next” head (no second 1).
   *
   * Accessibility and semantics
   * - We only construct structure here; styling/ARIA states are applied elsewhere.
   * - Rows are appended after every 7 cells to mirror the visual week grid.
   *
   * Input example
   * - For May 2025 starting on Thursday:
   *   dates might look like [27, 28, 29, 30, 1, 2, 3, ..., 31, 1, 2, 3, 4, 5, 6]
   *   → first 1 marks the start of May; the next 1 marks the start of June.
   */
  #fillCalendarWithDates(dates) {
    // 🎯 Identify boundaries between previous/current/next month segments.
    const firstCurrentIdx = dates.indexOf(1); // start of the current month
    const secondOneIdx = dates.indexOf(1, firstCurrentIdx + 1); // start of the next month (if any)

    // 📅 Resolve year/month for out-of-month cells once.
    const prevYM = this.#getRelativeYearAndMonth("previous");
    const nextYM = this.#getRelativeYearAndMonth("next");

    // 🛠️ Helper to render and append a date cell from a <template>.
    const appendCell = (row, templateTarget, year, monthIndex, day) => {
      const fragment = templateTarget.content.cloneNode(true);
      const cell = fragment.querySelector("td");
      cell.innerText = day;
      cell.setAttribute(
        "data-date",
        this.#getFormattedStringDate(year, monthIndex, day),
      );
      cell.setAttribute(
        "aria-label",
        this.#getDateAriaLabel(year, this.monthsValue[monthIndex], day),
      );
      row.appendChild(fragment);
    };

    let row = this.#createRow();

    dates.forEach((day, i) => {
      // 🧩 Classify this index into prev/current/next.
      const isPrev = firstCurrentIdx !== -1 && i < firstCurrentIdx;
      const isCurrent =
        firstCurrentIdx !== -1 &&
        (secondOneIdx === -1
          ? i >= firstCurrentIdx
          : i >= firstCurrentIdx && i < secondOneIdx);
      // 👉 If it's neither prev nor current, it's in the "next" segment.

      if (isCurrent) {
        appendCell(
          row,
          this.inMonthDateTemplateTarget,
          this.#selectedYear,
          this.#selectedMonthIndex,
          day,
        );
      } else if (isPrev) {
        appendCell(
          row,
          this.outOfMonthDateTemplateTarget,
          prevYM.year,
          prevYM.month,
          day,
        );
      } else {
        appendCell(
          row,
          this.outOfMonthDateTemplateTarget,
          nextYM.year,
          nextYM.month,
          day,
        );
      }

      // 📆 Commit the row every 7 cells to form a full week.
      if ((i + 1) % 7 === 0) {
        this.calendarTarget.append(row);
        row = this.#createRow();
      }
    });
  }

  #createRow() {
    const row = document.createElement("tr");
    row.setAttribute("role", "row");

    return row;
  }

  // returns date range
  // if startingDate = 27; endingDate = 30; returns [27, 28, 29, 30]
  #getDateRange = (startingDate, endingDate) => {
    return Array.from(
      { length: (endingDate - startingDate) / 1 + 1 },
      (_, index) => startingDate + index * 1,
    );
  };

  // get February's last date based on leap year
  #getFebLastDate(year) {
    return new Date(year, 1, 29).getDate() === 29 ? 29 : 28;
  }

  #onLastDate() {
    const lastDate =
      this.#todaysMonthIndex === 1
        ? this.#getFebLastDate(this.#todaysYear)
        : DAYS_IN_MONTH[this.#todaysMonthIndex];
    return this.#todaysDate === lastDate;
  }

  #getRelativeYearAndMonth(relativePosition) {
    let year = this.#selectedYear;
    let month = this.#selectedMonthIndex;
    // if relativePosition === 'previous', check if we're in January to pass back December and previous year
    // else pass previous month and same year
    if (relativePosition === "previous") {
      if (this.#selectedMonthIndex === 0) {
        year--;
        month = 11;
      } else {
        month--;
      }
      // else, check if we're in December, and pass back January and next year, else pass next month and same year
    } else {
      if (this.#selectedMonthIndex === 11) {
        year++;
        month = 0;
      } else {
        month++;
      }
    }
    return { year: year, month: month };
  }

  // range mode: in-progress preview of the range between the anchor and `previewDate` (e.g. the currently
  // hovered/focused date), rendered without committing any state. Pass nothing to fall back to the
  // anchor-only (or fully committed) rendering.
  #addStylingToDates(previewDate = null) {
    // always start from a clean slate: previous calls may have left SELECTED_DATE/IN_RANGE/TODAYS_DATE
    // classes on nodes that are no longer part of the current selection (e.g. a stale committed range's
    // highlighting, or a prior hover preview), and those calls restyle in place rather than rebuilding the
    // grid, so stale classes must be explicitly cleared before reapplying.
    this.#resetDateStyling();

    // today's date
    const today = getDateNode(
      this.calendarTarget,
      this.#todaysFormattedFullDate,
    );

    // minimum date where dates prior will be disabled
    const minDate = getDateNode(this.calendarTarget, this.#minDate);
    // maximum date where dates after will be disabled
    const maxDate = getDateNode(this.calendarTarget, this.#maxDate);

    if (minDate || maxDate) {
      // get all the date nodes within current calendar, and all dates prior the minDate index will be disabled
      const allDates = Array.from(
        this.calendarTarget.querySelectorAll("[data-date]"),
      );
      // disable dates from start of calendar to minDate
      if (minDate) {
        this.#disableDates(0, allDates.indexOf(minDate), allDates);
      }
      // disable dates from maxDate to end of calendar
      if (maxDate) {
        this.#disableDates(
          allDates.indexOf(maxDate) + 1,
          allDates.length,
          allDates,
        );
      }
    }

    const selectedDate = this.rangeValue
      ? this.#applyRangeStyling(previewDate)
      : this.#applySingleDateStyling();

    // today's date is present but is not selected, add the 'dot' styling to indicate today's date
    if (today && selectedDate !== today) {
      today.classList.add(...CALENDAR_CLASSES["TODAYS_DATE"]);
      today.setAttribute("aria-current", "true");
    }
  }

  // clears the conditional classes/attributes a previous #addStylingToDates() call may have applied
  // (SELECTED_DATE, IN_RANGE, TODAYS_DATE, aria-selected/aria-current), restoring each date node's base
  // IN_MONTH/OUT_OF_MONTH styling. Safe to call on a freshly rebuilt grid (a no-op there) or on an
  // existing grid being restyled in place.
  #resetDateStyling() {
    this.calendarTarget.querySelectorAll("[data-date]").forEach((node) => {
      node.classList.remove(
        ...CALENDAR_CLASSES["SELECTED_DATE"],
        ...CALENDAR_CLASSES["IN_RANGE"],
        ...CALENDAR_CLASSES["TODAYS_DATE"],
      );
      node.classList.add(
        ...CALENDAR_CLASSES[
          node.getAttribute("data-date-within-month-position") === "outOfMonth"
            ? "OUT_OF_MONTH"
            : "IN_MONTH"
        ],
      );
      node.removeAttribute("aria-selected");
      node.removeAttribute("aria-current");
    });
  }

  // single-date mode: styles the one already-selected date (if it exists) and returns its node
  #applySingleDateStyling() {
    const selectedDate = getDateNode(this.calendarTarget, this.#selectedDate);

    // Keep visual precedence clear: disabled dates should not also look selected/today.
    if (selectedDate && selectedDate.getAttribute("aria-disabled") !== "true") {
      selectedDate.classList.remove(...CALENDAR_CLASSES["IN_MONTH"]);
      selectedDate.classList.add(...CALENDAR_CLASSES["SELECTED_DATE"]);
      selectedDate.setAttribute("aria-selected", "true");
    }

    return selectedDate;
  }

  // range mode: styles the committed start/end dates (or the in-progress anchor), shades the days in between,
  // and returns the start-date node (used by the caller to avoid double-styling today's date). While an
  // anchor is pending and no end date is committed yet, `previewDate` (e.g. the hovered/focused date) is
  // rendered as a tentative end date, without committing any state. A tentative end date (and the dates
  // shaded between it and the anchor) get the SELECTED_DATE/IN_RANGE visual styling but not aria-selected,
  // since nothing has actually been selected yet; only the anchor and a truly committed range are announced
  // as selected to assistive technology.
  #applyRangeStyling(previewDate = null) {
    const isPreviewing = Boolean(this.#rangeAnchor && previewDate);

    const endpointStyle = (dateString, selected) => {
      const node = getDateNode(this.calendarTarget, dateString);
      if (node && node.getAttribute("aria-disabled") !== "true") {
        node.classList.remove(...CALENDAR_CLASSES["IN_MONTH"]);
        node.classList.add(...CALENDAR_CLASSES["SELECTED_DATE"]);
        if (selected) node.setAttribute("aria-selected", "true");
      }
      return node;
    };

    // while an anchor is pending, the committed range is hidden (but kept, so Escape can restore it)
    const rangeStart = this.#rangeAnchor || this.#selectedStartDate;
    const rangeEnd = this.#rangeAnchor
      ? previewDate || ""
      : this.#selectedEndDate;

    // the anchor (or a committed start date) is always a real selection
    const startNode = endpointStyle(rangeStart, true);
    if (rangeEnd && rangeEnd !== rangeStart) {
      endpointStyle(rangeEnd, !isPreviewing);
    }

    if (rangeStart && rangeEnd && rangeStart !== rangeEnd) {
      const [lowerBound, upperBound] =
        rangeStart < rangeEnd ? [rangeStart, rangeEnd] : [rangeEnd, rangeStart];
      this.calendarTarget.querySelectorAll("[data-date]").forEach((node) => {
        const date = node.getAttribute("data-date");
        if (date > lowerBound && date < upperBound) {
          node.classList.add(...CALENDAR_CLASSES["IN_RANGE"]);
          if (!isPreviewing) node.setAttribute("aria-selected", "true");
        }
      });
    }

    return startNode;
  }

  #disableDates(lowerBound, upperBound, dates) {
    for (let i = lowerBound; i < upperBound; i++) {
      dates[i].setAttribute("aria-disabled", "true");
    }
  }

  // set the tab index to a single date
  #setTabIndex() {
    const today = getDateNode(
      this.calendarTarget,
      this.#todaysFormattedFullDate,
    );
    const selectedDate = getDateNode(this.calendarTarget, this.#selectedDate);
    const minDate = getDateNode(this.calendarTarget, this.#minDate);
    // if minimum date and selected or todays date land on same calendar (year/month),
    // prioritize selectedDate > todaysDate > minDate as tabbable

    // else check if selected then todays dates are on the calendar and within the current selected month and year

    // else set the 1st of the month as tab target
    if (minDate) {
      if (selectedDate && this.#selectedDate > this.#minDate) {
        selectedDate.tabIndex = 0;
        return;
      } else if (today && this.#todaysFormattedFullDate > this.#minDate) {
        today.tabIndex = 0;
        return;
      } else if (verifyDateIsInMonth(minDate)) {
        minDate.tabIndex = 0;
        return;
      }
    } else if (selectedDate && verifyDateIsInMonth(selectedDate)) {
      selectedDate.tabIndex = 0;
      return;
    } else if (today && verifyDateIsInMonth(today)) {
      today.tabIndex = 0;
      return;
    }

    getFirstOfMonthNode(this.calendarTarget).tabIndex = 0;
  }

  #setMonthNavButtons() {
    const backButton = this.backButtonTarget;
    const forwardButton = this.forwardButtonTarget;

    this.#configureNavButton(
      backButton,
      backButton.firstElementChild,
      this.#preventMonthNavigation(this.#minDate),
    );

    this.#configureNavButton(
      forwardButton,
      forwardButton.firstElementChild,
      this.#preventMonthNavigation(this.#maxDate),
    );
  }

  #configureNavButton(button, arrow, disable) {
    if (disable) {
      button.setAttribute("aria-disabled", "true");
      arrow.classList.remove(...CALENDAR_CLASSES["MONTH_NAV_ARROW_ENABLED"]);
      arrow.classList.add(...CALENDAR_CLASSES["MONTH_NAV_ARROW_DISABLED"]);
    } else {
      button.setAttribute("aria-disabled", "false");
      arrow.classList.add(...CALENDAR_CLASSES["MONTH_NAV_ARROW_ENABLED"]);
      arrow.classList.remove(...CALENDAR_CLASSES["MONTH_NAV_ARROW_DISABLED"]);
    }
  }

  // navigate to previous month by back button on calendar
  previousMonth() {
    this.#selectedMonthIndex =
      this.#selectedMonthIndex == 0 ? 11 : this.#selectedMonthIndex - 1;
    this.monthSelectTarget.value = this.monthsValue[this.#selectedMonthIndex];

    if (this.#selectedMonthIndex == 11) {
      --this.#selectedYear;
    }
    this.idempotentConnect();
  }

  // navigate to next month by next button on calendar
  nextMonth() {
    this.#selectedMonthIndex =
      this.#selectedMonthIndex == 11 ? 0 : this.#selectedMonthIndex + 1;
    this.monthSelectTarget.value = this.monthsValue[this.#selectedMonthIndex];

    if (this.#selectedMonthIndex == 0) {
      ++this.#selectedYear;
    }
    this.idempotentConnect();
  }

  // change calendar via month select dropdown
  changeMonth() {
    this.#selectedMonthIndex = this.monthsValue.indexOf(
      this.monthSelectTarget.value,
    );
    this.idempotentConnect();
    this.monthSelectTarget.focus();
  }

  // change year via year input
  changeYear() {
    const targetYear = parseInt(this.yearTarget.value);
    if (targetYear !== this.#selectedYear) {
      this.#performYearChange(targetYear < this.#selectedYear);
    }
  }

  #performYearChange(goToEarlierYear) {
    let dateToVerify;
    if (goToEarlierYear && this.#minDate) {
      dateToVerify = this.#minDate;
    } else if (this.#maxDate) {
      dateToVerify = this.#maxDate;
    }

    if (dateToVerify) {
      const date = new Date(dateToVerify);
      const year = date.getUTCFullYear();
      const month = date.getUTCMonth();
      if (goToEarlierYear && this.#minDate) {
        // verify if minDate is after target MM-YYYY
        if (this.yearTarget.value < year) {
          this.yearTarget.value = year;
          // if minDate was 2025-06-01 and user was on January 2026 and changes year to 2025, since we don't want
          // January 2025 to be selectable, we want to set the month to June
          if (this.#selectedMonthIndex < month) {
            this.#selectedMonthIndex = month;
          }
        }
      } else {
        // verify if maxDate is before target MM-YYYY
        if (this.yearTarget.value > year) {
          this.yearTarget.value = year;
          // if maxDate was 2027-03-31 and user was on June 2026 and changes year to 2027, since we don't want
          // June 2027 to be selectable, we want to set the month to March
          if (this.#selectedMonthIndex > month) {
            this.#selectedMonthIndex = month;
          }
        }
      }
    }

    this.#selectedYear = this.yearTarget.value;
    this.idempotentConnect();
  }

  // show today on calendar via show today button
  showToday() {
    this.#selectedYear = this.#todaysYear;
    if (this.#onLastDate()) {
      this.#selectedMonthIndex = this.#todaysMonthIndex + 1;
    } else {
      this.#selectedMonthIndex = this.#todaysMonthIndex;
    }

    this.idempotentConnect();
  }

  // handles keyboard inputs on the calendar
  navigateCalendar(event) {
    const handler = this.#getKeyboardHandler(event.key);
    if (handler) {
      // Stops page/dialog scrolling
      event.preventDefault();
      handler.call(this, event);
    }
  }

  #getKeyboardHandler(key) {
    const handlers = {
      " ": this.selectDate.bind(this),
      Enter: this.selectDate.bind(this),
      ArrowLeft: (event) => this.#handleHorizontalNavigation(event, "left"),
      ArrowRight: (event) => this.#handleHorizontalNavigation(event, "right"),
      ArrowUp: (event) => this.#handleVerticalNavigation(event, "up"),
      ArrowDown: (event) => this.#handleVerticalNavigation(event, "down"),
      Home: (event) => this.#handleWeekNavigation(event, "start"),
      End: (event) => this.#handleWeekNavigation(event, "end"),
      PageUp: (event) => this.#handleNavigationByPageKeys(event, "up"),
      PageDown: (event) => this.#handleNavigationByPageKeys(event, "down"),
    };
    return handlers[key];
  }

  // select date either by click or Enter/Space
  selectDate(event) {
    const selectedDate = event.target;
    // return if disabled date is selected (failsafe as they already shouldn't be selectable)
    if (selectedDate.getAttribute("aria-disabled")) return;
    const clickedDate = selectedDate.getAttribute("data-date");

    if (this.rangeValue) {
      this.#selectRangeDate(clickedDate, event);
      return;
    }

    // fill date input value to the selected date
    this.comboboxDatepickerV1InputOutlet.setInputValue(clickedDate);

    if (event.key === " ") {
      this.focusCurrentDate();
    } else {
      this.#hideCalendar();
    }
  }

  // range mode: while an anchor is pending (first date chosen, second not yet), preview the range between the
  // anchor and the hovered/focused date without committing any state. No-ops outside range mode or before an
  // anchor is chosen.
  previewRangeDate(event) {
    if (!this.rangeValue || !this.#rangeAnchor) return;
    const hoveredDate = event.target;
    if (hoveredDate.getAttribute("aria-disabled")) return;
    this.#addStylingToDates(hoveredDate.getAttribute("data-date"));
  }

  // range mode: called when the mouse/focus leaves a date cell, reverting the preview back to the anchor-only
  // (or fully committed) rendering.
  clearRangePreview() {
    if (!this.rangeValue || !this.#rangeAnchor) return;
    this.#addStylingToDates();
  }

  setRangeAnchor(date) {
    if (!this.rangeValue) return;
    this.#rangeAnchor = date || null;
    this.#addStylingToDates();
  }

  clearRangeAnchor() {
    this.#rangeAnchor = null;
    if (this.rangeValue) this.#addStylingToDates();
  }

  // range mode: called whenever the calendar opens or closes. Discards an unfinished calendar pick so it can't
  // outlive the popup, falling back to the lone committed date (if any) as the anchor.
  resetRangeAnchor() {
    this.#rangeAnchor = this.#committedRangeAnchor();
    this.#addStylingToDates();
  }

  // a lone committed start or end date (e.g. typed into one input) anchors the range; the next pick completes it
  #committedRangeAnchor() {
    if (this.#selectedStartDate && this.#selectedEndDate) return null;
    return this.#selectedStartDate || this.#selectedEndDate || null;
  }

  // range mode: first click/Enter/Space sets the anchor (start) date; the second normalizes order and commits
  // the full range. A third click after a completed range starts a brand-new range at that date. The visible
  // input is left untouched until both dates are chosen (see #selectRangeDate's second branch), so it never
  // shows a half-finished range.
  #selectRangeDate(clickedDate, event) {
    if (!this.#rangeAnchor) {
      this.#rangeAnchor = clickedDate;
      this.#updateRangeStatus("start");
      // restyle in place (no grid rebuild) so keyboard focus on the anchor date is preserved
      this.#addStylingToDates();
      if (event.key === " ") this.focusCurrentDate();
      return;
    }

    const start =
      this.#rangeAnchor < clickedDate ? this.#rangeAnchor : clickedDate;
    const end =
      this.#rangeAnchor < clickedDate ? clickedDate : this.#rangeAnchor;
    this.#rangeAnchor = null;
    // triggers a round-trip back through the input controller which re-shares params and rebuilds the grid
    this.comboboxDatepickerV1InputOutlet.setRangeValue(start, end);
    this.#updateRangeStatus("complete");

    if (event.key === " ") {
      this.focusCurrentDate();
    } else {
      this.#hideCalendar();
    }
  }

  #updateRangeStatus(state) {
    if (!this.hasRangeStatusTarget) return;
    const announcements = {
      start: this.rangeStartAnnouncementValue,
      complete: this.rangeCompleteAnnouncementValue,
      cancel: this.rangeCancelAnnouncementValue,
    };
    this.rangeStatusTarget.innerText = announcements[state];
  }

  // clear selection by clicking clear button
  clearSelection() {
    if (this.rangeValue) {
      this.#rangeAnchor = null;
      this.comboboxDatepickerV1InputOutlet.clearRangeValue();
    } else {
      this.comboboxDatepickerV1InputOutlet.setInputValue("");
    }
    this.#hideCalendar();
  }

  // range mode: Escape while a start date picked in the calendar is awaiting its end date undoes that pick
  // instead of closing the calendar. An anchor that is a committed (typed) date isn't pending, so it's kept.
  // Returns true if a pending selection was undone.
  undoPendingRangeSelection() {
    if (
      !this.rangeValue ||
      !this.#rangeAnchor ||
      this.#rangeAnchor === this.#committedRangeAnchor()
    ) {
      return false;
    }

    this.#rangeAnchor = this.#committedRangeAnchor();
    this.#updateRangeStatus("cancel");

    if (this.#selectedStartDate && this.#selectedEndDate) {
      // restore the previously committed range and move the calendar back to its start date
      const startDate = new Date(this.#selectedStartDate);
      this.#selectedYear = startDate.getUTCFullYear();
      this.#selectedMonthIndex = startDate.getUTCMonth();
      this.idempotentConnect();
      focusDate(
        this.calendarTarget,
        getDateNode(this.calendarTarget, this.#selectedStartDate),
      );
    } else {
      // restyle in place (no grid rebuild) so keyboard focus stays on the current date
      this.#addStylingToDates();
    }
    return true;
  }

  // handles ArrowLeft/Right keyboard navigation
  #handleHorizontalNavigation(event, direction) {
    let targetDate;
    const currentDate = parseInt(event.target.innerText);

    if (direction === "left") {
      targetDate = currentDate - 1;
    } else {
      targetDate = currentDate + 1;
    }

    const targetFullDate = this.#getFormattedStringDate(
      this.#selectedYear,
      this.#selectedMonthIndex,
      targetDate,
    );

    // if navigating 'left', check if the minimum date is higher than the target date to prevent navigation
    if (
      direction === "left" &&
      this.#minDate &&
      this.#minDate > targetFullDate
    ) {
      return;
    }

    // if navigating 'right', check if the max date is lower than the target date to prevent navigation
    if (
      direction === "right" &&
      this.#maxDate &&
      targetFullDate > this.#maxDate
    ) {
      return;
    }

    // try to retrieve the target date node, and if the dateNode doesn't exist or is not inMonth (eg: we're on the 1st
    // and navigating back/Arrowleft), change the month based on direction and re-assign dateNode
    let targetDateNode = getDateNode(this.calendarTarget, targetFullDate);
    if (!targetDateNode || !verifyDateIsInMonth(targetDateNode)) {
      direction === "left" ? this.previousMonth() : this.nextMonth();
      targetDateNode = getDateNode(this.calendarTarget, targetFullDate);
    }
    focusDate(this.calendarTarget, targetDateNode);
  }

  // handle ArrowUp/Down keyboard navigation
  #handleVerticalNavigation(event, direction) {
    let targetWeek;
    let targetDate;
    const currentWeek = event.target.parentNode;
    const currentDate = parseInt(event.target.innerText);

    // find previous/next week and deduct/add 7 days since we're navigating by week with vertical navigation
    if (direction === "up") {
      targetWeek = currentWeek.previousElementSibling;
      targetDate = currentDate - 7;
    } else {
      targetWeek = currentWeek.nextElementSibling;
      targetDate = currentDate + 7;
    }

    // target date is the date we'd like to 'end' on after keypress0
    const targetFullDate = this.#getFormattedStringDate(
      this.#selectedYear,
      this.#selectedMonthIndex,
      targetDate,
    );

    // if navigating 'up', check if the minimum date is higher than the target date to prevent navigation
    if (direction === "up" && this.#minDate && this.#minDate > targetFullDate) {
      return;
    }

    // if navigating 'down', check if the maximum date is lower than the target date to prevent navigation
    if (
      direction === "down" &&
      this.#maxDate &&
      targetFullDate > this.#maxDate
    ) {
      return;
    }

    // try to retrieve the target date node, and if target week is non-existant (eg: we're going up and we're already
    // currently on the first week), or the dateNode doesn't exist or is not inMonth, change the month based on
    // direction and re-assign dateNode
    let targetDateNode = getDateNode(this.calendarTarget, targetFullDate);
    if (!targetWeek || !verifyDateIsInMonth(targetDateNode)) {
      direction === "up" ? this.previousMonth() : this.nextMonth();
      targetDateNode = getDateNode(this.calendarTarget, targetFullDate);
    }
    focusDate(this.calendarTarget, targetDateNode);
  }

  // navigate to start or end of the week by Home and End keys, excluding disabled and outOfMonth dates
  #handleWeekNavigation(event, direction) {
    const currentWeekNode = event.target.parentElement;
    const activeDateNodes = currentWeekNode.querySelectorAll(
      ':not([aria-disabled="true"]):not([data-date-within-month-position="outOfMonth"])',
    );

    const dateNodeToFocus =
      direction === "start"
        ? activeDateNodes[0]
        : activeDateNodes[activeDateNodes.length - 1];
    focusDate(this.calendarTarget, dateNodeToFocus);
  }

  #handleNavigationByPageKeys(event, direction) {
    let dateToFocus = event.target.innerText;
    if (event.shiftKey) {
      if (direction === "up") {
        this.yearTarget.value = parseInt(this.yearTarget.value) - 1;
        this.#performYearChange(true);
      } else {
        this.yearTarget.value = parseInt(this.yearTarget.value) + 1;
        this.#performYearChange(false);
      }
      // if we're on Feb 29 and change year, we can default to Feb 28 of the before/after year
      if (this.#selectedMonthIndex === 1 && parseInt(dateToFocus) === 29) {
        dateToFocus = 28;
      }
    } else {
      direction === "up" ? this.previousMonth() : this.nextMonth();
      // when changing, and we're on a potential 'last of month' date, verify if date exists
      // eg: focused on Jan 31st, and going to next month, we want to focus Feb 28/29 (leap year) since 31 doesn't
      // exist
      if (dateToFocus > 28) {
        dateToFocus = this.#verifyLastDate(dateToFocus);
      }
    }

    const targetDate = this.#getFormattedStringDate(
      this.#selectedYear,
      this.#selectedMonthIndex,
      dateToFocus,
    );

    const nodeToFocus =
      direction === "up"
        ? this.#verifyMinDateFocus(targetDate)
        : this.#verifyMaxDateFocus(targetDate);

    focusDate(this.calendarTarget, nodeToFocus);
  }

  #verifyLastDate(date) {
    if (this.#selectedMonthIndex === 1) {
      return this.#getFebLastDate(this.#selectedYear);
    } else {
      return date > DAYS_IN_MONTH[this.#selectedMonthIndex]
        ? DAYS_IN_MONTH[this.#selectedMonthIndex]
        : date;
    }
  }

  #verifyMinDateFocus(targetDate) {
    if (this.#minDate) {
      const minDateNode = getDateNode(this.calendarTarget, this.#minDate);
      // if there's a minimum date and it exists in the calendar, and is after targetDate,
      // focus minDate,
      // else focus targetDate
      if (
        minDateNode &&
        verifyDateIsInMonth(minDateNode) &&
        this.#minDate > targetDate
      ) {
        return minDateNode;
      }
    }

    return getDateNode(this.calendarTarget, targetDate);
  }

  #verifyMaxDateFocus(targetDate) {
    if (this.#maxDate) {
      const maxDateNode = getDateNode(this.calendarTarget, this.#maxDate);
      // if there's a maximum date and it exists in the calendar, and is before targetDate,
      // focus maxDate,
      // else focus targetDate
      if (
        maxDateNode &&
        verifyDateIsInMonth(maxDateNode) &&
        targetDate > this.#maxDate
      ) {
        return maxDateNode;
      }
    }
    return getDateNode(this.calendarTarget, targetDate);
  }

  #preventMonthNavigation(boundaryDate) {
    if (boundaryDate) {
      const boundaryDateNode = getDateNode(this.calendarTarget, boundaryDate);
      if (boundaryDateNode && verifyDateIsInMonth(boundaryDateNode))
        return true;
    }
    return false;
  }

  // getFirst/LastFocusableElement is used by datepicker/input_controller.js for Tab logic
  getFirstFocusableElement() {
    return this.backButtonTarget;
  }

  getLastFocusableElement() {
    return this.clearButtonTarget;
  }

  focusCurrentDate() {
    const currentDate =
      this.calendarTarget.querySelectorAll('[tabindex="0"]')[0];
    focusDate(this.calendarTarget, currentDate);
  }

  #getDateAriaLabel(year, month, day) {
    if (this.localeValue === "fr") {
      return `${day} ${month}, ${year}`;
    } else {
      return `${month} ${day}, ${year}`;
    }
  }

  #getFormattedStringDate(year, monthIndex, day) {
    const d = new Date(year, monthIndex, day);
    const y = d.getFullYear();
    const m = String(d.getMonth() + 1).padStart(2, "0");
    const dd = String(d.getDate()).padStart(2, "0");
    return `${y}-${m}-${dd}`;
  }

  #hideCalendar() {
    this.comboboxDatepickerV1InputOutlet.hideCalendar();
    this.comboboxDatepickerV1InputOutlet.focusDatepickerInput();
  }
}
