import spreadsheet from "xlsx";

const ROW_CHUNK_SIZE = 100;
const MAX_RETRY_ATTEMPTS = 3;
const RETRY_DELAY_MS = 250;
const SUPPORTED_MIME_TYPES = [
  "text/csv",
  "text/tab-separated-values",
  "application/vnd.ms-excel",
  "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
];
const readOptionsForMimeType = (mimeType) => {
  // For CSV/TSV files, use raw: true to prevent type coercion
  if (mimeType === "text/csv" || mimeType === "text/tab-separated-values") {
    return { raw: true };
  }

  // For XLSX/XLS files, use cellDates: true to convert date cells to Date objects
  return { cellDates: true };
};

const buildBulkUpdateSampleMetadataMutation = (namespaceField) => `
  mutation BulkUpdateSampleMetadata($metadata: JSON!, $${namespaceField}: ID!) {
    bulkUpdateSampleMetadata(
      input: {
        metadata: $metadata
        ${namespaceField}: $${namespaceField}
      }
    ) {
      overallStatus
      status
      errors {
        path
        message
      }
    }
  }
`;

const namespaceSelection = ({ groupId, groupPuid, projectId, projectPuid }) => {
  if (groupId) return { field: "groupId", value: groupId };
  if (groupPuid) return { field: "groupPuid", value: groupPuid };
  if (projectId) return { field: "projectId", value: projectId };
  if (projectPuid) return { field: "projectPuid", value: projectPuid };

  return null;
};

const retryableError = (message, cause) => {
  const error = new Error(message, { cause });
  error.retryable = true;

  return error;
};

const postGraphql = async ({
  graphqlUrl,
  query,
  variables,
  operationName,
  csrfToken,
}) => {
  let response;

  try {
    response = await fetch(graphqlUrl, {
      method: "POST",
      credentials: "same-origin",
      headers: {
        "Content-Type": "application/json",
        Accept: "application/graphql-response+json, application/json",
        ...(csrfToken ? { "X-CSRF-Token": csrfToken } : {}),
      },
      body: JSON.stringify({ query, variables, operationName }),
    });
  } catch (error) {
    throw retryableError(
      `Network error while updating sample metadata: ${error?.message || "request failed"}`,
      error,
    );
  }

  if (!response.ok) {
    if (response.status === 429 || response.status >= 500) {
      throw retryableError(`GraphQL request failed (${response.status}).`);
    }

    throw new Error(`GraphQL request failed (${response.status}).`);
  }

  let payload;

  try {
    payload = await response.json();
  } catch {
    throw new Error("GraphQL response was not valid JSON.");
  }

  if (Array.isArray(payload?.errors) && payload.errors.length > 0) {
    const firstMessage = payload.errors[0]?.message;
    throw new Error(firstMessage || "GraphQL request failed.");
  }

  return payload;
};

export const bulkUpdateSampleMetadata = async ({
  graphqlUrl,
  csrfToken,
  metadata,
  groupId,
  groupPuid,
  projectId,
  projectPuid,
}) => {
  if (!graphqlUrl) {
    throw new Error("Missing GraphQL endpoint for linelist import.");
  }

  if (!metadata || typeof metadata !== "object") {
    throw new Error("Metadata payload is required for import.");
  }

  const selectedNamespace = namespaceSelection({
    groupId,
    groupPuid,
    projectId,
    projectPuid,
  });

  if (!selectedNamespace) {
    throw new Error(
      "One of groupId, groupPuid, projectId, or projectPuid is required.",
    );
  }

  const variables = {
    metadata,
    [selectedNamespace.field]: selectedNamespace.value,
  };

  const payload = await postGraphql({
    graphqlUrl,
    query: buildBulkUpdateSampleMetadataMutation(selectedNamespace.field),
    variables,
    operationName: "BulkUpdateSampleMetadata",
    csrfToken,
  });

  return payload?.data?.bulkUpdateSampleMetadata;
};

