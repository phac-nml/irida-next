const DEFAULT_PAGE_SIZE = 100;
const DEFAULT_BATCH_SIZE = 100;
const MAX_RETRY_ATTEMPTS = 3;
const RETRY_DELAY_MS = 250;

const GROUP_BY_PUID_QUERY = `
  query GroupByPuid($groupPuid: ID!) {
    group(puid: $groupPuid) {
      id
    }
  }
`;

const GROUP_FILTERED_SAMPLES_QUERY = `
  query GroupFilteredSamplesSnapshot(
    $groupId: ID!
    $filter: SampleFilter
    $first: Int!
    $after: String
    $metadataKeys: [String!]
  ) {
    samples(
      groupId: $groupId
      filter: $filter
      first: $first
      after: $after
    ) {
      nodes {
        puid
        metadata(keys: $metadataKeys)
      }
      pageInfo {
        hasNextPage
        endCursor
      }
      totalCount
    }
  }
`;

const PROJECT_FILTERED_SAMPLES_BY_PUID_QUERY = `
  query ProjectFilteredSamplesSnapshotByPuid(
    $projectPuid: ID!
    $filter: SampleFilter
    $first: Int!
    $after: String
    $metadataKeys: [String!]
  ) {
    project(puid: $projectPuid) {
      id
      samples(
        filter: $filter
        first: $first
        after: $after
      ) {
        nodes {
          puid
          metadata(keys: $metadataKeys)
        }
        pageInfo {
          hasNextPage
          endCursor
        }
        totalCount
      }
    }
  }
`;

const PROJECT_FILTERED_SAMPLES_BY_ID_QUERY = `
  query ProjectFilteredSamplesSnapshotById(
    $projectId: ID!
    $filter: SampleFilter
    $first: Int!
    $after: String
    $metadataKeys: [String!]
  ) {
    project: node(id: $projectId) {
      ... on Project {
        id
        samples(
          filter: $filter
          first: $first
          after: $after
        ) {
          nodes {
            puid
            metadata(keys: $metadataKeys)
          }
          pageInfo {
            hasNextPage
            endCursor
          }
          totalCount
        }
      }
    }
  }
`;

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

const retryableError = (message, cause) => {
  const error = new Error(message, { cause });
  error.retryable = true;
  return error;
};

const ensureGraphqlUrl = (graphqlUrl) => {
  if (!graphqlUrl) {
    throw new Error("Missing GraphQL endpoint for bulk metadata update.");
  }
};

const namespaceSelection = ({ groupId, groupPuid, projectId, projectPuid }) => {
  if (groupId) return { field: "groupId", value: groupId, scope: "group" };
  if (groupPuid)
    return { field: "groupPuid", value: groupPuid, scope: "group" };
  if (projectId)
    return { field: "projectId", value: projectId, scope: "project" };
  if (projectPuid)
    return { field: "projectPuid", value: projectPuid, scope: "project" };
  return null;
};

const ensureNamespaceSelection = (selection) => {
  if (!selection) {
    throw new Error(
      "One of groupId, groupPuid, projectId, or projectPuid is required.",
    );
  }
};

const validPositiveInteger = (value) => Number.isInteger(value) && value > 0;

const normalizePageSize = (pageSize) => {
  if (pageSize == null) return DEFAULT_PAGE_SIZE;
  if (!validPositiveInteger(pageSize)) {
    throw new Error("Page size must be a positive integer.");
  }
  return pageSize;
};

const normalizeBatchSize = (batchSize) => {
  if (batchSize == null) return DEFAULT_BATCH_SIZE;
  if (!validPositiveInteger(batchSize)) {
    throw new Error("Batch size must be a positive integer.");
  }
  return batchSize;
};

