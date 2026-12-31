import {
  buildBulkUpdateSampleMetadataMutation,
  DEFAULT_PAGE_SIZE,
  ensureNamespaceSelection,
  MAX_PAGE_SIZE,
  namespaceSelection,
  postGraphql,
  withRetry,
} from "./graphql_worker_utils.js";

const DEFAULT_BATCH_SIZE = 100;
export const MAX_SNAPSHOT_SAMPLES = 10_000;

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

const ensureGraphqlUrl = (graphqlUrl) => {
  if (!graphqlUrl) {
    throw new Error("Missing GraphQL endpoint for bulk metadata update.");
  }
};

const validPositiveInteger = (value) => Number.isInteger(value) && value > 0;

const normalizePageSize = (pageSize) => {
  if (pageSize == null) return DEFAULT_PAGE_SIZE;
  if (!validPositiveInteger(pageSize)) {
    throw new Error("Page size must be a positive integer.");
  }
  if (pageSize > MAX_PAGE_SIZE) {
    throw new Error(`Page size must not exceed ${MAX_PAGE_SIZE}.`);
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
    const payload = await postGraphql({
      graphqlUrl,
      query: GROUP_FILTERED_SAMPLES_QUERY,
      variables: {
        groupId: selection.value,
        filter,
        first,
        after,
        metadataKeys,
      },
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
  maxSamples = MAX_SNAPSHOT_SAMPLES,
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
  if (!validPositiveInteger(maxSamples)) {
    throw new Error("Snapshot sample cap must be a positive integer.");
  }

  let resolvedSelection = selection;
  if (selection.field === "groupPuid") {
    const groupId = await withRetry({
      current: 0,
      total: null,
      onRetry,
      operation: () =>
        resolveGroupIdFromPuid({
          graphqlUrl,
          csrfToken,
          groupPuid: selection.value,
        }),
    });
    resolvedSelection = { field: "groupId", value: groupId, scope: "group" };
  }
  const seen = new Set();
  const samples = [];
  let totalCount = 0;
  let hasNextPage = true;
  let after = null;
  let firstPage = true;
  const seenCursors = new Set();

  while (hasNextPage) {
    const connection = await withRetry({
      current: samples.length,
      total: totalCount || null,
      onRetry,
      operation: () =>
        fetchSampleSnapshotPage({
          graphqlUrl,
          csrfToken,
          selection: resolvedSelection,
          filter,
          metadataKeys: normalizedMetadataKeys,
          first: normalizedPageSize,
          after,
        }),
    });

    const pageSamples = snapshotNodesFromConnection(connection);
    if (firstPage) {
      if (
        !Number.isInteger(connection?.totalCount) ||
        connection.totalCount < 0
      ) {
        throw new Error("GraphQL response included an invalid total count.");
      }
      totalCount = connection.totalCount;
      if (totalCount > maxSamples) {
        throw new Error(
          `Snapshot contains ${totalCount} samples, exceeding the maximum of ${maxSamples}.`,
        );
      }
      firstPage = false;
    }

    if (samples.length + pageSamples.length > maxSamples) {
      throw new Error(`Snapshot exceeds the maximum of ${maxSamples} samples.`);
    }
    pageSamples.forEach((sample) => {
      if (seen.has(sample.puid)) return;
      seen.add(sample.puid);
      samples.push(sample);
    });

    const pageInfo = connection?.pageInfo;
    if (!pageInfo || typeof pageInfo.hasNextPage !== "boolean") {
      throw new Error("GraphQL response included invalid pageInfo.");
    }
    hasNextPage = pageInfo.hasNextPage;
    if (hasNextPage) {
      if (
        typeof pageInfo.endCursor !== "string" ||
        pageInfo.endCursor.length === 0 ||
        seenCursors.has(pageInfo.endCursor)
      ) {
        throw new Error(
          "GraphQL response included an invalid or repeated pagination cursor.",
        );
      }
      seenCursors.add(pageInfo.endCursor);
      after = pageInfo.endCursor;
    } else {
      after = null;
    }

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
  let hasSuccessful = false;
  let hasPartial = false;
  let hasUnsuccessful = false;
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

    hasSuccessful ||= batchResult?.overallStatus === "successful";
    hasPartial ||= batchResult?.overallStatus === "successful with errors";
    hasUnsuccessful ||= batchResult?.overallStatus === "unsuccessful";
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
    overallStatus:
      !hasSuccessful && !hasPartial && hasUnsuccessful
        ? "unsuccessful"
        : errors.length || hasPartial || hasUnsuccessful
          ? "successful with errors"
          : hasSuccessful
            ? "successful"
            : "unsuccessful",
    status: mergedStatus,
    errors,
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
    max_samples: maxSamples,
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
        maxSamples,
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