const workbookFromFile = async (file, readOptions = {}) => {
  const workbook = spreadsheet.read(await file.arrayBuffer(), readOptions);
  const worksheetName = workbook.SheetNames[0];

  return { workbook, worksheet: workbook.Sheets[worksheetName] };
};

const worksheetHeaders = (worksheet) =>
  spreadsheet.utils.sheet_to_json(worksheet, { header: 1 })[0] || [];

const formatCellValue = (cell) => {
  if (!cell) return null;

  const { v } = cell;

  // If cellDates is true, date cells have already been converted to Date objects
  if (v instanceof Date) {
    // For time-only cells (where only the fraction of a day is set),
    // convert to HH:MM:SS format. Check year/month/date directly for clarity:
    // Excel time-only cells are represented with the epoch date (1899-12-30).
    // This approach is correct for real-world data since dates before 1900
    // are extremely rare in spreadsheets.
    const year = v.getUTCFullYear();
    const month = v.getUTCMonth() + 1; // getUTCMonth() returns 0-11
    const date = v.getUTCDate();

    if (year === 1899 && month === 12 && date === 30) {
      const hours = String(v.getUTCHours()).padStart(2, "0");
      const minutes = String(v.getUTCMinutes()).padStart(2, "0");
      const seconds = String(v.getUTCSeconds()).padStart(2, "0");
      return `${hours}:${minutes}:${seconds}`;
    }

    // For regular date/datetime cells, return ISO format (date only or full datetime)
    const isoString = v.toISOString();
    // Check if it's a date-only value (no time component beyond 00:00:00)
    if (isoString.endsWith("T00:00:00.000Z")) {
      return isoString.split("T")[0];
    }
    return isoString;
  }

  // For non-date values, return as-is, normalizing a missing/nullish
  // value (e.g. a formatted-but-empty cell with no `v` property) to null
  // so blank-row detection treats it as empty.
  return v ?? null;
};

const rowValue = (worksheet, row, column) =>
  formatCellValue(
    worksheet[spreadsheet.utils.encode_cell({ r: row, c: column })],
  );

const rowHasValues = (worksheet, row, range) => {
  for (let column = range.s.c; column <= range.e.c; column += 1) {
    if (rowValue(worksheet, row, column) !== null) return true;
  }
  return false;
};

const spreadsheetRowCount = (worksheet, range) => {
  let count = 0;
  for (let row = range.s.r + 1; row <= range.e.r; row += 1) {
    if (rowHasValues(worksheet, row, range)) count += 1;
  }
  return count;
};

const spreadsheetRows = function* ({
  worksheet,
  headers,
  sampleIdColumn,
  metadataColumns,
  ignoreEmptyValues,
}) {
  const range = spreadsheet.utils.decode_range(worksheet["!ref"] || "A1");
  const normalizedHeaders = headers.map((header) => String(header));
  const headerIndexes = new Map(
    normalizedHeaders.map((header, index) => [header, index]),
  );
  const sampleIdColumnIndex = headerIndexes.get(String(sampleIdColumn));

  for (let row = range.s.r + 1; row <= range.e.r; row += 1) {
    if (!rowHasValues(worksheet, row, range)) continue;

    const metadata = {};

    metadataColumns.forEach((column) => {
      const value = rowValue(worksheet, row, headerIndexes.get(String(column)));
      if (!ignoreEmptyValues || value != null) metadata[column] = value;
    });

    yield [rowValue(worksheet, row, sampleIdColumnIndex), metadata];
  }
};

