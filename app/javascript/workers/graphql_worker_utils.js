export const MAX_RETRY_ATTEMPTS = 3;
export const RETRY_DELAY_MS = 250;
export const DEFAULT_PAGE_SIZE = 100;
export const MAX_PAGE_SIZE = 100;

export const namespaceSelection = ({
  groupId,
  groupPuid,
  projectId,
  projectPuid,
}) => {
  if (groupId) return { field: "groupId", value: groupId, scope: "group" };
  if (groupPuid)
    return { field: "groupPuid", value: groupPuid, scope: "group" };
  if (projectId)
    return { field: "projectId", value: projectId, scope: "project" };
  if (projectPuid)
    return { field: "projectPuid", value: projectPuid, scope: "project" };
  return null;
};

export const ensureNamespaceSelection = (selection) => {
  if (!selection) {
    throw new Error(
      "One of groupId, groupPuid, projectId, or projectPuid is required.",
    );
  }
};

export const buildBulkUpdateSampleMetadataMutation = (namespaceField) => `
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

export const retryableError = (message, cause) => {
  const error = new Error(message, { cause });
  error.retryable = true;
  return error;
};

export const postGraphql = async ({
  graphqlUrl,
  query,
  variables,
  operationName,
  csrfToken,
  networkErrorPrefix = "Network error while processing bulk metadata update",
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
      `${networkErrorPrefix}: ${error?.message || "request failed"}`,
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

export const withRetry = async ({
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

      await new Promise((resolve) => {
        setTimeout(resolve, RETRY_DELAY_MS * 2 ** attempt);
      });
    }
  }
};
