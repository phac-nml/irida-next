import spreadsheet from "xlsx";
import {
  buildBulkUpdateSampleMetadataMutation,
  namespaceSelection,
  postGraphql,
  withRetry,
} from "./graphql_worker_utils.js";

const ROW_CHUNK_SIZE = 100;
const SUPPORTED_MIME_TYPES = [
  "text/csv",
  "text/tab-separated-values",
  "application/vnd.ms-excel",
  "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
];
const HEADER_READ_OPTIONS = { sheetRows: 1 };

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
    networkErrorPrefix: "Network error while updating sample metadata",
  });

  return payload?.data?.bulkUpdateSampleMetadata;
};

const workbookFromFile = async (file, readOptions = {}) => {
  const workbook = spreadsheet.read(await file.arrayBuffer(), readOptions);
  const worksheetName = workbook.SheetNames[0];

  return workbook.Sheets[worksheetName];
};

const worksheetHeaders = (worksheet) =>
  spreadsheet.utils.sheet_to_json(worksheet, { header: 1 })[0] || [];

const rowValue = (worksheet, row, column) =>
  worksheet[spreadsheet.utils.encode_cell({ r: row, c: column })]?.v ?? null;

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
  const headerIndexes = new Map(
    headers.map((header, index) => [header, index]),
  );
  const sampleIdColumnIndex = headerIndexes.get(sampleIdColumn);

  for (let row = range.s.r + 1; row <= range.e.r; row += 1) {
    if (!rowHasValues(worksheet, row, range)) continue;

    const metadata = {};

    metadataColumns.forEach((column) => {
      const value = rowValue(worksheet, row, headerIndexes.get(column));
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
  return withRetry({
    current,
    total,
    onRetry: (retry) => self.postMessage({ type: "retry", ...retry }),
    operation: () => importRowChunk(options),
  });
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
      const worksheet = await workbookFromFile(file, HEADER_READ_OPTIONS);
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
      const worksheet = await workbookFromFile(file);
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