const normalizeMetadataKeys = (metadataKeys) => {
  if (metadataKeys == null) return null;
  if (
    !Array.isArray(metadataKeys) ||
    !metadataKeys.every((key) => typeof key === "string")
  ) {
    throw new Error("metadataKeys must be an array of strings.");
  }
  return metadataKeys;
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
      `Network error while processing bulk metadata update: ${error?.message || "request failed"}`,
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

const wait = (ms) =>
  new Promise((resolve) => {
    setTimeout(resolve, ms);
  });

const withRetry = async ({
  current,
  total,
  /* c8 ignore next */
  onRetry = () => {},
  operation,
}) => {
  for (let attempt = 0; ; attempt += 1) {
    try {
      return await operation();
    } catch (error) {
      if (!error.retryable || attempt >= MAX_RETRY_ATTEMPTS) throw error;

      onRetry({
        current,
        total,
        attempt: attempt + 1,
        maxAttempts: MAX_RETRY_ATTEMPTS,
      });

      await wait(RETRY_DELAY_MS * 2 ** attempt);
    }
  }
};

const resolveGroupIdFromPuid = async ({ graphqlUrl, csrfToken, groupPuid }) => {
  const payload = await postGraphql({
    graphqlUrl,
    query: GROUP_BY_PUID_QUERY,
    variables: { groupPuid },
    operationName: "GroupByPuid",
    csrfToken,
  });

  const groupId = payload?.data?.group?.id;
  if (!groupId) {
    throw new Error(`Group not found by provided PUID: ${groupPuid}`);
  }

  return groupId;
};

const snapshotNodesFromConnection = (connection) => {
  if (!connection) {
    throw new Error("GraphQL response did not include a samples connection.");
  }

  if (!Array.isArray(connection.nodes)) {
    throw new Error("GraphQL response did not include sample nodes.");
  }

  return connection.nodes
    .filter((node) => typeof node?.puid === "string" && node.puid.length > 0)
    .map((node) => ({
      puid: node.puid,
      metadata: node.metadata || {},
    }));
};

const fetchSampleSnapshotPage = async ({
  graphqlUrl,
  csrfToken,
  selection,
  filter,
  metadataKeys,
  first,
  after,
}) => {
  if (selection.scope === "group") {
    const groupId =
      selection.field === "groupPuid"
        ? await resolveGroupIdFromPuid({
            graphqlUrl,
            csrfToken,
            groupPuid: selection.value,
          })
        : selection.value;

    const payload = await postGraphql({
      graphqlUrl,
      query: GROUP_FILTERED_SAMPLES_QUERY,
      variables: { groupId, filter, first, after, metadataKeys },
      operationName: "GroupFilteredSamplesSnapshot",
      csrfToken,
    });

    return payload?.data?.samples;
  }

  if (selection.field === "projectPuid") {
    const payload = await postGraphql({
      graphqlUrl,
      query: PROJECT_FILTERED_SAMPLES_BY_PUID_QUERY,
      variables: {
        projectPuid: selection.value,
        filter,
        first,
        after,
        metadataKeys,
      },
      operationName: "ProjectFilteredSamplesSnapshotByPuid",
      csrfToken,
    });

    const project = payload?.data?.project;
    if (!project?.id) {
      throw new Error(`Project not found by provided PUID: ${selection.value}`);
    }

    return project.samples;
  }

  const payload = await postGraphql({
    graphqlUrl,
    query: PROJECT_FILTERED_SAMPLES_BY_ID_QUERY,
    variables: {
      projectId: selection.value,
      filter,
      first,
      after,
      metadataKeys,
    },
    operationName: "ProjectFilteredSamplesSnapshotById",
    csrfToken,
  });

  const project = payload?.data?.project;
  if (!project?.id) {
    throw new Error(`Project not found by provided ID: ${selection.value}`);
  }

  return project.samples;
};

export const snapshotSamplesByFilter = async ({
  graphqlUrl,
  csrfToken,
  filter = null,
  metadataKeys = null,
  pageSize = DEFAULT_PAGE_SIZE,
  /* c8 ignore next */
  onProgress = () => {},
  /* c8 ignore next */
  onRetry = () => {},
  ...namespace
}) => {
  ensureGraphqlUrl(graphqlUrl);
  const selection = namespaceSelection(namespace);
  ensureNamespaceSelection(selection);

  const normalizedPageSize = normalizePageSize(pageSize);
  const normalizedMetadataKeys = normalizeMetadataKeys(metadataKeys);

  const seen = new Set();
  const samples = [];
  let totalCount = 0;
  let hasNextPage = true;
  let after = null;
  let firstPage = true;

  while (hasNextPage) {
    const connection = await withRetry({
      current: samples.length,
      total: totalCount || null,
      onRetry,
      operation: () =>
        fetchSampleSnapshotPage({
          graphqlUrl,
          csrfToken,
          selection,
          filter,
          metadataKeys: normalizedMetadataKeys,
          first: normalizedPageSize,
          after,
        }),
    });

    if (firstPage) {
      totalCount = connection?.totalCount || 0;
      firstPage = false;
    }

    snapshotNodesFromConnection(connection).forEach((sample) => {
      if (seen.has(sample.puid)) return;
      seen.add(sample.puid);
      samples.push(sample);
    });

    hasNextPage = !!connection?.pageInfo?.hasNextPage;
    after = connection?.pageInfo?.endCursor || null;

    onProgress({
      phase: "snapshot",
      current: samples.length,
      total: totalCount,
    });
  }

  return {
    totalCount,
    matchedCount: samples.length,
    samples,
  };
};

const chunkEntries = (entries, size) => {
  const chunks = [];
  for (let index = 0; index < entries.length; index += size) {
    chunks.push(entries.slice(index, index + size));
  }
  return chunks;
};

const validateMetadataBatchInput = (metadata) => {
  if (!metadata || typeof metadata !== "object" || Array.isArray(metadata)) {
    throw new Error(
      "Metadata payload must be an object keyed by sample identifier.",
    );
  }
};

const bulkUpdateSampleMetadata = async ({
  graphqlUrl,
  csrfToken,
  metadata,
  selection,
}) => {
  const payload = await postGraphql({
    graphqlUrl,
    query: buildBulkUpdateSampleMetadataMutation(selection.field),
    variables: {
      metadata,
      [selection.field]: selection.value,
    },
    operationName: "BulkUpdateSampleMetadata",
    csrfToken,
  });

  return payload?.data?.bulkUpdateSampleMetadata || {};
};

const aggregateOverallStatus = ({ batchResults, errors }) => {
  const statuses = batchResults
    .map((result) => result?.overallStatus)
    .filter(Boolean);

  if (!statuses.length) return "unsuccessful";

  const hasSuccessful = statuses.some((status) => status === "successful");
  const hasErrors = errors.length > 0;
  const hasPartial = statuses.some(
    (status) => status === "successful with errors",
  );
  const hasUnsuccessful = statuses.some((status) => status === "unsuccessful");

  if (!hasSuccessful && !hasPartial && hasUnsuccessful) {
    return "unsuccessful";
  }

  if (hasErrors || hasPartial || hasUnsuccessful) {
    return "successful with errors";
  }

  return "successful";
};

export const applyBulkUpdateSampleMetadataBatches = async ({
  graphqlUrl,
  csrfToken,
  metadata,
  batchSize = DEFAULT_BATCH_SIZE,
  /* c8 ignore next */
  onProgress = () => {},
  /* c8 ignore next */
  onRetry = () => {},
  ...namespace
}) => {
  ensureGraphqlUrl(graphqlUrl);
  const selection = namespaceSelection(namespace);
  ensureNamespaceSelection(selection);
  validateMetadataBatchInput(metadata);

  const normalizedBatchSize = normalizeBatchSize(batchSize);
  const entries = Object.entries(metadata);
  const total = entries.length;

  if (!total) {
    throw new Error("Metadata payload must contain at least one sample.");
  }

  const mergedStatus = {};
  const errors = [];
  const batchResults = [];
  let processed = 0;

  for (const chunk of chunkEntries(entries, normalizedBatchSize)) {
    const chunkPayload = Object.fromEntries(chunk);

    const batchResult = await withRetry({
      current: processed,
      total,
      onRetry,
      operation: () =>
        bulkUpdateSampleMetadata({
          graphqlUrl,
          csrfToken,
          metadata: chunkPayload,
          selection,
        }),
    });

    batchResults.push(batchResult);
    Object.assign(mergedStatus, batchResult?.status || {});
    errors.push(...(batchResult?.errors || []));

    processed += chunk.length;
    onProgress({
      phase: "apply",
      current: processed,
      total,
      result: batchResult,
    });
  }

  return {
    overallStatus: aggregateOverallStatus({ batchResults, errors }),
    status: mergedStatus,
    errors,
    batchResults,
  };
};

self.onmessage = async (event) => {
  const data = event.data || {};
  const {
    type,
    graphql_url: graphqlUrl,
    csrf_token: csrfToken,
    filter,
    metadata_keys: metadataKeys,
    page_size: pageSize,
    metadata,
    batch_size: batchSize,
    group_id: groupId,
    group_puid: groupPuid,
    project_id: projectId,
    project_puid: projectPuid,
  } = data;

  try {
    if (type === "snapshot") {
      const result = await snapshotSamplesByFilter({
        graphqlUrl,
        csrfToken,
        filter,
        metadataKeys,
        pageSize,
        groupId,
        groupPuid,
        projectId,
        projectPuid,
        onProgress: (progress) => {
          self.postMessage({ type: "progress", ...progress });
        },
        onRetry: (retry) => {
          self.postMessage({ type: "retry", phase: "snapshot", ...retry });
        },
      });

      self.postMessage({ type: "snapshot_done", ...result });
      return;
    }

    if (type === "apply") {
      const result = await applyBulkUpdateSampleMetadataBatches({
        graphqlUrl,
        csrfToken,
        metadata,
        batchSize,
        groupId,
        groupPuid,
        projectId,
        projectPuid,
        onProgress: (progress) => {
          self.postMessage({ type: "progress", ...progress });
        },
        onRetry: (retry) => {
          self.postMessage({ type: "retry", phase: "apply", ...retry });
        },
      });

      self.postMessage({ type: "apply_done", result });
      return;
    }

    throw new Error("Unsupported worker message type.");
  } catch (error) {
    self.postMessage({
      type: "error",
      /* c8 ignore next */
      message:
        error?.message ||
        "Unexpected error while processing bulk metadata update.",
    });
  }
};