const importRowChunks = async ({
  rows,
  graphqlUrl,
  csrfToken,
  groupId,
  groupPuid,
  projectId,
  projectPuid,
  total,
}) => {
  let importedCount = 0;
  let rowChunk = [];

  for (const row of rows) {
    rowChunk.push(row);
    if (rowChunk.length < ROW_CHUNK_SIZE) continue;

    const result = await importRowChunkWithRetry({
      rowChunk,
      graphqlUrl,
      csrfToken,
      groupId,
      groupPuid,
      projectId,
      projectPuid,
      current: importedCount,
      total,
    });
    importedCount += rowChunk.length;
    self.postMessage({
      type: "progress",
      current: importedCount,
      total,
      result,
    });
    rowChunk = [];
  }

  if (rowChunk.length > 0) {
    const result = await importRowChunkWithRetry({
      rowChunk,
      graphqlUrl,
      csrfToken,
      groupId,
      groupPuid,
      projectId,
      projectPuid,
      current: importedCount,
      total,
    });
    importedCount += rowChunk.length;
    self.postMessage({
      type: "progress",
      current: importedCount,
      total,
      result,
    });
  }
};

const importRowChunk = async ({
  rowChunk,
  graphqlUrl,
  csrfToken,
  groupId,
  groupPuid,
  projectId,
  projectPuid,
}) => {
  /* v8 ignore next */
  if (rowChunk.length === 0) return null;

  return bulkUpdateSampleMetadata({
    graphqlUrl,
    csrfToken,
    metadata: Object.fromEntries(rowChunk),
    groupId,
    groupPuid,
    projectId,
    projectPuid,
  });
};

const importRowChunkWithRetry = async ({ current, total, ...options }) => {
  for (let attempt = 0; ; attempt += 1) {
    try {
      return await importRowChunk(options);
    } catch (error) {
      if (!error.retryable || attempt >= MAX_RETRY_ATTEMPTS) throw error;

      self.postMessage({
        type: "retry",
        current,
        total,
        attempt: attempt + 1,
        maxAttempts: MAX_RETRY_ATTEMPTS,
      });
      await new Promise((resolve) => {
        setTimeout(resolve, RETRY_DELAY_MS * 2 ** attempt);
      });
    }
  }
};

self.onmessage = async (event) => {
  const {
    type,
    csrf_token: csrfToken,
    mime_type: mimeType,
    graphql_url: graphqlUrl,
    group_id: groupId,
    group_puid: groupPuid,
    project_id: projectId,
    project_puid: projectPuid,
    rows,
    file,
    sample_id_column: sampleIdColumn,
    metadata_columns: metadataColumns,
    ignore_empty_values: ignoreEmptyValues,
  } = event.data || {};

  if (type === "read_headers") {
    try {
      const { worksheet } = await workbookFromFile(
        file,
        Object.assign({ sheetRows: 1 }, readOptionsForMimeType(mimeType)),
      );
      self.postMessage({
        type: "headers",
        headers: worksheetHeaders(worksheet),
      });
    } catch (error) {
      self.postMessage({
        type: "error",
        message: error?.message || "Unable to read the uploaded spreadsheet.",
      });
    }
    return;
  }

  if (!SUPPORTED_MIME_TYPES.includes(mimeType)) {
    self.postMessage({
      type: "error",
      message: "Unsupported linelist format.",
    });
    return;
  }

  try {
    if (file) {
      const { worksheet } = await workbookFromFile(
        file,
        readOptionsForMimeType(mimeType),
      );
      const headers = worksheetHeaders(worksheet);
      const range = spreadsheet.utils.decode_range(worksheet["!ref"] || "A1");
      await importRowChunks({
        rows: spreadsheetRows({
          worksheet,
          headers,
          sampleIdColumn,
          metadataColumns,
          ignoreEmptyValues,
        }),
        graphqlUrl,
        csrfToken,
        groupId,
        groupPuid,
        projectId,
        projectPuid,
        // Count separately so progress excludes blank rows without materializing all metadata rows.
        total: spreadsheetRowCount(worksheet, range),
      });
    } else {
      await importRowChunks({
        rows,
        graphqlUrl,
        csrfToken,
        groupId,
        groupPuid,
        projectId,
        projectPuid,
        total: rows.length,
      });
    }
    self.postMessage({ type: "done" });
  } catch (error) {
    self.postMessage({
      type: "error",
      message: error?.message || "Unexpected error while importing metadata.",
    });
  }
};
